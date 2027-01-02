# EchoTone 前端协作说明

本文件用于指导 AI 助手、后续开发者和自动化任务在 EchoTone Flutter/Android 前端仓库中工作。Debug 与 Release 前端仓使用同一份说明；如果两个仓库的权限边界不同，以“仓库边界与同步”一节为准。

> 文档与代码冲突时，先核对当前分支代码、Gradle 配置和测试结果，再更新本文档。不要凭记忆补写不存在的模块、通道或协议。

## 1. 项目概览

EchoTone 是一个 Flutter 前端 + Android 原生壳工程，当前核心能力包括：

- 局域网设备发现、验证码配对、连接仲裁和断线恢复；
- 主控端/被控端远程控制、触控事件注入和投屏画面传输；
- 局域网聊天、文本消息、文件发送/接收、缓存清理和系统下载目录保存；
- 账号登录、注册、资料完善、协议同意状态和本地演示账号；
- 版本检测、更新公告、问题反馈、日志收集和本地通知；
- Android 前台服务、媒体投影、无障碍服务、Wi-Fi 组播锁、文件保存和系统手势避让。

关键标识：

- Dart 包名：`remote_control_app`；
- Android 应用 ID / Kotlin 包名：`com.qikexing.echotone`；
- Android 原生 MethodChannel 名称统一使用 `com.qikexing.echotone/<channel>` 前缀；
- 应用显示名：`EchoTone`；
- 前端采用 Apache License 2.0。新增第三方依赖、图片、字体或代码前，先确认许可证与 Apache-2.0 兼容。

工程主要目录：

```text
lib/
  account/       账号状态、API 客户端、演示账号
  core/          持久化、权限、原生通道、日志、更新、反馈等基础能力
  network/       局域网发现、配对、控制会话、分享会话、消息模型
  pair/          验证码配对状态机
  remote/        投屏帧、触控事件、Dart 侧媒体状态桥
  ui/            页面、弹窗、通用组件和公告页
android/app/src/main/
  AndroidManifest.xml
  kotlin/com/qikexing/echotone/
                 MainActivity.kt
                 ScreenMediaCodecController.kt
                 RemoteControlService.kt
                 RemoteControlAccessibilityService.kt
                 SessionProvider.kt
                 ShareAppWidgetProvider.kt
test/            Dart 单元测试、Widget 测试和 Socket 测试
```

## 2. 仓库边界与同步

### 2.1 前端仓库

- 公开 Release 前端仓：`Racc-r/EchoTone`，本地 remote 通常为 `origin`。
- 私有 Debug 前端仓：`Racc-r/EchoTone_debug`，本地 remote 通常为 `debug`。
- 前端代码、配置、文档、测试和必要的前端构建脚本默认同时同步到两个仓库的 `main`。
- 用户明确要求只改一边、暂不推送、只本地构建或只发附件时，按当轮指令执行。

### 2.2 不进入公开前端仓的内容

以下内容不得提交到公开 Release 仓：

- 后端服务源码、后端 API 实现、后端配置、密钥、证书私钥；
- 后端构建产物、后端依赖缓存和后端运行数据；
- `android/app/key.properties`、`android/app/release.jks`、签名密码、Token；
- `android/local.properties`、本机 SDK 路径、凭据和环境变量；
- 本地 `backend/` 目录、APK 产物、`build/`、`rust/target/`；
- 与本次修改无关的本地文件。

后端代码只进入用户指定的私有后端仓。未明确要求审计、打包或同步后端时，不主动处理后端目录。

### 2.3 Git 操作

提交前至少检查：

```bash
git status --short
git diff --check
git diff --stat
```

- 只暂存本次任务相关文件，不要把未跟踪的 `backend/`、APK、日志或凭据带入提交。
- 普通 `git push` 遇到 credential helper 异常时，可使用本机已认证的 `gh` 配置构造临时认证；Token 不得写入文件、日志、提交信息或最终回复。
- 不合并后端分支到公开前端分支。
- 已发布的 GitHub Release 资产默认保留；不要覆盖、删除或重命名历史 APK，除非用户当轮明确要求。

## 3. 本机工具链与常用命令

非交互 shell 中如找不到工具，先显式设置：

```bash
export PATH="/home/user/toolchains/flutter/flutter/bin:$PATH"
export ANDROID_HOME="/home/user/android-sdk"
export JAVA_HOME="/home/user/jdk17/jdk-17.0.21.1+2"
export CARGO_HOME="/home/user/.cargo"
```

常用命令：

```bash
# 针对性分析；信息级 lint 也可能使退出码非 0，需看日志内容
flutter analyze lib/main.dart lib/ui/echo_ui.dart

# 全量静态分析
flutter analyze

# 全量测试
flutter test

# 单个测试文件
flutter test test/share_session_test.dart

# Debug / Release APK
flutter build apk --debug --no-pub
flutter build apk --release --no-pub
```

Gradle Wrapper 实际位于：

```text
android/gradlew
```

修改 Kotlin、Gradle、Android Manifest、原生通道或 Rust FFI 后，至少完成对应 Debug 或 Release APK 编译。仅跑 Dart 测试不能证明原生层可编译。

### 3.1 验证优先级

1. 改动对应的 Dart 单元测试或 Widget 测试；
2. 针对性 `flutter analyze`，必要时全量 `flutter analyze`；
3. 涉及原生层时执行 APK 构建；
4. 涉及投屏、手势、后台保活、Wi-Fi 组播、厂商 ROM 权限时，明确标注“待真机验收”。

没有成功执行的步骤不能标记为完成。被中断的构建、测试或上传要说明当前状态和恢复方式。

### 3.2 格式化与 diff 纪律

- 不要对整个文件执行无意义的 `dart format`，只格式化本次改动涉及的代码段。
- UI/UX 修改必须精准执行用户指定的字体、间距、颜色、动画、文案、跳转、边距和组件状态；不要顺手重构未提及的界面。
- 已有界面未被点名时，不更换视觉体系，不擅自迁移 Glass、Miuix 版本或主题系统。
- 除公告弹窗确认按钮关闭点按触感反馈外，其他 `EchoButton` 保留默认 `HapticFeedback`。
- 玻璃材质、转场、弹窗动画和品牌图片按用户指定分支与范围处理；未点名的旧分支不要删除，品牌图片不进入 `main`。

## 4. 版本、公告、打包与 Release

### 4.1 版本号

- `versionCode`、`versionName`、`debugVersionCode`、`debugVersionName` 和打包日期以用户当轮明确指令或 `android/app/build.gradle.kts` 当前配置为准。
- 未明确指定版本号、日期序号或 `versionCode` 时，不自行递增。
- Release 版本通常形如：

```text
BETA-<主版本段>-<YYMMDD>.<当日序号>
```

例如 `BETA-0.1.0.5-261226.0.1`。末尾当日序号不是补丁号，不能按语义化版本自行推断。

- Debug 版本规则以用户当前偏好和 Gradle 配置为准；历史上曾使用 `BETA-0.1.0.0-<debugCode>.0.1` 形式。

### 4.2 公告规则

- Debug 公告默认沿用上一版正文且不询问；用户明确要求沿用旧公告时，只更新公告头部版本号，保留旧正文。
- Release 公告和更新日志必须每次单独确认。用户未提供内容时，不擅自填写、不创建公开 Release。
- 公告正文是用户可见文案，必须按确认内容逐字使用；不要自行“优化”措辞。
- 公告展示状态由 `AnnouncementStore` 按正文内容指纹保存；正文变化后会再次展示。
- 公告弹窗的阅读倒计时、滚动到底判断和按钮状态只驱动按钮自身，避免每秒重建整个弹窗。

### 4.3 GitHub Release

- GitHub Release 标题必须以“版本现已发布”结尾：
  - 公开仓：`EchoTone <version>版本现已发布`
  - Debug 仓：`EchoTone Debug <version>版本现已发布`
- Git tag 只使用版本号，例如 `BETA-0.1.0.5-261226.0.1`。
- Debug APK 构建完成后，按既有偏好上传到私有 Debug GitHub Release；保留旧资产，不覆盖、不删除历史 APK。
- 公开 Release 的创建、公告正文、更新日志和资产上传必须以用户确认和当轮指令为准。

### 4.4 APK 文件名

后续新构建的 APK 统一命名为：

```text
EchoTone-<versionName>.apk
```

不再追加日期、修复说明或 `release`/`debug` 长后缀。例如：

```text
EchoTone-BETA-0.1.0.5-261226.0.1.apk
```

已发布的历史长文件名资产不重命名、不删除，除非用户当轮明确要求处理。APK 是构建产物，不提交到 Git。

### 4.5 README

- 公开 README 以用户可见的前端能力和更新日志为主。
- 不保留后端实现介绍；更新日志除外。
- 未明确要求发版或打包时，改动留在当前迭代；README 中待发版内容合并为“下一版”，不要拆成多个未发版条目。

## 5. 模块地图

### 5.1 `lib/main.dart`：应用外壳与全局流程

`main.dart` 是当前最大的 Dart 文件，包含应用启动、主题、首页底部/侧边导航、全局路由观察、异常兜底、账号入口、更新检测和部分设置/奖励弹窗。

启动链路大致为：

```text
main()
  -> BugReportController.initialize()
  -> PlatformCompatibility.ensureInitialized()
  -> BackGestureSettings.initialize()
  -> MiuixGlassRendering.load()
  -> runApp(RemoteControlApp)
  -> HomePage
  -> AccountController.init()
  -> AnnouncementStore.shouldShow()
  -> UpdateChecker.check()
```

注意：

- `runZonedGuarded` 和 `FlutterError.onError` 负责把未捕获异常送入日志/反馈体系，不要让单个插件异常直接拖垮主流程。
- 首页持有 `PairController`、`ShareSession`、`ControlSession`、`LanDiscovery`、`ScreenMediaController` 等控制器；修改生命周期时要同时检查 `dispose`、前后台监听和路由观察者。
- 更新公告弹窗已从 `main.dart` 抽离到 `lib/ui/update_announcement_dialog.dart`，后续新增弹窗优先按业务域拆文件，不要继续把所有对话框堆进 `main.dart`。

### 5.2 `lib/account/`：账号与服务端访问

- `account_controller.dart`：账号状态、Token、用户资料、本地会话、协议同意状态、设备列表、心跳和退出/注销清理。
- `api_client.dart`：基于 `dart:io HttpClient` 的 JSON API 客户端、超时、Bearer Token、错误转换和非 JSON 响应处理。
- `demo_account.dart`：离线演示账号和本地会话迁移。

本地状态文件包括：

```text
agreement_consent.json
account_state.json
```

这些文件损坏时应回退到安全默认值，不能让应用启动崩溃；读取失败要写日志。

### 5.3 `lib/core/`：基础服务与原生桥

| 文件 | 职责 |
| --- | --- |
| `announcement_store.dart` | 公告已展示状态和内容指纹 |
| `app_version.dart` | 构建时版本注入与默认版本常量 |
| `back_gesture_settings.dart` | 预测性返回开关状态、Android 导航模式与系统能力检测、Flutter 返回接管策略 |
| `back_gesture_store.dart` | 预测性返回开关的本地 JSON 持久化 |
| `bug_report.dart` | 日志缓冲、异常记录、反馈引导和日志导出 |
| `connection_history_store.dart` | 分享连接历史本地存储，最多保留 200 条 |
| `content_audit.dart` | 前端文件内容/扩展名等基础审核规则 |
| `control_injection_controller.dart` | 被控端触摸注入 MethodChannel 桥 |
| `device_info.dart` | 机型、Android 版本和稳定设备标识 |
| `feedback_service.dart` | 反馈分类、提交内容和顺序 |
| `native_fallback.dart` | MethodChannel/FFI 不可用时的统一弹窗兜底 |
| `native_frame_queue.dart` | Rust 原生帧队列与分片重组 FFI 绑定 |
| `notification_controller.dart` | 分享消息本地通知 |
| `permission_guard.dart` | 按业务场景申请权限 |
| `platform_compatibility.dart` | Android 版本与 Material/MIUIX 兼容边界 |
| `received_file_service.dart` | 已接收文件保存到系统下载目录后的结果处理 |
| `remote_service_controller.dart` | Android 前台服务生命周期 |
| `system_gesture_controller.dart` | 全屏投屏页系统手势避让 |
| `update_checker.dart` | 后端版本检测、下载地址校验和更新结果模型 |
| `verification_code.dart` | 全角数字、空白字符清洗 |
| `wifi_multicast_controller.dart` | Wi-Fi 组播锁 |

### 5.4 `lib/network/`：局域网与分享协议

- `lan_addresses.dart`：本机网卡、IPv4 地址、广播地址和候选地址选择。
- `lan_endpoint.dart`：设备端点模型、地址去重、候选连接和本机端点识别。
- `lan_discovery.dart`：UDP 广播/组播发现、TCP 服务端点、发现超时、重试和网络变化刷新。
- `lan_network_monitor.dart`：监听本机 IPv4 地址变化，处理 Wi-Fi 漫游、DHCP 续期和网络切换。
- `lan_socket_helpers.dart`：TCP Socket 统一稳定性配置。
- `pair_controller.dart`：6 位验证码生成、冷却、失效和配对状态。
- `connection_offer.dart`：连接请求仲裁、重复连接去重、拒绝原因和连接方向。
- `connection_session.dart`：视频帧通道与触控事件通道的会话边界。
- `control_session.dart`：主控/被控控制事件、握手、心跳、手动结束和断线处理。
- `share_session.dart`：分享发现、聊天消息、文件收发、缓存清理、投屏通道和重连策略，是当前最大的网络会话文件。
- `share_message.dart`：聊天/文件消息模型。
- `ble_pairing.dart`：BLE 配对占位实现。

### 5.5 `lib/remote/`：投屏与触控

- `screen_frame.dart`：视频帧模型、编解码类型、分片重组、SPS/PPS 配置帧标志和 codec 名称映射。
- `control_event.dart`：触控/手势动作序列化、反序列化和坐标归一化。
- `screen_media_controller.dart`：Dart 侧投屏采集、解码器配置、关键帧请求、纹理和原生事件状态桥。

视频载荷是二进制数据，不能按 UTF-8 文本解码。只有 codec 名称、JSON 消息头和文本消息可以按 UTF-8 处理。

### 5.6 `lib/ui/`：页面与共享组件

- `echo_ui.dart`：`EchoButton`、`EchoText`、`EchoCard`、`EchoDialogScaffold`、`EchoConfirmDialog`、`EchoAlertDialog`、弹窗尺寸和间距规范。
- `echo_layout.dart`：手机/平板/横屏共用的页面骨架、导航和响应式布局。
- `account_profile.dart`：登录、注册、资料展示和账号相关表单；当前仍较大，后续可按登录、注册、资料详情拆分。
- `agreement_page.dart`：用户协议页。
- `registration_profile_page.dart`：注册资料完善页。
- `feedback_pages.dart`：问题反馈二级页和反馈分类。
- `share_history_page.dart`：分享连接历史。
- `remote_share_panel.dart`：远程分享入口和占位骨架。
- `update_announcement_dialog.dart`：更新公告弹窗、阅读倒计时和滚动到底逻辑。

### 5.7 Android 原生层

`android/app/src/main/kotlin/com/qikexing/echotone/`：

- `MainActivity.kt`：Flutter Activity、所有 MethodChannel、权限请求、文件保存、通知、Wi-Fi 锁、投屏事件和系统手势。
- `ScreenMediaCodecController.kt`：H.264 编解码器、MediaCodec 输入/输出、帧队列和纹理相关生命周期。
- `RemoteControlService.kt`：前台服务骨架，承载采集、保活和通知。
- `RemoteControlAccessibilityService.kt`：被控端触摸注入和无障碍服务。
- `SessionProvider.kt`：会话状态 Provider 占位。
- `ShareAppWidgetProvider.kt`：桌面分享入口小部件。

Android 权限和组件以 `android/app/src/main/AndroidManifest.xml` 为准，包含网络、Wi-Fi、定位/附近设备、本地网络、前台服务、媒体投影、通知、旧版存储和无障碍权限。

## 6. 主要数据流与协议

### 6.1 局域网发现与连接

```text
UDP 广播/组播发现
  -> LanEndpoint 解析与去重
  -> 用户确认/验证码配对
  -> TCP 控制通道或分享通道
  -> 应用层 JSON 握手、心跳、消息和文件传输
```

- UDP 发现包可能来自其他设备、网络扫描器或损坏数据；解析失败应记录并忽略，不能让监听循环崩溃。
- 正式帧流和触控事件走 TCP，避免 UDP 丢帧。
- 本机端点、重复地址和未指定地址要在 `LanEndpoint`/`LanAddresses` 层去重和排除。
- 网络切换后必须通过 `LanNetworkMonitor` 刷新本机地址、广播目标和已发现端点。

### 6.2 控制会话与手动结束

