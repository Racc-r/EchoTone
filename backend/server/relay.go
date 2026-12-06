package main

import (
	"bufio"
	"bytes"
	"crypto/tls"
	"encoding/json"
	"errors"
	"io"
	"log"
	"net"
	"net/http"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/gorilla/websocket"
)

// RelayServer 是透明的字节中继：匹配同一账号下的两台设备后原样转发，
// EchoTone 自己的握手与业务协议全部端到端保留，服务端看不到明文内容。
//
// 相比旧版，这里加了房间上限、单账号房间上限、空闲超时与字节计量，
// 并把房间状态暴露给后台面板与 /metrics。
type RelayServer struct {
	store      *Store
	presence   *Presence
	metrics    *Metrics
	PublicHost string
	PublicPort int

	MaxRooms        int
	MaxRoomsPerUser int
	IdleTimeout     time.Duration

	mu       sync.Mutex
	rooms    map[string]*relayRoom
	listener net.Listener
	closed   bool
}

type relayRoom struct {
	key       string
	id        string
	hostUser  string
	hostID    string
	hostConn  net.Conn
	hostRead  *bufio.Reader
	clientID  string
	createdAt time.Time
	matchedAt time.Time
	matched   chan struct{}
	done      chan struct{}
	closeOnce sync.Once

	bytesIn  atomic.Int64 // 客户端 -> 主机
	bytesOut atomic.Int64 // 主机 -> 客户端
	lastAct  atomic.Int64 // 最近一次有数据流动的时间（纳秒）
}

func (r *relayRoom) touch() { r.lastAct.Store(time.Now().UnixNano()) }

// RoomView 是给后台面板看的中继房间快照。
type RoomView struct {
	ID           string `json:"id"`
	HostDevice   string `json:"hostDevice"`
	HostUser     string `json:"hostUser"`
	ClientDevice string `json:"clientDevice"`
	State        string `json:"state"` // waiting / paired
	CreatedAt    int64  `json:"createdAt"`
	Seconds      int64  `json:"seconds"`
	BytesIn      int64  `json:"bytesIn"`
	BytesOut     int64  `json:"bytesOut"`
}

type relayHello struct {
	Type     string `json:"type"`
	Token    string `json:"token"`
	DeviceID string `json:"deviceId"`
	Model    string `json:"model"`
	Platform string `json:"platform"`
	Role     string `json:"role"`
	Target   string `json:"target"`
}

var relayUpgrader = websocket.Upgrader{
	ReadBufferSize:  32 * 1024,
	WriteBufferSize: 32 * 1024,
	CheckOrigin:     func(r *http.Request) bool { return true },
}

func NewRelayServer(store *Store, presence *Presence, metrics *Metrics) *RelayServer {
	return &RelayServer{
		store:           store,
		presence:        presence,
		metrics:         metrics,
		rooms:           make(map[string]*relayRoom),
		MaxRooms:        256,
		MaxRoomsPerUser: 8,
		IdleTimeout:     15 * time.Minute,
	}
}

// RoomCount 返回当前内存中的中继房间数（含等待配对与已配对）。
func (r *RelayServer) RoomCount() int {
	r.mu.Lock()
	defer r.mu.Unlock()
	return len(r.rooms)
}

// Rooms 返回房间快照，供后台面板展示。
func (r *RelayServer) Rooms() []RoomView {
	r.mu.Lock()
	rooms := make([]*relayRoom, 0, len(r.rooms))
	for _, room := range r.rooms {
		rooms = append(rooms, room)
	}
	r.mu.Unlock()

	now := time.Now()
	out := make([]RoomView, 0, len(rooms))
	for _, room := range rooms {
		state := "waiting"
		seconds := int64(now.Sub(room.createdAt).Seconds())
		if room.clientID != "" {
			state = "paired"
			if !room.matchedAt.IsZero() {
				seconds = int64(now.Sub(room.matchedAt).Seconds())
			}
		}
		out = append(out, RoomView{
			ID:           room.id,
			HostDevice:   room.hostID,
			HostUser:     room.hostUser,
			ClientDevice: room.clientID,
			State:        state,
			CreatedAt:    room.createdAt.Unix(),
			Seconds:      seconds,
			BytesIn:      room.bytesIn.Load(),
			BytesOut:     room.bytesOut.Load(),
		})
	}
	return out
}

// KickRoom 主动断开某个主机房间（后台操作）。
func (r *RelayServer) KickRoom(deviceID string) bool {
	r.mu.Lock()
	room := r.rooms[deviceID]
	r.mu.Unlock()
	if room == nil || room.hostConn == nil {
		return false
	}
	_ = room.hostConn.Close()
	return true
}

