package main

import (
	"encoding/json"
	"errors"
	"io"
	"log"
	"net"
	"net/http"
	"strings"
	"sync"
	"time"
)

// Presence 只保存在内存：进程重启后由客户端心跳与中继连接自动恢复。
type Presence struct {
	mu      sync.Mutex
	devices map[string]*presenceEntry
}

type presenceEntry struct {
	UserID     string
	LastSeen   int64
	RelayReady bool
}

func NewPresence() *Presence {
	return &Presence{devices: make(map[string]*presenceEntry)}
}

func (p *Presence) Touch(userID, deviceID string, relayReady *bool) {
	if deviceID == "" {
		return
	}
	p.mu.Lock()
	defer p.mu.Unlock()
	e := p.devices[deviceID]
	if e == nil {
		e = &presenceEntry{}
		p.devices[deviceID] = e
	}
	e.UserID = userID
	e.LastSeen = time.Now().Unix()
	if relayReady != nil {
		e.RelayReady = *relayReady
	}
}

func (p *Presence) SetRelay(deviceID string, ready bool) {
	p.mu.Lock()
	defer p.mu.Unlock()
	if e := p.devices[deviceID]; e != nil {
		e.RelayReady = ready
		e.LastSeen = time.Now().Unix()
	}
}

// Stats 返回 90 秒内在线的设备数与其中中继待命的设备数。
func (p *Presence) Stats() (online int, relayReady int, total int) {
	p.mu.Lock()
	defer p.mu.Unlock()
	now := time.Now().Unix()
	for _, e := range p.devices {
		total++
		if now-e.LastSeen < 90 {
			online++
			if e.RelayReady {
				relayReady++
			}
		}
	}
	return online, relayReady, total
}

func (p *Presence) Snapshot(deviceID string) (online bool, relayReady bool, lastSeen int64) {
	p.mu.Lock()
	defer p.mu.Unlock()
	e := p.devices[deviceID]
	if e == nil {
		return false, false, 0
	}
	online = time.Now().Unix()-e.LastSeen < 90
	return online, e.RelayReady && online, e.LastSeen
}

type API struct {
	store        *Store
	presence     *Presence
	relay        *RelayServer
	registration bool
	limiter      *rateLimiter
	startedAt    time.Time
	admin        *Admin
}

func NewAPI(store *Store, presence *Presence, relay *RelayServer, registration bool) *API {
	return &API{
		store:        store,
		presence:     presence,
		relay:        relay,
		registration: registration,
		limiter:      newRateLimiter(10, 10*time.Minute),
		startedAt:    time.Now(),
		admin:        NewAdmin(store, presence, relay),
	}
}

func (a *API) Handler() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", a.handleHealth)
	mux.HandleFunc("GET /api/v1/server", a.handleServer)
	mux.HandleFunc("GET /api/v1/app/release", a.handleAppRelease)
	mux.HandleFunc("POST /api/v1/auth/register", a.handleRegister)
	mux.HandleFunc("POST /api/v1/auth/login", a.handleLogin)
	mux.HandleFunc("POST /api/v1/auth/logout", a.withAuth(a.handleLogout))
	mux.HandleFunc("GET /api/v1/me", a.withAuth(a.handleMe))
	mux.HandleFunc("POST /api/v1/me/password", a.withAuth(a.handleChangePassword))
	mux.HandleFunc("GET /api/v1/devices", a.withAuth(a.handleListDevices))
	mux.HandleFunc("GET /api/v1/friends", a.withAuth(a.handleListFriends))
	mux.HandleFunc("POST /api/v1/friends", a.withAuth(a.handleAddFriend))
	mux.HandleFunc("POST /api/v1/devices/heartbeat", a.withAuth(a.handleHeartbeat))
	mux.HandleFunc("GET /api/v1/relay/info", a.withAuth(a.handleRelayInfo))
	mux.HandleFunc("/relay", a.relay.HandleWS)
	if a.admin.Enabled() {
		mux.Handle("/admin/", a.admin.Handler())
		mux.Handle("/admin", a.admin.Handler())
	}
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("X-Content-Type-Options", "nosniff")
		w.Header().Set("Cache-Control", "no-store")
		mux.ServeHTTP(w, r)
	})
}