- 主控端主动结束连接时，应在关闭 Socket 前发送应用层 `connection_closed` 帧。
- 被控端只有收到显式手动结束帧后，才清除同 IP 自动信任、分享自动接受和信任主机。
- 普通弱网导致的 TCP 断开仍保留短暂宽限与自动恢复，不能和用户主动结束混为一谈。
- 切后台时暂停自动重连，回前台后再按规则尝试；进程被清理或进入 detached 后不继续自动重连。
- 用户手动关闭分享、停止主机或主动断开后，不自动重连；下次主动开启或连接时再恢复。

### 6.3 分享消息与文件

- 控制/分享消息头采用换行分隔的 UTF-8 JSON；二进制文件载荷单独按字节处理。
- 文本消息、文件消息、进度消息和系统通知通过 `ShareMessage` 模型传递。
- 接收文件先写入应用私有目录，完成后再按 Android 版本和原生文件通道保存到系统下载目录。
- 已保存到系统 Download 目录的用户文件不属于缓存，不能删除。
- 分享缓存主要包括：
  - 接收缓存：应用文档目录下的 `received_share`；
  - 上传选择缓存：临时目录下的 `file_picker`。
- 关闭分享时可等待短暂时间，再清理明确属于分享功能的应用私有缓存；删除失败不能阻断断开流程。
- 保存成功提示应展示实际保存路径；Android 10+ 优先使用原生回传的绝对路径。
- 分享“设备与消息”二级页的文件保存、清理和拒绝反馈使用该页面自己的 `MiuixSnackbarHost`，不要挂到首页全局 Snackbar Host，避免二级页不可见或层级错位。

### 6.4 投屏与解码

- 视频帧可能经过分片重组、乱序到达、SPS/PPS 配置帧和 IDR 关键帧。
- 接收端要检查帧序号连续性。发现序号缺口、解码器重建、分辨率变化或纹理重建后，应在收到下一个 IDR 前丢弃尚未送入 MediaCodec 的 P/B 帧并请求关键帧，避免参考链断裂后出现黑块、花屏或乱码。
- 已进入 MediaCodec 输入队列且位于缺口之前的连续帧不要盲目 `flush()`。
- 原生输入积压时需要背压或丢弃策略，避免内存持续增长；超大非法分片应触发协议保护并断开。
- 投屏触控坐标必须按被控端实际显示区域和方向换算，避免把横滑误判为点击。
- 真机花屏、黑屏、比例错误、弱网卡顿和手势冲突，应优先核对真实显示尺寸、输出格式、解码器配置、背压、心跳超时、Socket 错误、重连和原始指针事件，不要仅凭日志猜测根因。

### 6.5 账号与更新

- 账号状态保存在本地 JSON；API 客户端负责服务端请求和错误转换。
- 更新检测只在进入“我的”页后执行一次；后端不可达时静默降级，手动检测时再给出明确反馈。
- 下载地址必须经过 scheme/host 校验，拒绝非官方或格式非法的 URL。
- 更新公告正文由 Debug/Release 不同常量提供，通过 `kReleaseMode` 选择；公告指纹用于判断是否需要再次展示。

## 7. 编码、乱码与解码错误处理

### 7.1 源码编码基线

当前源码文件应保持 UTF-8 无 BOM。2026-12-30 的全量扫描结果：

- `lib/`、`test/`、Android Kotlin 源码及常见 XML/Gradle/Markdown 文件未发现 UTF-8 解码错误；
- 未发现 Unicode 替换字符 `U+FFFD`；
- 未发现源码文件带 UTF-8 BOM。

后续新增文件不要使用 GBK、UTF-16 或带 BOM 的 UTF-8，除非有明确的原生工具链要求并在 PR 中说明。

### 7.2 网络与本地数据解码

- UDP 发现包、TCP JSON 消息头、HTTP 响应和本地 JSON 状态均按 UTF-8 文本处理。
- 不可信网络数据不能直接假设合法。现有局域网发现、分享消息头和控制消息头通常已用 `try/catch` 捕获 `FormatException`、`TypeError` 或 JSON 解析错误；新增解析路径也要保留边界处理。
- 损坏的 UDP 广播可以忽略并记录调试日志；损坏的 TCP 协议头应按协议违规处理，避免无限累积脏数据。
- 本地账号、公告、连接历史和配对状态文件损坏时，应回退默认值或空列表，不能让应用启动失败。
- 视频帧、图片、APK、文件传输载荷是二进制，不要调用 `utf8.decode`。
- 对原生 FFI 返回的 codec 名称，可使用 `utf8.decode(bytes, allowMalformed: true)` 避免内部字节异常直接打断帧循环；未知 codec 仍应走默认安全分支。

### 7.3 常见“乱码”误判

以下情况不是源码编码问题：

- 视频花屏、色块、绿屏、黑屏：优先检查 H.264 参考帧、IDR、SPS/PPS、解码器重建、帧序号和背压。
- 中文显示为方框：优先检查字体资产、字重、字体回退和设备系统字体，而不是转码源码。
- 文件名或下载路径异常：检查原生文件通道返回值、URI/路径转换、Android 版本和 MediaStore 行为。
- 聊天消息乱码：检查发送端是否按 UTF-8 编码、消息头长度、二进制/文本通道是否混用，以及接收端是否按行缓冲切分。

## 8. 原生通道清单

Dart 与 Android 之间的主要 MethodChannel：

| Channel | 用途 |
| --- | --- |
| `com.qikexing.echotone/bug_report` | 日志读取、导出和异常反馈 |
| `com.qikexing.echotone/device_info` | 设备标识、机型和系统信息 |
| `com.qikexing.echotone/wifi_multicast` | Wi-Fi 组播锁 |
| `com.qikexing.echotone/local_network` | 本地网络权限请求 |
| `com.qikexing.echotone/service` | 前台服务和投屏服务生命周期 |
| `com.qikexing.echotone/notification` | 本地通知 |
| `com.qikexing.echotone/files` | 文件保存、下载目录和系统媒体扫描 |
| `com.qikexing.echotone/control_injection` | 无障碍触摸注入 |
| `com.qikexing.echotone/system_gesture` | 全屏手势排除区域 |
| `com.qikexing.echotone/back_gesture` | 读取 Android 导航模式、是否全面屏手势和 SDK 版本，用于预测性返回开关显隐 |
| `com.qikexing.echotone/screen_media` | 投屏编码帧、采集状态、投影授权和纹理事件 |

另有 Rust FFI 帧队列绑定：

```text
lib/core/native_frame_queue.dart
```

修改通道名、参数 key、返回值结构或 Kotlin handler 时，必须同时修改 Dart 侧和原生侧，并运行对应测试或 APK 构建。不要只改一端。

## 9. 代码清理与重构原则

### 9.0 每轮任务记录要求

用户明确要求：后续每一次提出新的功能、修复、打包、发布、文档或流程调整，都必须在完成过程中或完成后更新本文件，且记录要尽量详细。

每条任务记录至少包含：

- 用户当轮原始诉求或准确的修改口径；
- 涉及的文件、类、方法、配置、通道、版本号和构建参数；
- 实现方案、关键取舍、未做的改动及原因；
- 已执行的测试、静态分析、构建、提交和远端同步结果；
- 尚未完成、等待用户确认或受凭据/设备/发布规则阻塞的事项；
- 后续继续该任务时应先读取的代码位置和注意事项。

不要只在聊天回复中说明，也不要把 AGENT.md 写成空泛的变更日志；要让后续代理仅凭本文件和当前代码就能恢复上下文。若任务改变模块边界、协议、原生通道、版本规则、发布流程或验收方式，必须同步更新对应章节，而不是只追加在文末。

### 9.1 已确认的清理基线

2026-12-30 审计时：

- `lib/` 下 48 个 Dart 模块均可从 `lib/main.dart` 或 `test/` 的导入图到达，未发现完全不可达的 Dart 库文件；
- 主要源码约 1.8 万行 Dart/Kotlin；
- 最大文件包括 `lib/main.dart`、`lib/ui/account_profile.dart`、`lib/network/share_session.dart`、`lib/ui/echo_ui.dart`、`MainActivity.kt`、`lib/core/bug_report.dart` 和 `ScreenMediaCodecController.kt`；
- 未发现实际遗留的 `TODO/FIXME/HACK` 标记；搜索命中的“临时”多为正常业务注释。

本轮已做的安全清理：

- 将更新公告弹窗从 `main.dart` 抽离到 `lib/ui/update_announcement_dialog.dart`，并删除因此不再使用的导入；
- 修复公告/确认弹窗双按钮固定 `88dp` 宽度导致“立即更新”等文案可能被裁切的问题：保留最小宽度，实际宽度随文字和内边距自适应；
- 更新检测弹窗的次要按钮使用“稍后更新”，不要写成语义泛化的“稍后再说”；
- 新增 `test/dialog_button_test.dart`，验证按钮宽度能容纳文字和左右内边距；
- 修复账号登录流程中 `await` 后使用 `BuildContext` 的异步上下文检查；
- 原生 FFI codec 名称解码改为允许畸形字节，未知 codec 继续走默认 H.264 分支。

### 9.2 不要进行无保护的大重构

当前缺少完整真机回归和 UI 快照测试，以下改动应拆成小步、可验证、可回滚的提交：

- 大规模拆分 `main.dart`；
- 重写 `share_session.dart` 的连接、文件和投屏状态机；
- 替换 `ScreenMediaCodecController.kt` 的编解码生命周期；
- 批量替换 `package:flutter/material.dart` 为新的 `material_ui` 导入；
- 统一替换所有弹窗、按钮或页面视觉组件。

当前 `flutter analyze` 可能提示 `package:flutter/material.dart` 已废弃并建议使用 `package:material_ui/material_ui.dart`。这是当前 Flutter 版本的迁移提示，不代表现有功能错误；未经过完整编译和 UI 回归前，不做全仓机械替换。

### 9.3 后续优先拆分方向

1. `main.dart`
   - 已抽出更新公告；
   - 后续可继续抽离更新检测弹窗、设置页、奖励弹窗和首页 Tab 控制器。
2. `share_session.dart`
   - 将 UDP 发现、TCP 会话、文件 IO、消息协议和投屏通道分开；
   - 拆分时必须保留现有断线重连、手动结束、缓存清理和协议违规测试。
3. `account_profile.dart`
   - 拆分登录表单、注册表单、资料展示和协议勾选；
   - 保持路由名、返回值和账号状态刷新行为不变。
4. `MainActivity.kt`
   - 按 MethodChannel 拆分 handler；
   - 保持 channel 名称、参数 key、权限请求码和原生回调线程不变。
5. `ScreenMediaCodecController.kt`
   - 拆分编码器、解码器、帧队列和纹理输出；
   - 涉及真机花屏/黑屏的修改必须标注待真机验收。

### 9.4 日志与异常

- 业务日志优先使用 `BugReportController.instance.log(...)`，不要新增大量 `print`。
- `debugPrint` 可用于开发期兜底，但不要输出 Token、密码、完整文件内容或敏感个人信息。
- 捕获异常时要区分：
  - 可忽略的损坏广播/缓存；
  - 需要记录的网络失败；
  - 需要断开的协议违规；
  - 需要提示用户的权限或文件保存失败。
- 不要用空 `catch` 吞掉所有错误；即使忽略，也应说明原因并在需要时写日志。

### 9.5 2026-12-30 预测性返回手势开关

用户原始口径：

> “做一下预测性返回手势，Kotlin 有，然后 Flutter 也有。在设置的最顶上，就是所有内容的最前面第一条放一个可以手动开关的开关，默认关闭；只有全面屏手势下显示这个开关。经典导航栏/三大金刚键下不可以有这个开关，而且也是默认关闭。只有全面屏手势下有这个开关，但默认关闭，需要打开后才能启用。做完之后更新版本号打包。后续每次交代任务都要详细记录到 AGENT.md。”

本次已实现的代码结构：

- 新增 `lib/core/back_gesture_settings.dart`：
  - `BackGestureSettings` 单例 `ChangeNotifier`；
  - `enabled` 保存用户开关意图，默认 `false`；
  - `isGestureNavigation` 只在 Android 且原生检测为全面屏手势时为 `true`；
  - `isPredictiveBackSupported` 要求 Android SDK >= 33；
  - `showSwitch` 同时要求手势导航和系统能力支持；
  - `isEnabled` 是实际生效值，必须同时满足用户打开、手势导航、系统版本支持；
  - `refreshNavigationMode()` 每次进入设置页时重新读取系统导航模式；非手势或不支持时强制关闭并持久化；
  - 关闭状态下，初始化、导航模式刷新和用户切换后会调用 `SystemNavigator.setFrameworkHandlesBack(true)`，强制 Flutter 接管返回；开启状态下不在该控制器里全局调用 `setFrameworkHandlesBack(false)`，因为二级页仍需 Flutter 接收预测返回事件并驱动路由转场，具体逐路由状态由 `MaterialApp.onNavigationNotification` 按 `notification.canHandlePop` 同步；
  - 提供 `@visibleForTesting` 的 `debugIsAndroid` 和 `BackGestureSettings.test()`，用于在宿主非 Android 环境下验证手势导航分支。
- 新增 `lib/core/back_gesture_store.dart`：
  - 使用应用文档目录下 `back_gesture_state.json` 保存 `predictiveBackEnabled`；
  - JSON 损坏、字段类型错误、目录或写入失败均回退为关闭，不阻断启动；
  - 提供 `@visibleForTesting` 的 `debugDirectory`，测试可写入临时目录。
- 修改 `lib/main.dart`：
  - 启动链路在 `PlatformCompatibility.ensureInitialized()` 后执行 `BackGestureSettings.instance.initialize()`；
  - `RemoteControlApp` 使用 `ListenableBuilder<BackGestureSettings>` 包裹 `MediaQuery` + `MaterialApp`，开关变化时重建 `ThemeData.pageTransitionsTheme`；
  - `MaterialApp.onNavigationNotification` 拦截 Flutter 默认返回处理：开关关闭时始终调用 `SystemNavigator.setFrameworkHandlesBack(true)`，让 Flutter 框架接管返回事件，避免根路由直接走系统预测返回预览；开关开启时保留 `notification.canHandlePop` 的框架默认行为，使二级页由 Flutter 接收预测返回事件，根路由在不可 pop 时把返回交给系统；
  - Android 页面转场按开关动态切换：开启时使用 Flutter 官方 `PredictiveBackPageTransitionsBuilder`，关闭时继续使用项目原有 `_HyperOsPageTransitionsBuilder`；这是“开启后二级页滑动返回有跟随式转场”的必要条件，仅设置 `enableOnBackInvokedCallback=true` 或只改返回接管标志不会自动让自定义转场支持手势进度；
  - `_SettingsPageState` 持有 `BackGestureSettings.instance`，`initState()` 刷新导航模式；
  - 设置页 `Column` 改为 `ListenableBuilder`，第一条在问题反馈卡片之前插入 `_buildPredictiveBackCard()`；
  - 该开关卡按用户第二轮视觉口径改为 `EchoCard` + 单行 `Row` + `MiuixSwitch`：不显示图标、不显示副标题，只保留标题“预测性返回手势”；标题字号为 16，字重沿用 `EchoUiSpec.fontWeightTitle`，与右侧开关在卡片内垂直居中；因不再有前置 46dp 图标盒，标题从卡片内容左边缘开始，与下方卡片左侧图标盒的最左边缘对齐；整卡和开关均可切换；非手势/不支持时整个卡片不渲染。后续新增“标题 + 尾部开关”卡片时沿用这套无图标、无副标题、垂直居中、左缘对齐的样式。
- 修改 `android/app/src/main/kotlin/com/qikexing/echotone/MainActivity.kt`：
  - 新增通道 `com.qikexing.echotone/back_gesture`；
  - `getNavigationMode` 返回 `navigationMode`、`gestureNavigation`、`sdkInt`；
  - 优先读取 `Settings.Secure.getInt(contentResolver, "navigation_mode", -1)`，值 `2` 判定为全面屏手势；
  - 当 AOSP `navigation_mode` 不可用时，用小米/HyperOS 的 `Settings.Global.force_fsg_nav_bar == 1` 兜底；
  - 读取异常时按非手势、不支持处理。
- 修改 `android/app/src/main/AndroidManifest.xml`：
  - `<application>` 增加 `android:enableOnBackInvokedCallback="true"`，允许 Flutter 引擎在 Android 13+ 注册预测返回回调。

关键技术取舍：

