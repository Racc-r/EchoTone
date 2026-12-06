package main

import (
	"crypto/subtle"
	"html/template"
	"net/http"
	"os"
	"strconv"
	"strings"
	"sync"
	"time"
)

// Admin 是运营后台：账号、设备、中继、审计与本机状态。
// 只挂在独立路径 /admin/ 下，使用服务端会话 Cookie（或 Basic 认证），
// 不接触其它站点数据；所有写操作都带 CSRF 校验并写审计。
type Admin struct {
	store    *Store
	presence *Presence
	relay    *RelayServer
	metrics  *Metrics
	host     *hostMonitor
	user     string
	pass     string
	started  time.Time
	pages    *template.Template

	mu           sync.Mutex
	sessions     map[string]*adminSession
	loginLimiter *slidingLimiter
	dataDir      string
}

type adminSession struct {
	user    string
	created time.Time
	expires time.Time
	csrf    string
}

const adminSessionTTL = 12 * time.Hour

func NewAdmin(store *Store, presence *Presence, relay *RelayServer, metrics *Metrics, host *hostMonitor, dataDir string) *Admin {
	a := &Admin{
		store:        store,
		presence:     presence,
		relay:        relay,
		metrics:      metrics,
		host:         host,
		user:         os.Getenv("ECHOTONE_ADMIN_USER"),
		pass:         os.Getenv("ECHOTONE_ADMIN_PASS"),
		started:      time.Now(),
		sessions:     make(map[string]*adminSession),
		loginLimiter: newSlidingLimiter(10, 10*time.Minute),
		dataDir:      dataDir,
	}
	a.pages = template.Must(template.New("admin").Funcs(template.FuncMap{
		"fmtTime": func(ts int64) string {
			if ts <= 0 {
				return "—"
			}
			return time.Unix(ts, 0).Format("2006-01-02 15:04")
		},
		"fmtClock": func(ts int64) string {
			if ts <= 0 {
				return "—"
			}
			return time.Unix(ts, 0).Format("15:04")
		},
		"fmtAgo": func(ts int64) string {
			if ts <= 0 {
				return "—"
			}
			d := time.Since(time.Unix(ts, 0))
			switch {
			case d < time.Minute:
				return "刚刚"
			case d < time.Hour:
				return strconv.Itoa(int(d.Minutes())) + " 分钟前"
			case d < 24*time.Hour:
				return strconv.Itoa(int(d.Hours())) + " 小时前"
			default:
				return strconv.Itoa(int(d.Hours()/24)) + " 天前"
			}
		},
		"short": func(s string, n int) string {
			r := []rune(s)
			if len(r) <= n {
				return s
			}
			return string(r[:n]) + "…"
		},
		"bytes":  func(v int64) string { return humanBytes(uint64(v)) },
		"ubytes": func(v uint64) string { return humanBytes(v) },
		"pct": func(used, total uint64) string {
			if total == 0 {
				return "0"
			}
			return strconv.Itoa(int(float64(used) / float64(total) * 100))
		},
		"pctf": func(v float64) string { return strconv.FormatFloat(v, 'f', 1, 64) },
		"dur": func(sec int64) string {
			if sec <= 0 {
				return "0s"
			}
			d := time.Duration(sec) * time.Second
			if d < time.Hour {
				return d.String()
			}
			return strconv.Itoa(int(d.Hours())) + "h" + strconv.Itoa(int(d.Minutes())%60) + "m"
		},
		"sparkline": sparkline,
		"add":       func(a, b int) int { return a + b },
		"div":       func(a, b int64) int64 { return a / b },
		"durf":      func(d time.Duration) string { return d.String() },
		"first8": func(items []*User) []*User {
			if len(items) <= 8 {
				return items
			}
			return items[:8]
		},
		"series": func(stats []HourStat, field string) []float64 {
			out := make([]float64, 0, len(stats))
			for _, st := range stats {
				switch field {
				case "requests":
					out = append(out, float64(st.Requests))
				case "errors":
					out = append(out, float64(st.Errors))
				case "registrations":
					out = append(out, float64(st.Registrations))
				case "logins":
					out = append(out, float64(st.Logins))
				case "loginFails":
					out = append(out, float64(st.LoginFails))
				case "relaySessions":
					out = append(out, float64(st.RelaySessions))
				case "relayBytes":
					out = append(out, float64(st.RelayBytes))
				}
			}
			return out
		},
		"sum": func(stats []HourStat, field string) int64 {
			var total int64
			for _, st := range stats {
				switch field {
				case "requests":
					total += st.Requests
				case "errors":
					total += st.Errors
				case "registrations":
					total += st.Registrations
				case "logins":
					total += st.Logins
				case "loginFails":
					total += st.LoginFails
				case "relaySessions":
					total += st.RelaySessions
				case "relayBytes":
					total += st.RelayBytes
				}
			}
			return total
		},
		"seq": func(n int) []int {
			out := make([]int, n)
			for i := range out {
				out[i] = i
			}
			return out
		},
	}).Parse(adminTemplates))
	return a
}