// HealthHandler 仅绑定 127.0.0.1，供本机探活；不暴露任何账号数据。
func (a *API) HealthHandler() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", a.handleHealth)
	return mux
}

func (a *API) handleHealth(w http.ResponseWriter, r *http.Request) {
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":      true,
		"service": "echotone-account-relay",
		"uptime":  int64(time.Since(a.startedAt).Seconds()),
	})
}

func (a *API) handleServer(w http.ResponseWriter, r *http.Request) {
	writeJSON(w, http.StatusOK, map[string]any{
		"name":         "EchoTone 账号与中继服务",
		"version":      serverVersion,
		"registration": a.registration,
	})
}

const serverVersion = "1.0.0"

type appReleaseInfo struct {
	VersionName string `json:"versionName"`
	VersionCode int    `json:"versionCode"`
	ReleaseURL  string `json:"releaseUrl"`
	Notes       string `json:"notes"`
}

// latestAppRelease 保存后端记录的最新客户端版本。后续上传新版本时更新这里，
// 前端进入“我的”页后通过 /api/v1/app/release 检测并弹窗提醒。
var latestAppRelease = appReleaseInfo{
	VersionName: "28.0.1",
	VersionCode: 28,
	ReleaseURL:  "",
	Notes:       "当前已是最新版本。",
}

func (a *API) handleAppRelease(w http.ResponseWriter, r *http.Request) {
	writeJSON(w, http.StatusOK, latestAppRelease)
}

type devicePayload struct {
	DeviceID string `json:"deviceId"`
	Model    string `json:"model"`
	Platform string `json:"platform"`
	Name     string `json:"name"`
}

type authRequest struct {
	Username string        `json:"username"`
	Password string        `json:"password"`
	Nickname string        `json:"nickname"`
	Device   devicePayload `json:"device"`
}

type userPayload struct {
	ID        string `json:"id"`
	Username  string `json:"username"`
	Nickname  string `json:"nickname"`
	Tier      string `json:"tier"`
	CreatedAt int64  `json:"createdAt"`
}

func toUserPayload(u *User) *userPayload {
	return &userPayload{ID: u.ID, Username: u.Username, Nickname: u.Nickname, Tier: u.Tier, CreatedAt: u.CreatedAt}
}

func (a *API) handleRegister(w http.ResponseWriter, r *http.Request) {
	if !a.registration {
		writeError(w, http.StatusForbidden, "当前服务器未开放注册")
		return
	}
	var req authRequest
	if err := decodeJSON(r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "请求格式不正确")
		return
	}
	ip := clientIP(r)
	if !a.limiter.Allow("register:" + ip) {
		writeError(w, http.StatusTooManyRequests, "操作过于频繁，请稍后再试")
		return
	}
	user, err := a.store.CreateUser(req.Username, req.Password, req.Nickname)
	if err != nil {
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}
	device, _ := a.store.RebindDevice(user.ID, req.Device.DeviceID, req.Device.Model, req.Device.Platform, req.Device.Name)
	token, _, err := a.store.CreateSession(user.ID, req.Device.DeviceID)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "创建会话失败")
		return
	}
	if device != nil {
		a.presence.Touch(user.ID, device.ID, boolPtr(false))
	}
	log.Printf("新账号注册: %s (%s)", user.Username, user.ID)
	writeJSON(w, http.StatusOK, map[string]any{
		"token": token,
		"user":  toUserPayload(user),
	})
}