- Android Manifest 的 `android:enableOnBackInvokedCallback` 是静态配置，公开 API 不支持运行时直接改写。本次没有采用 Activity alias + `PackageManager.setComponentEnabledSetting` + 重启切换的重方案，而是在 Manifest 允许回调的前提下，通过 Flutter `NavigationNotification` / `SystemNavigator.setFrameworkHandlesBack` 控制框架是否接管返回。
- 关闭状态下，Flutter 持续注册返回回调，根路由不会走系统默认的返回桌面预览；开启状态下恢复 Flutter 默认导航通知行为。开启时必须同时把 Android 转场切换为 `PredictiveBackPageTransitionsBuilder`，否则系统/引擎虽然可能把返回事件交给 Flutter，原有自定义 `_HyperOsPageTransitionsBuilder` 不消费 `handleStartBackGesture` / `handleUpdateBackGestureProgress`，用户仍会感觉“开关打开后没有反应”。
- `BackGestureSettings._syncFrameworkHandlesBack()` 不能在开启时全局设置 `false`：设置页本身是可 pop 的二级路由，全局 false 会让引擎在该路由上把返回交给系统，覆盖 `MaterialApp.onNavigationNotification` 对当前栈状态的逐路由判断。开启时该方法直接返回，由 `NavigationNotification` 负责二级页 true、根路由 false 的动态同步。
- 若后续要求“关闭时连系统级 Manifest 预测返回能力都必须彻底关闭”，需要新增双 Activity alias 或其他原生组件切换方案，并提示用户重启应用；不能只靠 Dart 开关声称已修改 Manifest。
- 经典三键/两键导航下不仅隐藏入口，`refreshNavigationMode()` 还会把已保存的开启状态重置为 `false`。
- 真机验收至少覆盖：Android 13+ 全面屏手势、Android 13+ 三键导航、小米/HyperOS `force_fsg_nav_bar` 兜底、设置页第一条位置、开关重启后持久化、根页面返回桌面行为、二级页返回和弹窗返回。

已执行验证：

- 针对性 Dart 分析：`flutter analyze lib/main.dart lib/core/back_gesture_settings.dart lib/core/back_gesture_store.dart test/back_gesture_settings_test.dart`，无 error；仅有既有 `package:flutter/material.dart` 废弃 info。
- Kotlin 编译：`./gradlew :app:compileDebugKotlin` 成功；输出只有项目既有 deprecated API 警告。
- 新增 `test/back_gesture_settings_test.dart`，覆盖手势+Android 13+ 显示与恢复、三键隐藏并重置、低版本隐藏、开关同步 Flutter 返回接管、非手势禁止开启、损坏状态文件兜底；6 个测试全部通过。
- 完整 Flutter 测试最终为 74 个全部通过（`flutter test --no-pub`）；日志中的 path_provider/Binding 提示来自既有测试兜底，未导致失败。
- 功能提交 `2ce0bb1`（`Add predictive back gesture setting`）和文档提交 `c10a5f7`（`Document predictive back gesture work`）均已推送到公开 Release 前端仓 `Racc-r/EchoTone` 的 `main` 和私有 Debug 前端仓 `Racc-r/EchoTone_debug` 的 `main`。
- 用户随后明确选择建议版本：Release `versionCode=106`、`versionName=BETA-0.1.0.6-261230.0.1`；Debug `debugVersionCode=72`、`debugVersionName=BETA-0.1.0.0-72.0.1`。同时明确本次不发公开 Release。
- 版本配置同时修改 `android/app/build.gradle.kts` 和 `android/gradle.properties`；后者会覆盖 Gradle 默认值，只改 `build.gradle.kts` 会导致 Debug 包仍使用旧版本。
- Debug APK 已构建并通过 `aapt2 dump badging` 校验为 `versionCode=72` / `versionName=BETA-0.1.0.0-72.0.1`，已上传到私有 Debug 仓 Release `BETA-0.1.0.0-72.0.1`：`https://github.com/Racc-r/EchoTone_debug/releases/tag/BETA-0.1.0.0-72.0.1`。
- Release APK 已构建并校验为 `versionCode=106` / `versionName=BETA-0.1.0.6-261230.0.1`；按用户选择不创建公开 Release，只作为附件交付。
- 本地产物目录：`/home/user/Doubao/chats/38457817466959362/echotone-release-builds/build-261230-back-gesture/`；APK 按第 4.4 节使用无日期/后缀的标准文件名。
  - Debug SHA-256：`184584c7b052f8631b8fdbfa03dc2d0692314d6c1d98dcff500c73845d92ba60`
  - Release SHA-256：`efa918421bab15e174d7017c640d3d98cedab595bbcb98f6169b2e59a66aef37`
- 构建过程会把 Rust 产物复制到 `android/app/src/main/jniLibs`；本次提交前已用 Git 还原被构建覆盖的 `.so`，避免把未按发布流程处理的二进制差异混入版本号提交。

本轮打包结果与边界：

- 用户已确认建议版本，版本号修改和双包构建已完成。
- 用户明确选择“本次不发公开 Release”，因此未创建 `Racc-r/EchoTone` 公开 Release，也未填写 Release 公告或更新日志；Release APK 仅作为附件交付。
- Debug 私有 Release 已按既有规则创建并上传，tag 为 `BETA-0.1.0.0-72.0.1`；Debug 公告沿用上一版正文，仅将头部版本更新为本次 Debug 版本。
- 若后续要发布公开 Release，仍需用户单独确认 Release 公告、更新日志、当日序号和是否上传资产。

恢复指针：

- 继续功能时先读 `lib/core/back_gesture_settings.dart`、`lib/core/back_gesture_store.dart`、`lib/main.dart` 中 `RemoteControlApp` 与 `_SettingsPage`。
- 原生检测继续看 `MainActivity.readNavigationMode()` 和 `BACK_GESTURE_CHANNEL`。
- 打包前先核对 `android/app/build.gradle.kts` 当前版本、用户当轮版本号、公告/更新日志和远端同步范围。

### 9.6 2026-12-30 预测性返回“开启后无反应”修复与设置卡样式调整

用户第二轮反馈：

> “为什么现在启用了还没反应？然后啊，那个副标题你给我改一下，那个仅在全面屏手势下显示，那一大段都不要了，然后不要图标，然后这个开关类型的，就是后面有开关的这种的都要求。你就是直接把那个标题放在最中间，不是不是，不是那个位置的最最中间是上下的中间，上中下放到中间的位置，然后你把它就是稍微扩大一点，放到左侧左侧一点，然后和下面那个图那个对齐就行了，和底下那些东西都对齐就可以了，文字和那个底下那个图标的最左侧对齐就可以，然后只需要写一一个标题就可以。”

排查结论：

1. 初版只完成了“Flutter 框架是否接管返回”的状态控制和 Manifest 静态能力声明，但应用内二级页仍使用 `_HyperOsPageTransitionsBuilder`。该 builder 只做普通 `SlideTransition`，没有实现 Flutter 预测返回所需的 `handleStartBackGesture`、`handleUpdateBackGestureProgress`、`handleCommitBackGesture` 和 `handleCancelBackGesture`，因此在设置页等二级页滑动时看不到跟随手指的预测转场，主观感受是“打开开关没反应”。
2. `BackGestureSettings._syncFrameworkHandlesBack()` 初版在开启时执行 `SystemNavigator.setFrameworkHandlesBack(false)`。这会在用户停留在设置页时把当前可 pop 路由的返回处理全局交给系统，和 `MaterialApp.onNavigationNotification` 按 `notification.canHandlePop` 逐路由同步的策略冲突。开启状态下不应由控制器强行写 false。
3. 设置卡初版复用 `EchoCardHeader`，包含前置图标和长副标题；标题因为 46dp 图标盒 + 12dp 间距而向右缩进，不符合用户要求的“无图标、标题与下方卡片图标左缘对齐、垂直居中、只保留标题”。

本轮代码改动：

- `lib/core/back_gesture_settings.dart`：
  - `_syncFrameworkHandlesBack()` 改为仅在关闭时强制 `SystemNavigator.setFrameworkHandlesBack(true)`；
  - 开启时直接返回，不再全局设置 false；
  - 二级页返回事件和转场由 Flutter 框架与 `PredictiveBackPageTransitionsBuilder` 处理，根路由仍由 `MaterialApp.onNavigationNotification` 在 `canHandlePop=false` 时交给系统。
- `lib/main.dart`：
  - `RemoteControlApp` 从 `Builder` 改为 `ListenableBuilder<BackGestureSettings>`，监听开关状态；
  - `_materialTheme()` 增加 `predictiveBackEnabled` 参数，Android `pageTransitionsTheme` 在开启时使用 `PredictiveBackPageTransitionsBuilder`，关闭时继续使用 `_HyperOsPageTransitionsBuilder`；
  - 浅色和深色主题都传入当前开关状态，保证主题重建时两套主题一致；
  - `_buildPredictiveBackCard()` 删除 `EchoCardHeader`、图标和副标题，改为 `EchoCard` 内 `Row`：左侧 `Expanded` 标题“预测性返回手势”，字号 16、字重 `EchoUiSpec.fontWeightTitle`；右侧 `MiuixSwitch`；`crossAxisAlignment: CrossAxisAlignment.center` 保证标题和开关上下居中；
  - 因为不再渲染前置图标盒，标题从 `EchoCard` 内容左边缘开始，与下方反馈/公告等卡片左侧图标盒的最左边缘对齐；
  - 整卡点击切换和开关自身切换逻辑保留。
- `test/back_gesture_settings_test.dart`：
  - 开启状态的测试不再期望控制器调用 `setFrameworkHandlesBack(false)`，而是断言不存在 false 调用；
  - 打开开关后同样断言不强制全局 false；
  - 关闭开关仍断言调用 `setFrameworkHandlesBack(true)`；
  - 三键/低版本强制关闭分支继续验证 true。

本轮验证：

- 针对性分析命令：`flutter analyze lib/main.dart lib/core/back_gesture_settings.dart lib/core/back_gesture_store.dart test/back_gesture_settings_test.dart --no-pub`；结果无 error/warning，仅有项目既有 `package:flutter/material.dart` 废弃 info。
- 针对性测试：`flutter test test/back_gesture_settings_test.dart --no-pub`，6 个测试全部通过。
- 全量测试：`flutter test --no-pub`，74 个测试全部通过；日志中的 path_provider/Binding 提示来自既有测试兜底，未导致失败。
- 代码与本文档的首轮提交为 `dbe262b`（`Fix predictive back gesture transition`），已推送到公开 Release 前端仓 `Racc-r/EchoTone` 的 `main` 和私有 Debug 前端仓 `Racc-r/EchoTone_debug` 的 `main`。
- 本轮没有修改版本号、没有构建 APK、没有上传 Release；用户当轮只要求修复问题和调整 UI，因此改动留在当前迭代。
- 尚未进行真机验收。下一次打包前应在 Android 13+ 全面屏手势设备重点验证：设置页开关开启后，从设置页右滑能看到预测返回转场；滑到一半取消能回弹；提交后返回上一页；根页面右滑能预览桌面；关闭开关后恢复普通返回且不出现系统预测预览；重启后开关状态保持。若 HyperOS 系统设置中存在“预测性返回动画”开发者选项，也需确认未被 ROM 关闭。

### 9.7 2026-12-30 预测返回修复后的同版本重建包

用户在修复完成后要求“重新打包”，并明确选择：

- 沿用当前版本号：Debug `versionCode=72` / `versionName=BETA-0.1.0.0-72.0.1`；Release `versionCode=106` / `versionName=BETA-0.1.0.6-261230.0.1`。
- Debug 上传私有 GitHub Release；Release 只作为附件交付，不创建公开 Release。

本次构建结果：

- 构建目录：`/home/user/Doubao/chats/38457817466959362/echotone-release-builds/build-261230-back-gesture-rebuild/`
- 构建日志：`/home/user/Doubao/chats/38457817466959362/build-261230-back-gesture-rebuild.log`
- Debug APK：`EchoTone-BETA-0.1.0.0-72.0.1.apk`
  - 包名：`com.qikexing.echotone.debug`
  - 校验：`versionCode=72`，`versionName=BETA-0.1.0.0-72.0.1`
  - SHA-256：`d5dc6d0e971d62958af5bdec95aa06271361cfaa6f14906e276f4034bb01b605`
- Release APK：`EchoTone-BETA-0.1.0.6-261230.0.1.apk`
  - 包名：`com.qikexing.echotone`
  - 校验：`versionCode=106`，`versionName=BETA-0.1.0.6-261230.0.1`
  - SHA-256：`b20f5bed54b66742487709cbf02a303fe333665513914c44256066e9a49166bb`

Debug 私有 Release 处理：

- Release tag 仍为 `BETA-0.1.0.0-72.0.1`：`https://github.com/Racc-r/EchoTone_debug/releases/tag/BETA-0.1.0.0-72.0.1`
- 为遵守“旧 Debug 版本产物保留、不能覆盖删除”的要求，重建前的首个 72 包已下载并改名为 `EchoTone-BETA-0.1.0.0-72.0.1-initial.apk` 保留在同一 Release；其 SHA-256 仍为 `184584c7b052f8631b8fdbfa03dc2d0692314d6c1d98dcff500c73845d92ba60`。
- 本次重建包使用标准资产名 `EchoTone-BETA-0.1.0.0-72.0.1.apk` 上传；上传后重新下载校验，SHA-256 与本地重建包一致。
- 本次没有创建公开 Release，也没有填写 Release 公告或更新日志；Release APK 仅作为本地附件交付。
- 构建后已还原 Rust 产物覆盖的 `android/app/src/main/jniLibs`，`git status` 仅剩未跟踪的 `backend/`，未把二进制构建产物或后端目录加入前端提交。

### 9.8 2026-12-30 预测返回开关标题调整为“预测性返回动画（Beta）”

用户先要求在“手势”后加括号 Beta，随后明确要求使用全角括号；之后又纠正名称：“预测性返回动画，不是预测性返回手势”。最终设置页第一条开关标题为“预测性返回动画（Beta）”。

- 修改文件：`lib/main.dart` 的 `_buildPredictiveBackCard()`。
- 仅修改展示文案，不改变开关逻辑、导航检测、返回接管策略、布局、字号、对齐方式或版本号。
- 内部文件名、MethodChannel、状态字段和持久化键仍沿用 `back_gesture` / `predictiveBackEnabled`，避免无意义迁移；它们表示“预测返回能力”，不代表 UI 文案。
- 针对性分析：`flutter analyze lib/main.dart --no-pub` 无 error/warning，仅有项目既有 `package:flutter/material.dart` 废弃 info。

### 9.9 2026-12-30 标题改名后的第二次同版本重建包

用户要求改完标题后重新打包，并明确选择继续沿用 72/106；Debug 上传私有 GitHub Release，Release 只作为附件交付。

- 构建目录：`/home/user/Doubao/chats/38457817466959362/echotone-release-builds/build-261230-back-animation-rebuild2/`
- 构建日志：`/home/user/Doubao/chats/38457817466959362/build-261230-back-animation-rebuild2.log`
- Debug APK：`EchoTone-BETA-0.1.0.0-72.0.1.apk`
  - 包名：`com.qikexing.echotone.debug`
  - 校验：`versionCode=72`，`versionName=BETA-0.1.0.0-72.0.1`
  - SHA-256：`f2fc5b8056c4b6d1dddee3533f624a663ef013fe5c6830214652c64ce1b4abf9`
- Release APK：`EchoTone-BETA-0.1.0.6-261230.0.1.apk`
  - 包名：`com.qikexing.echotone`
  - 校验：`versionCode=106`，`versionName=BETA-0.1.0.6-261230.0.1`
  - SHA-256：`206c7395fff41a5a89d164a0b95c12146d5b771268ceedd6bab1b0013e907ff0`
- Debug 私有 Release 仍为 `BETA-0.1.0.0-72.0.1`：`https://github.com/Racc-r/EchoTone_debug/releases/tag/BETA-0.1.0.0-72.0.1`
- 为保留旧产物，本次上传前把上一个“预测性返回手势（Beta）”重建包归档为 `EchoTone-BETA-0.1.0.0-72.0.1-gesture-beta.apk`，SHA-256 为 `d5dc6d0e971d62958af5bdec95aa06271361cfaa6f14906e276f4034bb01b605`；更早的初始包仍保留为 `EchoTone-BETA-0.1.0.0-72.0.1-initial.apk`。
- 本次标准资产上传后已重新下载校验，SHA-256 与本地最终 Debug APK 一致。
- 未创建公开 Release，未填写 Release 公告或更新日志；Release APK 仅作为附件交付。
- 构建后已还原 Rust 产物覆盖的 `android/app/src/main/jniLibs`，`git status` 仅剩未跟踪的 `backend/`。

### 9.10 2026-12-30 恢复开启预测返回后的普通进出场动画，并修复入场中立即侧滑

用户反馈：开启预测性返回后，二级页进入/退出动画被 Flutter 官方 `PredictiveBackPageTransitionsBuilder` 的 `FadeForwardsPageTransitionsBuilder` 替换，和项目原有 HyperOS 横向滑动/视差效果不一致；另外二级页刚进入、入场动画尚未结束时立即侧滑，无法触发预测性返回。用户明确表示卡片式预测返回视觉暂时保留，本轮只优化普通进出场和入场中手势接管。

