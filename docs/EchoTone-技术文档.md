# EchoTone（同频 EchoTone）项目技术文档

> 文档对象：Flutter / Android 局域网投屏、聊天、文件传输应用 EchoTone。
> 生成口径：基于 Debug 16.0.1 源码快照整理；本轮已构建 Debug APK，APK 大小、SHA-256 与版本记录以 `artifacts/ARTIFACTS.md` 和私有 Release 为准。

## 1. 项目概览

### 1.1 产品定位

EchoTone 是一款在同一局域网内使用的直连型应用，核心能力包括：

- 控制流程设备发现与验证码配对；分享会话按局域网 IP:端口端点直连；
- 文本聊天；
- 文件发送与接收；
- 屏幕采集、H.264 编码、分片传输、重组与解码预览；
- 后台服务保活、分享消息通知、桌面分享入口小部件；
- 手机竖屏底部导航、平板/横屏宽窗侧边导航的自适应界面。

当前运行时优先使用同一 Wi-Fi 下的 TCP Socket 直连。账号、设备心跳与 WebSocket 中继的 Go 服务端源码、Dart 客户端接入层和公开证书资产已纳入私有 Debug 仓库 `backend/`，并作为 Flutter assets 打包进本轮 Debug APK；这些后端能力尚未在应用界面正式接线，服务部署、线上 API 与跨网真机验证属于后续工作。

### 1.2 技术栈

| 层 | 技术 |
|---|---|
| 应用框架 | Flutter，Dart |
| UI 组件库 | `flutter_miuix` 1.4.0，Material 3 兼容主题 |
| 原生平台 | Android Kotlin，MethodChannel 桥接 Flutter |
| 原生加速状态与帧队列 | Rust `cdylib` / `staticlib`，通过 Dart `dart:ffi` 调用 |
| 网络 | TCP Socket、UDP 广播、JSON 协议帧头 + 二进制载荷；预留 WebSocket 中继通道 |
| 预留后端 | Go 1.25 HTTP/JSON 服务、bbolt 本地存储、gorilla/websocket；Dart 客户端 SDK 位于 `backend/client-sdk` |
| 视频编解码 | Android `MediaCodec`，H.264 / AVC |
| 权限 | `permission_handler` |
| 文件选择 | `file_picker` |
| 文件目录 | `path_provider` |
| 加密 | `crypto`（预留中继 SDK 的 HMAC-SHA256；当前局域网分享会话不使用验证码握手） |

### 1.3 关键依赖

`pubspec.yaml`：

- `ffi: ^2.1.2`
- `crypto: ^3.0.8`
- `permission_handler: ^11.3.1`
- `file_picker: ^13.4.1`
- `path_provider: ^2.1.6`
- `flutter_miuix: ^1.4.0`
- 开发依赖：`flutter_test`、`flutter_lints: ^4.0.0`

`backend/server/go.mod` 的服务端依赖：

- `go.etcd.io/bbolt`：账号、设备与会话本地键值存储；
- `github.com/gorilla/websocket`：中继 WebSocket 连接升级与帧转发；
- `golang.org/x/sys`：bbolt 的间接系统依赖。

### 1.4 版本与应用标识（快照口径）

| 构建类型 | 状态口径 | versionName | versionCode | applicationId |
|---|---|---|---:|---|
| Release 基线 | 当前不构建 Release APK；公开仓库保持旧基线 | `ALPHA-0.0.2.3-261203.0.1` | 23 | `com.qikexing.echotone` |
| Debug | 本轮 Debug 快照；`build.gradle.kts`、`gradle.properties`、README 与远端 Debug 仓库以最终同步结果为准 | `BETA-0.1.0.0-16.0.1` | 16 | `com.qikexing.echotone.debug` |

版本号仅在用户明确要求更新时同步调整；未明确要求时版本号与 `versionCode` 保持不变。Debug 与 Release 若同时构建，版本号和 `versionCode` 同步更新；当前默认只构建 Debug APK，Release 需用户明确要求恢复。

## 2. 总体架构

### 2.1 分层结构

```text
┌─────────────────────────────────────────────────────────┐
│ Flutter UI 层                                            │
│ main.dart：页面、导航、会话面板、公告、我的页、控制占位页   │
│ ui/echo_ui.dart：设计 token、统一卡片/按钮/气泡/图标组件     │
├─────────────────────────────────────────────────────────┤
│ Dart 业务状态层                                          │
│ core：权限、自适应布局、公告、反馈、设备信息、通知、服务、  │
│       Wi-Fi 组播锁、Rust FFI 队列封装                      │
│ pair：验证码生命周期与冷却状态                              │
│ network：端点发现、TCP 会话、消息模型、BLE 占位             │
│ remote：帧分片/重组模型、投屏媒体控制器                     │
├─────────────────────────────────────────────────────────┤
│ Rust 原生层                                              │
│ 有界帧队列、分片重组、就绪帧缓存、消息 ID、对等端去重、触控队列 │
├─────────────────────────────────────────────────────────┤
│ Android Kotlin 原生层                                     │
│ MainActivity：MethodChannel、MediaProjection、纹理注册      │
│ ScreenMediaCodecController：编码器/解码器/VirtualDisplay     │
│ RemoteControlService：前台服务、Wi-Fi 锁、服务通知          │
│ SessionProvider：Provider 边界占位                          │
│ ShareAppWidgetProvider：桌面小部件入口                     │
├─────────────────────────────────────────────────────────┤
│ 预留后端（源码基线，未在当前应用运行接线）                 │
│ backend/server：账号 API、设备心跳、会话校验、WebSocket 中继 │
│ backend/client-sdk：账号控制器、API 客户端、中继隧道与会话快照 │
└─────────────────────────────────────────────────────────┘
```

