package main

import (
	"encoding/json"
	"io"
	"log"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"time"
)

const serverVersion = "2.0.0"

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

// Forget 在删除设备时清掉它的在线状态。
func (p *Presence) Forget(deviceID string) {
	p.mu.Lock()
	delete(p.devices, deviceID)
	p.mu.Unlock()
}

type API struct {
	store        *Store
	presence     *Presence
	relay        *RelayServer
	registration bool
	metrics      *Metrics
	admin        *Admin
	host         *hostMonitor
	publicHost   string
	metricsToken string
	startedAt    time.Time

	loginLimiter    *slidingLimiter
	loginIPLimiter  *slidingLimiter
	registerLimiter *slidingLimiter
	apiLimiter      *slidingLimiter
}

func NewAPI(store *Store, presence *Presence, relay *RelayServer, metrics *Metrics, host *hostMonitor, admin *Admin, registration bool, publicHost, metricsToken string) *API {
	return &API{
		store:           store,
		presence:        presence,
		relay:           relay,
		registration:    registration,
		metrics:         metrics,
		admin:           admin,
		host:            host,
		publicHost:      publicHost,
		metricsToken:    metricsToken,
		startedAt:       time.Now(),
		loginLimiter:    newSlidingLimiter(10, 10*time.Minute),
		loginIPLimiter:  newSlidingLimiter(30, 10*time.Minute),
		registerLimiter: newSlidingLimiter(10, 10*time.Minute),
		apiLimiter:      newSlidingLimiter(600, time.Minute),
	}
}

func (a *API) Handler() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", a.handleHealth)
	mux.HandleFunc("GET /readyz", a.handleReady)
	mux.HandleFunc("GET /metrics", a.handleMetrics)
	mux.HandleFunc("GET /api/v1/server", a.handleServer)
	mux.HandleFunc("POST /api/v1/auth/register", a.handleRegister)
	mux.HandleFunc("POST /api/v1/auth/login", a.handleLogin)
	mux.HandleFunc("POST /api/v1/auth/logout", a.withAuth(a.handleLogout))
	mux.HandleFunc("POST /api/v1/auth/refresh", a.withAuth(a.handleRefresh))
	mux.HandleFunc("GET /api/v1/me", a.withAuth(a.handleMe))
	mux.HandleFunc("POST /api/v1/me/password", a.withAuth(a.handleChangePassword))
	mux.HandleFunc("POST /api/v1/me/profile", a.withAuth(a.handleUpdateProfile))
	mux.HandleFunc("GET /api/v1/devices", a.withAuth(a.handleListDevices))
	mux.HandleFunc("POST /api/v1/devices/heartbeat", a.withAuth(a.handleHeartbeat))
	mux.HandleFunc("GET /api/v1/relay/info", a.withAuth(a.handleRelayInfo))
	mux.HandleFunc("/relay", a.relay.HandleWS)
	if a.admin != nil && a.admin.Enabled() {
		mux.Handle("/admin/", a.admin.Handler())
		mux.Handle("/admin", a.admin.Handler())
	}
	return chain(mux,
		withRecover,
		withRequestID,
		withSecurityHeaders,
		func(h http.Handler) http.Handler { return withAccessLog(a.metrics, h) },
	)
}

// HealthHandler 仅绑定 127.0.0.1，供本机探活；不暴露任何账号数据。
func (a *API) HealthHandler() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", a.handleHealth)
	mux.HandleFunc("GET /readyz", a.handleReady)
	return chain(mux, withRecover, withSecurityHeaders)
}

func (a *API) handleHealth(w http.ResponseWriter, r *http.Request) {
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":      true,
		"service": "echotone-account-relay",
		"version": serverVersion,
		"uptime":  int64(time.Since(a.startedAt).Seconds()),
	})
}

// handleReady 除存活外还会确认数据库可读，用于滚动发布时的流量切换。
func (a *API) handleReady(w http.ResponseWriter, r *http.Request) {
	if err := a.store.Ping(); err != nil {
		writeError(w, http.StatusServiceUnavailable, "数据库不可用")
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"ok": true, "db": true})
}