func (r *RelayServer) reject(conn net.Conn, reason string) {
	if r.metrics != nil {
		r.metrics.RelayRejects.Add(1)
	}
	writeLine(conn, map[string]any{"type": "relay_error", "reason": reason})
	_ = conn.Close()
}

// HandleWS 把 WebSocket 连接当作一条全双工字节流，交给同一套中继逻辑。
// 生产环境由 nginx 在 443 上终结 TLS 后转发到这里，避免额外开放端口。
func (s *RelayServer) HandleWS(w http.ResponseWriter, r *http.Request) {
	ws, err := relayUpgrader.Upgrade(w, r, nil)
	if err != nil {
		log.Printf("中继 WebSocket 升级失败: %v", err)
		return
	}
	ws.SetReadLimit(8 << 20)
	_ = ws.SetReadDeadline(time.Now().Add(20 * time.Second))
	_, data, err := ws.ReadMessage()
	if err != nil {
		_ = ws.Close()
		return
	}
	_ = ws.SetReadDeadline(time.Time{})
	conn := newWSConn(ws)
	// WebSocket 天然按消息分帧，首帧不要求带换行；去掉自带换行后补一个，
	// 避免残留字节被当作中继数据转发给对端。
	first := bytes.TrimRight(data, "\r\n")
	conn.pending = append(append([]byte{}, first...), '\n')
	s.handleConn(conn)
}

type wsConn struct {
	ws      *websocket.Conn
	reader  io.Reader
	pending []byte
	munge   sync.Mutex
}

func newWSConn(ws *websocket.Conn) *wsConn { return &wsConn{ws: ws} }

func (c *wsConn) Read(p []byte) (int, error) {
	if len(c.pending) > 0 {
		n := copy(p, c.pending)
		c.pending = c.pending[n:]
		return n, nil
	}
	for {
		if c.reader == nil {
			_, reader, err := c.ws.NextReader()
			if err != nil {
				return 0, err
			}
			c.reader = reader
		}
		n, err := c.reader.Read(p)
		if errors.Is(err, io.EOF) {
			c.reader = nil
			if n > 0 {
				return n, nil
			}
			continue
		}
		return n, err
	}
}

func (c *wsConn) Write(p []byte) (int, error) {
	c.munge.Lock()
	defer c.munge.Unlock()
	if err := c.ws.WriteMessage(websocket.BinaryMessage, p); err != nil {
		return 0, err
	}
	return len(p), nil
}

func (c *wsConn) Close() error                       { return c.ws.Close() }
func (c *wsConn) LocalAddr() net.Addr                { return c.ws.LocalAddr() }
func (c *wsConn) RemoteAddr() net.Addr               { return c.ws.RemoteAddr() }
func (c *wsConn) SetDeadline(t time.Time) error      { return nil }
func (c *wsConn) SetReadDeadline(t time.Time) error  { return nil }
func (c *wsConn) SetWriteDeadline(t time.Time) error { return nil }

func (s *RelayServer) ListenAndServe(addr string, tlsConfig *tls.Config) error {
	ln, err := tls.Listen("tcp", addr, tlsConfig)
	if err != nil {
		return err
	}
	s.listener = ln
	for {
		conn, err := ln.Accept()
		if err != nil {
			if s.closed {
				return nil
			}
			var ne net.Error
			if errors.As(err, &ne) && ne.Timeout() {
				continue
			}
			return err
		}
		go s.handleConn(conn)
	}
}

func (s *RelayServer) Close() {
	s.mu.Lock()
	s.closed = true
	ln := s.listener
	rooms := make([]*relayRoom, 0, len(s.rooms))
	for _, r := range s.rooms {
		rooms = append(rooms, r)
	}
	s.rooms = make(map[string]*relayRoom)
	s.mu.Unlock()
	if ln != nil {
		_ = ln.Close()
	}
	for _, r := range rooms {
		if r.hostConn != nil {
			_ = r.hostConn.Close()
		}
	}
}