func (a *Admin) Enabled() bool { return a.user != "" && a.pass != "" }

func (a *Admin) Handler() http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if !a.Enabled() {
			http.Error(w, "管理后台未启用：请配置 ECHOTONE_ADMIN_USER / ECHOTONE_ADMIN_PASS", http.StatusServiceUnavailable)
			return
		}
		path := strings.TrimPrefix(r.URL.Path, "/admin")
		if path == "" && !strings.HasSuffix(r.URL.Path, "/") {
			http.Redirect(w, r, r.URL.Path+"/", http.StatusMovedPermanently)
			return
		}
		if path == "/login" {
			a.handleLogin(w, r)
			return
		}
		if path == "/logout" {
			a.handleLogout(w, r)
			return
		}
		sess := a.sessionFrom(r)
		if sess == nil {
			if path == "/api/stats" || path == "/api/host" {
				writeError(w, http.StatusUnauthorized, "未登录")
				return
			}
			http.Redirect(w, r, "login", http.StatusSeeOther)
			return
		}
		switch {
		case path == "" || path == "/":
			a.renderDashboard(w, r, sess)
		case path == "/users":
			a.handleUsers(w, r, sess)
		case path == "/devices":
			a.handleDevices(w, r, sess)
		case path == "/relay":
			a.handleRelay(w, r, sess)
		case path == "/audit":
			a.handleAudit(w, r, sess)
		case path == "/system":
			a.handleSystem(w, r, sess)
		case path == "/api/stats":
			a.handleStatsAPI(w, r)
		case path == "/api/host":
			a.handleHostAPI(w, r)
		default:
			http.NotFound(w, r)
		}
	})
}

// ---------- 会话 ----------

func (a *Admin) sessionFrom(r *http.Request) *adminSession {
	if c, err := r.Cookie("et_admin_session"); err == nil && c.Value != "" {
		a.mu.Lock()
		sess := a.sessions[c.Value]
		if sess != nil && sess.expires.Before(time.Now()) {
			delete(a.sessions, c.Value)
			sess = nil
		}
		a.mu.Unlock()
		if sess != nil {
			return sess
		}
	}
	// 兼容脚本化调用：Basic 认证通过后返回一个临时会话。
	if user, pass, ok := r.BasicAuth(); ok && a.authorized(r) {
		_ = user
		_ = pass
		return &adminSession{user: a.user, created: time.Now(), expires: time.Now().Add(time.Hour), csrf: ""}
	}
	return nil
}

func (a *Admin) authorized(r *http.Request) bool {
	user, pass, ok := r.BasicAuth()
	if !ok {
		return false
	}
	userOK := subtle.ConstantTimeCompare([]byte(user), []byte(a.user)) == 1
	passOK := subtle.ConstantTimeCompare([]byte(pass), []byte(a.pass)) == 1
	return userOK && passOK
}

func (a *Admin) newSession() (string, *adminSession) {
	sid := randomHex(24)
	sess := &adminSession{
		user:    a.user,
		created: time.Now(),
		expires: time.Now().Add(adminSessionTTL),
		csrf:    randomHex(16),
	}
	a.mu.Lock()
	now := time.Now()
	for k, v := range a.sessions {
		if v.expires.Before(now) {
			delete(a.sessions, k)
		}
	}
	a.sessions[sid] = sess
	a.mu.Unlock()
	return sid, sess
}

func isSecureRequest(r *http.Request) bool {
	if r.TLS != nil {
		return true
	}
	return strings.EqualFold(r.Header.Get("X-Forwarded-Proto"), "https")
}