### 2.2 运行时数据流

1. `HomePage` 初始化控制流程的配对控制器、局域网发现、权限守卫、连接状态、投屏媒体控制器和界面状态；分享标签页独立持有 `ShareSession`。
2. `LanDiscovery` 通过 UDP 广播发现同网段端点；控制流程发现到的验证码进入 `PairController`。
3. 控制流程在校验通过后建立 TCP Socket；分享会话不携带验证码，按端点 `host:port` 直连同一局域网内的对端。
4. Socket 接入成功后，文本、文件和投屏帧复用同一条分享 Socket；分享会话不再执行验证码或 HMAC 握手。
5. 投屏帧先在 Dart 层打包为分片；到达对端后优先交给 Rust FFI 重组，Rust 不可用时使用 Dart 兜底重组器。
6. 重组完成的帧进入 Rust 有界帧队列，再交给 `ScreenMediaController`，通过 MethodChannel 调用 Android `MediaCodec` 解码并输出到 Flutter 纹理。
7. 会话状态变化、消息列表、文件进度和帧列表通过 `ChangeNotifier` 驱动 Flutter 面板刷新。

## 3. 源码目录与模块职责

### 3.1 Flutter 页面与 UI

| 路径 | 职责 |
|---|---|
| `lib/main.dart` | 应用根组件、首页导航、分享页、设备面板、消息面板、工作台、主控/被控标签页、公告弹窗、我的页、控制占位页及业务接线 |
| `lib/ui/echo_ui.dart` | `EchoUiSpec` 间距/圆角/图标/字号 token、`EchoMotion` 动效分组、`EchoHaptic` 触感入口、`EchoCard`、`EchoGlassPanel`、`EchoButton`、`EchoIcon`、`EchoCardHeader`、`EchoEmptyState`、`EchoBubble`、文件内容卡片 |
| `lib/ui/echo_layout.dart` | 首页与二级页共用的响应式页面骨架：安全区、水平边距、内容最大宽度、底部留白，以及标签栏与业务区域的统一布局 |

### 3.2 Dart 核心服务

| 路径 | 职责 |
|---|---|
| `lib/core/adaptive_layout.dart` | 断点、宽窗/窄窗导航选择、内边距、最大内容宽度、气泡宽度、最小触控目标 |
| `lib/core/permission_guard.dart` | 发现权限与通知权限检查、申请、系统设置跳转；静态队列串行化权限请求 |
| `lib/core/announcement_store.dart` | 公告是否已展示的本地状态文件 |
| `lib/core/bug_report.dart` | 运行日志环形缓冲、错误记录、反馈弹窗原生通道调用 |
| `lib/core/device_info.dart` | 设备型号、Android ID、设备标识封装 |
| `lib/core/notification_controller.dart` | 分享消息通知、冷启动打开分享页标记 |
| `lib/core/remote_service_controller.dart` | 前台服务启动/停止通道封装 |
| `lib/core/wifi_multicast_controller.dart` | Wi-Fi 组播锁获取/释放通道封装 |
| `lib/core/native_frame_queue.dart` | Rust FFI 绑定、帧队列、重组器、对等端去重、消息 ID；原生缺失时提供 Dart 兜底 |

### 3.3 网络与会话

| 路径 | 职责 |
|---|---|
| `lib/network/lan_endpoint.dart` | 局域网端点模型：首选主机、候选主机列表、端口、设备型号、设备 ID、控制配对验证码、时间戳、本机标记与多地址 TCP 建连 |
| `lib/network/lan_addresses.dart` | 网卡地址排序、私网地址识别和常见网段定向广播地址推导 |
| `lib/network/lan_discovery.dart` | UDP 端点发现与查询响应、TCP 被控端监听、发现流与连接关闭回调 |
| `lib/network/connection_session.dart` | 控制通道连接状态标记与远端端点附着 |
| `lib/network/share_message.dart` | 聊天/文件消息模型、复制与进度更新 |
| `lib/network/share_session.dart` | 分享会话主控制器：TCP 服务端/客户端、按 IP:端口端点识别、文本、文件、投屏帧、进度、重连、通知触发、本地文件保存 |
| `lib/network/ble_pairing.dart` | BLE 广播负载格式与占位流；真实 Android BLE 广播/扫描尚未接入 |

### 3.4 配对、投屏与原生桥接

