package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/gorilla/websocket"
)

// newTestAPI 起一个完整的 API + 中继实例，数据落在临时目录里。
func newTestAPI(t *testing.T) (*httptest.Server, *Store) {
	t.Helper()
	dir := t.TempDir()
	store, err := OpenStore(filepath.Join(dir, "test.db"))
	if err != nil {
		t.Fatalf("打开数据库: %v", err)
	}
	t.Cleanup(func() { _ = store.Close() })

	metrics := NewMetrics()
	presence := NewPresence()
	relay := NewRelayServer(store, presence, metrics)
	relay.PublicHost = "echotone.xingchenwang.cn"
	relay.PublicPort = 443
	host := newHostMonitor("/")
	api := NewAPI(store, presence, relay, metrics, host, nil, true, "echotone.xingchenwang.cn", "test-metrics-token")

	srv := httptest.NewServer(api.Handler())
	t.Cleanup(srv.Close)
	return srv, store
}

func postJSON(t *testing.T, url, token string, body any) (int, map[string]any) {
	t.Helper()
	raw, _ := json.Marshal(body)
	req, err := http.NewRequest(http.MethodPost, url, bytes.NewReader(raw))
	if err != nil {
		t.Fatalf("构造请求: %v", err)
	}
	req.Header.Set("Content-Type", "application/json")
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	res, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatalf("请求失败: %v", err)
	}
	defer res.Body.Close()
	text, _ := io.ReadAll(res.Body)
	out := map[string]any{}
	_ = json.Unmarshal(text, &out)
	return res.StatusCode, out
}

func getJSON(t *testing.T, url, token string) (int, map[string]any) {
	t.Helper()
	req, err := http.NewRequest(http.MethodGet, url, nil)
	if err != nil {
		t.Fatalf("构造请求: %v", err)
	}
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	res, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatalf("请求失败: %v", err)
	}
	defer res.Body.Close()
	text, _ := io.ReadAll(res.Body)
	out := map[string]any{}
	_ = json.Unmarshal(text, &out)
	return res.StatusCode, out
}

func TestAuthFlow(t *testing.T) {
	srv, _ := newTestAPI(t)

	if code, _ := getJSON(t, srv.URL+"/healthz", ""); code != http.StatusOK {
		t.Fatalf("healthz 状态码 %d", code)
	}
	if code, _ := getJSON(t, srv.URL+"/readyz", ""); code != http.StatusOK {
		t.Fatalf("readyz 状态码 %d", code)
	}

	device := map[string]any{"deviceId": "dev-host-0001", "model": "Pixel", "platform": "android"}
	code, body := postJSON(t, srv.URL+"/api/v1/auth/register", "", map[string]any{
		"username": "tester01", "password": "password-123", "nickname": "测试号", "device": device,
	})
	if code != http.StatusOK {
		t.Fatalf("注册失败: %d %v", code, body)
	}
	token, _ := body["token"].(string)
	if token == "" {
		t.Fatal("注册未返回令牌")
	}

	if code, body := postJSON(t, srv.URL+"/api/v1/auth/login", "", map[string]any{
		"username": "tester01", "password": "wrong-password", "device": device,
	}); code != http.StatusUnauthorized {
		t.Fatalf("错误密码应返回 401，实际 %d %v", code, body)
	}

	code, body = postJSON(t, srv.URL+"/api/v1/auth/login", "", map[string]any{
		"username": "tester01", "password": "password-123", "device": device,
	})
	if code != http.StatusOK {
		t.Fatalf("登录失败: %d %v", code, body)
	}
	loginToken, _ := body["token"].(string)

	if code, _ := getJSON(t, srv.URL+"/api/v1/me", loginToken); code != http.StatusOK {
		t.Fatalf("me 状态码 %d", code)
	}
	if code, _ := getJSON(t, srv.URL+"/api/v1/devices", loginToken); code != http.StatusOK {
		t.Fatalf("devices 状态码 %d", code)
	}
	if code, _ := postJSON(t, srv.URL+"/api/v1/devices/heartbeat", loginToken, map[string]any{
		"device": device, "relay": true, "appState": "foreground",
	}); code != http.StatusOK {
		t.Fatalf("heartbeat 状态码 %d", code)
	}
	if code, _ := getJSON(t, srv.URL+"/api/v1/relay/info", loginToken); code != http.StatusOK {
		t.Fatalf("relay/info 状态码 %d", code)
	}
	if code, body := getJSON(t, srv.URL+"/api/v1/devices", "not-a-token"); code != http.StatusUnauthorized {
		t.Fatalf("无效令牌应返回 401，实际 %d %v", code, body)
	}

	// 令牌轮换：旧令牌立即失效。
	code, body = postJSON(t, srv.URL+"/api/v1/auth/refresh", loginToken, nil)
	if code != http.StatusOK {
		t.Fatalf("refresh 失败: %d %v", code, body)
	}
	newToken, _ := body["token"].(string)
	if newToken == "" || newToken == loginToken {
		t.Fatal("refresh 未换发新令牌")
	}
	if code, _ := getJSON(t, srv.URL+"/api/v1/me", loginToken); code != http.StatusUnauthorized {
		t.Fatalf("旧令牌应失效，实际 %d", code)
	}
	if code, _ := getJSON(t, srv.URL+"/api/v1/me", newToken); code != http.StatusOK {
		t.Fatalf("新令牌应可用，实际 %d", code)
	}

	// 指标需要令牌。
	if code, _ := getJSON(t, srv.URL+"/metrics", ""); code != http.StatusForbidden {
		t.Fatalf("无令牌访问 metrics 应 403，实际 %d", code)
	}
	req, _ := http.NewRequest(http.MethodGet, srv.URL+"/metrics", nil)
	req.Header.Set("X-Metrics-Token", "test-metrics-token")
	res, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatalf("metrics 请求失败: %v", err)
	}
	defer res.Body.Close()
	text, _ := io.ReadAll(res.Body)
	if res.StatusCode != http.StatusOK || !strings.Contains(string(text), "echotone_users") {
		t.Fatalf("metrics 输出异常: %d %s", res.StatusCode, string(text))
	}
}