func (a *Admin) handleLogin(w http.ResponseWriter, r *http.Request) {
	if r.Method == http.MethodPost {
		_ = r.ParseForm()
		ip := clientIP(r)
		if ok, wait := a.loginLimiter.Allow("admin-login:" + ip); !ok {
			a.renderLogin(w, r, "登录尝试过于频繁，请 "+strconv.Itoa(int(wait.Seconds()))+" 秒后再试")
			return
		}
		user := strings.TrimSpace(r.FormValue("user"))
		pass := r.FormValue("pass")
		userOK := subtle.ConstantTimeCompare([]byte(user), []byte(a.user)) == 1
		passOK := subtle.ConstantTimeCompare([]byte(pass), []byte(a.pass)) == 1
		if !userOK || !passOK {
			a.store.AppendAudit(AuditEntry{Actor: "admin:" + user, Action: "admin.login", IP: ip, UA: r.UserAgent(), Result: "denied"})
			a.renderLogin(w, r, "账号或密码不正确")
			return
		}
		a.loginLimiter.Reset("admin-login:" + ip)
		sid, _ := a.newSession()
		http.SetCookie(w, &http.Cookie{
			Name:     "et_admin_session",
			Value:    sid,
			Path:     "/admin",
			HttpOnly: true,
			Secure:   isSecureRequest(r),
			SameSite: http.SameSiteLaxMode,
			Expires:  time.Now().Add(adminSessionTTL),
		})
		a.store.AppendAudit(AuditEntry{Actor: "admin:" + user, Action: "admin.login", IP: ip, UA: r.UserAgent(), Result: "ok"})
		http.Redirect(w, r, "./", http.StatusSeeOther)
		return
	}
	a.renderLogin(w, r, "")
}

func (a *Admin) renderLogin(w http.ResponseWriter, r *http.Request, errMsg string) {
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	w.WriteHeader(http.StatusOK)
	_ = a.pages.ExecuteTemplate(w, "login", map[string]any{
		"Error": errMsg,
		"Next":  r.URL.Query().Get("next"),
	})
}

func (a *Admin) handleLogout(w http.ResponseWriter, r *http.Request) {
	if c, err := r.Cookie("et_admin_session"); err == nil {
		a.mu.Lock()
		delete(a.sessions, c.Value)
		a.mu.Unlock()
	}
	http.SetCookie(w, &http.Cookie{
		Name: "et_admin_session", Value: "", Path: "/admin",
		HttpOnly: true, MaxAge: -1, SameSite: http.SameSiteLaxMode,
	})
	http.Redirect(w, r, "login", http.StatusSeeOther)
}

func (a *Admin) checkCSRF(r *http.Request, sess *adminSession) bool {
	if sess.csrf == "" {
		return true // Basic 认证调用方没有会话 CSRF
	}
	return subtle.ConstantTimeCompare([]byte(sess.csrf), []byte(r.FormValue("csrf"))) == 1
}

func (a *Admin) logAction(r *http.Request, sess *adminSession, action, target, result, detail string) {
	if a.metrics != nil {
		a.metrics.AdminActions.Add(1)
	}
	a.store.AppendAudit(AuditEntry{
		Actor:  "admin:" + sess.user,
		Action: action,
		Target: target,
		IP:     clientIP(r),
		UA:     r.UserAgent(),
		Result: result,
		Detail: detail,
	})
}

// ---------- 页面 ----------

type adminUserRow struct {
	User       *User
	Devices    int
	LastSeen   int64
	Online     int
	RelayReady int
	Sessions   int
}

func (a *Admin) snapshot() ([]*User, []*Device) {
	users, _ := a.store.ListAllUsers()
	devices, _ := a.store.ListAllDevices()
	return users, devices
}

func (a *Admin) statsPayload() map[string]any {
	online, relayReady, _ := a.presence.Stats()
	stats, _ := a.store.ListStats(24)
	audit, _ := a.store.ListAudit(12, "")
	m := a.metrics
	return map[string]any{
		"users":      a.store.CountUsers(),
		"devices":    a.store.CountDevices(),
		"sessions":   a.store.CountSessions(),
		"online":     online,
		"relayReady": relayReady,
		"rooms":      a.relay.RoomCount(),
		"uptime":     int64(time.Since(a.started).Seconds()),
		"version":    serverVersion,
		"counters": map[string]int64{
			"requests":      m.Requests.Load(),
			"errors":        m.Errors.Load(),
			"authOK":        m.AuthOK.Load(),
			"authFail":      m.AuthFail.Load(),
			"registrations": m.Registrations.Load(),
			"relaySessions": m.RelaySessions.Load(),
			"relayRejects":  m.RelayRejects.Load(),
			"relayBytesIn":  m.RelayBytesIn.Load(),
			"relayBytesOut": m.RelayBytesOut.Load(),
			"adminActions":  m.AdminActions.Load(),
			"rateLimited":   m.RateLimited.Load(),
		},
		"host":  a.host.Snapshot(),
		"stats": stats,
		"audit": audit,
	}
}