func (a *API) handleMetrics(w http.ResponseWriter, r *http.Request) {
	token := strings.TrimSpace(r.Header.Get("X-Metrics-Token"))
	allowed := a.metricsToken != "" && token != "" && token == a.metricsToken
	if !allowed && a.admin != nil && a.admin.authorized(r) {
		allowed = true
	}
	if !allowed {
		writeError(w, http.StatusForbidden, "需要指标访问令牌")
		return
	}
	online, relayReady, _ := a.presence.Stats()
	gauges := Gauges{
		Users:      a.store.CountUsers(),
		Devices:    a.store.CountDevices(),
		Sessions:   a.store.CountSessions(),
		Online:     online,
		RelayReady: relayReady,
		Rooms:      a.relay.RoomCount(),
	}
	w.Header().Set("Content-Type", "text/plain; version=0.0.4; charset=utf-8")
	w.WriteHeader(http.StatusOK)
	a.metrics.WritePrometheus(w, gauges)
}

func (a *API) handleServer(w http.ResponseWriter, r *http.Request) {
	writeJSON(w, http.StatusOK, map[string]any{
		"name":         "EchoTone 账号与中继服务",
		"version":      serverVersion,
		"registration": a.registration,
		"domain":       a.publicHost,
		"serverNow":    time.Now().Unix(),
		"features": map[string]any{
			"relay":   true,
			"refresh": true,
			"metrics": true,
		},
	})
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
	ID          string `json:"id"`
	Username    string `json:"username"`
	Nickname    string `json:"nickname"`
	CreatedAt   int64  `json:"createdAt"`
	LastLoginAt int64  `json:"lastLoginAt"`
}

func toUserPayload(u *User) *userPayload {
	return &userPayload{
		ID:          u.ID,
		Username:    u.Username,
		Nickname:    u.Nickname,
		CreatedAt:   u.CreatedAt,
		LastLoginAt: u.LastLoginAt,
	}
}

// tooMany 统一处理限流拒绝：写 Retry-After 并计数。
func (a *API) tooMany(w http.ResponseWriter, wait time.Duration, msg string) {
	if a.metrics != nil {
		a.metrics.RateLimited.Add(1)
	}
	w.Header().Set("Retry-After", strconvItoa(int(wait.Seconds())))
	writeError(w, http.StatusTooManyRequests, msg)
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
	if ok, wait := a.registerLimiter.Allow("register:" + ip); !ok {
		a.tooMany(w, wait, "操作过于频繁，请稍后再试")
		return
	}
	user, err := a.store.CreateUser(req.Username, req.Password, req.Nickname)
	if err != nil {
		a.audit(r, "", "auth.register", req.Username, "error", err.Error())
		if a.metrics != nil {
			a.metrics.AuthFail.Add(1)
		}
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}
	device, _ := a.store.RebindDevice(user.ID, req.Device.DeviceID, req.Device.Model, req.Device.Platform, req.Device.Name)
	deviceID := ""
	if device != nil {
		deviceID = device.ID
	}
	token, _, err := a.store.CreateSession(user.ID, deviceID, ip, r.UserAgent())
	if err != nil {
		writeError(w, http.StatusInternalServerError, "创建会话失败")
		return
	}
	if device != nil {
		a.presence.Touch(user.ID, device.ID, boolPtr(false))
	}
	a.store.MarkLogin(user.ID, ip)
	a.store.BumpStat("registrations", 1)
	if a.metrics != nil {
		a.metrics.Registrations.Add(1)
		a.metrics.AuthOK.Add(1)
	}
	a.audit(r, "user:"+user.Username, "auth.register", deviceID, "ok", "")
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
	username := normalizeUsername(req.Username)
	if ok, wait := a.loginIPLimiter.Allow("login-ip:" + ip); !ok {
		a.tooMany(w, wait, "登录尝试过于频繁，请稍后再试")
		return
	}
	lk := "login:" + ip + ":" + username
	if ok, wait := a.loginLimiter.Allow(lk); !ok {
		a.tooMany(w, wait, "登录尝试过于频繁，请 10 分钟后再试")
		return
	}
	user, err := a.store.GetUserByUsername(req.Username)
	if err != nil || user.Disabled || !verifyPassword(user.PasswordHash, req.Password) {
		if a.metrics != nil {
			a.metrics.AuthFail.Add(1)
		}
		a.store.BumpStat("loginFails", 1)
		a.audit(r, "user:"+username, "auth.login", "", "denied", "用户名或密码不正确")
		writeError(w, http.StatusUnauthorized, "用户名或密码不正确")
		return
	}
	a.loginLimiter.Reset(lk)
	device, err := a.store.RebindDevice(user.ID, req.Device.DeviceID, req.Device.Model, req.Device.Platform, req.Device.Name)
	if err != nil {
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}
	token, _, err := a.store.CreateSession(user.ID, device.ID, ip, r.UserAgent())
	if err != nil {
		writeError(w, http.StatusInternalServerError, "创建会话失败")
		return
	}
	a.presence.Touch(user.ID, device.ID, boolPtr(false))
	a.store.MarkLogin(user.ID, ip)
	a.store.BumpStat("logins", 1)
	if a.metrics != nil {
		a.metrics.AuthOK.Add(1)
	}
	a.audit(r, "user:"+user.Username, "auth.login", device.ID, "ok", "")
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

const authKey ctxKey = "auth"

type ctxKey string

func (a *API) withAuth(next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		ip := clientIP(r)
		if ok, wait := a.apiLimiter.Allow("api:" + ip); !ok {
			a.tooMany(w, wait, "请求过于频繁，请稍后再试")
			return
		}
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
		a.store.TouchSession(token)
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
		a.audit(r, "user:"+ac.User.Username, "auth.logout", "", "ok", "")
	}
	writeJSON(w, http.StatusOK, map[string]any{"ok": true})
}

