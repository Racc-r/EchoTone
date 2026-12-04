package main

import (
	"crypto/rand"
	"crypto/subtle"
	"encoding/hex"
	"fmt"
	"html/template"
	"net/http"
	"os"
	"sort"
	"strings"
	"time"
)

// Admin 是一个极简运营后台：账号、设备、平台链路与在线情况。
// 只挂在独立路径 /admin/ 下，使用 HTTP Basic 认证，不接触其它站点数据。
type Admin struct {
	store    *Store
	presence *Presence
	relay    *RelayServer
	user     string
	pass     string
	started  time.Time
	pages    *template.Template
}

func NewAdmin(store *Store, presence *Presence, relay *RelayServer) *Admin {
	a := &Admin{
		store:    store,
		presence: presence,
		relay:    relay,
		user:     os.Getenv("ECHOTONE_ADMIN_USER"),
		pass:     os.Getenv("ECHOTONE_ADMIN_PASS"),
		started:  time.Now(),
	}
	a.pages = template.Must(template.New("admin").Funcs(template.FuncMap{
		"fmtTime": func(ts int64) string {
			if ts <= 0 {
				return "—"
			}
			return time.Unix(ts, 0).Format("2006-01-02 15:04")
		},
		"short": func(s string, n int) string {
			if len(s) <= n {
				return s
			}
			return s[:n] + "…"
		},
		"add": func(a, b int) int { return a + b },
	}).Parse(adminTemplates))
	return a
}

func (a *Admin) Enabled() bool { return a.pass != "" }

func (a *Admin) Handler() http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if !a.Enabled() {
			http.Error(w, "管理后台未启用：请配置 ECHOTONE_ADMIN_PASS", http.StatusServiceUnavailable)
			return
		}
		if !a.authorized(r) {
			w.Header().Set("WWW-Authenticate", `Basic realm="EchoTone Admin"`)
			http.Error(w, "需要登录", http.StatusUnauthorized)
			return
		}
		path := strings.TrimPrefix(r.URL.Path, "/admin")
		switch {
		case path == "" || path == "/":
			a.renderDashboard(w, r)
		case path == "/users":
			a.handleUsers(w, r)
		case path == "/devices":
			a.handleDevices(w, r)
		case path == "/links":
			a.handleLinks(w, r)
		default:
			http.NotFound(w, r)
		}
	})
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

type adminUserRow struct {
	User       *User
	Devices    int
	LastSeen   int64
	Online     int
	RelayReady int
}

func (a *Admin) snapshot() ([]*User, []*Device) {
	users, _ := a.store.ListAllUsers()
	devices, _ := a.store.ListAllDevices()
	return users, devices
}

func (a *Admin) renderDashboard(w http.ResponseWriter, r *http.Request) {
	users, devices := a.snapshot()
	online, relay, _ := a.presence.Stats()
	_ = a.pages.ExecuteTemplate(w, "layout", map[string]any{
		"Title":        "概览",
		"Page":         "dashboard",
		"Users":        len(users),
		"Devices":      len(devices),
		"Online":       online,
		"Relay":        relay,
		"Rooms":        a.relay.RoomCount(),
		"Uptime":       int64(time.Since(a.started).Seconds()),
		"RecentUsers":  firstN(users, 8),
		"RecentDevice": firstN(devices, 8),
	})
}

func firstN[T any](items []T, n int) []T {
	if len(items) <= n {
		return items
	}
	return items[:n]
}

func (a *Admin) handleUsers(w http.ResponseWriter, r *http.Request) {
	if r.Method == http.MethodPost {
		if !a.checkCSRF(r) {
			http.Error(w, "CSRF 校验失败", http.StatusForbidden)
			return
		}
		_ = r.ParseForm()
		id := r.FormValue("id")
		action := r.FormValue("action")
		switch action {
		case "disable":
			_ = a.store.SetUserDisabled(id, true)
		case "enable":
			_ = a.store.SetUserDisabled(id, false)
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
		"Rows":  rows,
		"CSRF":  a.csrfToken(w, r),
	})
}

func (a *Admin) handleDevices(w http.ResponseWriter, r *http.Request) {
	if r.Method == http.MethodPost {
		if !a.checkCSRF(r) {
			http.Error(w, "CSRF 校验失败", http.StatusForbidden)
			return
		}
		_ = r.ParseForm()
		if r.FormValue("action") == "delete" {
			_ = a.store.DeleteDevice(r.FormValue("id"))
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
		"Rows":  rows,
		"CSRF":  a.csrfToken(w, r),
	})
}