- 新增文件：`lib/widgets/echo_page_transitions.dart`。
  - `EchoHyperOsPageTransitionsBuilder`：从 `lib/main.dart` 移出的原有 HyperOS 二级页转场，保持右侧滑入、底层页面 `-0.12` 视差、`MiuixMotion.standardDecelerate` / `standardAccelerate` 曲线不变。
  - `EchoPredictiveBackPageTransitionsBuilder`：继承 Flutter 3.50 官方预测返回共享元素卡片动画，保留缩放、圆角、位移、提交/取消阶段行为；非预测手势期间不再使用官方 `FadeForwardsPageTransitionsBuilder`，改为调用 `EchoHyperOsPageTransitionsBuilder`。
  - `transitionDuration` 跟随原有 HyperOS builder，避免普通进出场时长被官方 450ms 覆盖。
  - 预测手势检测器不再只允许 `route.popGestureEnabled`（该条件要求 `animation.isCompleted`）。在路由当前为顶层、非首页、无内部路由消费、`PopScope`/路由未禁止返回，且入场动画处于 `AnimationStatus.forward` 时也允许接管；退出 reverse 过程中不重复接管。
  - 入场未结束时，手势开始先记录 `route.animation.value`，后续进度按 `startValue * (1 - backEvent.progress)` 写入路由，避免一开始就跳到 `value=1`；取消时由路由继续 forward 完成入场，提交时由路由执行 pop/reverse。
- 修改文件：`lib/main.dart`。
  - 引入 `widgets/echo_page_transitions.dart`。
  - 删除文件内私有 `_HyperOsPageTransitionsBuilder`，全部替换为 `EchoHyperOsPageTransitionsBuilder`。
  - Android 开启预测返回时使用 `EchoPredictiveBackPageTransitionsBuilder`，关闭时及其他平台继续使用 `EchoHyperOsPageTransitionsBuilder`。
- 验证：
  - `flutter analyze lib/main.dart lib/widgets/echo_page_transitions.dart --no-pub` 无 error/warning，仅有项目既有 `package:flutter/material.dart` 废弃 info。
  - 全量 `flutter test --no-pub`：74 个测试全部通过。
- 本轮没有修改版本号、没有构建 APK、没有上传 Release；改动留在当前迭代，等待用户明确要求打包。
- 转场修复提交为 `cd863ba`（`Fix predictive back transition fallback`），已推送到公开仓 `origin/main` 和私有 Debug 仓 `debug/main`。
- 仍需真机验收：Android 13+ 全面屏手势下，二级页正常进入/退出仍为原 HyperOS 滑动；进入后立刻侧滑能从当前入场位置跟手返回，中途取消能继续入场，松手提交能完成返回；`PopScope` 禁止返回的页面和首页不应被手势接管。

### 9.11 2026-12-30 同版本重建包，并将“当前 APP 版本”改为运行时自动读取

用户在 9.10 修复后要求“重新打包”，并明确选择：

- 沿用当前版本号：Debug `versionCode=72` / `versionName=BETA-0.1.0.0-72.0.1`；Release `versionCode=106` / `versionName=BETA-0.1.0.6-261230.0.1`。
- 同时构建 Debug 与 Release；Debug 上传私有 GitHub Release，Release 只作为附件交付，不创建公开 Release。
- Release 公告和更新日志暂不修改、不填写。

第一次 Debug 构建启动后被用户新消息打断；检查产物时间戳确认当时没有生成新 APK，随后先完成版本自动检测修复，再重新构建，避免把旧代码包当作本次结果。

用户补充反馈：设置页“当前 APP 版本”没有随实际包版本变化；但不希望每次手工改版本常量，要求正常自动检测当前安装包版本。

排查结果：

- `lib/core/app_version.dart` 原先使用 `static const String versionName = String.fromEnvironment('APP_VERSION_NAME', defaultValue: UpdateChecker.currentVersionName)`，`versionCode` 同理。
- 常规 `flutter build apk` 没有传入 `APP_VERSION_NAME` / `APP_VERSION_CODE`，因此界面会回退到 `UpdateChecker.currentVersionName=BETA-0.1.0.5-261226.0.1`、`currentVersionCode=105`，与 Gradle 实际版本不一致。
- `lib/main.dart` 设置页直接读取 `AppVersion.versionName`，反馈和崩溃报告也读取同一来源，所以修复源头后这些位置会一起更新。

本次代码修改：

- 新增 Android MethodChannel：`com.qikexing.echotone/app_info`。
  - `MainActivity.kt` 新增 `APP_INFO_CHANNEL`。
  - `getAppInfo` 通过 `PackageManager` 读取 `packageName`、`versionName`，并用 `PackageInfoCompat.getLongVersionCode(...).toInt()` 读取整数版本号。
  - Android 13+ 使用 `PackageManager.PackageInfoFlags.of(0)`，低版本使用已废弃但兼容的 `getPackageInfo(packageName, 0)`。
  - 原生读取失败时通过 `result.error("APP_INFO_FAILED", ...)` 返回，Dart 侧安全回退。
- 重写 `lib/core/app_version.dart`：
  - 启动时 `await AppVersion.ensureInitialized()`，通过 MethodChannel 读取真实安装包信息并缓存。
  - 仍保留 `--dart-define=APP_VERSION_NAME=...` / `APP_VERSION_CODE=...` 构建注入能力，注入值优先于运行时值。
  - 原生通道不可用、测试环境或非 Android 平台使用兜底值：`fallbackVersionName=BETA-0.1.0.6-261230.0.1`、`fallbackVersionCode=106`；正常 Android 包不会依赖该兜底。
  - 增加 `@visibleForTesting debugReset()`，便于单元测试重置静态缓存。
- 修改 `lib/main.dart`：在 `WidgetsFlutterBinding.ensureInitialized()` 后、`BugReportController.initialize()` 前等待版本信息初始化，确保设置页、反馈和崩溃日志拿到运行时版本。
- 修改 `lib/core/update_checker.dart`：
  - 删除硬编码的 `currentVersionCode=105` 和 `currentVersionName=BETA-0.1.0.5-261226.0.1`。
  - 更新检测比较改为 `info.versionCode <= AppVersion.versionCode`，避免实际包已是 106 时仍按旧常量 105 判断。
- 修改 `lib/core/feedback_service.dart`：
  - `FeedbackReport` 构造函数不再是 `const`，版本字段改为可选参数；未显式传入时在初始化列表中读取 `AppVersion.versionName` / `AppVersion.versionCode`，解决运行时 getter 不能用于 const 默认值的编译错误。
- 新增 `test/app_version_test.dart`，覆盖：
  - 未初始化时使用兜底版本；
  - 原生通道返回 Debug 包信息时正确读取 `BETA-0.1.0.0-72.0.1` / `72`；
  - 原生通道抛错时不崩溃并保留兜底值。

验证状态：

- 针对性分析 `lib/core/app_version.dart`、`lib/core/update_checker.dart`、`lib/main.dart`、`test/app_version_test.dart` 无 error/warning，仅有项目既有 `package:flutter/material.dart` 废弃 info。
- 全量 `flutter test --no-pub` 最终为 77 个测试全部通过（原 74 个 + 新增 3 个版本检测测试）；日志中的 path_provider、ServicesBinding 等异常文本是既有测试环境兜底输出，未导致失败。
- 运行时版本检测提交为 `e7b1070`（`Detect installed app version at runtime`），已推送到公开仓 `origin/main` 和私有 Debug 仓 `debug/main`。
- 构建结果：
  - 构建目录：`/home/user/Doubao/chats/38457817466959362/echotone-release-builds/build-261230-back-transition-fix/`
  - Debug 日志：`/home/user/Doubao/chats/38457817466959362/build-261230-back-transition-fix-debug.log`
  - Release 首次后台构建异常退出且日志只留下字体 tree-shaking 输出，没有 Gradle 错误；立即重试成功，重试日志：`/home/user/Doubao/chats/38457817466959362/build-261230-back-transition-fix-release-retry.log`。未根据该次无日志失败修改代码。
- Debug APK：`EchoTone-BETA-0.1.0.0-72.0.1.apk`
  - 包名：`com.qikexing.echotone.debug`
  - 校验：`versionCode=72`，`versionName=BETA-0.1.0.0-72.0.1`
  - SHA-256：`abec663076d67b15a4ceeac985aa273b5dd89b8369ec87b79d5edd22b84304cf`
  - 已上传私有 Debug Release `BETA-0.1.0.0-72.0.1`：`https://github.com/Racc-r/EchoTone_debug/releases/tag/BETA-0.1.0.0-72.0.1`
  - 上传后重新下载校验，SHA-256 与本地最终包一致。
  - 为保留旧产物，上一版标准包已在同一 Release 中归档为 `EchoTone-BETA-0.1.0.0-72.0.1-animation-rebuild2.apk`，SHA-256 为 `f2fc5b8056c4b6d1dddee3533f624a663ef013fe5c6830214652c64ce1b4abf9`；此前的 `*-gesture-beta.apk`、`*-initial.apk` 资产仍保留。
- Release APK：`EchoTone-BETA-0.1.0.6-261230.0.1.apk`
  - 包名：`com.qikexing.echotone`
  - 校验：`versionCode=106`，`versionName=BETA-0.1.0.6-261230.0.1`
  - SHA-256：`fdcaa01fadb963b0e381ea6832d098b7b8c15de1205146e63a8b87170807e512`
  - 按用户选择只作为附件交付，未创建公开 Release，未上传公开仓 Release。
- 本次没有修改版本号、公告正文或更新日志；构建后 `git status` 未出现 `android/app/src/main/jniLibs` 二进制差异，仍只有未跟踪的 `backend/`。

### 9.12 2026-12-30 写入 BETA-0.1.0.6-261230.0.1 Release 公告

用户先后提供了三版公告：第一版包含 5 条更新日志；第二版删除“控制页顶部导航栏切换动画”和“页面滑动至最底部或最顶部时支持超出动画回弹效果”，保留 3 条更新日志，并把升级说明改回手动安装/软件内检测升级；第三版（最终版）进一步把开头升级说明精简为“欢迎您升级至最新版本，体验新版本的全新内容。”。最终以第三版为准。

- 修改文件：`lib/ui/update_announcement_dialog.dart` 的 `_releaseAnnouncementBody`。
- 公告头部版本为 `BETA-0.1.0.6-261230.0.1`，正文按用户最后一版原文写入，包括精简升级说明、3 条更新日志、BETA 不稳定提示和反馈入口。
- 最终更新日志原文：
  - `•新增 预测性返回手势动画`
  - `•修复 设置内的APP版本无法随版本变化的问题`
  - `•修复 部分场景下弹窗按钮文字显示不全的问题`
- 仅修改 Release 公告正文；Debug 公告 `_debugAnnouncementBody` 未改，版本号、Gradle 配置、后端接口和公告展示逻辑未改。
- `announcementContentKey` 由公告正文 SHA-256 自动生成，正文变化后会生成新的已读标记键，已读旧公告的设备会再次展示新公告。
- 公告修改提交为 `c31b686`（`Update release announcement for beta 0.1.0.6`），已推送到公开仓 `origin/main` 和私有 Debug 仓 `debug/main`。
- 本次代码修改发生在 9.11 Release APK 构建完成之后；截至本节记录时，尚未用新公告正文重新构建 Release APK，也未重新上传或覆盖已交付附件。若要让已交付 APK 内置该公告，需要用户明确要求同版本重建。是否同版本重建需等待用户明确指令。

### 9.13 2026-12-30 最终公告重建、双仓上传、README 与 AGENT 全量同步

用户在 9.12 公告定稿后明确要求“重新打包，然后上传到各个仓库里”，随后又补充：不只更新 README 和本文件，已完成的前端代码、配置、文档、开发进度和项目文件都要提交并推送到两个 GitHub 仓库；后端目录可以不提交。该当轮指令覆盖了 9.11“Release 只发附件、不创建公开 Release”的旧选择，因此本轮 Release APK 也上传到公开 Release 仓；但后端源码、证书、密钥、二进制和构建产物仍不进入前端 Git 历史。

#### 9.13.1 版本与构建口径

- 未递增版本号，沿用当前已确认配置：
  - Release：`versionCode=106`，`versionName=BETA-0.1.0.6-261230.0.1`，applicationId `com.qikexing.echotone`。
  - Debug：`versionCode=72`，`versionName=BETA-0.1.0.0-72.0.1`，applicationId `com.qikexing.echotone.debug`。
- 版本配置同时存在于 `android/app/build.gradle.kts` 与 `android/gradle.properties`；后者覆盖 Gradle 默认值，本轮未改版本号。
- 构建环境：
  - Flutter `/home/user/toolchains/flutter/flutter/bin/flutter`，Flutter 3.50.1 / Dart 3.14.0。
  - JDK 17：`/home/user/jdk17/jdk-17.0.21.1+2`。
  - Android SDK：`/home/user/android-sdk`。
  - `CARGO_HOME=/home/user/.cargo`。
- 构建命令：
  - `flutter build apk --debug --no-pub`
  - `flutter build apk --release --no-pub`
- 构建目录：`/home/user/Doubao/chats/38457817466959362/echotone-release-builds/build-261230-final-announcement/`
- 合并日志：`/home/user/Doubao/chats/38457817466959362/build-261230-final-announcement-all.log`
- Debug 构建耗时约 203.2 秒，Release 构建耗时约 111.2 秒，均成功；Release 仅出现既有字体 tree-shaking 输出，不是错误。

#### 9.13.2 最终 APK 校验

- Debug 标准资产：`EchoTone-BETA-0.1.0.0-72.0.1.apk`
  - 本地路径：`build-261230-final-announcement/EchoTone-BETA-0.1.0.0-72.0.1.apk`
  - 大小：约 201 MiB。
  - `aapt2 dump badging`：`name='com.qikexing.echotone.debug' versionCode='72' versionName='BETA-0.1.0.0-72.0.1'`。
  - SHA-256：`2880c8a2335db2743015ef338e88cdf02b06a00f187ec0ae165ef863bbee4d50`。
- Release 标准资产：`EchoTone-BETA-0.1.0.6-261230.0.1.apk`
  - 本地路径：`build-261230-final-announcement/EchoTone-BETA-0.1.0.6-261230.0.1.apk`
  - 大小：约 67 MiB（构建日志显示 70.2MB）。
  - `aapt2 dump badging`：`name='com.qikexing.echotone' versionCode='106' versionName='BETA-0.1.0.6-261230.0.1'`。
  - SHA-256：`bfac31025212787e53fa1db8cb9b772fa587cf36b44e6576c2e824f8b00dd7e9`。
- 构建后 `git status` 没有出现 `android/app/src/main/jniLibs` 或其他已跟踪二进制差异；未跟踪项只有明确排除的 `backend/`。

#### 9.13.3 旧 Debug 资产保留与上传

- 同 tag 重建前，先把 9.11 已上传的 Debug 标准包复制到新构建目录并归档为：
  - `EchoTone-BETA-0.1.0.0-72.0.1-transition-fix.apk`
  - SHA-256：`abec663076d67b15a4ceeac985aa273b5dd89b8369ec87b79d5edd22b84304cf`。
- 该旧包已作为额外资产上传到私有 Debug Release，未覆盖、删除或重命名历史资产。
- 私有 Debug Release：`https://github.com/Racc-r/EchoTone_debug/releases/tag/BETA-0.1.0.0-72.0.1`
- 最终 Debug 标准资产使用 `gh release upload --clobber` 覆盖同名标准文件；上传后重新下载到临时目录校验，SHA-256 与本地最终包完全一致：
  - 远端下载校验值：`2880c8a2335db2743015ef338e88cdf02b06a00f187ec0ae165ef863bbee4d50`。
- 同一 Debug Release 保留的历史资产包括：
  - `EchoTone-BETA-0.1.0.0-72.0.1-initial.apk`
  - `EchoTone-BETA-0.1.0.0-72.0.1-gesture-beta.apk`
  - `EchoTone-BETA-0.1.0.0-72.0.1-animation-rebuild2.apk`
  - `EchoTone-BETA-0.1.0.0-72.0.1-transition-fix.apk`
  - 最新标准资产 `EchoTone-BETA-0.1.0.0-72.0.1.apk`。
- 9.11 的公告前 Release 包仅在本地归档为 `EchoTone-BETA-0.1.0.6-261230.0.1-pre-announcement.apk`，SHA-256 `fdcaa01fadb963b0e381ea6832d098b7b8c15de1205146e63a8b87170807e512`；它没有上传到公开仓，避免把不含最终公告的包作为新 Release 资产发布。

#### 9.13.4 公开 Release 上传口径