| 路径 | 职责 |
|---|---|
| `lib/pair/pair_controller.dart` | 6 位验证码生成、有效期、刷新冷却、连接失效、本地持久化、对端码与本机码区分 |
| `lib/remote/screen_frame.dart` | `ScreenCodec`、`ScreenFrame`、`ScreenFramePacket`、Dart 分片打包器与兜底重组器 |
| `lib/remote/screen_media_controller.dart` | 投屏请求、采集启动/停止、解码器纹理、帧解码、会话附着与资源释放 |
| `rust/src/lib.rs` | Rust FFI 帧队列、重组器、消息 ID、对等端去重、触控事件队列及单元测试 |

### 3.5 Android 原生代码

| 路径 | 职责 |
|---|---|
| `android/app/src/main/kotlin/com/qikexing/echotone/MainActivity.kt` | Flutter Activity、各 MethodChannel 处理器、`MediaProjection` 授权、编码帧回调、纹理注册、通知与反馈弹窗 |
| `android/app/src/main/kotlin/com/qikexing/echotone/ScreenMediaCodecController.kt` | H.264 编码器、解码器、`VirtualDisplay`、编码/解码 HandlerThread、帧回调与资源释放 |
| `android/app/src/main/kotlin/com/qikexing/echotone/RemoteControlService.kt` | 前台服务、低优先级服务通知、Wi-Fi 锁、服务类型区分数据同步与媒体投影 |
| `android/app/src/main/kotlin/com/qikexing/echotone/SessionProvider.kt` | 标准 Provider 组件边界，当前不写真实数据库 |
| `android/app/src/main/kotlin/com/qikexing/echotone/ShareAppWidgetProvider.kt` | 桌面小部件更新与点击回启动应用分享入口 |

### 3.6 预留后端源码

| 路径 | 职责 |
|---|---|
| `backend/server/main.go` | 服务启动、HTTP API 与中继端口、TLS/明文监听和优雅关闭配置 |
| `backend/server/api.go` | 健康检查、注册/登录/登出、当前账号、修改密码、设备列表、设备心跳与中继信息路由 |
| `backend/server/authctx.go` | 会话令牌解析、账号上下文注入与鉴权中间件 |
| `backend/server/store.go` | bbolt 存储、PBKDF2-HMAC-SHA256 口令校验、随机盐、令牌哈希、设备记录与归属关系 |
| `backend/server/relay.go` | WebSocket 连接注册、账号/设备归属校验、二进制帧转发与连接清理 |
| `backend/server/admin.go` | 环境变量 Basic 认证、CSRF Cookie 与账号/设备管理后台页面 |
| `backend/server/tls.go` | 服务端 TLS 配置与证书链加载 |
| `backend/client-sdk/lib/account/account_controller.dart` | 客户端账号状态、本地会话缓存、注册/登录/登出与设备信息上报接入封装 |
| `backend/client-sdk/lib/account/api_client.dart` | HTTP JSON 请求、令牌携带、错误解析与基础网络调用封装 |
| `backend/client-sdk/lib/network/relay_tunnel.dart` | WebSocket 中继隧道连接、收发帧与断线资源释放封装 |
| `backend/client-sdk/lib/network/share_session.relay.dart` | 中继模式会话快照、设备/会话状态与局域网会话之间的预留适配层 |
| `backend/certs/`、`backend/client-sdk/assets/certs/` | 公开 CA 证书与服务端证书链；仓库不保存私钥 |

## 4. 页面与 UI 组件设计

### 4.1 主要页面

| 页面 / 组件 | 说明 |
|---|---|
| `RemoteControlApp` | 应用根组件；`MiuixSystemTheme` 包裹 `MaterialApp`，明暗主题跟随系统，字体 MiSans，自定义页面转场 |
| `HomePage` | 底部/侧边导航容器，持有控制页、分享页和我的页；维护导航索引、角色标签索引、连接状态与权限状态 |
| `ShareTab` | 分享会话入口；持有 `ShareSession` 与权限控制器，不持有控制验证码控制器 |
| `_PeerPanel` | 本机卡片、远端设备卡片、配对/连接状态、设备发现空态与操作入口 |
| `_MessagePanel` | 消息气泡列表、文件卡片、传输进度、消息输入栏、附件选择与发送、自动滚动到底部 |
| `_ShareWorkspacePage` | 工作台内设备面板与消息面板的二级导航容器 |
| `MasterTab` | 主控端输入验证码、连接远端、控制状态与投屏预览占位 |
| `HostTab` | 被控端开启分享、展示验证码、过期/连接结束状态与采集入口 |
| `ProfileTab` | 我的页、反馈入口、公告入口与版本信息展示 |
| `UpdateAnnouncementDialog` | 更新公告；可配置强制阅读，滚动到底部并倒计时解锁关闭；公告确认按钮关闭点按触感，其他按钮保留默认触感反馈 |
| `_ControlPanel` / 控制占位页 | 远程控制能力当前为占位说明，触控事件队列已在 Rust 预留，完整控制交互待后续接入 |

### 4.2 设计 Token