func (a *Admin) handleLinks(w http.ResponseWriter, r *http.Request) {
	online, relay, _ := a.presence.Stats()
	_ = a.pages.ExecuteTemplate(w, "layout", map[string]any{
		"Title":  "平台数据与链接",
		"Page":   "links",
		"Online": online,
		"Relay":  relay,
		"Rooms":  a.relay.RoomCount(),
		"Uptime": int64(time.Since(a.started).Seconds()),
	})
}

func (a *Admin) csrfToken(w http.ResponseWriter, r *http.Request) string {
	if c, err := r.Cookie("et_admin_csrf"); err == nil && len(c.Value) >= 16 {
		return c.Value
	}
	buf := make([]byte, 16)
	_, _ = rand.Read(buf)
	token := hex.EncodeToString(buf)
	http.SetCookie(w, &http.Cookie{
		Name:     "et_admin_csrf",
		Value:    token,
		Path:     "/",
		HttpOnly: true,
		SameSite: http.SameSiteStrictMode,
	})
	return token
}

func (a *Admin) checkCSRF(r *http.Request) bool {
	c, err := r.Cookie("et_admin_csrf")
	if err != nil || c.Value == "" {
		return false
	}
	return subtle.ConstantTimeCompare([]byte(c.Value), []byte(r.FormValue("csrf"))) == 1
}

var _ = fmt.Sprintf
var _ = sort.Strings