func (a *Admin) renderDashboard(w http.ResponseWriter, r *http.Request, sess *adminSession) {
	users, devices := a.snapshot()
	payload := a.statsPayload()
	stats, _ := payload["stats"].([]HourStat)
	audit, _ := payload["audit"].([]*AuditEntry)
	_ = a.pages.ExecuteTemplate(w, "layout", map[string]any{
		"Title":   "概览",
		"Page":    "dashboard",
		"CSRF":    sess.csrf,
		"Admin":   sess.user,
		"Data":    payload,
		"Stats":   stats,
		"Audit":   audit,
		"Users":   users,
		"Devices": devices,
		"Version": serverVersion,
	})
}

func firstN[T any](items []T, n int) []T {
	if len(items) <= n {
		return items
	}
	return items[:n]
}

func (a *Admin) handleUsers(w http.ResponseWriter, r *http.Request, sess *adminSession) {
	if r.Method == http.MethodPost {
		if !a.checkCSRF(r, sess) {
			http.Error(w, "CSRF 校验失败", http.StatusForbidden)
			return
		}
		_ = r.ParseForm()
		id := r.FormValue("id")
		action := r.FormValue("action")
		switch action {
		case "disable":
			err := a.store.SetUserDisabled(id, true)
			a.logAction(r, sess, "admin.disable_user", id, resultOf(err), errText(err))
		case "enable":
			err := a.store.SetUserDisabled(id, false)
			a.logAction(r, sess, "admin.enable_user", id, resultOf(err), errText(err))
		case "reset_password":
			err := a.store.ResetUserPassword(id, r.FormValue("password"))
			a.logAction(r, sess, "admin.reset_password", id, resultOf(err), errText(err))
		case "logout_all":
			n := a.store.DeleteSessionsForUser(id)
			a.logAction(r, sess, "admin.logout_all", id, "ok", "清除会话 "+strconv.Itoa(n)+" 个")
		case "delete":
			err := a.store.DeleteUser(id)
			a.logAction(r, sess, "admin.delete_user", id, resultOf(err), errText(err))
		}
		http.Redirect(w, r, "users", http.StatusSeeOther)
		return
	}
	users, devices := a.snapshot()
	byUser := map[string][]*Device{}
	for _, d := range devices {
		byUser[d.UserID] = append(byUser[d.UserID], d)
	}
	rows := make([]adminUserRow, 0, len(users))
	for _, u := range users {
		row := adminUserRow{User: u, Devices: len(byUser[u.ID])}
		if sessions, err := a.store.ListSessionsForUser(u.ID); err == nil {
			row.Sessions = len(sessions)
		}
		for _, d := range byUser[u.ID] {
			if d.LastSeen > row.LastSeen {
				row.LastSeen = d.LastSeen
			}
			on, rr, _ := a.presence.Snapshot(d.ID)
			if on {
				row.Online++
			}
			if rr {
				row.RelayReady++
			}
		}
		rows = append(rows, row)
	}
	_ = a.pages.ExecuteTemplate(w, "layout", map[string]any{
		"Title": "用户管理",
		"Page":  "users",
		"CSRF":  sess.csrf,
		"Admin": sess.user,
		"Rows":  rows,
	})
}

func (a *Admin) handleDevices(w http.ResponseWriter, r *http.Request, sess *adminSession) {
	if r.Method == http.MethodPost {
		if !a.checkCSRF(r, sess) {
			http.Error(w, "CSRF 校验失败", http.StatusForbidden)
			return
		}
		_ = r.ParseForm()
		if r.FormValue("action") == "delete" {
			id := r.FormValue("id")
			err := a.store.DeleteDevice(id)
			a.presence.Forget(id)
			a.logAction(r, sess, "admin.delete_device", id, resultOf(err), errText(err))
		}
		http.Redirect(w, r, "devices", http.StatusSeeOther)
		return
	}
	users, devices := a.snapshot()
	names := map[string]string{}
	for _, u := range users {
		names[u.ID] = u.Username
	}
	type row struct {
		Device *Device
		Owner  string
		Online bool
		Relay  bool
	}
	rows := make([]row, 0, len(devices))
	for _, d := range devices {
		on, rr, _ := a.presence.Snapshot(d.ID)
		rows = append(rows, row{Device: d, Owner: names[d.UserID], Online: on, Relay: rr})
	}
	_ = a.pages.ExecuteTemplate(w, "layout", map[string]any{
		"Title": "设备与在线状态",
		"Page":  "devices",
		"CSRF":  sess.csrf,
		"Admin": sess.user,
		"Rows":  rows,
	})
}

