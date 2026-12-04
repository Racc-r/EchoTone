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
	"time"

	"github.com/gorilla/websocket"
)

// RelayServer 是透明的 TCP 中继：匹配同一账号下的两台设备后，
// 原样转发字节流，EchoTone 现有的验证码 + HMAC 握手全部端到端保留。
type RelayServer struct {
	store      *Store
	presence   *Presence
	PublicHost string
	PublicPort int

	mu       sync.Mutex
	rooms    map[string]*relayRoom
	listener net.Listener
	closed   bool
}

type relayRoom struct {
	key       string
	hostUser  string
	hostID    string
	hostConn  net.Conn
	hostRead  *bufio.Reader
	clientID  string
	matched   chan struct{}
	done      chan struct{}
	closeOnce sync.Once
}

// RoomCount 返回当前内存中的中继房间数（含等待配对与已配对）。
func (r *RelayServer) RoomCount() int {
	r.mu.Lock()
	defer r.mu.Unlock()
	return len(r.rooms)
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

func NewRelayServer(store *Store, presence *Presence) *RelayServer {
	return &RelayServer{
		store:    store,
		presence: presence,
		rooms:    make(map[string]*relayRoom),
	}
}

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
		writeLine(conn, map[string]any{"type": "relay_error", "reason": "bad_request"})
		_ = conn.Close()
		return
	}
	_ = conn.SetDeadline(time.Time{})

	session, err := s.store.GetSession(hello.Token)
	if err != nil {
		writeLine(conn, map[string]any{"type": "relay_error", "reason": "unauthorized"})
		_ = conn.Close()
		return
	}
	user, err := s.store.GetUserByID(session.UserID)
	if err != nil || user.Disabled {
		writeLine(conn, map[string]any{"type": "relay_error", "reason": "unauthorized"})
		_ = conn.Close()
		return
	}
	deviceID := strings.TrimSpace(hello.DeviceID)
	if deviceID == "" || len(deviceID) > 128 {
		writeLine(conn, map[string]any{"type": "relay_error", "reason": "bad_device"})
		_ = conn.Close()
		return
	}
	switch hello.Role {
	case "host":
		s.handleHost(conn, reader, user, deviceID, hello)
	case "client":
		s.handleClient(conn, reader, user, deviceID, hello)
	default:
		writeLine(conn, map[string]any{"type": "relay_error", "reason": "bad_role"})
		_ = conn.Close()
	}
}

func (s *RelayServer) handleHost(conn net.Conn, reader *bufio.Reader, user *User, deviceID string, hello relayHello) {
	if _, err := s.store.UpsertDevice(user.ID, deviceID, hello.Model, hello.Platform, ""); err != nil {
		writeLine(conn, map[string]any{"type": "relay_error", "reason": "device_conflict"})
		_ = conn.Close()
		return
	}
	room := &relayRoom{
		key:      deviceID,
		hostUser: user.ID,
		hostID:   deviceID,
		hostConn: conn,
		hostRead: reader,
		matched:  make(chan struct{}),
		done:     make(chan struct{}),
	}
	s.mu.Lock()
	if s.closed {
		s.mu.Unlock()
		_ = conn.Close()
		return
	}
	if old := s.rooms[deviceID]; old != nil && old.hostConn != nil {
		_ = old.hostConn.Close()
	}
	s.rooms[deviceID] = room
	s.mu.Unlock()

	s.presence.Touch(user.ID, deviceID, boolPtr(true))
	log.Printf("中继主机上线: %s", deviceID)

	defer func() {
		s.mu.Lock()
		if s.rooms[deviceID] == room {
			delete(s.rooms, deviceID)
		}
		s.mu.Unlock()
		s.presence.SetRelay(deviceID, false)
		_ = conn.Close()
		log.Printf("中继主机离线: %s", deviceID)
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

func (s *RelayServer) handleClient(conn net.Conn, reader *bufio.Reader, user *User, deviceID string, hello relayHello) {
	target := strings.TrimSpace(hello.Target)
	if target == "" {
		writeLine(conn, map[string]any{"type": "relay_error", "reason": "missing_target"})
		_ = conn.Close()
		return
	}
	hostDevice, err := s.store.GetDevice(target)
	if err != nil || hostDevice.UserID != user.ID {
		writeLine(conn, map[string]any{"type": "relay_error", "reason": "not_your_device"})
		_ = conn.Close()
		return
	}
	s.mu.Lock()
	room := s.rooms[target]
	if room == nil || room.hostConn == nil {
		s.mu.Unlock()
		writeLine(conn, map[string]any{"type": "relay_error", "reason": "host_offline"})
		_ = conn.Close()
		return
	}
	if room.clientID != "" {
		s.mu.Unlock()
		writeLine(conn, map[string]any{"type": "relay_error", "reason": "busy"})
		_ = conn.Close()
		return
	}
	room.clientID = deviceID
	s.mu.Unlock()

	if _, err := s.store.UpsertDevice(user.ID, deviceID, hello.Model, hello.Platform, ""); err == nil {
		s.presence.Touch(user.ID, deviceID, nil)
	}

	writeLine(room.hostConn, map[string]any{"type": "relay_ready", "role": "host", "peer": deviceID})
	writeLine(conn, map[string]any{"type": "relay_ready", "role": "client", "peer": target})
	close(room.matched)
	log.Printf("中继配对建立: %s -> %s", deviceID, target)

	hostConn := &bufferedConn{Reader: room.hostRead, Conn: room.hostConn}
	clientConn := &bufferedConn{Reader: reader, Conn: conn}
	pipe(hostConn, clientConn)
	room.closeOnce.Do(func() { close(room.done) })

	s.mu.Lock()
	if s.rooms[target] == room {
		delete(s.rooms, target)
	}
	room.clientID = ""
	s.mu.Unlock()
	_ = room.hostConn.Close()
	s.presence.SetRelay(target, false)
}

func pipe(a, b net.Conn) {
	var wg sync.WaitGroup
	wg.Add(2)
	cp := func(dst, src net.Conn) {
		defer wg.Done()
		_, _ = io.Copy(dst, src)
		_ = dst.Close()
		_ = src.Close()
	}
	go cp(a, b)
	go cp(b, a)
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