- 用户本轮明确要求“上传到各个仓库”，因此公开 Release 仓 `Racc-r/EchoTone` 创建 `BETA-0.1.0.6-261230.0.1` Release。
- Release 标题遵循既有规则：`EchoTone BETA-0.1.0.6-261230.0.1版本现已发布`。
- Release Notes 使用用户最后确认的公告原文，不自行增删更新日志：
  - 开头：`【更新公告】EchoTone BETA-0.1.0.6-261230.0.1版本现已发布，感谢您的耐心等待。欢迎您升级至最新版本，体验新版本的全新内容。`
  - 更新日志三条：预测性返回手势动画；设置内 APP 版本随包变化；部分场景弹窗按钮文字显示不全。
  - 结尾保留 BETA 不稳定性提示、问题反馈入口和建议征集。
- 公开 Release 资产为最终 Release APK：`EchoTone-BETA-0.1.0.6-261230.0.1.apk`，GitHub 记录大小为 `70211584` 字节。
- 公开 Release 已创建并上传成功：`https://github.com/Racc-r/EchoTone/releases/tag/BETA-0.1.0.6-261230.0.1`。
- 上传后重新下载公开 Release 资产校验，SHA-256 与本地最终包一致：`bfac31025212787e53fa1db8cb9b772fa587cf36b44e6576c2e824f8b00dd7e9`。

#### 9.13.5 README 全量更新

用户指出 README 的“本版已完成”和顶部版本信息仍停留在旧版 `BETA-0.1.0.0-68.0.1` / `ALPHA-0.0.2.3`。本轮修改 `README.md`：

- 顶部版本区改为：
  - Release `BETA-0.1.0.6-261230.0.1` / `106` / `com.qikexing.echotone`。
  - Debug `BETA-0.1.0.0-72.0.1` / `72` / `com.qikexing.echotone.debug`。
  - 说明运行时版本检测优先读取真实安装包，不再依赖更新检查器陈旧常量。
- 功能范围从“投屏和触控延后”的旧描述更新为当前已实现的局域网分享、屏幕采集/解码、投屏帧、控制连接、无障碍触控入口、账号/好友/设置/反馈/公告和预测返回能力；同时保留“真机性能与兼容性待验收”的边界。
- 模块地图补充：
  - `lib/ui/update_announcement_dialog.dart`
  - `lib/widgets/echo_page_transitions.dart`
  - `lib/core/back_gesture_settings.dart`
  - `lib/core/back_gesture_store.dart`
  - `lib/core/app_version.dart`
  - `lib/core/update_checker.dart`
  - `lib/core/feedback_service.dart`
  - `MainActivity.kt` 的 `com.qikexing.echotone/back_gesture` 与 `com.qikexing.echotone/app_info` 通道。
- 当前构建状态更新为 106/72、双 applicationId、签名、ABI、版本配置双文件维护、GitHub Release 资产分发方式。
- “本版已完成”顶部新增 9.13 对应条目，详细记录预测返回开关、普通转场保留、入场中侧滑接管、运行时版本检测、弹窗按钮宽度修复和最终公告。
- 后续计划/未完成区改为预测返回真机验收、投屏与局域网稳定性真机回归、HyperOS 系统行为复核，并明确公开前端仓不接收后端源码、密钥、API 配置和后端构建产物。
- 历史 BETA 68 及更早 changelog 保留，避免丢失开发进度；只修正当前状态和明显过时的功能边界。
- README 提交为 `bd3926d`（`Update README for beta 0.1.0.6 release`）。

#### 9.13.6 AGENT.md 与全仓同步

- 本文件在 9.12 基础上新增 9.13，记录用户当轮“全部前端文件和开发进度推到两个仓库”的口径、构建参数、产物哈希、旧资产保留、公开 Release 创建、README 修改和排除项。
- 提交前检查使用 `git status --short --untracked-files=all`，确认已跟踪前端文件没有遗漏；未跟踪的 `backend/` 包含后端 Go/Dart 源码、证书、二进制和源码压缩包，按用户明确要求不加入提交。
- 被 `.gitignore` 忽略的 `.dart_tool/`、`build/`、`android/.gradle/`、`android/app/release.jks`、`android/app/key.properties`、`android/local.properties`、`rust/target/` 等属于依赖、构建产物、签名或本机配置，不提交到 Git；APK 通过 GitHub Release 资产分发。
- 代码、README、AGENT.md 最终均推送到：
  - 公开 Release 前端仓：`https://github.com/Racc-r/EchoTone.git`，remote 名 `origin`，分支 `main`。
  - 私有 Debug 前端仓：`https://github.com/Racc-r/EchoTone_debug.git`，remote 名 `debug`，分支 `main`。
- 推送使用本机 `~/.config/gh/hosts.yml` 中的 GitHub 凭据构造临时 credential helper；Token 不写入日志、文件、提交信息或最终回复。
- 后端 remote `backend` 指向 `Racc-r/EchoTone_Backend.git`，本轮不执行后端提交或推送。

#### 9.13.7 验证与遗留

- 本轮没有新增 Dart 逻辑改动；公告正文修改后已做针对性 `dart format` 与 `flutter analyze lib/ui/update_announcement_dialog.dart`，仅有项目既有 `package:flutter/material.dart` 废弃 info。
- 9.11 已完成的全量 77 个 Flutter 测试通过；9.12 之后仅修改公告字符串、README 和 AGENT.md，不影响测试覆盖的业务逻辑。
- 双 APK 均通过 `aapt2 dump badging` 包名、版本号和版本名校验；Debug 远端下载哈希一致。
- 仍需真机验收：Android 13+ 全面屏手势下预测返回跟手、取消/提交、入场中途接管、三键/两键隐藏、重启持久化；Release 包内公告展示、运行时版本号、更新检测和弹窗按钮宽度也建议真机确认。

### 9.14 2026-12-31 HyperOS 4 UI 重做、代码等价重写与 0.2.0.0 版本构建

#### 9.14.1 用户要求

- 按 flutter_miuix / HyperOS 4 规范重做前端全部 UI 与页面：文字与功能不变，动画视觉表现不变，只修复动画/编译问题。
- 审计特性分支没有被合入 main，并排查乱码。
- 在不改变行为与功能的前提下重写/替换全部代码，去掉旧 AI 痕迹与乱码。
- 最后将 Release 版本号改为 `BETA-0.2.0.0-270101.0.1`、VersionCode 改为 `200`，并在本机构建验证。

#### 9.14.2 UI 重做

- `lib/ui/echo_ui.dart`：卡片圆角 24、内边距 16、页面标题 20sp、正文 16sp、说明 13sp、前置图标容器 44、主色淡底图标容器；弹窗圆角 28、内边距 20、标题 17sp、正文 15sp。
- 全部界面图标切换为 `MiuixIcons.os4` 矢量图标；`EchoIcon`、`EchoCardHeader`、`EchoEmptyState`、共享弹窗支持 `vector` 参数，旧的 `IconData` 调用一并迁移。
- 新增 `EchoPageTopBar`（`MiuixGlassTopAppBar` + 玻璃返回按钮），登录、注册、个人信息、好友、设置、反馈、分享记录、协议、完善资料等全部二级页统一使用。
- 首页顶栏改为 `MiuixGlassTopAppBar`；底部导航去掉手工胶囊外壳，直接使用 `MiuixGlassNavigationBar` 自己的 OS4 外形；侧边导航沿用 `MiuixNavigationRail`；旧 Android 系统仍走原有降级导航。
- 共用标签栏由 `MiuixTabRow` 改为 `MiuixGlassSegmentedTabRow`；消息输入栏由 `MiuixCard` 改为 `EchoGlassPanel`；资料页菜单卡片改为 `MiuixArrowPreference`，设置页预测性返回开关改为 `MiuixSwitchPreference`。
- 分支审计：`origin/feat/liquid-glass-non-xiaomi-sync` 未合入公开仓 main；Debug 仓历史的 `backend/v2-new-domain` 合并（PR #3）保持原状，未新增合入。三仓源码与文档未发现 UTF-8 解码失败或替换字符。

#### 9.14.3 代码等价重写（进行中）

- 已等价重写 23/52 个 Dart 文件：`verification_code`、`account_username`、`platform_compatibility`、`announcement_store`、`app_version`、`back_gesture_store`、`back_gesture_settings`、`content_audit`、`remote_service_controller`、`lan_socket_helpers`、`wifi_multicast_controller`、`adaptive_layout`、`native_fallback`、`update_checker`、`device_info`、`control_injection_controller`、`notification_controller`、`system_gesture_controller`、`ble_pairing`、`received_file_service`、`connection_history_store`、`permission_guard`、`feedback_service`。
- 只改变写法、结构与注释，公开/私有 API、中文字符串、日志文案、常量、时序与异常处理保持不变；每批完成后执行 `flutter analyze` 与测试。
- 派出的等价重写子代理因本机无可用沙箱后端（`landlock-run: exec failed: Exec format error`）且无法升级权限而全部未能执行；后续由主会话继续重写剩余文件。

#### 9.14.4 版本与构建

- 公开仓与 Debug 仓 `android/app/build.gradle.kts` 的 Release 版本改为 `versionCode = 200`、`versionName = BETA-0.2.0.0-270101.0.1`；`AppVersion` 兜底值同步为 200 / `BETA-0.2.0.0-270101.0.1`。Debug 版本配置（72 / `BETA-0.1.0.0-72.0.1`）本轮未改。
- 本机执行 `flutter build apk --release --target-platform android-arm64 --no-pub` 成功，产物 38.5MB；`aapt2 dump badging` 校验 `name='com.qikexing.echotone' versionCode='200' versionName='BETA-0.2.0.0-270101.0.1'`。
- 产物已复制到 `/sdcard/Download/DSH-Go/EchoTone-BETA-0.2.0.0-270101.0.1.apk`。用户未发送更新公告，因此未修改 Release 公告正文、未创建 GitHub Release、未打 tag、未上传 APK 到 Release。

#### 9.14.5 验证与遗留

- `flutter analyze` 无 error/warning，仅保留项目既有的 `package:flutter/material.dart` 弃用 info。
- `flutter test -j 1` 全量 77/77 通过；并行运行全量测试时 `share_session_test.dart` 的“接收文件直接写入磁盘”偶发超时（等待 1 秒），单独运行及串行运行时通过。
- Debug APK 在本轮 UI 改动后已构建成功（68.3 秒）；最终代码重写完成后还需重新构建验证并同步两仓。
- 仍需完成：剩余 29 个 Dart 文件的等价重写、最终全量测试与构建、AGENT.md 与 README 收尾、两仓同步推送。

### 9.15 2026-12-31 全量重写收尾、双版本构建、Debug Release 上传与附件交付

- 9.14 记录的代码等价重写已继续完成：全部 52 个 Dart 文件相对本轮开始前基线均有改动。新增完成的主要重构包括 `agreement_page.dart`、`update_announcement_dialog.dart`、`feedback_pages.dart`、`echo_page_transitions.dart`、`account_controller.dart`、`bug_report.dart`、`control_session.dart`、`lan_discovery.dart`、`screen_media_controller.dart`、`share_session.dart`（动画转场与网络/会话大文件采用不改变任何逻辑的私有命名重构，其余为等价重写）；未改变的公开 API、协议、日志文案与中文界面文案继续保留。
- Debug 版本一度构建为 versionCode 72 / `BETA-0.1.0.0-72.0.1`：原因是 `android/gradle.properties` 中的 `debugVersionName` / `debugVersionCode` 覆盖了 `build.gradle.kts` 默认值。已将两仓该文件改为 `debugVersionName=BETA-0.2.0.0-1.0.1`、`debugVersionCode=200` 后重新构建。
- 最终版本配置：两仓 Release `versionCode=200`、`versionName=BETA-0.2.0.0-270101.0.1`；Debug `versionCode=200`、`versionName=BETA-0.2.0.0-1.0.1`；`AppVersion` 兜底值与 Release 一致。
- 本机验证：公开仓与 Debug 仓均执行 `flutter analyze`（无 error/warning）和 `flutter test -j 1`（77/77 通过）。并行全量测试时 `share_session_test.dart` 的文件接收用例偶发 1 秒超时，串行运行稳定通过。
- 构建命令与结果：
  - 公开仓 Release：`flutter build apk --release --target-platform android-arm64 --no-pub` 成功，38.5MB；`aapt2 dump badging` 为 `com.qikexing.echotone` / versionCode 200 / `BETA-0.2.0.0-270101.0.1`；SHA-256 `38aeda307739c8d89e7f517693ccc97719d6fcd08d2d67f79a9e78d8206072d3`。
  - Debug 仓 Debug：`flutter build apk --debug --no-pub` 成功；`aapt2 dump badging` 为 `com.qikexing.echotone.debug` / versionCode 200 / `BETA-0.2.0.0-1.0.1`；SHA-256 `874d410af8577c7fe92b63ba4d802536e6f712abc33223d98ee7f0c4ad911e5d`。
- 附件已放到：
  - `/sdcard/Download/DSH-Go/EchoTone-BETA-0.2.0.0-270101.0.1.apk`
  - `/sdcard/Download/DSH-Go/EchoTone-BETA-0.2.0.0-1.0.1.apk`
- Debug Release 已上传到私有仓 `Racc-r/EchoTone_debug`：tag `BETA-0.2.0.0-1.0.1`，标题 `EchoTone Debug BETA-0.2.0.0-1.0.1版本现已发布`，公告沿用上一版正文仅替换头部版本号；资产 `EchoTone-BETA-0.2.0.0-1.0.1.apk` 大小 183095231 字节，远端 digest 与本地 SHA-256 一致：`https://github.com/Racc-r/EchoTone_debug/releases/tag/BETA-0.2.0.0-1.0.1`。
- 公开仓未创建 Release、未打 tag、未上传 Release APK（API 查询 `BETA-0.2.0.0-270101.0.1` 返回 404）；Release APK 仅作为本地附件交付。
- 两仓 `lib/` 目录内容一致，构建后已还原被改写的 `android/app/src/main/jniLibs/*.so` 与 `pubspec.lock`，工作区干净并已推送 `main`。

### 9.16 2026-12-31 恢复原版视觉并按反馈重做页面标题顶栏

- 用户反馈上一版 HyperOS 4 玻璃/OS4 图标改造“完全乱套、不如原来的”，要求重做 UI，并把主页顶栏的 EchoTone 换成每个页签的页面标题（控制设备 / 分享 / 我的），上滑折叠到顶部并出现白色蒙版；同时把图标缩小、修复竖向对齐、把弹窗样式和登录方式切换图标回退到原来的设计。
- 处理方式：将 `main.dart`、`lib/ui/*`、`lib/widgets/echo_page_transitions.dart` 恢复到用户更认可的原版视觉基线，保留非 UI 文件的等价重写；随后只叠加用户点名的改动，避免自定义设计偏离 flutter_miuix 文档。
- 顶栏：主页改用 `MiuixTopAppBar`，`title` 按页签取 `控制设备 / 分享 / 我的`；使用 `MiuixExitUntilCollapsedScrollBehavior` 与包裹 `IndexedStack` 的 `MiuixScrollBehaviorListener` 驱动大标题折叠，切换页签时复位；顶栏 surface 纯色背景在折叠后覆盖内容形成白色蒙版；三个页面的内容区旧标题已删除。
- 图标与对齐：`EchoUiSpec` 在保留原版风格的前提下缩小图标（导航 25→24、卡片 22→20、按钮 20→18、小图标 18→16、前置图标容器 46→44），`EchoCardHeader` 图标与文字改为垂直居中；侧边导航补回图标并压缩项高。
- 回退项：弹窗样式随 `echo_ui.dart` 恢复为之前的圆角/间距/字号，默认信息图标保留；登录方式切换图标恢复为 `Icons.swap_horiz_outlined`；反馈分类与日志弹窗图标接口同步改回原 Material 图标。
- 验证：`flutter analyze` 无 error/warning；`flutter test -j 1` 77/77 通过（冒烟测试改为断言标题位于 `MiuixTopAppBar`）；本机 Release 与 Debug APK 均重新构建成功，`aapt2` 校验版本仍为 Release `BETA-0.2.0.0-270101.0.1` / Debug `BETA-0.2.0.0-1.0.1`，versionCode 均为 200；构建后已还原 jniLibs 与 pubspec.lock。
- 附件已更新：`/sdcard/Download/DSH-Go/EchoTone-BETA-0.2.0.0-270101.0.1.apk`（约 35MB）、`/sdcard/Download/DSH-Go/EchoTone-BETA-0.2.0.0-1.0.1.apk`（约 201MB）。本轮未创建新 Release、未上传 Debug 资产；GitHub 上已有的 Debug Release 仍是上一版 UI。
- 两仓已同步推送 `main`（公开仓 commit `add8ed1`，Debug 仓 commit `007e6ad`）。

### 9.17 2026-12-31 Compose→Flutter 选定 UI 迁移与性能迭代