`EchoUiSpec` 集中管理界面数值，避免各页面私自定义间距、圆角、字号和图标尺寸：

- **间距**：卡片外边距 `EdgeInsets.fromLTRB(12, 0, 12, 12)`，卡片内边距 `20`，卡片间距 `16`，行间距 `12`，紧凑间距序列 `4 / 8 / 12 / 16 / 20`。
- **圆角**：卡片 `20`，气泡 `18`，气泡尾部 `8`，控件 `16`，芯片 `15`，徽标 `10`。
- **图标刻度**：导航 `25`，卡片 `22`，按钮 `20`，辅助 `18`，前置图标容器 `46`。
- **字号**：标题 `18`，正文 `15`，辅助说明 `12`，脚注 `11`；正文行高 `1.35`；标题字重 `w600`，正文 `w400`。
- **触控目标**：最小 `48dp`；文件进度条最小高度 `5dp`。
- **颜色**：优先使用 `MiuixTheme.of(context).colors` 的语义角色，不写死 RGB，保证明暗主题可读。

### 4.3 动效与触感

- `EchoMotion.standard`：180ms；`spatialDuration`：240ms。
- 透明度、颜色、遮罩等效果类动画使用 `easeOutCubic`；尺寸、位置、缩放等空间类动画使用 `easeInOutCubic`。
- `EchoHaptic.tapGuard` 在执行回调前触发选择反馈；`longPress` 触发中等强度反馈。
- 公告弹窗的确认按钮通过 `EchoButton(hapticFeedback: false, ...)` 关闭触感；其余 `EchoButton` 默认开启触感反馈。

### 4.4 自适应规则

- 窄窗/竖屏使用底部导航；宽窗/横屏使用侧边导航栏。
- 页面内容根据窗口宽度限制最大宽度；气泡宽度、内边距和触控目标由 `AdaptiveLayout` 统一计算。
- Activity 支持可调整尺寸、屏幕方向变化、分屏和刘海屏短边布局；软键盘使用 `adjustResize`。

### 4.5 UI 实现注意事项

- 原生 `TextField` 需要 `Material` 祖先；消息输入栏外层使用透明 `Material(type: MaterialType.transparency)` 包装，避免 `MaterialApp` 本身被误判为 Material 祖先。
- 玻璃面板、卡片描边、模糊与高光优先复用 `flutter_miuix` 组件，不在应用内重复实现着色器；无 backdrop 或 shader 条件下降级为实色面板。
- Compose 专属机制在 Flutter 中只做等价实现，不引入 Flutter Miuix 中不存在的玻璃底部弹层 API。

## 5. 配对与认证协议

### 5.1 验证码规则

`PairController` 规则：

- 验证码为 6 位数字；
- 生成后 **10 分钟内有效**；
- 未被连接过时，生成后 **15 分钟内不允许再次生成**；
- 被连接导致失效后，再次生成冷却缩短为 **2 分钟**；
- 验证码、生成时间、已生成标记、失效标记和失效时间写入应用文档目录 `pair_state.json`；应用进程被杀后重启仍受有效期与冷却约束，已生成且未失效的验证码继续显示；
- 主控端收到的对端验证码只做本次数字匹配；本机验证码的过期/失效状态不会反向淘汰主控端保存的对端验证码。

### 5.2 控制验证码校验与分享局域网直连

控制流程先由主控端输入验证码并在 `PairController` 完成数字匹配；验证码只保留在该流程，不进入分享会话。

分享会话在同一 Wi-Fi 下直接连接端点 `host:port`：

```text
Client                                          Host
  │ ─────────────────── TCP connect(host, port) ───────────────▶ │
  │ ◀──────────────── TCP Socket 接入成功 ─────────────────────── │
```

- 分享 Socket 接入成功后，会话内部把连接标记为可用；文本、文件和投屏帧在此连接上传输。
- 分享流程不交换 `pairingCode`，不执行 challenge/nonce，也不计算 HMAC-SHA256 响应。
- `LanEndpoint.pairingCode` 字段仅服务于控制流程的端点广播与校验；分享面板只展示 IP:端口端点。

### 5.3 本机端点保护

- 回环地址 `127.0.0.1`、`::1` 以及与本机 IPv4 相同的远端地址会被拒绝。
- 端点身份以主机地址或设备标识识别；对端广播中的本机标记不能覆盖其远程端点身份。

## 6. 局域网发现与会话传输

### 6.1 端口

| 会话 | 服务端口 | 发现端口 |
|---|---:|---:|
| `ShareSession` 当前分享会话 | `47831` | `47832` |
| `LanDiscovery` 内保留的旧默认端口常量 | `47821` | `47822` |

文档实现时应注意两套端口常量并存；当前分享会话以 `ShareSession` 端口为准。

### 6.2 UDP 发现

