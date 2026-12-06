# EchoTone 账号与中继服务

EchoTone（同频）的账号、设备在线状态与跨网中继服务端。独立域名、独立进程、独立数据文件，
与服务器上的其它站点不共享任何数据。

- 入口域名：`https://echotone.xingchenwang.cn`（443 由 nginx 终结 TLS，证书为公网 CA 签发）
- 后台：`https://echotone.xingchenwang.cn/admin/`
- 数据：`/srv/echotone/data/echotone.db`（bbolt，账号 / 设备 / 会话 / 审计 / 小时统计）

## 目录

| 文件 | 作用 |
| --- | --- |
| `main.go` | 启动参数、HTTP 服务、优雅退出、后台清理任务 |
| `api.go` | 账号与设备 API、限流、审计、指标挂载 |
| `store.go` | bbolt 存储：用户、设备、会话、小时统计 |
| `relay.go` | WebSocket 字节中继：房间、限额、空闲超时、流量计量 |
| `admin.go` / `admin_templates.go` | 运营后台：概览、用户、设备、中继、审计、系统 |
| `metrics.go` | Prometheus 文本指标 |
| `sysinfo.go` | 本机 /proc 采样（CPU、内存、磁盘、负载、网络） |
| `audit.go` | 审计日志（保留最近 5000 条） |
| `ratelimit.go` | 滑动窗口限流器 |
| `middleware.go` | 请求 ID、访问日志、安全响应头、panic 兜底 |
| `server_test.go` | 账号流程与中继配对的集成测试 |

## 构建与测试

```bash
go build -o echotone-server .
go test ./...
```

## 启动参数

| 参数 | 默认值 | 说明 |
| --- | --- | --- |
| `-data` | `/srv/echotone/data` | 数据目录 |
| `-http` | `127.0.0.1:18082` | API 监听地址（生产由 nginx 反代） |
| `-public-host` | `echotone.xingchenwang.cn` | 对外公布的入口域名 |
| `-public-port` | `443` | 对外公布的入口端口 |
| `-registration` | `true` | 是否开放注册 |
| `-max-rooms` | `256` | 中继房间总数上限 |
| `-max-rooms-per-user` | `8` | 单账号中继房间上限 |
| `-relay-idle` | `15m` | 房间空闲超时 |
| `-metrics-token` | 环境变量 `ECHOTONE_METRICS_TOKEN` | `/metrics` 访问令牌 |
| `-relay` / `-cert` / `-key` | 空 | 可选：直连 TLS 中继与自带证书 |

环境变量：`ECHOTONE_ADMIN_USER`、`ECHOTONE_ADMIN_PASS`（后台账号密码，缺一则后台关闭）。

## 接口

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| GET | `/healthz` | 存活探针 |
| GET | `/readyz` | 就绪探针（含数据库可读） |
| GET | `/metrics` | Prometheus 指标（需 `X-Metrics-Token` 或后台会话） |
| GET | `/api/v1/server` | 服务信息、版本、是否开放注册 |
| POST | `/api/v1/auth/register` | 注册并登录，返回令牌 |
| POST | `/api/v1/auth/login` | 登录，返回令牌 |
| POST | `/api/v1/auth/logout` | 退出（需 Bearer） |
| POST | `/api/v1/auth/refresh` | 换发新令牌，旧令牌立即作废 |
| GET | `/api/v1/me` | 当前账号 |
| POST | `/api/v1/me/password` | 修改密码 |
| POST | `/api/v1/me/profile` | 修改昵称 |
| GET | `/api/v1/devices` | 同账号设备与在线 / 中继状态 |
| POST | `/api/v1/devices/heartbeat` | 设备心跳（上报是否中继待命） |
| GET | `/api/v1/relay/info` | 中继入口信息 |
| WS | `/relay` | 跨网中继（见下） |

所有 JSON 请求体限制 64 KB 且拒绝未知字段；登录、注册与后台登录都有滑动窗口限流，
被拒绝时返回 `429` 与 `Retry-After`。

## 中继协议

客户端连上 `wss://<域名>/relay` 后先发一行 JSON 握手：

```json
{"type":"relay_hello","token":"<登录令牌>","deviceId":"<本机设备>","model":"Pixel","platform":"android","role":"host"}
{"type":"relay_hello","token":"<登录令牌>","deviceId":"<本机设备>","role":"client","target":"<对方设备>"}
```

服务端响应：

| 类型 | 含义 |
| --- | --- |
| `relay_ready` | 配对成功，带 `role`、`peer`、`room`，之后双方字节原样转发 |
| `relay_ping` | 主机等待接入期间的心跳，客户端直接忽略 |
| `relay_error` | 拒绝，带 `reason`：`unauthorized` / `host_offline` / `busy` / `not_your_device` / `device_conflict` / `missing_target` / `bad_device` / `bad_role` / `server_busy` / `too_many_rooms` |

中继只做透明转发，EchoTone 自己的握手与业务协议端到端保留，服务端看不到明文内容。

## 部署

```bash
# 1. 目录与二进制
install -d -o echotone -g echotone /srv/echotone/{bin,data}
install -o echotone -g echotone -m 750 echotone-server /srv/echotone/bin/

# 2. 后台凭据
cat >/etc/echotone/admin.env <<'EOF'
ECHOTONE_ADMIN_USER=admin
ECHOTONE_ADMIN_PASS=<强密码>
ECHOTONE_METRICS_TOKEN=<随机串>
EOF
chmod 600 /etc/echotone/admin.env

# 3. 服务单元（见 deploy/echotone-server.service）后启动
systemctl daemon-reload && systemctl enable --now echotone-server

# 4. nginx（见 deploy/echotone.xingchenwang.cn.conf）
nginx -t && systemctl reload nginx
```

## 客户端接入

客户端接入层在 `lib/account/`（账号与设备）与 `lib/network/relay_tunnel.dart`（中继隧道），
`ShareSession` 通过 `SessionLink` 抽象同时支持局域网 Socket 与中继隧道：

```dart
// 被控端：登录后开启中继待命
await session.enableRelayHost();

// 主控端：连接同账号下中继待命的设备
await session.connectRelayDevice(targetDeviceId: device.deviceId, label: device.title);
```

域名与入口统一在 `lib/account/api_client.dart` 的 `EchoServerConfig` 里配置。