- 完整会话记录见工作区 `/root/workspace/2026-12-31-UI迭代记录.md`。Compose 预览源码已删除，可经 git reflog 的 `36496b2` 找回（脚本：`git show 36496b2:compose-preview/app/src/main/kotlin/com/qikexing/echotone/composepreview/MainActivity.kt`）。
- 用户保留项：底栏整体交互与图标（后明确改实色白底）、卡片样式与 Symbol 图标、分享记录/好友/设置三行组合卡片、控制设备页整体、分享入口动画去文字、MiSans。回退项：设置页入口、无障碍流程、验证码输入框 dialpad 图标、账号登录/注册卡片内容布局、弹窗。
- 已完成：登录切换图标恢复 `Icons.swap_horiz_outlined`；固定尺寸图标容器加 `alignment` 修复被撑满（20dp/44dp）；底栏图标 25dp + 选中蓝色；分享页备注移入卡片；三合一与赞赏卡片位置互换；"进入设备与消息"当前最终为图标 + 文字（文字无渐隐动画，展开 0.5 后出现）。这些已随 9.16 之后的提交进入 main。
- 顶栏：从旧 `MiuixTopAppBar` 改为 `MiuixGlassTopAppBar`，但当前**未启用 backdrop/progressiveBlur、内容不上提，且 `largeTitleBlurRadius: 0`**；标题折叠改由新 `EchoTopBarScrollPhysics` 预消费驱动（上滑先折叠标题，折叠完再滚动内容；下滑在内容顶部才展开），移除首页 `MiuixScrollBehaviorListener`、整页 `MiuixLayerBackdropCapture` 和内容上提 8dp。内容不足一屏时不再被强制滚动。严格说尚未完成 Compose 的玻璃模糊视觉与内容穿过顶栏下方的完整 PageScaffold 结构。
- 底栏：新增本地 `lib/widgets/echo_glass_navigation_bar.dart`（flutter_miuix 1.4.0 复制改名修改），当前 backdrop=null 实色白；实现 Compose 的 drag target/按压胶囊缩放/弹簧，并修复拖出底栏松手不选中；跟手阶段使用直接同步以降低帧耗时，外层加 RepaintBoundary。底栏内部实现使用了 flutter_miuix 的 src 内部导入。
- 性能：移除首页整页 backdrop 采样与顶栏玻璃合成；预测性返回转场缓存 `MediaQuery` 的屏幕尺寸/圆角并给页面 child 加 RepaintBoundary。尚未做真机帧率验收。用户建议用 Rust，本轮未采用；掉帧点是 Flutter 逐帧合成，不是适合 Rust 的 CPU 算法。
- 测试与构建：`flutter test -j 1` 77/77 通过（并行全量下 share_session_test 偶发失败）；`flutter analyze` 仍有约 40 条 info 与少量未使用私有字段 warning；Release APK 构建成功、v2 签名通过；版本仍为 Release `BETA-0.2.0.0-270101.0.1` / versionCode 200，未创建新 GitHub Release。
- 最新交付：`/sdcard/Download/DSH-Go/EchoTone-Flutter-BETA-0.2.0.0-270101.0.1-scroll-noblur.apk`。最新代码提交：公开 `97fbcb4` / 私有 `9ca0a6e`；此前代码提交为 `eb9ee85` / `3e58cc2`。
- 已知遗留差异：功能卡片/GlassTabRow/背景渐变 wallpaper 未迁移，仍为实色 Flutter 方案；顶栏无玻璃模糊且内容不在顶栏下方；`EchoCollapsiblePageScroll`、`EchoUiSpec.topBarCollapseScrollAllowance`、`_OptionalLayerBackdropCapture`、`_backdropCaptureEnabled`、`_updateGlassBackdrop` 等已成为未使用代码，可在后续清理。
- 用户特别强调只改点名项、不要乱动其他设计；在"进入设备与消息"按钮文字与顶栏效果上用户多次改口，后续如再修改先确认。

### 9.18 2026-12-31 性能专项（手机连接与代码优化）

- 用户要求连接手机，检查页面滑动、进入二级页、各种动画场景的掉帧，并直接优化。
- 手机连接：MCP 一度能打开 EchoTone 并读取控制/分享页；随后多次读屏返回“屏幕 s17·系统界面·这是 DSH 自己的界面，不读取也不操作”，key home/open 不能稳定切回 EchoTone；`mcp__phone__android_shell` 为 disabled，本机 adb 无设备。因此本轮**没有拿到真机帧耗时 trace**，不能给出量化结论；不要声称已完成真机性能验收。
- 应用内可用采样入口：我的 → 设置 → 问题反馈 → 提交应用卡顿问题 → 生成日志；日志包含 `FrameTiming` 的 15s/60s 帧摘要和慢帧明细。另可用 ADB/Shizuku 的 `dumpsys gfxinfo`。后续拿 trace 需用户解锁并停留 EchoTone 或开启 Shizuku/自连 ADB。
- 代码层优化（公开提交 `8876d9c` / 私有 `817ddd7`）：
  1. 首页顶栏预消费折叠会触发 MiuixScaffold content padding 变化，原先每次都会重建三个页签整棵子树；新增 `_cachedHomePages`、`_homePagesDirty`、`_cachedHomePagesOrBuild`，只在 HomePage 真正 rebuild 时重建页面，并在页面栈 child 内部加 RepaintBoundary，让页签切换的 Opacity/Transform 复用缓存图层。
  2. 底栏已确定实色白（用户明确要求），删掉无用的 `MiuixGlassPanel`/`RenderGlass`/`ClipPath` 路径，改为实现阴影/描边相近的 `DecoratedBox` 实色胶囊；保留 drag target、按压缩放、直接跟手和松手弹簧逻辑。
  3. `EchoHyperOsPageTransitionsBuilder` 的两层 SlideTransition 内部给页面 child 加 RepaintBoundary，普通二级页滑入/退出时缓存页面内容。
  4. 延续此前：首页 backdrop 采样已移除、顶栏 progressiveBlur/backdrop 关闭、顶栏大标题模糊设为 0、预测性返回已缓存 MediaQuery 尺寸/圆角并加 RepaintBoundary。
- 验证：`flutter test -j 1` 77/77 通过；`flutter analyze` 38 issues（info/旧未使用 warning，无 error）；Release 构建成功，v2 签名通过。版本未变 `BETA-0.2.0.0-270101.0.1` / versionCode 200，未创建 Release。
- 最新 APK：`/sdcard/Download/DSH-Go/EchoTone-Flutter-BETA-0.2.0.0-270101.0.1-perf-pass.apk`。代码基线：公开 `8876d9c` / 私有 `817ddd7`。
- 待办：真机复测页签切换、顶栏折叠、二级页进出场、预测性返回和底栏长按；若仍卡顿，用内置卡顿日志/ADB trace 定位，不要继续盲改或盲目下沉 Rust。

### 9.19 2026-12-31 局域网设备列表手机图标

- 用户要求将“局域网”里的设备列表图标全部改成手机图标。定位在分享页 → 进入设备与消息 → 局域网 tab 的 `_PeerPanel`：`_LocalPeerCard`、`_PeerCard` 和空状态“等待发现局域网设备…”。
- 原图标：本机卡 `Icons.smartphone_outlined`（EchoIcon 映射为 OS4 screenCapture，不是手机轮廓）、远端卡/空状态 `Icons.devices_outlined`（映射为 OS4 layers）。三处统一改为 Material `Icons.phone_iphone`；该图标没有 OS4 映射，按 Material 手机轮廓显示。
- 只改图标，不改文案、交互、连接状态；控制页“本机作为被控端”等其他 smartphone_outlined 位置未动，避免超出用户点名范围。
- 验证：`flutter test -j 1` 77/77 通过；Release 构建成功。提交：公开 `c923961` / 私有 `4d11ea6`；APK：`/sdcard/Download/DSH-Go/EchoTone-Flutter-BETA-0.2.0.0-270101.0.1-lan-phone-icons.apk`。
- 备注：临时测试进入设备与消息时被登录页挡住，没有 LAN 卡片实际截图；用户后续如仍觉得 Material 手机图标风格不搭，可再按用户给的样式替换。

### 9.20 2026-12-31 顶栏标题固定字号

- 用户要求顶部标题强制固定字号、不随系统字体缩放并稍微调小。
- `lib/ui/echo_ui.dart` 新增 `EchoTopBarTypography`：对顶栏子树使用 `TextScaler.noScaling`，并复制 MiuixTheme 的 textStyles，仅把 title1 设为 28、title3 设为 18（原来是 32/20）；另新增 `EchoSmallTopAppBar` 转发 MiuixSmallTopAppBar 全部参数。
- 应用范围：首页的 `MiuixGlassTopAppBar` / legacy `MiuixTopAppBar`，以及所有 `MiuixSmallTopAppBar` 调用点（main.dart、account_profile.dart、agreement_page.dart、feedback_pages.dart、registration_profile_page.dart、share_history_page.dart）。正文仍跟随系统字体缩放；底部导航本来就不缩放。
- 验证：临时探针在系统字体 scale 1.0 和 1.5 下读取首页标题 RichText，均为 fontSize=28、textScaler=noScaling；`flutter test -j 1` 77/77 通过；Release 构建成功。
- 提交：公开 `c639702` / 私有 `08362da`；APK 为 `...-topbar-fixed-font.apk`。
- 如用户觉得 28/18 还不够小，改 `EchoTopBarTypography` 中 `largeTitleSize`/`smallTitleSize` 即可，其他顶栏统一生效。

### 9.21 2026-12-31 BETA-0.2 更新公告与公开 Release

- 用户提供 0.2 更新公告原文并要求“把更新公告改一下放里面，然后重新打包上传至GitHub”。
- 应用内：只替换 `lib/ui/update_announcement_dialog.dart` 的 `_releaseAnnouncementBody` 为用户原文（506 字符逐字一致）；`_debugAnnouncementBody` 按规则保持旧版 0.1.0.4 正文；`announcementContentKey` 基于正文 SHA-256，自动让已读用户重新看到新公告。
- 版本未变：Release `BETA-0.2.0.0-270101.0.1` / versionCode 200；`flutter test -j 1` 77/77 通过；Release 构建成功（`.apk` 38,466,086 字节），v2 签名通过；`aapt2` 校验包名 `com.qikexing.echotone`、versionName/versionCode 正确。
- 公开 GitHub Release：tag `BETA-0.2.0.0-270101.0.1`，标题 `EchoTone BETA-0.2.0.0-270101.0.1版本现已发布`，正文为用户公告原文，标记为 latest。URL：https://github.com/Racc-r/EchoTone/releases/tag/BETA-0.2.0.0-270101.0.1 。
- 上传资产：`EchoTone-BETA-0.2.0.0-270101.0.1.apk`；本地/远端 SHA-256 `544edb6f350eb8e5ae4f091bddbdbbe351bb64d46daf0f86c40a5e98e0f4ce12`。本地标准文件 `/sdcard/Download/DSH-Go/EchoTone-BETA-0.2.0.0-270101.0.1.apk` 已复制。
- 本轮只重新构建并上传 Release；没有构建、上传 Debug（私有 Debug Release 仍保留旧的 `BETA-0.2.0.0-1.0.1` 资产）。未修改 README。
- 代码提交：公开 `29692b9` / 私有 `702b87b`。

### 9.23 2027-01-02 横屏侧栏与顶部标题堆叠修复

- 用户反馈：横屏侧边 tab 栏异常且与顶部标题堆叠，导致“控制”tab 无法点击；日志设备 `screen=3200x2136,dpr=2.5`。
- 复现与根因：`HomePage` 的 `useRail` 分支将 `MiuixNavigationRail` 放在 `MiuixScaffold.content` 的 Row 中，但 rail 没有消费 `padding.top`，因此 rail 从屏幕顶部开始；全宽 `MiuixGlassTopAppBar` 的大标题占据同一位置，标题覆盖了 rail 顶部的“控制”。
- 修复：`lib/main.dart` 的 useRail 分支给 rail 外包 `Padding(padding: EdgeInsets.only(top: padding.top))`，使侧栏从内容顶部（标题下）开始。属于最小修复：没有改成“rail 全高 + 标题只在右侧内容区”的大布局。
- 验证：3200x2136/2.5 渲染截图确认标题在侧栏上方，无堆叠；新增 `test/landscape_navigation_rail_test.dart` 断言 `rail.top >= topBar.bottom - 1`，并实际点击“分享”“控制”侧栏项切换成功；`flutter test -j 1` 78/78 通过；`flutter analyze` 无 error。
- 代码提交：公开 `bd305f8` / 私有 `dbe12dd`。
- 用户当轮明确要求“做完先只推代码，不打包”，因此本轮未运行 `flutter build apk`，未更新 GitHub Release 资产，也未创建新 Release；目前 GitHub 上 0.2 APK 仍是修复前版本。

### 9.24 2027-01-02 控制断开后无法重连

- 用户报告：控制页断开连接一次后无法再次连接，会弹失败；日志来自被控端（192.168.31.202）。日志中 21:03:39 收到 user_end，21:03:41 重新接入成功，21:06:36 socket done 后无新的 TCP 接入。
- 修复点：
  1. `_disconnectRemote` 增加 `_disconnectingRemote` 重入保护（`_connectRemote` 也检查），先发 `sendConnectionEnded` 再 `stop`/关闭 endpoint，清理包在 try/finally；不再清空 `_discovered`/`_lastDiscoveredKey`，保留最近发现端点供立即重试。
  2. `ControlSession.connect` 先取消 pending 自动重连；加入 `_connectionGeneration`，在手动连接、stop、显式拒绝、dispose 时递增，过期的异步 `_reconnect` Socket 关闭丢弃，避免与手动重连竞争。
  3. `PairController.markConnectionClosed` 保留验证码/revealed，新增 `reconnectCode`：连接结束后 10 分钟有效期内展示旧码供重连；`activeCode`/`codeExpired` 及 2 分钟生成冷却保持原语义。HostTab 连接结束状态显示“可继续使用当前验证码重新连接；2 分钟后可重新生成”。
- 回归测试：新增主动断开后重连、手动连接取消 pending 自动重连且不重复开 Socket、连接结束保留/过期 reconnectCode 共 3 项；`flutter test -j 1` 81/81 通过；`flutter analyze` 39 issues（无 error）。
- 代码提交：公开 `7177a04` / 私有 `7792f51`。按用户“只推代码，不打包”要求，本轮未构建 APK、未更新 GitHub Release；公开 0.2 APK 仍是修复前版本。
- 待确认：用户给的是被控端日志，主控端重连失败的具体状态不在其中；若仍失败，需要主控端“局域网问题”日志或失败提示原文继续定位。

### 9.25 2027-01-02 手机投屏画面冻结

- 用户报告：手机连接平板，手机上的画面不动，但滑动手机平板正常交互。手机端反馈日志（BETA-0.2.0.0-270101.0.1，1440x3200，dpr 3.51）处于 `ProjectionPage`，60 秒 636 帧/137 慢帧、rasterDominant 202、buildDominant 3、最大 222.8ms vsync 停顿，无崩溃/内存溢出；没有视频帧接收/解码/上屏统计。
- 原生修复：`ScreenMediaCodecController` 的 `drainEncoder` / `drainDecoder` 原先没有处理 `INFO_OUTPUT_BUFFERS_CHANGED`（-3）或其它负值，会静默停止输出；两处都改为继续调度，并对编解码线程异常 try/catch、回传 Dart，避免画面冻结但控制仍通。
- 原生遥测接口：解码器输出计数与最后一次输出时间、`decoderHealth()`、`onDecoderError`、`onEncoderError` 已通过 `MainActivity` 方法通道暴露；Dart 每秒查询健康状态。
- Dart 自动恢复：4 秒没有真实渲染输出且最近 2 秒有远端帧时请求关键帧，1.2 秒未恢复则重建解码器/纹理、重放 codec config 并再次请求关键帧（连续最多 3 次）；每 10 秒写入投屏健康日志，冻结/恢复/错误日志纳入卡顿反馈。
- 测试稳定性：`test/share_session_test.dart` 文件接收测试改为等待 `localPath` 出现，避免 progress=1 先于异步落盘的既有竞态；新增 `test/feedback_log_filter_test.dart` 验证卡顿反馈日志筛选包含投屏与编解码日志。
- 验证：`flutter test -j 1` 82/82 通过；`flutter analyze` 39 条 info/warning 无 error；`./gradlew :app:compileReleaseKotlin --offline` 仅做 Kotlin 语法检查并通过（未打 APK）。
- 代码提交：公开 `dc76ec6` / 私有 `59b94b5`。按用户“只推代码，不打包”要求，本轮未构建/上传 APK、未更新 GitHub Release；公开 0.2 APK 仍是修复前版本。
- 待确认：本轮没有真机复现，也没有平板端编码日志；若手机画面再次冻结，需要新版手机端每 10 秒投屏健康日志，或平板端“投屏编码器异常”日志，以区分解码器/上屏链路和平板编码/采集链路。

### 9.26 2027-01-02 Release BETA-0.2.0.1-270102.0.1 发布