1. 本机枚举非回环 IPv4 网卡，Wi-Fi/以太网地址优先，VPN、移动数据和链路本地地址作为候选；按常见私网网段推导定向广播地址，无法枚举时退回 `255.255.255.255` 与组播地址。
2. 端点模型序列化为 JSON，通过 UDP 周期广播；主控端也会周期性发送发现查询，被控端收到后向查询来源单播响应。
3. 广播和查询响应均携带首选 `host` 与全部候选 `hosts`；接收方解析端点，通过流通知 UI 和配对控制器。
4. 主控端建立 TCP 连接时依次尝试候选地址；Wi-Fi 组播锁通过 Android 原生通道获取和释放；UDP 广播失败不阻断已建立的 TCP 会话。

### 6.3 TCP 会话与重连

- 文本、文件、投屏帧复用同一已认证 TCP Socket。
- 收到 TCP `done` 或 `error` 时清理 Socket、订阅和接收缓冲。
- 若此前已认证且对端非认证失败，按指数退避尝试重连，间隔上限 10 秒；重连成功后重置重试计数。
- 认证失败或会话被主动停止时不进入自动重连。

### 6.4 文本消息

- 发送前去除首尾空白；空文本不发送。
- 协议帧为一行 JSON：`{"type": "text", "text": "..."}`。
- 收到文本后创建远端消息，更新消息列表；应用处于后台时触发分享消息通知。
- 消息列表上限 `300`，超出时从队首移除旧消息。

### 6.5 文件消息

发送流程：

1. 创建本地文件消息占位，文件名、大小、进度 `0`。
2. 先发送 JSON 文件头：`type`、`fileName`、`size`、`messageId`。
3. 随后流式追加文件原始二进制字节。
4. 每段写入后按已发送字节数更新消息进度。

接收流程：

1. 文件头到达后创建远端占位消息与进度状态。
2. 接收缓冲持续追加原始字节，进度按已接收字节数更新。
3. 文件完整接收后保存到应用文档目录 `received_share` 子目录。
4. 文件名中的 `\ / : * ? " < > |` 替换为下划线；保存文件名前缀使用毫秒时间戳，避免同名覆盖。
5. 完成消息保留本地路径，进度标记为 `1.0`。

### 6.6 接收缓冲与帧分隔

Socket 数据先进入内存缓冲：

- 文本、握手和文件头以换行符 `\n` 分隔 JSON；
- 文件二进制载荷跟随 JSON 头中的 `size` 字段；
- 投屏帧二进制载荷跟随 JSON 帧头中的 `payloadSize` 字段；
- 未达到完整长度的载荷留在缓冲中，等待后续数据包补齐；
- 解析失败的 JSON 帧头被跳过，不中断整个会话。

## 7. 投屏帧管线

### 7.1 Dart 帧模型

- `ScreenCodec` 当前编码类型仅 `h264`。
- `ScreenFrame` 保存宽度、高度、编码类型、载荷和采集时间戳等信息。
- `ScreenFramePacket` 保存帧序号、分片序号、分片总数、宽高、编码类型与分片载荷。
- `ScreenFramePacketizer` 默认分片大小 `64 KiB`。
- `ScreenFrameReassembler` 是 Rust FFI 不可用时的 Dart 兜底重组器。

### 7.2 Rust FFI 队列与重组器

Rust 侧有界状态：

| 限制 | 数值 | 说明 |
|---|---:|---|
| 就绪帧队列 `MAX_FRAMES` | 30 | 满员保留最新帧、丢弃最旧帧，不阻塞生产者 |
| 待重组分片序列 `MAX_PENDING_SEQUENCES` | 16 | 溢出时淘汰最旧待重组帧 |
| 就绪帧缓存 `MAX_READY_FRAMES` | 16 | 解码前就绪帧缓冲上限 |

处理顺序：

1. 分片先进入重组器；
2. 完整帧重组完成后立即进入原生解码队列；
3. 解码积压或丢帧时，主控端请求被控端立即生成关键帧；
4. Dart 侧不再保留整帧列表，避免弱网积压时占用额外内存。

### 7.3 Rust FFI 符号

| 符号 | 职责 |
|---|---|
| `rc_nav_reset` | 导航位置状态重置 |
| `rc_nav_push_position` | 推入导航位置并返回位置值 |
| `rc_peer_seen` | 对等端标识去重登记 |
| `rc_peer_clear` | 清空对等端去重记录 |
| `rc_next_message_id` | 生成递增原生消息 ID |
| `rc_push_frame` | 旧签名帧载荷入队 |
| `rc_push_frame_meta` | 携带序号与采集时间戳的帧入队 |
| `rc_frame_count` | 返回当前队列帧数 |
| `rc_next_frame_info` | 读取下一个帧元信息 |
| `rc_dispatch_frame` | 弹出并分派帧载荷 |
| `rc_frame_queue_clear` | 清空帧队列 |
| `rc_reassembler_add` | 添加分片到重组器 |
| `rc_reassembler_next` | 读取下一个完整就绪帧 |
| `rc_reassembler_dispatch` | 弹出并分派完整帧 |
| `rc_reassembler_reset` | 重置重组器待处理状态 |
| `rc_push_touch` | 预留触控事件入队 |
| `rc_touch_count` | 预留触控队列计数 |
| `rc_pop_touch` | 预留触控事件弹出 |