// handleRefresh 换发新令牌并作废旧令牌，客户端可在令牌快过期时主动续期。
func (a *API) handleRefresh(w http.ResponseWriter, r *http.Request) {
	ac := authFrom(r)
	token, session, err := a.store.RotateSession(ac.Token)
	if err != nil {
		writeError(w, http.StatusUnauthorized, "登录状态已失效，请重新登录")
		return
	}
	a.audit(r, "user:"+ac.User.Username, "auth.refresh", session.DeviceID, "ok", "")
	writeJSON(w, http.StatusOK, map[string]any{
		"token":     token,
		"expiresAt": session.ExpiresAt,
	})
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
		a.audit(r, "user:"+ac.User.Username, "auth.password", "", "error", err.Error())
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}
	a.audit(r, "user:"+ac.User.Username, "auth.password", "", "ok", "")
	writeJSON(w, http.StatusOK, map[string]any{"ok": true})
}

type profileRequest struct {
	Nickname string `json:"nickname"`
}

func (a *API) handleUpdateProfile(w http.ResponseWriter, r *http.Request) {
	ac := authFrom(r)
	var req profileRequest
	if err := decodeJSON(r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "请求格式不正确")
		return
	}
	if err := a.store.SetUserNickname(ac.User.ID, req.Nickname); err != nil {
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}
	user, err := a.store.GetUserByID(ac.User.ID)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "读取账号失败")
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"user": toUserPayload(user)})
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
		"host":      a.relay.PublicHost,
		"port":      a.relay.PublicPort,
		"tls":       true,
		"version":   serverVersion,
		"path":      "/relay",
		"transport": "websocket",
	})
}

// audit 写一条审计记录；actor 为空时按请求里的登录身份或匿名处理。
func (a *API) audit(r *http.Request, actor, action, target, result, detail string) {
	if actor == "" {
		if ac := authFrom(r); ac != nil {
			actor = "user:" + ac.User.Username
		} else {
			actor = "anonymous"
		}
	}
	a.store.AppendAudit(AuditEntry{
		Actor:  actor,
		Action: action,
		Target: target,
		IP:     clientIP(r),
		UA:     r.UserAgent(),
		Result: result,
		Detail: detail,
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

func strconvItoa(v int) string { return strconv.Itoa(v) }