func (s *RelayServer) handleConn(conn net.Conn) {
	defer func() {
		if rec := recover(); rec != nil {
			log.Printf("中继连接异常: %v", rec)
			_ = conn.Close()
		}
	}()
	_ = conn.SetDeadline(time.Now().Add(20 * time.Second))
	reader := bufio.NewReaderSize(conn, 32*1024)
	line, err := readLimitedLine(reader, 16*1024)
	if err != nil {
		_ = conn.Close()
		return
	}
	var hello relayHello
	if err := json.Unmarshal(line, &hello); err != nil || hello.Type != "relay_hello" {
		s.reject(conn, "bad_request")
		return
	}
	_ = conn.SetDeadline(time.Time{})

	session, err := s.store.GetSession(hello.Token)
	if err != nil {
		s.reject(conn, "unauthorized")
		return
	}
	user, err := s.store.GetUserByID(session.UserID)
	if err != nil || user.Disabled {
		s.reject(conn, "unauthorized")
		return
	}
	deviceID := strings.TrimSpace(hello.DeviceID)
	if deviceID == "" || len(deviceID) > 128 {
		s.reject(conn, "bad_device")
		return
	}
	switch hello.Role {
	case "host":
		s.handleHost(conn, reader, user, deviceID, hello)
	case "client":
		s.handleClient(conn, reader, user, deviceID, hello)
	default:
		s.reject(conn, "bad_role")
	}
}

func (s *RelayServer) handleHost(conn net.Conn, reader *bufio.Reader, user *User, deviceID string, hello relayHello) {
	if _, err := s.store.UpsertDevice(user.ID, deviceID, hello.Model, hello.Platform, ""); err != nil {
		s.reject(conn, "device_conflict")
		return
	}
	room := &relayRoom{
		key:       deviceID,
		id:        "room_" + randomHex(4),
		hostUser:  user.ID,
		hostID:    deviceID,
		hostConn:  conn,
		hostRead:  reader,
		createdAt: time.Now(),
		matched:   make(chan struct{}),
		done:      make(chan struct{}),
	}
	room.touch()

	s.mu.Lock()
	if s.closed {
		s.mu.Unlock()
		_ = conn.Close()
		return
	}
	if s.MaxRooms > 0 && len(s.rooms) >= s.MaxRooms {
		s.mu.Unlock()
		s.reject(conn, "server_busy")
		return
	}
	if s.MaxRoomsPerUser > 0 {
		mine := 0
		for _, existing := range s.rooms {
			if existing.hostUser == user.ID {
				mine++
			}
		}
		if mine >= s.MaxRoomsPerUser {
			s.mu.Unlock()
			s.reject(conn, "too_many_rooms")
			return
		}
	}
	if old := s.rooms[deviceID]; old != nil && old.hostConn != nil {
		_ = old.hostConn.Close()
	}
	s.rooms[deviceID] = room
	s.mu.Unlock()

	s.presence.Touch(user.ID, deviceID, boolPtr(true))
	log.Printf("中继主机上线: %s (%s)", deviceID, room.id)

	defer func() {
		s.mu.Lock()
		if s.rooms[deviceID] == room {
			delete(s.rooms, deviceID)
		}
		s.mu.Unlock()
		s.presence.SetRelay(deviceID, false)
		_ = conn.Close()
		log.Printf("中继主机离线: %s (%s) 上行 %dB 下行 %dB", deviceID, room.id, room.bytesIn.Load(), room.bytesOut.Load())
	}()

	// 等待客户端接入。用低频心跳写探测主机是否断开；匹配前不读取任何字节，
	// 避免和稍后的 pipe 争抢同一个连接。
	ticker := time.NewTicker(15 * time.Second)
	defer ticker.Stop()
	for {
		select {
		case <-room.matched:
			<-room.done
			return
		case <-ticker.C:
			if err := writeLineErr(conn, map[string]any{"type": "relay_ping"}); err != nil {
				return
			}
		}
	}
}

// claimRoom 抢占目标主机的房间；主机可能刚刚上线还没登记，
// 所以在 wait 时间内轮询等待，避免两端同时启动时误判“主机离线”。
func (s *RelayServer) claimRoom(target, clientID string, wait time.Duration) (*relayRoom, string) {
	deadline := time.Now().Add(wait)
	for {
		s.mu.Lock()
		if s.closed {
			s.mu.Unlock()
			return nil, "server_busy"
		}
		room := s.rooms[target]
		if room != nil && room.hostConn != nil {
			if room.clientID != "" {
				s.mu.Unlock()
				return nil, "busy"
			}
			room.clientID = clientID
			room.matchedAt = time.Now()
			s.mu.Unlock()
			return room, ""
		}
		s.mu.Unlock()
		if time.Now().After(deadline) {
			return nil, "host_offline"
		}
		time.Sleep(100 * time.Millisecond)
	}
}