### 7.4 Android 编码与解码

`ScreenMediaCodecController`：

- **编码**：`MediaFormat.MIMETYPE_VIDEO_AVC`，输入 Surface，通过 `VirtualDisplay` 镜像 `MediaProjection` 采集画面；编码线程使用独立 `HandlerThread` 排空输出缓冲。
- **解码**：根据宽高和 Flutter `SurfaceTexture` 创建的 Surface 配置解码器；解码线程独立排空输出缓冲。
- 编码帧通过 `FrameCallback` 回到 `MainActivity`，再经 MethodChannel 以 Base64、宽高和序号发送给 Flutter。
- 停止采集或停止编码时注销 Projection 回调，退出线程，释放 VirtualDisplay、编码器和输入 Surface。
- 解码器停止时退出解码线程，释放解码器和解码 Surface。

## 8. Android 原生通道与组件

### 8.1 MethodChannel

| 通道名 | Dart 控制器 | 原生职责 |
|---|---|---|
| `com.qikexing.echotone/screen_media` | `ScreenMediaController` | 请求投影、启动/停止采集、创建解码纹理、准备解码器、解码帧 |
| `com.qikexing.echotone/service` | `RemoteServiceController` | 启动/停止前台服务 |
| `com.qikexing.echotone/notification` | `NotificationController` | 显示分享消息通知、读取冷启动打开分享标记 |
| `com.qikexing.echotone/bug_report` | `BugReportController` | 显示反馈弹窗，附带日志 |
| `com.qikexing.echotone/device_info` | `DeviceInfoController` | 读取型号、Android ID 和设备标识 |
| `com.qikexing.echotone/wifi_multicast` | `WifiMulticastController` | 获取/释放 Wi-Fi 组播锁 |

### 8.2 权限声明

`AndroidManifest.xml` 声明：

- 网络与状态：`INTERNET`、`ACCESS_WIFI_STATE`、`ACCESS_NETWORK_STATE`；
- 定位：`ACCESS_FINE_LOCATION`；
- 蓝牙：`BLUETOOTH`、`BLUETOOTH_ADMIN`、`BLUETOOTH_CONNECT`、`BLUETOOTH_SCAN`；
- 前台服务：`FOREGROUND_SERVICE`、`FOREGROUND_SERVICE_DATA_SYNC`、`FOREGROUND_SERVICE_MEDIA_PROJECTION`；
- 网络保活：`WAKE_LOCK`、`CHANGE_WIFI_MULTICAST_STATE`；
- 屏幕采集：`MEDIA_PROJECTION`；
- 通知：`POST_NOTIFICATIONS`。

### 8.3 服务、Provider 与小部件

- `RemoteControlService`：`exported=false`；前台服务类型为 `dataSync|mediaProjection`；创建低重要性通知渠道，通知点击回启动应用。
- `SessionProvider`：`exported=false`；当前保留标准 Android Provider 边界，不访问真实数据库。
- `ShareAppWidgetProvider`：`exported=false`；更新桌面“局域网分享”小部件，点击通过 `PendingIntent` 打开 `MainActivity`。

## 9. 本地状态与持久化

| 数据 | 文件 / 位置 | 职责 |
|---|---|---|
| 配对验证码状态 | 应用文档目录 `pair_state.json` | 验证码、生成时间、已生成标记、失效标记、失效时间与冷却状态 |
| 公告展示状态 | 应用文档目录 `announcement_state.json` | 记录公告是否已确认展示 |
| 接收文件 | 应用文档目录 `received_share/` | 保存完整接收的聊天文件 |
| 运行日志 | `BugReportController` 内存环形缓冲 | 上限约 200 条，供反馈弹窗使用；不写入敏感账号信息 |

当前应用客户端尚未正式接入账号体系，本地不保存账号密码或后端密钥。`backend/server` 服务端源码中的口令以 PBKDF2-HMAC-SHA256 加盐校验，数据库只保存令牌哈希；账号相关持久化属于预留后端实现，待后续界面接线和部署时再做真机与安全复核。

## 10. 测试体系

### 10.1 Dart 单元与组件测试

测试目录：`test/`。

| 测试文件 | 覆盖内容 |
|---|---|
| `test/pair_controller_test.dart` | 未连接时 15 分钟冷却；连接失效后 2 分钟冷却；生成前保持遮罩、生成后验证码可见；本机失效不误判对端验证码过期 |
| `test/screen_frame_test.dart` | 分片按序还原；乱序分片补齐；空载荷单分片重组 |
| `test/share_session_test.dart` | 关闭分享恢复初始状态；本机端点识别与隐藏；远端身份不被本机标记覆盖；按 IP 或设备标识拒绝本机端点且不使用验证码；文件进度更新且原消息不变 |
| `test/smoke_test.dart` | 平板横屏侧边导航、手机竖屏底部导航；浅色与深色模式可正常构建 |

### 10.2 Rust 单元测试

`rust/src/lib.rs` 覆盖：