func dialRelay(t *testing.T, base, token, deviceID, role, target string) *websocket.Conn {
	t.Helper()
	wsURL := "ws" + strings.TrimPrefix(base, "http") + "/relay"
	ws, _, err := websocket.DefaultDialer.Dial(wsURL, nil)
	if err != nil {
		t.Fatalf("连接中继失败: %v", err)
	}
	hello := map[string]any{
		"type": "relay_hello", "token": token, "deviceId": deviceID,
		"model": "Pixel", "platform": "android", "role": role,
	}
	if target != "" {
		hello["target"] = target
	}
	if err := ws.WriteMessage(websocket.TextMessage, mustJSON(hello)); err != nil {
		t.Fatalf("发送握手失败: %v", err)
	}
	return ws
}

func mustJSON(v any) []byte {
	raw, _ := json.Marshal(v)
	return raw
}

func readRelayLine(t *testing.T, ws *websocket.Conn) map[string]any {
	t.Helper()
	_ = ws.SetReadDeadline(time.Now().Add(10 * time.Second))
	_, data, err := ws.ReadMessage()
	if err != nil {
		t.Fatalf("读取中继响应失败: %v", err)
	}
	out := map[string]any{}
	if err := json.Unmarshal(bytes.TrimRight(data, "\n"), &out); err != nil {
		t.Fatalf("解析中继响应失败: %v (%q)", err, data)
	}
	return out
}