func (s *RelayServer) handleClient(conn net.Conn, reader *bufio.Reader, user *User, deviceID string, hello relayHello) {
	target := strings.TrimSpace(hello.Target)
	if target == "" {
		s.reject(conn, "missing_target")
		return
	}
	hostDevice, err := s.store.GetDevice(target)
	if err != nil || hostDevice.UserID != user.ID {
		s.reject(conn, "not_your_device")
		return
	}
	room, reason := s.claimRoom(target, deviceID, 2*time.Second)
	if room == nil {
		s.reject(conn, reason)
		return
	}

	if _, err := s.store.UpsertDevice(user.ID, deviceID, hello.Model, hello.Platform, ""); err == nil {
		s.presence.Touch(user.ID, deviceID, nil)
	}

	writeLine(room.hostConn, map[string]any{"type": "relay_ready", "role": "host", "peer": deviceID, "room": room.id})
	writeLine(conn, map[string]any{"type": "relay_ready", "role": "client", "peer": target, "room": room.id})
	close(room.matched)
	if s.metrics != nil {
		s.metrics.RelaySessions.Add(1)
	}
	s.store.BumpStat("relaySessions", 1)
	log.Printf("中继配对建立: %s -> %s (%s)", deviceID, target, room.id)

	hostConn := &bufferedConn{Reader: room.hostRead, Conn: &activityConn{Conn: room.hostConn, room: room}}
	clientConn := &bufferedConn{Reader: reader, Conn: &activityConn{Conn: conn, room: room}}
	room.touch()
	if s.IdleTimeout > 0 {
		go s.watchIdle(room, room.hostConn, conn)
	}
	pipe(hostConn, clientConn, room)
	room.closeOnce.Do(func() { close(room.done) })

	s.mu.Lock()
	if s.rooms[target] == room {
		delete(s.rooms, target)
	}
	room.clientID = ""
	s.mu.Unlock()
	_ = room.hostConn.Close()
	s.presence.SetRelay(target, false)

	in, out := room.bytesIn.Load(), room.bytesOut.Load()
	if s.metrics != nil {
		s.metrics.RelayBytesIn.Add(in)
		s.metrics.RelayBytesOut.Add(out)
	}
	if in+out > 0 {
		s.store.BumpStat("relayBytes", in+out)
	}
}

// activityConn 在每次读到数据时刷新房间的活跃时间，用于空闲超时判断。
type activityConn struct {
	net.Conn
	room *relayRoom
}

func (c *activityConn) Read(p []byte) (int, error) {
	n, err := c.Conn.Read(p)
	if n > 0 {
		c.room.touch()
	}
	return n, err
}

// watchIdle 在房间长时间没有任何数据流动时把两端一起断开。
func (s *RelayServer) watchIdle(room *relayRoom, conns ...net.Conn) {
	ticker := time.NewTicker(30 * time.Second)
	defer ticker.Stop()
	for {
		select {
		case <-room.done:
			return
		case <-ticker.C:
			last := time.Unix(0, room.lastAct.Load())
			if time.Since(last) > s.IdleTimeout {
				log.Printf("中继房间空闲超时: %s", room.id)
				for _, c := range conns {
					_ = c.Close()
				}
				return
			}
		}
	}
}

func pipe(a, b net.Conn, room *relayRoom) {
	var wg sync.WaitGroup
	wg.Add(2)
	cp := func(dst, src net.Conn, counter *atomic.Int64) {
		defer wg.Done()
		n, _ := io.Copy(dst, src)
		counter.Add(n)
		_ = dst.Close()
		_ = src.Close()
	}
	go cp(a, b, &room.bytesOut) // 主机 -> 客户端
	go cp(b, a, &room.bytesIn)  // 客户端 -> 主机
	wg.Wait()
}

// bufferedConn 让读取从 bufio.Reader 继续，避免握手行之后已缓冲的字节丢失。
type bufferedConn struct {
	*bufio.Reader
	net.Conn
}

func (c *bufferedConn) Read(p []byte) (int, error) { return c.Reader.Read(p) }

func readLimitedLine(reader *bufio.Reader, max int) ([]byte, error) {
	var buf []byte
	for {
		chunk, err := reader.ReadSlice('\n')
		if len(buf)+len(chunk) > max {
			return nil, errors.New("line too long")
		}
		buf = append(buf, chunk...)
		if err == nil {
			return buf, nil
		}
		if errors.Is(err, bufio.ErrBufferFull) {
			continue
		}
		return nil, err
	}
}

func writeLine(conn net.Conn, payload any) {
	_ = writeLineErr(conn, payload)
}

func writeLineErr(conn net.Conn, payload any) error {
	raw, err := json.Marshal(payload)
	if err != nil {
		return err
	}
	_ = conn.SetWriteDeadline(time.Now().Add(10 * time.Second))
	_, err = conn.Write(append(raw, '\n'))
	return err
}