- 满员时帧队列丢弃最旧帧；
- 队列保留帧序号与时间戳；
- 有序分片完成重组；
- 乱序分片完成重组；
- 缺失分片保持待处理直到重置；
- 非法分片序号被拒绝；
- 待重组序列溢出时淘汰最旧序列。

### 10.3 常用校验命令

在项目根目录执行：

```bash
# Dart 静态分析
flutter analyze --no-pub

# Dart / Widget 单元测试
flutter test --no-pub

# Rust 测试
cd rust && cargo test

# Kotlin Debug 编译校验
cd android && ./gradlew :app:compileDebugKotlin --quiet
```

### 10.4 最近一次本地校验记录

- `flutter analyze --no-pub`：7 条 info，0 error，0 warning；info 与改动前基线一致（5 条 Material 弃用提示、2 条测试 const 提示）。
- `flutter test --no-pub`：15 个测试全部通过。
- Rust：7 个单元测试全部通过；`backend/server` 尚未在当前 Linux 环境完成 Go 编译与 vet，原因是本地 Go 为 1.23，而 bbolt v1.5.0 与服务端 `go.mod` 要求 Go 1.25。
- `cargo test`：7 个 Rust 测试全部通过，0 失败。
- `:app:compileDebugKotlin`：Debug Kotlin 编译通过。
- Debug APK：`applicationId` 为 `com.qikexing.echotone.debug`，versionCode 16，versionName `BETA-0.1.0.0-16.0.1`；`backend/server`、`backend/client-sdk` 与公开证书已作为 assets 打包进 APK；APK 大小与 SHA-256 以 `artifacts/ARTIFACTS.md` 为准。

### 10.5 测试边界

云端 Linux 主机没有真机、Android 模拟器或 system image；`adb devices` 为空。因此当前自动化测试只能覆盖代码逻辑、协议模型、帧重组、Widget 构建与静态分析。以下项目必须在真机环境验证：

- 投屏帧率、卡顿与丢帧；
- 大文件传输稳定性、断点与网络波动表现；
- 触控延迟与完整远程控制交互；
- HyperOS / MIUI 真机窗口尺寸、通知、后台保活、桌面小部件点击；
- 不同 Wi-Fi 网段、路由器隔离策略和蓝牙权限组合下的配对表现。

## 11. 构建、仓库与发布规则

### 11.1 构建工具链

- Flutter stable；当前记录版本 3.50.1，Dart 3.14.0；
- Rust 2021 edition；
- JDK 17；
- Android SDK，Build Tools 36.0.0；
- Gradle 的 `assembleDebug` 与 `assembleRelease` 均依赖 `buildRust`，Rust 库随 APK 构建一起编译。

### 11.2 仓库边界

| 仓库 | 用途 | 当前规则 |
|---|---|---|
| `Racc-r/EchoTone_debug`（私有） | Debug 迭代源码、配置、文档同步 | Debug 阶段改动进入此仓库；Debug APK 构建完成后上传到私有 GitHub Release |
| `Racc-r/EchoTone`（公开） | Release 前端基线 | Debug 迭代不向公开仓库推送；只有明确准备 Release 构建或发布时才更新 |
| 后续 Release 后端私有仓库 | 后端实现预留 | 仓库中的后端源码只进入私有 Debug 仓库；本轮 Debug APK 另将后端源码与公开证书作为 assets 打包；公开 Release 前端仓库不接收后端代码、API、账号内容或任何密钥 |

### 11.3 APK 与忽略规则

以下内容不进入普通 Git 树：

- 构建产物 APK；
- `local.properties`；
- 签名凭据、`*.keystore`、`*.jks`；
- `rust/target/`、`build/`、`.dart_tool/`、`android/.gradle/`、`artifacts/apks/`。

凭据、Token 和密钥不得进入提交日志、源码配置、文档或最终回复。

### 11.4 发布顺序与产物口径

当前主线要求：

1. 全量 UI 与图标重做、规范校准完成；
2. 静态分析、Dart 测试、Rust 测试通过；
3. 确认业务接线、配对握手、聊天文件会话、帧管线与测试签名未被破坏；
4. 再按要求更新版本号；
5. 重新构建 Debug APK；
6. 源码、配置、文档同步私有 Debug 仓库；
7. Debug APK 上传私有 GitHub Release；
8. 公开 Release 仓库保持不动。

历史旧 APK 不作为新版本的源码继承对象；新版本必须完整继承上一版 Debug 的源码、功能和已有内容，再在此基础上增加或修改。当前交付不额外留存旧 APK 文件。

### 11.5 公告规则

- 用户未提供新公告正文时，公告弹窗内容不改动；
- 版本更新后只提醒用户撰写公告；用户未给内容时不擅自填写；
- 用户明确要求沿用旧公告时，保留旧公告正文，仅更新公告头部版本号；
- 公告确认按钮关闭点按触感，其余按钮保持默认触感反馈。

## 12. 当前能力边界与后续路线

### 12.1 已落地或已预留