- 用户给出最终公告（第二次发送的版本），要求按规则更新版本号、打包并推送至 Release 仓库；第一次发送的公告已作废，未使用。
- 版本：Release `versionCode=201` / `versionName=BETA-0.2.0.1-270102.0.1`；Debug 配置保持 `200` / `BETA-0.2.0.0-1.0.1`，本轮未构建 Debug。
- 配置改动：两仓 `android/app/build.gradle.kts` Release versionCode 200→201、versionName 改为新版本；`lib/core/app_version.dart` 兜底值同步为 201 / 新版本；两仓 `lib/ui/update_announcement_dialog.dart` 的 `_releaseAnnouncementBody` 逐字替换为用户最终公告（263 字符，验证时去除常量前导换行）。`_debugAnnouncementBody` 未改。
- 验证：`flutter test -j 1` 82/82 通过；`flutter analyze` 39 条 info/warning 无 error；`flutter build apk --release --target-platform android-arm64 --no-pub` 成功（90.6 秒），产物 38,466,086 字节，SHA-256 `676c8ca9cd6cf5e4874739dce198110e35860c6f51964d93f80a28ed5fdbb57a`；`aapt2 dump badging` 校验包名 `com.qikexing.echotone`、versionCode 201、versionName `BETA-0.2.0.1-270102.0.1`；v2 签名校验通过。构建后已还原被改写的 `android/app/src/main/jniLibs/*.so`。
- 公开 GitHub Release 已创建：tag `BETA-0.2.0.1-270102.0.1`，标题 `EchoTone BETA-0.2.0.1-270102.0.1版本现已发布`，公告正文逐字一致（263 字符），标记为 latest，资产 `EchoTone-BETA-0.2.0.1-270102.0.1.apk` 上传成功且远端/本地 SHA-256 一致。URL：https://github.com/Racc-r/EchoTone/releases/tag/BETA-0.2.0.1-270102.0.1 。
- 本地交付：`/sdcard/Download/DSH-Go/EchoTone-BETA-0.2.0.1-270102.0.1.apk`；历史 0.2.0.0 APK 和 Release 资产保留。
- 代码提交：公开 `a8e24d3` / 私有 `979b953`；本轮只构建/上传 Release，未重建或上传 Debug，私有 Debug Release 仍为 `BETA-0.2.0.0-1.0.1`。

### 9.27 2027-01-02 README 后续版本计划补充

- 用户从本轮功能建议中选取 1、2、3、5、6 的“一键暂停画面”、7、8，要求写入 README.md 的“后续版本计划”并同步 GitHub；第 4 项投屏页文件直达未被选中，未记录。
- README 在“后续版本计划”下新增“后续功能候选（用户筛选，待排期）”小节，依次记录：远程键盘与文本直接输入、双向剪贴板、扫码或邀请链接连接、协助模式、一键暂停画面、多端观看与控制权交接、无路由器近场直连。
- 本次仅文档改动，不改代码、版本号、公告或 Release。

### 9.28 2027-01-03 Windows 端适配（手动连接、Windows设备命名与分享页电脑图标）

- 依据 Windows V1.0.0-270102.ET 的《MOBILE_APP_ADAPTATION.md》（Android 协议基线 `ef88d58`）适配手机端；未新增协议消息、端口或字段，未改版本号、公告、Release，按用户要求不打包。
- 手动 IP：控制页新增 `手动连接 Windows设备（IP[:端口]）`（控制默认端口 47821）；分享页设备列表顶部新增 `手动连接 Windows设备`（分享默认端口 47831）。`LanEndpoint.parseManualAddress` 仅接受 IPv4 和可选端口，拒绝域名、IPv6、`0.0.0.0` 与非法端口；手动连接控制时只申请本地网络权限，不依赖 UDP 发现。
- 配对：只有发现端点的 `pairingCode` 非空时才做本地验证码校验；手动地址和空验证码发现端点跳过本地校验并调用 `PairController.clearPeerCode()` 清除旧 peer code，依赖被控端允许/拒绝。发现广播中的空字符串验证码按无验证码处理。
- 等待与错误：TCP 建立后显示 `等待 Windows 端允许`；保留 60 秒 acceptance 超时；`user_denied`/拒绝、超时、连接失败（补充 Windows 防火墙专用网络检查）与成功状态使用 Windows 专用提示；拒绝后不启动自动重连。
- 设备命名与图标：`LanEndpoint` 新增 `isWindows`、`deviceTypeLabel`、`windowsModel`、`hasPairingCode`；Windows 型号在显示名中统一为 `Windows设备`（保留昵称前缀）。分享页本机/远端设备卡按 Windows 判定使用 `Icons.computer`，其他设备保持 `Icons.phone_iphone`；控制页手动入口与分享页手动卡片使用电脑图标。
- 分享信任：手机作为被控端时，控制通道断开立即清除 `autoAcceptIncoming` 和 `trustedIncomingHost`，只有再次完成控制确认才恢复同 IP 的分享信任；原 user_end 清理逻辑保留。
- 投屏兼容：保留现有 Windows 高分辨率帧、重复 `screen_capture_state`、关键帧请求和 codecConfig 处理；手机主控端连接 Windows 后，若自动采集未开启，投屏等待提示会要求在 Windows 上点击开始共享屏幕。
- 验证：`flutter test -j 1` 90/90 通过；`flutter analyze` 39 条既有 info/warning、无 error；`git diff --check` 无空白错误。新增/更新测试覆盖 Windows 显示名与空身份字段、空验证码、手动地址解析、清旧 peer code、控制页 Windows 手动入口与电脑图标。
- 产品确认（2027-01-03）：账号登录门槛 `_ensureAccount` 保持原样，不放开未登录局域网连接。Windows 真机上的控制确认后分享、2880×1800@30 解码/操控仍需联调验证。

### 9.29 2027-01-03 触控跟手/点击修复与 Release BETA-0.2.0.2-270103.0.1

- 用户反馈：投屏画面滑动时被控端移动幅度与主控端手指操作无法对应（不跟手），点击偶发无响应；反馈日志来自 `BETA-0.2.0.1-270102.0.1(201)`，日志未包含远端分辨率与输入事件明细。
- 根因与修复：
  - 被控端坐标注入与投屏采集改为使用完整显示尺寸（`Display.getRealSize`），不再使用宿主 Activity 的 `currentWindowMetrics`；宿主处于分屏、系统栏变化或窗口尺寸不同于整屏时，旧写法会同时造成幅度缩放和位置偏移。
  - 连续手势每次 `continueStroke` 后都推进 `activeStroke`，避免后续 move 全部从最初笔画分叉；continuation 的 `startTime` 改为相对于本次新 gesture 的剩余排队时间（不再使用最初按下以来的累计时间），解决拖动越久越延迟、抬手无响应；`dispatchGesture` 返回 false 时也清理活动笔画并回退。
  - 主控端解码帧只要宽或高任一变化就刷新 `videoSize`，避免分辨率/方向变化后仍按旧画面尺寸换算触控坐标。
- 版本：Release `versionCode=202` / `versionName=BETA-0.2.0.2-270103.0.1`；Release 兜底版本同步。Debug 配置保持 `200` / `BETA-0.2.0.0-1.0.1`，本轮未构建 Debug。
- 公告与 Release：用户本轮未提供新版本公告；`_releaseAnnouncementBody` 保持旧文案、未创建或上传 GitHub Release。
- 验证：`flutter test -j 1` 90/90 通过；`flutter analyze` 39 条既有 info/warning、无 error；Release APK 构建成功（100.7 秒）。构建时生成的 `android/app/src/main/jniLibs` 改动已还原。
- APK：`build/app/outputs/flutter-apk/app-release.apk`，38,466,118 字节，SHA-256 `b89bb17d9e75ebe5028f13490c676876f3c5e6a7e4c5593639c21e21f89b61ba`；`aapt2 dump badging` 确认 versionCode `202` / versionName `BETA-0.2.0.2-270103.0.1`，v2 签名校验通过；已复制到 `/sdcard/Download/DSH-Go/EchoTone-BETA-0.2.0.2-270103.0.1.apk`。
- 提交：公开 `418f71c`（修复） / `b8a561f`（版本） / `3e5d8fb`（账号门槛确认记录）；私有 `c19f5d8` / `0b47272` / `7e688b2`。
- 待验收：仍需真机验证长距离拖动、不同分屏/旋转场景、连续点击和 Windows 端主控输入是否恢复跟手；如仍异常，需要同时提供主控端与被控端日志及远端画面尺寸。

### 9.30 2027-01-03 Windows 连接二级页、控制配对切换与底栏 Compose 重写（原版本重打包）

- 用户要求本轮全部做完后一起重新打包、不升版本：Release 仍为 `BETA-0.2.0.2-270103.0.1` / versionCode 202；Debug 保持 `BETA-0.2.0.0-1.0.1` / 200，本轮未构建 Debug。
- 分享页 Windows 连接入口与二级页：
  - 局域网卡片的「本机」下方新增 `Windows设备连接` 入口；未连接时蓝色底白色电脑图标，连接后为蓝色电脑图标 + 右下角手机徽标，标题改为 `您已连接至Windows设备`。
  - 新增 `WindowsConnectPage` 二级页，顶部标题 `Windows设备连接`，导航 `局域网连接` / `手动连接`；局域网 tab 只列 Windows 设备，空态文案在局域网空态原文后追加 `若无法发现Windows设备则需切换至手动连接，完成连接后请退出至上一页面进行分享。`。
  - 手动连接 tab 卡片标题 `手动连接Windows设备`，副标题 `若无法发现Windows设备，请填写对应设备的「IP:端口」进行连接。`，连接按钮文字 `连接设备`，输入提示为分享默认端口 47831；原 `Windows设备需要先……` 提示删除。连接成功后在表单下方显示已连接样式设备卡。
  - 分享页原手动连接卡片移除；所有 Windows 发现/手动连接统一在二级页完成。局域网 tab 与上级局域网卡片都会显示 `已手动连接，详情请查看手动连接页。` 的已连接样式卡片。
- 控制页 `验证码配对` 卡片：
  - 标题下方新增与登录方式切换同款图标按钮和文字 `可切换手动配对` / `可切换验证码配对`；图标旋转、内容 AnimatedSwitcher 使用同款 500ms/250ms 与缓动时序。
  - 切换后标题 `验证码配对` ↔ `手动配对`，字段区在验证码输入与手动连接区之间切换；手动区显示 `手动连接Windows设备` 和输入提示 `默认控制端口47821`；删除旧“可选……”整段文案。
  - 副标题追加 `若无法发现Windows设备，请切换为手动配对，填写对应设备的「IP:端口」进行连接。`；发现失败提示同步改为手动配对说明。
  - 用户消息中写的端口 `47281` 按笔误处理，沿用协议现有默认端口：控制 47821、分享 47831；如 Windows 端实际变更需同时改协议。
- 底栏（当前应用使用的三入口实色底栏）按 compose-miuix-ui/miuix v0.9.5-rc08 的 `GlassNavigationBar.kt`、`NavigationDragTarget.kt`、`GlassMotion.kt`、`GlassNavigationIndicator.kt`、`GlassPress.kt` 重写：
  - 移除上一轮跟手阶段直接同步位置，恢复两条 `navDragFollow` 临界阻尼弹簧；拖动槽宽在按下时冻结，跨项使用前后缘不同弹簧，松手保留速度回弹。
  - 动画目标与 Compose 一样做相等检查，目标不变不重启弹簧；指示器按压填色改用 `navPressEnter` / `navPressExit` 弹簧，项目按压缩放和 150ms 按压淡出/文字着色按 Compose 时序。
  - 项目改为 Compose 同款 Tab 语义、Focus 和 Enter/NumPadEnter/空格松开激活；移除 `isAction`（Compose 无此字段）和 `GlassInteractive` 焦点边框。
  - 项目图标基准 25、水平内边距 5；拖动阈值优先读取平台 `DeviceGestureSettings.touchSlop`（Android 缺省回退 8dp），与 Compose `viewConfiguration.touchSlop` 对齐；底部图标 25、选中蓝色、MiSans 400、实色白底等既有偏好保留；当前应用未使用 `trailingAction`，无新公告/新 Release。
- 测试：`flutter test -j 1` 93/93 通过；新增回归覆盖 Windows 连接二级页、控制页配对方式切换和底栏长按来回拖动后松手选中断续；`flutter analyze` 34 条既有 info/warning、无 error；`git diff --check` 通过。
- 构建：Release APK 构建成功（47.1 秒）；`/sdcard/Download/DSH-Go/EchoTone-BETA-0.2.0.2-270103.0.1.apk`，38,466,134 字节，SHA-256 `29bec69ecb2e04c0a322f26171ebdd2bb7e94d34ebab25cc6af007f53f5e3853`；`aapt2 dump badging` 确认 versionCode 202 / versionName `BETA-0.2.0.2-270103.0.1`，v2 签名校验通过；构建后已还原 `jniLibs`。该文件覆盖此前同版本旧 APK。
- 提交：公开 `6405394` / 私有 `76ab672`（代码）；本记录随文档提交一并推送。
- 待验收：真机复核 Windows 连接二级页、手动/验证码配对切换动画，以及底栏长按跟手、快速甩动回弹和帧率。因恢复跟手弹簧、移除直接同步，上一轮性能优化效果需真机重测；底栏不传 `trailingAction`，该项现有可选功能本轮未改。
### 9.31 2027-01-03 底栏长按性能修复、配对页/Windows入口修正与局域网权限说明弹窗

- 用户反馈 9.30 的底栏改版长按严重掉帧、偶尔卡死、触控不跟手，并要求修正控制页/Windows 入口 UI，同时把控制页配对卡里的权限说明长句移到使用中缺权限时的说明弹窗。
- 控制页配对卡：
  - 删除主控端手动配对输入框上方的 `手动连接Windows设备` 标题，只保留输入框和 `默认控制端口47821` 提示；旧的 Windows 手动配对说明句仍保留在副标题。
  - 配对标题去掉切换位移/缩放动画（`手动配对` / `验证码配对` 直接切换、标题左侧固定）；切换按钮 `可切换手动配对` / `可切换验证码配对` 改为标题右侧固定对齐，不再随标题/旧换行布局移动；输入字段切换动画保留。
- Windows 连接入口：未连接和已连接都改用其他图标卡片同款 `surfaceContainerHigh` 灰色底衬；未连接为白色电脑图标，已连接为蓝色电脑图标 + 右下角手机徽标。
- 底栏性能（对 9.30 Compose 弹簧跟手的性能修复）：
  - 同项目内拖动跟手改回直接更新两个指示器边缘（不再每个指针事件重建 `navDragFollow` 弹簧）；跨项目仍用 Compose 前后缘弹簧，松手仍按边弹簧/速度回弹；保留目标值记录与 Compose 目标相等检查。
  - 移除包住整条底栏的按压索引 `ValueListenableBuilder`，按压透明度监听下放到每个项目内部；指示器动画单独加 `RepaintBoundary`，拖动时不再连带重绘全部图标/文字。
  - 保留 Tab 语义、Focus、Enter/NumPadEnter/空格松开激活、平台 `touchSlop`、150ms 按压淡出/文字着色和指示器按压填色弹簧；白底、图标 25/选中蓝色、MiSans 400 等既有偏好不变。
- 局域网权限说明：
  - 控制页配对卡副标题移除 `需获取网络及定位权限才可使用：网络与定位均用于发现同一 Wi-Fi 或近距离配对设备。`，只留 Windows 手动配对提示；新增 `showLanPermissionExplanationDialog`，标题 `局域网权限说明`，正文 `局域网连接` + 上述权限说明句子，按钮 `取消` / `开始授权`。
  - 主控页 `_ensureDiscovery` 和分享页 `_startShare` 在用户点击需要局域网权限的操作时，先用 `checkDiscovery()` 判断；缺权限时先弹说明，确认后再走原系统授权；查询异常沿用原流程；`ShareTab.initState` 的首次自动授权请求保持不变。
- 验证：`flutter test -j 1` 94/94 通过（新增局域网权限说明弹窗标题/正文/按钮测试，并验证首次自动路径不弹说明、控制页配对标题右侧固定、旧输入框标题移除）；`flutter analyze` 34 条既有 info/warning、无 error；`git diff --check` 通过。
- 构建：以原版本号重打 Release APK 成功（49.6 秒）；`/sdcard/Download/DSH-Go/EchoTone-BETA-0.2.0.2-270103.0.1.apk`，38,466,134 字节，SHA-256 `6d4772efa51940a797a070662610afbb50e95e5385fb191997df627130afdda3`；versionCode 202 / versionName `BETA-0.2.0.2-270103.0.1`，v2 签名校验通过；构建后已还原 `jniLibs`。
- 提交：公开 `86f9056` / 私有 `e3753a8`（代码）；本记录与两仓 AGENT.md 随文档提交一并推送。
- 未进入本轮范围：底栏 `trailingAction` 当前应用未使用，沿用旧布局；权限说明只覆盖局域网发现权限的主动请求，手动 Windows 配对的本地网络权限请求未改。恢复直接跟手后仍需真机复测长按帧率/卡顿；首次自动权限流程与通知/存储权限流程未改。
### 9.32 2027-01-03 底栏完整回退、标题/切换位置回调与按压反馈圆角修复