const adminTemplates = `
{{define "layout"}}<!doctype html>
<html lang="zh-CN"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>{{.Title}} · EchoTone 管理后台</title>
<style>
:root{--bg:#f5f6f8;--card:#fff;--ink:#17181a;--muted:#6b7280;--line:#e5e7eb;--accent:#2563eb;--danger:#dc2626;--ok:#16a34a}
*{box-sizing:border-box}body{margin:0;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI","PingFang SC","Microsoft YaHei",sans-serif;background:var(--bg);color:var(--ink)}
header{background:#111827;color:#fff;padding:14px 22px;display:flex;align-items:center;gap:18px;flex-wrap:wrap}
header b{font-size:16px;letter-spacing:.5px}header a{color:#cbd5e1;text-decoration:none;font-size:14px}header a.on{color:#fff;font-weight:600}
main{max-width:1120px;margin:26px auto;padding:0 18px}
h1{font-size:20px;margin:0 0 18px}
.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(180px,1fr));gap:14px}
.card{background:var(--card);border:1px solid var(--line);border-radius:14px;padding:18px}
.card .k{color:var(--muted);font-size:13px}.card .v{font-size:28px;font-weight:700;margin-top:6px}
table{width:100%;border-collapse:collapse;background:#fff;border:1px solid var(--line);border-radius:14px;overflow:hidden}
th,td{padding:11px 12px;border-bottom:1px solid var(--line);font-size:13px;text-align:left;vertical-align:middle}
th{background:#fafafa;color:var(--muted);font-weight:600}
tr:last-child td{border-bottom:none}
.tag{display:inline-block;padding:2px 8px;border-radius:999px;font-size:12px}
.ok{background:#dcfce7;color:#166534}.off{background:#f3f4f6;color:#6b7280}.bad{background:#fee2e2;color:#991b1b}
button{border:1px solid var(--line);background:#fff;border-radius:8px;padding:6px 10px;font-size:12px;cursor:pointer}
button.danger{color:var(--danger);border-color:#fecaca}
code{background:#f3f4f6;padding:2px 6px;border-radius:6px;font-size:12px}
.row{display:flex;gap:10px;align-items:center;flex-wrap:wrap}
.muted{color:var(--muted);font-size:12px}
</style></head><body>
<header><b>EchoTone 管理后台</b>
<a href="./" class="{{if eq .Page "dashboard"}}on{{end}}">概览</a>
<a href="users" class="{{if eq .Page "users"}}on{{end}}">用户</a>
<a href="devices" class="{{if eq .Page "devices"}}on{{end}}">设备</a>
<a href="links" class="{{if eq .Page "links"}}on{{end}}">平台与链接</a>
</header><main>
<h1>{{.Title}}</h1>
{{if eq .Page "dashboard"}}
<div class="grid">
<div class="card"><div class="k">注册用户</div><div class="v">{{.Users}}</div></div>
<div class="card"><div class="k">登记设备</div><div class="v">{{.Devices}}</div></div>
<div class="card"><div class="k">90 秒内在线</div><div class="v">{{.Online}}</div></div>
<div class="card"><div class="k">中继待命设备</div><div class="v">{{.Relay}}</div></div>
<div class="card"><div class="k">当前中继房间</div><div class="v">{{.Rooms}}</div></div>
<div class="card"><div class="k">服务运行时长</div><div class="v">{{.Uptime}}s</div></div>
</div>
<h1 style="margin-top:28px">最近注册</h1>
<table><tr><th>用户名</th><th>昵称</th><th>注册时间</th><th>状态</th></tr>
{{range .RecentUsers}}<tr><td>{{.Username}}</td><td>{{.Nickname}}</td><td>{{fmtTime .CreatedAt}}</td><td>{{if .Disabled}}<span class="tag bad">已禁用</span>{{else}}<span class="tag ok">正常</span>{{end}}</td></tr>{{else}}<tr><td colspan="4" class="muted">暂无</td></tr>{{end}}
</table>
<h1 style="margin-top:28px">最近活跃设备</h1>
<table><tr><th>设备</th><th>机型</th><th>最后心跳</th></tr>
{{range .RecentDevice}}<tr><td><code>{{short .ID 18}}</code></td><td>{{.Model}}</td><td>{{fmtTime .LastSeen}}</td></tr>{{else}}<tr><td colspan="3" class="muted">暂无</td></tr>{{end}}
</table>
{{end}}

{{if eq .Page "users"}}
<table><tr><th>用户名</th><th>昵称</th><th>设备</th><th>在线</th><th>最后活跃</th><th>状态</th><th>操作</th></tr>
{{range .Rows}}<tr>
<td>{{.User.Username}}</td><td>{{.User.Nickname}}</td><td>{{.Devices}}</td><td>{{.Online}}</td><td>{{fmtTime .LastSeen}}</td>
<td>{{if .User.Disabled}}<span class="tag bad">已禁用</span>{{else}}<span class="tag ok">正常</span>{{end}}</td>
<td>
<form method="post" action="users" style="display:inline">
<input type="hidden" name="csrf" value="{{$.CSRF}}"><input type="hidden" name="id" value="{{.User.ID}}">
{{if .User.Disabled}}<input type="hidden" name="action" value="enable"><button>恢复</button>{{else}}<input type="hidden" name="action" value="disable"><button class="danger">禁用</button>{{end}}
</form>
</td></tr>{{else}}<tr><td colspan="7" class="muted">还没有用户</td></tr>{{end}}
</table>
{{end}}

{{if eq .Page "devices"}}
<table><tr><th>设备 ID</th><th>归属账号</th><th>机型</th><th>平台</th><th>在线</th><th>中继</th><th>最后心跳</th><th></th></tr>
{{range .Rows}}<tr>
<td><code>{{short .Device.ID 22}}</code></td><td>{{.Owner}}</td><td>{{.Device.Model}}</td><td>{{.Device.Platform}}</td>
<td>{{if .Online}}<span class="tag ok">在线</span>{{else}}<span class="tag off">离线</span>{{end}}</td>
<td>{{if .Relay}}<span class="tag ok">待命</span>{{else}}<span class="tag off">—</span>{{end}}</td>
<td>{{fmtTime .Device.LastSeen}}</td>
<td><form method="post" action="devices" onsubmit="return confirm('删除该设备并清掉它的登录态？')">
<input type="hidden" name="csrf" value="{{$.CSRF}}"><input type="hidden" name="id" value="{{.Device.ID}}"><input type="hidden" name="action" value="delete">
<button class="danger">删除</button></form></td>
</tr>{{else}}<tr><td colspan="8" class="muted">还没有登记设备</td></tr>{{end}}
</table>
{{end}}

{{if eq .Page "links"}}
<div class="grid">
<div class="card"><div class="k">在线设备</div><div class="v">{{.Online}}</div></div>
<div class="card"><div class="k">中继待命</div><div class="v">{{.Relay}}</div></div>
<div class="card"><div class="k">中继房间</div><div class="v">{{.Rooms}}</div></div>
</div>
<div class="card" style="margin-top:16px">
<div class="k">客户端使用的固定入口</div>
<p><code>https://echotone.local/echotone</code> — 账号 API（SNI 固定，证书内置）</p>
<p><code>wss://echotone.local/echotone/relay</code> — 跨网络中继</p>
<p><code>https://echotone.local/echotone/healthz</code> — 健康检查</p>
<p class="muted">实际地址由启动参数与 nginx 配置决定；公网只开放 22/80/443。</p>
</div>
<div class="card" style="margin-top:16px">
<div class="k">本机服务</div>
<p>systemd：<code>echotone-server</code> · 监听 <code>127.0.0.1:18082</code> · 数据 <code>/srv/echotone/data/echotone.db</code></p>
<p>运行时长：{{.Uptime}} 秒</p>
</div>
{{end}}
</main></body></html>{{end}}
`