- 局域网 UDP 发现与 TCP 直连；
- 验证码握手、HMAC 响应认证、认证前业务帧隔离；
- 文本聊天、文件收发与进度展示；
- H.264 帧分片、Rust 有界队列与乱序重组；
- Android 编码器、解码器、VirtualDisplay 和 Flutter 纹理桥接；
- 前台服务、Wi-Fi 锁、消息通知、反馈日志、桌面小部件入口；
- 手机/平板、竖屏/横屏/分屏自适应导航；
- 配对、帧模型、会话协议与 Widget 自动化测试。
- 预留后端源码：账号/设备/会话 API、bbolt 存储、WebSocket 中继、管理后台和 Dart 客户端接入层已进入私有 Debug 仓库；当前属于代码基线，不代表应用已启用云端账号或中继。

### 12.2 尚未完成或待真机完善

- 完整远程控制交互：触控、按键、鼠标、滚动等事件的通道与界面仍待接入；Rust 触控队列已预留符号；
- 真实 BLE 广播与扫描：`BlePairing` 当前只定义负载格式和占位流；
- 服务器中继：服务端与客户端隧道源码已预留，界面接线、服务部署、跨网连接稳定性和真机延迟仍待后续完成；
- 后端账号、云端同步、在线状态与远程跨网访问：服务端和客户端接入源码已纳入私有 Debug 仓库，正式启用前还需要完成部署、账号安全复核与真机联网验证；
- 真机投屏质量、编解码兼容性、后台稳定性和功耗优化需要在 HyperOS / Android 设备上实测迭代；
- 公告、反馈与设置项的产品细节可在真机验收后继续收敛。

## 13. 关键源码索引

### 13.1 Dart

```text
lib/main.dart
lib/ui/echo_ui.dart
lib/ui/echo_layout.dart
lib/core/adaptive_layout.dart
lib/core/permission_guard.dart
lib/core/announcement_store.dart
lib/core/bug_report.dart
lib/core/device_info.dart
lib/core/notification_controller.dart
lib/core/remote_service_controller.dart
lib/core/wifi_multicast_controller.dart
lib/core/native_frame_queue.dart
lib/pair/pair_controller.dart
lib/network/lan_endpoint.dart
lib/network/lan_discovery.dart
lib/network/connection_session.dart
lib/network/share_message.dart
lib/network/share_session.dart
lib/network/ble_pairing.dart
lib/remote/screen_frame.dart
lib/remote/screen_media_controller.dart
```

### 13.2 Rust 与 Android

```text
rust/src/lib.rs
android/app/src/main/kotlin/com/qikexing/echotone/MainActivity.kt
android/app/src/main/kotlin/com/qikexing/echotone/ScreenMediaCodecController.kt
android/app/src/main/kotlin/com/qikexing/echotone/RemoteControlService.kt
android/app/src/main/kotlin/com/qikexing/echotone/SessionProvider.kt
android/app/src/main/kotlin/com/qikexing/echotone/ShareAppWidgetProvider.kt
android/app/src/main/AndroidManifest.xml
android/app/build.gradle.kts
```

### 13.3 预留后端

```text
backend/server/main.go
backend/server/api.go
backend/server/authctx.go
backend/server/store.go
backend/server/relay.go
backend/server/admin.go
backend/server/tls.go
backend/server/go.mod
backend/server/go.sum
backend/client-sdk/lib/account/account_controller.dart
backend/client-sdk/lib/account/api_client.dart
backend/client-sdk/lib/network/relay_tunnel.dart
backend/client-sdk/lib/network/share_session.relay.dart
backend/certs/ca.crt
backend/certs/server-chain.crt
backend/client-sdk/assets/certs/echotone_ca.pem
```

### 13.4 测试

```text
test/pair_controller_test.dart
test/screen_frame_test.dart
test/share_session_test.dart
test/smoke_test.dart
```

## 14. 交付复核记录

Debug 16.0.1 本次发布已完成以下复核：

- [x] `flutter analyze --no-pub` 无新增 error / warning；既有 info 基线与改动前一致；
- [x] `flutter test --no-pub` 全部通过；
- [x] `cd rust && cargo test` 全部通过；
- [x] Kotlin Debug 编译校验通过；
- [x] 验证码本地持久化与重启恢复保留；本次启动手动生成前显示星号，生成后的验证码重启后继续显示至失效；配对有效期、冷却、本机端点保护和握手响应逻辑未回归；
- [x] 文本、文件消息进度与接收文件路径逻辑未回归；
- [x] 帧分片、乱序重组、队列淘汰和时间戳逻辑未回归；
- [x] UI 导航、明暗主题、触控目标、Material 祖先和图标语义正常；
- [x] `backend/server`、`backend/client-sdk` 与公开证书已作为 assets 打包进 Debug APK；
- [x] 版本号、`versionCode`、版本名与产物记录一致；
- [x] APK 大小、SHA-256 写入产物记录；
- [x] 源码、配置、文档同步私有 Debug 仓库；APK 上传私有 Release；公开仓库未被误改；
- [ ] 真机待验证项单独记录，不把云端未测能力写成已实测通过。