- 用户最终决定：切换按钮不再固定右侧对齐，因标题已固定，回退为标题后内联位置；底栏直接完整回退到 2027-01-03 Compose 重写之前的版本，"就当没让你改过"；控制页 `验证码配对` 标题位置略高，需下移；Windows 入口电脑图标改为与其他图标一致的蓝色（底衬仍为灰色，连接后的手机徽标不变）；"我的"页两处按压反馈出现纯直角，需修复圆角。
- 控制页：
  - 配对标题保持不播放位移动画；重排为 `Wrap`，恢复 `验证码配对`/`手动配对` 后直接紧跟切换按钮（不再右侧固定对齐）；标题行整体增加 4 逻辑像素上边距，使标题下移。
  - 保留删除主控端手动配对输入框上方 `手动连接Windows设备` 标题、以及权限说明弹窗等前序改动。
- 底栏：
  - `lib/widgets/echo_glass_navigation_bar.dart` 完整恢复为 Compose 重写前版本（公开 `395b00a` 中的实现）：恢复 `isAction`、`GlassInteractive`、旧项目布局/拖拽直接跟手逻辑；不再包含本轮新增的 Compose 语义/Tab 重写、局部按压监听、指示器 `RepaintBoundary` 等改动。
  - 主界面底栏调用处同步恢复三个图标的 `label` 语义参数；底栏相关拖动测试继续保留并通过。
- Windows 入口：电脑图标在未连接/已连接两种状态都使用主色蓝（`primary`）；底衬仍为 `surfaceContainerHigh` 灰色；连接后右下角手机徽标不变。
- 按压反馈："我的"页分组卡片 `分享记录/好友/设置` 的 `MiuixArrowPreference` 行内按压高亮本身没有圆角（`MiuixPressable` 未带 radius），导致卡片上下边缘出现纯直角。用与 `MiuixCard` 相同的 `MiuixSquircleBorder` 通过 `ClipPath` 裁剪整组行，使按压高亮沿卡片 squircle 圆角显示；不改变卡片背景/内容。新增回归测试验证该 `ClipPath` 存在。
- 验证：`flutter test -j 1` 95/95 通过；`flutter analyze` 39 条既有 info/warning、无 error（旧底栏恢复后原有未使用导入提示也随旧文件恢复）；`git diff --check` 通过。
- 构建：原版本号 `BETA-0.2.0.2-270103.0.1` / versionCode 202 重打成功（57.6 秒）；`/sdcard/Download/DSH-Go/EchoTone-BETA-0.2.0.2-270103.0.1.apk`，38,466,134 字节，SHA-256 `173e8f31ecccc0e42709189ca058b8b65426026f93512221001f0248e6406db5`；v2 签名校验通过；构建后已还原 `jniLibs`。
- 提交：公开 `54d20c8` / 私有 `e203137`（代码）；本记录与两仓 AGENT.md 随文档提交推送。
- 未改版本号、公告或 GitHub Release；账号门槛保持原样。底栏旧版本重新交付后仍待真机确认长按/拖动表现。
### 9.33 2027-01-03 主控配对卡紧凑布局与配对方式切换动画放慢

- 用户要求：主控配对卡再紧凑一些，区块间隔趋近被控端卡片；同时只放慢主控端切换配对方式的动画，不要改登录方式切换的动画。
- 布局：`_PairingCard` 标题区到输入框的间距由 `spaceLg` 16 收紧到 `spaceMd` 12，输入框到连接按钮由 16 收紧到 12，按钮到状态提示由 12 收紧到 8；标题仍下移 4 逻辑像素、切换按钮保持标题后内联，被控端卡片未改。
- 动画：配对方式切换只改 `_PairingCardState` 的参数：图标旋转 250ms → 320ms，内容切换 500ms → 650ms，切换期间禁用按钮的定时器 500ms → 650ms；`account_profile.dart` 登录方式切换的 250ms/500ms 保持不变；配对切换测试等待 600ms 调整为 800ms。
- 验证：`flutter test -j 1` 95/95 通过；`flutter analyze` 39 条既有 info/warning、无 error；`git diff --check` 通过。
- 构建：原版本号 `BETA-0.2.0.2-270103.0.1` / versionCode 202 重打成功（49.5 秒）；`/sdcard/Download/DSH-Go/EchoTone-BETA-0.2.0.2-270103.0.1.apk`，38,466,134 字节，SHA-256 `b83119077fde163584486472f6a9bac68afa0138b2f738523db8bed8a3d397fa`；v2 签名校验通过；构建后还原 `jniLibs`。
- 提交：公开 `c309f7e` / 私有 `2aadc66`（代码）；本记录与两仓 AGENT.md 随文档提交推送。
- 未改版本号、公告或 GitHub Release；账号门槛保持原样。
### 9.34 2027-01-03 主控配对卡顶部留白对齐其他卡片

- 用户反馈主控配对卡顶部留白过大，要求和其他卡片（如被控端卡片）一致。
- 问题来自上一轮给标题区额外加的 `Padding(top: 4)`；已移除该 Padding，标题行直接作为卡片内容起始，恢复与其他 `EchoCard` 相同的顶部内边距。标题切换仍不做位移动画、按钮仍紧跟标题，前一轮 12/8 区块间距和配对切换动画 320/650ms 参数不变；被控端卡片未改。
- 验证：`flutter test -j 1` 95/95 通过；`flutter analyze` 39 条既有 info/warning、无 error；`git diff --check` 通过。
- 构建：原版本号 `BETA-0.2.0.2-270103.0.1` / versionCode 202 重打成功（54.9 秒）；`/sdcard/Download/DSH-Go/EchoTone-BETA-0.2.0.2-270103.0.1.apk`，38,466,134 字节，SHA-256 `c034c4a3535ec4dcbe5370d6dd538841845ec8c425c23695768d1b1fc48458ea`；v2 签名校验通过；构建后还原 `jniLibs`。
- 提交：公开 `1712d4f` / 私有 `21e9fc3`（代码）；本记录与两仓 AGENT.md 随文档提交推送。
- 未改版本号、公告或 GitHub Release；账号门槛保持原样。
### 9.35 2027-01-03 BETA-0.2.1.0 前端大迭代（反馈记录、系统通知、连接记录、兼容模式、动画）

- 用户要求：新增反馈记录/处理进度/官方回复与红点/系统通知提醒；软件内系统通知入口替换“我的-好友”，好友移到分享页原“远程”标签位置、远程内容排在其下；注册协议、官方公告、近期更新、连接记录支持后端化；新增悬浮导航栏、低 Android 兼容模式、连接记录留存三个设置；顶部标签胶囊/内容横滑动画与页面超界回弹；最后升级到 `BETA-0.2.1.0-270103.0.1` 打包并给后端接入技术文档。
- 版本：Release `versionCode=210` / `versionName=BETA-0.2.1.0-270103.0.1`；`lib/core/app_version.dart` 兜底值同步。Debug 配置仍为 200 / `BETA-0.2.0.0-1.0.1`，本轮未重建。用户未提供 0.2.1.0 公告，未改公告/README/未创建 GitHub Release。
- 反馈记录：新增 `ui/feedback_history_page.dart`；设置问题反馈卡片在“前往反馈问题”下方加“查看反馈记录”及未读红点；展示反馈状态、进度附注、独立官方回复与单条未读红点；状态 `ignored`/旧标签“已忽略”统一显示“暂不处理”。
- 后端内容层：新增 `core/backend_content.dart`（反馈列表/已读、通知列表/已读、官方公告、近期更新、协议版本/同意、连接记录留存与记录同步方法、未读轮询中心）和 `core/connection_history_service.dart`。接口契约与后台字段见 `docs/后端接入技术文档-BETA-0.2.1.0.md`。
- 系统通知：新增 `ui/system_notifications_page.dart`；“我的”页“好友”行替换为带未读红点的“系统通知”，好友卡片移到分享页原“远程”标签（标签改名为“好友”，内容依次好友卡、远程卡）。反馈进展/回复由后端按文档生成系统通知；前端 30 秒轮询（仅后端账号登录在前台时）使用 `pushTitle`/`pushBody`（未配置回退 title/body）发 Android 本地系统通知，原生 `echotone_system_notifications` 渠道、Android 13+ 权限请求和点击 `open_route` 回传；`NotificationController` 新增路由处理。应用被杀后的真实远程推送仍需推送 SDK/token，文档明确此边界。
- 官方公告/近期更新：新增 `ui/official_announcements_page.dart`；设置“更新公告”卡改成无按钮的“官方公告”整卡入口（副标题“查看最新官方公告”），一条公告一张卡；版本检测按钮下新增“查看近期更新”二级页取 `/app/update-notes?limit=3`。后端未接入时两页使用内置旧公告兜底并标注。
- 自动版本检测：移除 `ProfileTab.initState` 的立即检测；首页启动后 10 秒执行一次自动检测，手动检测保持。
- 注册协议：`AgreementPage` 拉取后端协议章节/全文/标题/版本并保留内置兜底；头部可在设置“我的”页激活/登录时比较协议版本，弹窗询问，同意则本地记录并调用后端同意接口，不同意自动退出账号。
- 连接记录：设置“保留局域网连接记录”随账号；无账号/本地账号默认关闭，后端账号默认开启并读取服务端开关；服务器记录登录后恢复、按 `id` 合并并补传本地记录；退出或关闭留存清空本地；只展示 `lan`/`friend` 既有类型，其他类型仅后台；上传含 `deviceModel`/`platform`。前端“分享记录”全改“连接记录”。
- 设置：新增顶部“低Android版本兼容模式”（Android 9 及以下强制启用，开关禁用；注释固定文案；手动改变弹窗确认并调用原生 `restartApp`），其下新增“悬浮导航栏”（单独卡片、副标题固定）；两者都带“需重启生效”。移除旧的按 SDK < 35 自动关闭悬浮底栏逻辑；兼容模式下隐藏悬浮栏/预测性返回设置、关闭预测性返回。设置“反馈、官方公告、版本检测”卡片保留。新增 `AppPreferences` 持久化，原 `PlatformCompatibility.legacyUi` 改为只由新兼容模式/SDK<=28 决定。
- 兼容模式动画降级：页面转场改用 Material 默认；登录/配对切换动画时长 0；进入设备与消息按钮跳过展开/收缩；弹窗去掉自绘缩放动画并使用默认转场；顶部标签/内容切换动画为零时长；底部页签切换通过全局 `MediaQuery.disableAnimations` 跳过；滚动回弹退回 Clamping。
- 动画：新增 `EchoAnimatedTabRow`（选中胶囊用 `AnimatedPositioned` 平滑移动，支持禁用动画）并替换全部顶部标签；`EchoLazyIndexedStack` 加入按 tab 方向的 10px 横向滑入+淡入；`EchoFitContentScrollPhysics`/`EchoTopBarScrollPhysics` 改为 `BouncingScrollPhysics` 回弹，空列表仍不接受 user offset；兼容模式在对应类内部退回 Clamping。
- 原生：`MainActivity.kt` 新增系统通知渠道/展示/权限请求与补发、`consumeOpenRoute`/`onOpenRoute`、`restartApp`；`onRequestPermissionsResult` 与原有本地网络权限合并。
- 测试：`flutter test -j 1` **99/99 通过**；新增 `test/backend_content_test.dart`（状态映射/通知路径/协议解析）与 `test/settings_features_test.dart`（新设置入口）；更新 `test/smoke_test.dart` 的连接记录文案；修复设置页打开时 `BackGestureSettings.refreshNavigationMode` 在 build 期间 notify 的 setState-during-build。`flutter analyze` 无 error（47 issues，含既有无用字段/旧底栏 import 与新版 Flutter material deprecation info）；`git diff --check` 通过。
- 构建：Release APK 构建成功（修复重复权限回调后重跑 76.3 秒）；`/sdcard/Download/DSH-Go/EchoTone-BETA-0.2.1.0-270103.0.1.apk`，38,597,514 字节，SHA-256 `515bc57830a99e9b678ed7df3de5fae17464694f8d0033957ad19a04a246112f`；`aapt2` 确认 versionCode 210 / versionName `BETA-0.2.1.0-270103.0.1`，v2 签名校验通过；构建后已还原 `jniLibs`。
- 文档：`/sdcard/Download/DSH-Go/EchoTone-BETA-0.2.1.0-后端接入技术文档.md` 已交付；仓库内为本文件同内容的 `docs/后端接入技术文档-BETA-0.2.1.0.md`。
- 提交：代码公开 `1ef4b0f` / 私有 `dea61c6`；后端文档公开 `bf78a59` / 私有 `cfe6a23`；本 AGENT/交接记录随后以文档提交推送。
- 注意：应用内系统通知轮询、本地系统通知和点击路由已完成；后台的真实推送通道（FCM/厂商推送）及前端 SDK/token 上报尚未接入，用户点系统通知的场景需按文档后续联调。
## 10. 测试与验收清单

### 10.1 提交前检查

- [ ] `git status` 只包含本次相关文件；
- [ ] `git diff --check` 无空白错误；
- [ ] 改动文件通过针对性 `flutter analyze`；
- [ ] 相关测试通过；逻辑改动尽量运行全量 `flutter test`；
- [ ] Kotlin/Gradle/原生通道改动完成 APK 编译；
- [ ] 未提交后端、密钥、APK、`backend/` 或构建产物；
- [ ] 文档、版本号、公告和 Release 标题符合用户当轮指令；
- [ ] 前端改动按要求同步公开仓和私有 Debug 仓。

### 10.2 局域网与分享回归

- [ ] 被控端广播可被主控端发现；
- [ ] 同机地址、重复地址和无效地址被排除；
- [ ] 验证码配对、错误验证码和冷却时间符合预期；
- [ ] 主控端手动结束后，被控端不自动重连；
- [ ] 普通弱网断开仍有短暂恢复；
- [ ] 切后台不立即重连，回前台后恢复；
- [ ] 文件接收中断会删除未完成临时文件；
- [ ] 分享关闭后私有缓存按规则清理，系统下载文件保留；
- [ ] 保存成功提示路径正确，Android 10+ 原生路径可用。

### 10.3 投屏与控制回归

- [ ] 正常 Wi-Fi 下画面连续、无明显花屏/绿屏；
- [ ] 丢帧后能请求 IDR 并恢复，不持续输出坏帧；
- [ ] 解码器重建、分辨率变化和纹理重建后画面可恢复；
- [ ] 触控坐标在横屏、竖屏和不同显示区域下正确；
- [ ] 无障碍权限未开启时给出明确引导；
- [ ] 全屏页手势避让不影响返回和系统手势。

### 10.4 账号、公告与更新回归

- [ ] 登录、注册、协议勾选、退出登录和注销行为正确；
- [ ] 本地账号状态损坏时不崩溃；
- [ ] Debug/Release 公告正文选择正确；Release `BETA-0.1.0.6-261230.0.1` 公告以 9.12 的 3 条更新日志为准；
- [ ] 公告阅读倒计时、滚动到底和返回拦截符合预期；
- [ ] 双按钮在小屏和长文案下不裁切、不溢出；
- [ ] 预测性返回开关仅在 Android 13+ 全面屏手势下出现，默认关闭；三键/两键下隐藏且不生效；
- [ ] 设置页“当前APP版本”运行时读取实际安装包 `versionName`，Debug/Release 包分别显示各自版本；更新检测使用实际 `versionCode`；
- [ ] 预测性返回动画卡片标题为“预测性返回动画（Beta）”，无图标、无副标题，标题与开关垂直居中，标题左缘与下方卡片图标左缘对齐；
- [ ] 开启后普通进入/退出仍保持原有 HyperOS 横向滑动与视差，只有预测返回手势进行中使用卡片式预测转场；
- [ ] 二级页入场动画未结束时立即侧滑也能从当前进度跟手返回，中途取消可继续入场，提交后正常退出；
- [ ] 开启后预测返回有跟随手指的转场，中途取消可回弹，关闭后恢复普通返回；
- [ ] 更新检测、非法下载地址拦截和系统浏览器跳转正确。

## 11. 完成回复格式

一次任务完成后，最终回复应简要说明：

1. 改了哪些文件或行为；
2. 运行了哪些分析、测试或构建；
3. 提交和同步到了哪些仓库；
4. 生成的 APK、Release 或附件状态；
5. 仍需真机验收、用户确认或后续处理的事项。

如果某一步失败，要明确说明失败原因、当前状态和恢复方式，不能把未执行的构建、测试、上传或提交标记为完成。
