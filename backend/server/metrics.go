package main

import (
	"fmt"
	"io"
	"sync/atomic"
	"time"
)

// Metrics 是进程内的累计计数，供 /metrics（Prometheus）与后台面板共用。
type Metrics struct {
	Requests      atomic.Int64
	Errors        atomic.Int64
	AuthOK        atomic.Int64
	AuthFail      atomic.Int64
	Registrations atomic.Int64
	RelaySessions atomic.Int64
	RelayRejects  atomic.Int64
	RelayBytesIn  atomic.Int64
	RelayBytesOut atomic.Int64
	AdminActions  atomic.Int64
	RateLimited   atomic.Int64
	StartedAt     time.Time
}

func NewMetrics() *Metrics {
	return &Metrics{StartedAt: time.Now()}
}

// Gauges 是需要读实时状态的指标，由调用方从 store / presence / relay 现场取。
type Gauges struct {
	Users      int
	Devices    int
	Sessions   int
	Online     int
	RelayReady int
	Rooms      int
}

// WritePrometheus 以 Prometheus 文本格式输出全部指标。
func (m *Metrics) WritePrometheus(w io.Writer, g Gauges) {
	write := func(name, help, typ string, value int64) {
		fmt.Fprintf(w, "# HELP %s %s\n# TYPE %s %s\n%s %d\n", name, help, name, typ, name, value)
	}
	write("echotone_uptime_seconds", "进程运行时长（秒）", "gauge", int64(time.Since(m.StartedAt).Seconds()))
	write("echotone_requests_total", "已处理的 HTTP 请求数", "counter", m.Requests.Load())
	write("echotone_request_errors_total", "5xx 响应数", "counter", m.Errors.Load())
	write("echotone_rate_limited_total", "被限流拒绝的请求数", "counter", m.RateLimited.Load())
	write("echotone_auth_success_total", "登录与注册成功次数", "counter", m.AuthOK.Load())
	write("echotone_auth_failure_total", "登录与注册失败次数", "counter", m.AuthFail.Load())
	write("echotone_registrations_total", "注册成功次数", "counter", m.Registrations.Load())
	write("echotone_relay_sessions_total", "中继配对成功次数", "counter", m.RelaySessions.Load())
	write("echotone_relay_rejected_total", "中继连接被拒绝次数", "counter", m.RelayRejects.Load())
	write("echotone_relay_bytes_in_total", "中继转发的上行字节数", "counter", m.RelayBytesIn.Load())
	write("echotone_relay_bytes_out_total", "中继转发的下行字节数", "counter", m.RelayBytesOut.Load())
	write("echotone_admin_actions_total", "后台管理操作次数", "counter", m.AdminActions.Load())
	write("echotone_users", "已注册账号数", "gauge", int64(g.Users))
	write("echotone_devices", "已登记设备数", "gauge", int64(g.Devices))
	write("echotone_sessions", "有效登录会话数", "gauge", int64(g.Sessions))
	write("echotone_devices_online", "90 秒内在线的设备数", "gauge", int64(g.Online))
	write("echotone_devices_relay_ready", "中继待命设备数", "gauge", int64(g.RelayReady))
	write("echotone_relay_rooms", "当前中继房间数", "gauge", int64(g.Rooms))
}