func (a *API) handleLogin(w http.ResponseWriter, r *http.Request) {
	var req authRequest
	if err := decodeJSON(r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "请求格式不正确")
		return
	}
	ip := clientIP(r)
	lk := "login:" + ip + ":" + normalizeUsername(req.Username)
	if !a.limiter.Allow(lk) {
		writeError(w, http.StatusTooManyRequests, "登录尝试过于频繁，请 10 分钟后再试")
		return
	}
	user, err := a.store.GetUserByUsername(req.Username)
	if err != nil || user.Disabled || !verifyPassword(user.PasswordHash, req.Password) {
		writeError(w, http.StatusUnauthorized, "用户名或密码不正确")
		return
	}
	a.limiter.Reset(lk)
	device, err := a.store.RebindDevice(user.ID, req.Device.DeviceID, req.Device.Model, req.Device.Platform, req.Device.Name)
	if err != nil {
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}
	token, _, err := a.store.CreateSession(user.ID, req.Device.DeviceID)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "创建会话失败")
		return
	}
	a.presence.Touch(user.ID, device.ID, boolPtr(false))
	log.Printf("账号登录: %s (%s) 设备 %s", user.Username, user.ID, device.ID)
	writeJSON(w, http.StatusOK, map[string]any{
		"token": token,
		"user":  toUserPayload(user),
	})
}

type authContext struct {
	User   *User
	Device *Device
	Token  string
}

type ctxKey string

const authKey ctxKey = "auth"

func (a *API) withAuth(next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		header := r.Header.Get("Authorization")
		if !strings.HasPrefix(header, "Bearer ") {
			writeError(w, http.StatusUnauthorized, "未登录")
			return
		}
		token := strings.TrimSpace(strings.TrimPrefix(header, "Bearer "))
		session, err := a.store.GetSession(token)
		if err != nil {
			writeError(w, http.StatusUnauthorized, "登录状态已失效，请重新登录")
			return
		}
		user, err := a.store.GetUserByID(session.UserID)
		if err != nil || user.Disabled {
			writeError(w, http.StatusUnauthorized, "账号不可用")
			return
		}
		device, err := a.store.GetDevice(session.DeviceID)
		if err != nil {
			device = nil
		}
		r = r.WithContext(withAuthContext(r.Context(), &authContext{User: user, Device: device, Token: token}))
		next(w, r)
	}
}

func (a *API) handleLogout(w http.ResponseWriter, r *http.Request) {
	ac := authFrom(r)
	if ac != nil {
		a.store.DeleteSession(ac.Token)
		if ac.Device != nil {
			a.presence.SetRelay(ac.Device.ID, false)
		}
	}
	writeJSON(w, http.StatusOK, map[string]any{"ok": true})
}

func (a *API) handleMe(w http.ResponseWriter, r *http.Request) {
	ac := authFrom(r)
	writeJSON(w, http.StatusOK, map[string]any{"user": toUserPayload(ac.User)})
}

type passwordRequest struct {
	OldPassword string `json:"oldPassword"`
	NewPassword string `json:"newPassword"`
}

func (a *API) handleChangePassword(w http.ResponseWriter, r *http.Request) {
	ac := authFrom(r)
	var req passwordRequest
	if err := decodeJSON(r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "请求格式不正确")
		return
	}
	if err := a.store.UpdatePassword(ac.User.ID, req.OldPassword, req.NewPassword); err != nil {
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"ok": true})
}

type deviceView struct {
	devicePayload
	Online     bool  `json:"online"`
	RelayReady bool  `json:"relayReady"`
	LastSeen   int64 `json:"lastSeen"`
	IsCurrent  bool  `json:"isCurrent"`
}

func (a *API) handleListDevices(w http.ResponseWriter, r *http.Request) {
	ac := authFrom(r)
	devices, err := a.store.ListDevices(ac.User.ID)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "读取设备失败")
		return
	}
	views := make([]deviceView, 0, len(devices))
	for _, d := range devices {
		online, relayReady, lastSeen := a.presence.Snapshot(d.ID)
		if !online && d.LastSeen > lastSeen {
			lastSeen = d.LastSeen
		}
		views = append(views, deviceView{
			devicePayload: devicePayload{DeviceID: d.ID, Model: d.Model, Platform: d.Platform, Name: d.Name},
			Online:        online,
			RelayReady:    relayReady,
			LastSeen:      lastSeen,
			IsCurrent:     ac.Device != nil && ac.Device.ID == d.ID,
		})
	}
	writeJSON(w, http.StatusOK, map[string]any{"devices": views})
}