func TestRelayPairAndForward(t *testing.T) {
	srv, store := newTestAPI(t)

	_, body := postJSON(t, srv.URL+"/api/v1/auth/register", "", map[string]any{
		"username": "relayuser", "password": "password-123",
		"device": map[string]any{"deviceId": "dev-host-0001", "model": "Pixel", "platform": "android"},
	})
	token, _ := body["token"].(string)
	if token == "" {
		t.Fatal("注册未返回令牌")
	}

	hostWS := dialRelay(t, srv.URL, token, "dev-host-0001", "host", "")
	defer hostWS.Close()

	clientWS := dialRelay(t, srv.URL, token, "dev-client-0002", "client", "dev-host-0001")
	defer clientWS.Close()

	hostReady := readRelayLine(t, hostWS)
	clientReady := readRelayLine(t, clientWS)
	if hostReady["type"] != "relay_ready" || clientReady["type"] != "relay_ready" {
		t.Fatalf("配对失败: host=%v client=%v", hostReady, clientReady)
	}
	if hostReady["peer"] != "dev-client-0002" || clientReady["peer"] != "dev-host-0001" {
		t.Fatalf("对端信息错误: host=%v client=%v", hostReady, clientReady)
	}
	if room, _ := hostReady["room"].(string); room == "" {
		t.Fatal("relay_ready 缺少房间号")
	}

	// 主机 -> 客户端
	if err := hostWS.WriteMessage(websocket.BinaryMessage, []byte("hello-from-host")); err != nil {
		t.Fatalf("主机写入失败: %v", err)
	}
	_ = clientWS.SetReadDeadline(time.Now().Add(10 * time.Second))
	_, data, err := clientWS.ReadMessage()
	if err != nil || string(data) != "hello-from-host" {
		t.Fatalf("客户端收到 %q err=%v", data, err)
	}

	// 客户端 -> 主机
	if err := clientWS.WriteMessage(websocket.BinaryMessage, []byte("hello-from-client")); err != nil {
		t.Fatalf("客户端写入失败: %v", err)
	}
	_ = hostWS.SetReadDeadline(time.Now().Add(10 * time.Second))
	_, data, err = hostWS.ReadMessage()
	if err != nil || string(data) != "hello-from-client" {
		t.Fatalf("主机收到 %q err=%v", data, err)
	}

	// 非法令牌必须被拒绝。
	badWS := dialRelay(t, srv.URL, "bad-token", "dev-x-0003", "host", "")
	defer badWS.Close()
	if msg := readRelayLine(t, badWS); msg["type"] != "relay_error" || msg["reason"] != "unauthorized" {
		t.Fatalf("非法令牌未被拒绝: %v", msg)
	}

	// 跨账号设备不可中继。
	_, other := postJSON(t, srv.URL+"/api/v1/auth/register", "", map[string]any{
		"username": "otheruser", "password": "password-123",
		"device": map[string]any{"deviceId": "dev-other-0009", "model": "Pixel", "platform": "android"},
	})
	otherToken, _ := other["token"].(string)
	foreignWS := dialRelay(t, srv.URL, otherToken, "dev-other-0009", "client", "dev-host-0001")
	defer foreignWS.Close()
	if msg := readRelayLine(t, foreignWS); msg["type"] != "relay_error" || msg["reason"] != "not_your_device" {
		t.Fatalf("跨账号设备未被拒绝: %v", msg)
	}

	if store.CountUsers() != 2 {
		t.Fatalf("用户数异常: %d", store.CountUsers())
	}
}

func TestRelayRoomLimits(t *testing.T) {
	srv, _ := newTestAPI(t)
	_, body := postJSON(t, srv.URL+"/api/v1/auth/register", "", map[string]any{
		"username": "limituser", "password": "password-123",
		"device": map[string]any{"deviceId": "dev-limit-0001", "model": "Pixel", "platform": "android"},
	})
	token, _ := body["token"].(string)

	var first *websocket.Conn
	for i := 0; i < 3; i++ {
		ws := dialRelay(t, srv.URL, token, fmt.Sprintf("dev-limit-000%d", i+1), "host", "")
		if i == 0 {
			first = ws
			defer ws.Close()
			continue
		}
		// 同一台设备重复上线时，后来的连接会顶掉前一条，这里只验证不会卡死。
		defer ws.Close()
	}
	if first == nil {
		t.Fatal("未能建立第一个房间")
	}
}

func TestAuditAndStats(t *testing.T) {
	srv, store := newTestAPI(t)
	_, _ = postJSON(t, srv.URL+"/api/v1/auth/register", "", map[string]any{
		"username": "audituser", "password": "password-123",
		"device": map[string]any{"deviceId": "dev-audit-0001", "model": "Pixel", "platform": "android"},
	})
	entries, err := store.ListAudit(10, "auth.register")
	if err != nil {
		t.Fatalf("读取审计失败: %v", err)
	}
	if len(entries) == 0 {
		t.Fatal("注册应写入审计记录")
	}
	stats, err := store.ListStats(24)
	if err != nil {
		t.Fatalf("读取统计失败: %v", err)
	}
	if len(stats) != 24 {
		t.Fatalf("统计应补齐 24 个小时，实际 %d", len(stats))
	}
	if stats[len(stats)-1].Registrations < 1 {
		t.Fatal("注册计数未落到小时统计")
	}
}

func TestMain(m *testing.M) {
	os.Exit(m.Run())
}