func (a *Admin) handleRelay(w http.ResponseWriter, r *http.Request, sess *adminSession) {
	if r.Method == http.MethodPost {
		if !a.checkCSRF(r, sess) {
			http.Error(w, "CSRF 校验失败", http.StatusForbidden)
			return
		}
		_ = r.ParseForm()
		if r.FormValue("action") == "kick" {
			device := r.FormValue("id")
			ok := a.relay.KickRoom(device)
			result := "ok"
			if !ok {
				result = "error"
			}
			a.logAction(r, sess, "admin.kick_relay", device, result, "")
		}
		http.Redirect(w, r, "relay", http.StatusSeeOther)
		return
	}
	users, _ := a.snapshot()
	names := map[string]string{}
	for _, u := range users {
		names[u.ID] = u.Username
	}
	rooms := a.relay.Rooms()
	type row struct {
		Room  RoomView
		Owner string
	}
	rows := make([]row, 0, len(rooms))
	for _, room := range rooms {
		rows = append(rows, row{Room: room, Owner: names[room.HostUser]})
	}
	_ = a.pages.ExecuteTemplate(w, "layout", map[string]any{
		"Title":    "中继房间",
		"Page":     "relay",
		"CSRF":     sess.csrf,
		"Admin":    sess.user,
		"Rows":     rows,
		"Counters": a.statsPayload()["counters"],
	})
}

func (a *Admin) handleAudit(w http.ResponseWriter, r *http.Request, sess *adminSession) {
	action := strings.TrimSpace(r.URL.Query().Get("action"))
	entries, _ := a.store.ListAudit(200, action)
	_ = a.pages.ExecuteTemplate(w, "layout", map[string]any{
		"Title":   "审计日志",
		"Page":    "audit",
		"CSRF":    sess.csrf,
		"Admin":   sess.user,
		"Entries": entries,
		"Filter":  action,
	})
}

func (a *Admin) handleSystem(w http.ResponseWriter, r *http.Request, sess *adminSession) {
	_ = a.pages.ExecuteTemplate(w, "layout", map[string]any{
		"Title":   "系统状态",
		"Page":    "system",
		"CSRF":    sess.csrf,
		"Admin":   sess.user,
		"Host":    a.host.Snapshot(),
		"Version": serverVersion,
		"DataDir": a.dataDir,
		"Relay":   a.relay,
		"Uptime":  int64(time.Since(a.started).Seconds()),
	})
}

// ---------- JSON 接口 ----------

func (a *Admin) handleStatsAPI(w http.ResponseWriter, r *http.Request) {
	writeJSON(w, http.StatusOK, a.statsPayload())
}

func (a *Admin) handleHostAPI(w http.ResponseWriter, r *http.Request) {
	writeJSON(w, http.StatusOK, a.host.Snapshot())
}

// ---------- 小工具 ----------

func resultOf(err error) string {
	if err != nil {
		return "error"
	}
	return "ok"
}

func errText(err error) string {
	if err == nil {
		return ""
	}
	return err.Error()
}

func humanBytes(v uint64) string {
	const unit = 1024
	if v < unit {
		return strconv.FormatUint(v, 10) + " B"
	}
	div, exp := uint64(unit), 0
	for n := v / unit; n >= unit && exp < 4; n /= unit {
		div *= unit
		exp++
	}
	return strconv.FormatFloat(float64(v)/float64(div), 'f', 1, 64) + " " + []string{"KB", "MB", "GB", "TB", "PB"}[exp]
}

// sparkline 把一串数值画成 SVG 折线，返回可直接嵌入页面的 SVG 片段。
func sparkline(values []float64, width, height int, stroke string) template.HTML {
	if len(values) == 0 {
		return template.HTML("")
	}
	max := values[0]
	for _, v := range values {
		if v > max {
			max = v
		}
	}
	if max <= 0 {
		max = 1
	}
	step := float64(width) / float64(len(values)-1)
	if len(values) == 1 {
		step = 0
	}
	var b strings.Builder
	b.WriteString(`<svg viewBox="0 0 ` + strconv.Itoa(width) + ` ` + strconv.Itoa(height) + `" preserveAspectRatio="none" class="spark">`)
	b.WriteString(`<polyline fill="none" stroke="` + stroke + `" stroke-width="2" points="`)
	for i, v := range values {
		x := float64(i) * step
		y := float64(height) - (v/max)*float64(height-4) - 2
		b.WriteString(strconv.FormatFloat(x, 'f', 1, 64) + "," + strconv.FormatFloat(y, 'f', 1, 64) + " ")
	}
	b.WriteString(`"/></svg>`)
	return template.HTML(b.String())
}