type friendRequest struct {
	FriendID string `json:"friendId"`
}

func (a *API) handleListFriends(w http.ResponseWriter, r *http.Request) {
	ac := authFrom(r)
	friends, err := a.store.ListFriends(ac.User.ID)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "读取好友列表失败")
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"friends": friends})
}

func (a *API) handleAddFriend(w http.ResponseWriter, r *http.Request) {
	ac := authFrom(r)
	var req friendRequest
	if err := decodeJSON(r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "请求格式不正确")
		return
	}
	friendID := strings.TrimSpace(req.FriendID)
	if friendID == "" {
		writeError(w, http.StatusBadRequest, "好友 ID 不能为空")
		return
	}
	if err := a.store.AddFriend(ac.User.ID, friendID); err != nil {
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}
	friends, _ := a.store.ListFriends(ac.User.ID)
	writeJSON(w, http.StatusOK, map[string]any{"ok": true, "friends": friends})
}

type heartbeatRequest struct {
	Device   devicePayload `json:"device"`
	Relay    bool          `json:"relay"`
	AppState string        `json:"appState"`
}

func (a *API) handleHeartbeat(w http.ResponseWriter, r *http.Request) {
	ac := authFrom(r)
	var req heartbeatRequest
	if err := decodeJSON(r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "请求格式不正确")
		return
	}
	deviceID := req.Device.DeviceID
	if deviceID == "" {
		deviceID = ac.User.ID
	}
	device, err := a.store.UpsertDevice(ac.User.ID, deviceID, req.Device.Model, req.Device.Platform, req.Device.Name)
	if err != nil {
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}
	a.presence.Touch(ac.User.ID, device.ID, &req.Relay)
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":        true,
		"serverNow": time.Now().Unix(),
	})
}

func (a *API) handleRelayInfo(w http.ResponseWriter, r *http.Request) {
	writeJSON(w, http.StatusOK, map[string]any{
		"host":    a.relay.PublicHost,
		"port":    a.relay.PublicPort,
		"tls":     true,
		"version": serverVersion,
	})
}

// ---------- 工具 ----------

func boolPtr(v bool) *bool { return &v }

func decodeJSON(r *http.Request, dst any) error {
	defer r.Body.Close()
	dec := json.NewDecoder(io.LimitReader(r.Body, 64*1024))
	dec.DisallowUnknownFields()
	if err := dec.Decode(dst); err != nil {
		return err
	}
	return nil
}

func writeJSON(w http.ResponseWriter, status int, payload any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(payload)
}

func writeError(w http.ResponseWriter, status int, msg string) {
	writeJSON(w, status, map[string]any{"ok": false, "error": msg})
}

func clientIP(r *http.Request) string {
	if v := r.Header.Get("X-Real-IP"); v != "" {
		return v
	}
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		return r.RemoteAddr
	}
	return host
}

// rateLimiter 是进程内的固定窗口限流器，只用于登录/注册防爆破。
type rateLimiter struct {
	mu       sync.Mutex
	limit    int
	window   time.Duration
	attempts map[string]*rateEntry
}

type rateEntry struct {
	count int
	reset time.Time
}

func newRateLimiter(limit int, window time.Duration) *rateLimiter {
	return &rateLimiter{limit: limit, window: window, attempts: make(map[string]*rateEntry)}
}

func (l *rateLimiter) Allow(key string) bool {
	l.mu.Lock()
	defer l.mu.Unlock()
	now := time.Now()
	e := l.attempts[key]
	if e == nil || now.After(e.reset) {
		l.attempts[key] = &rateEntry{count: 1, reset: now.Add(l.window)}
		return true
	}
	if e.count >= l.limit {
		return false
	}
	e.count++
	return true
}

func (l *rateLimiter) Reset(key string) {
	l.mu.Lock()
	defer l.mu.Unlock()
	delete(l.attempts, key)
}

var errUnauthorized = errors.New("unauthorized")
