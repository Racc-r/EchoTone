package main

import (
	"bufio"
	"context"
	"log"
	"net"
	"net/http"
	"strings"
	"time"
)

const requestIDKey ctxKey = "requestID"

// statusRecorder 记录响应状态与字节数；实现 Hijacker，保证 WebSocket 升级不被中间件打断。
type statusRecorder struct {
	http.ResponseWriter
	status int
	bytes  int64
}

func (s *statusRecorder) WriteHeader(code int) {
	if s.status == 0 {
		s.status = code
	}
	s.ResponseWriter.WriteHeader(code)
}

func (s *statusRecorder) Write(p []byte) (int, error) {
	if s.status == 0 {
		s.status = http.StatusOK
	}
	n, err := s.ResponseWriter.Write(p)
	s.bytes += int64(n)
	return n, err
}

func (s *statusRecorder) Flush() {
	if f, ok := s.ResponseWriter.(http.Flusher); ok {
		f.Flush()
	}
}

func (s *statusRecorder) Hijack() (net.Conn, *bufio.ReadWriter, error) {
	h, ok := s.ResponseWriter.(http.Hijacker)
	if !ok {
		return nil, nil, http.ErrNotSupported
	}
	s.status = http.StatusSwitchingProtocols
	return h.Hijack()
}

func (s *statusRecorder) Unwrap() http.ResponseWriter { return s.ResponseWriter }

// withRequestID 给每个请求分配可追踪 ID，并回写到响应头。
func withRequestID(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		id := strings.TrimSpace(r.Header.Get("X-Request-Id"))
		if id == "" || len(id) > 64 {
			id = randomHex(8)
		}
		w.Header().Set("X-Request-Id", id)
		next.ServeHTTP(w, r.WithContext(context.WithValue(r.Context(), requestIDKey, id)))
	})
}

func requestIDFrom(r *http.Request) string {
	id, _ := r.Context().Value(requestIDKey).(string)
	return id
}

// withSecurityHeaders 统一加安全响应头；后台页面额外禁止被 iframe 嵌套。
func withSecurityHeaders(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		h := w.Header()
		h.Set("X-Content-Type-Options", "nosniff")
		h.Set("Referrer-Policy", "no-referrer")
		h.Set("X-Frame-Options", "SAMEORIGIN")
		h.Set("Cache-Control", "no-store")
		if strings.HasPrefix(r.URL.Path, "/admin") {
			h.Set("X-Frame-Options", "DENY")
		}
		next.ServeHTTP(w, r)
	})
}

// withRecover 兜住 panic，避免单个请求打挂整个进程。
func withRecover(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		defer func() {
			if rec := recover(); rec != nil {
				log.Printf("panic: %v method=%s path=%s id=%s", rec, r.Method, r.URL.Path, requestIDFrom(r))
				writeError(w, http.StatusInternalServerError, "服务器内部错误")
			}
		}()
		next.ServeHTTP(w, r)
	})
}

// withAccessLog 统计请求并输出访问日志；健康检查与指标这类高频接口不打日志。
func withAccessLog(m *Metrics, next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		start := time.Now()
		rec := &statusRecorder{ResponseWriter: w}
		if m != nil {
			m.Requests.Add(1)
		}
		next.ServeHTTP(rec, r)
		if rec.status == 0 {
			rec.status = http.StatusOK
		}
		if m != nil && rec.status >= 500 {
			m.Errors.Add(1)
		}
		switch r.URL.Path {
		case "/healthz", "/readyz", "/metrics":
			return
		}
		log.Printf("%s %s %d %dB %s ip=%s id=%s ua=%q",
			r.Method, r.URL.Path, rec.status, rec.bytes,
			time.Since(start).Round(time.Millisecond), clientIP(r), requestIDFrom(r), shortUA(r.UserAgent()))
	})
}

func shortUA(ua string) string {
	ua = strings.TrimSpace(ua)
	if len(ua) > 120 {
		return ua[:120] + "…"
	}
	return ua
}

// clientIP 只在本机反代（127.0.0.1）来源时才信任 X-Real-IP / X-Forwarded-For，
// 避免把客户端可控的头直接当成来源地址。
func clientIP(r *http.Request) string {
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		host = r.RemoteAddr
	}
	if ip := net.ParseIP(host); ip != nil && ip.IsLoopback() {
		if v := strings.TrimSpace(r.Header.Get("X-Real-IP")); v != "" {
			return v
		}
		if v := r.Header.Get("X-Forwarded-For"); v != "" {
			if first, _, ok := strings.Cut(v, ","); ok {
				return strings.TrimSpace(first)
			}
			return strings.TrimSpace(v)
		}
	}
	return host
}

// chain 按声明顺序从外到内包装中间件。
func chain(h http.Handler, middlewares ...func(http.Handler) http.Handler) http.Handler {
	for i := len(middlewares) - 1; i >= 0; i-- {
		h = middlewares[i](h)
	}
	return h
}
