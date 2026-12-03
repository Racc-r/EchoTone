# 同频 EchoTone Android 应用

## 版本
- Release：versionName `ALPHA-0.0.2.2-261203.0.1`，versionCode `22`
- Debug：versionName `BETA-0.1.0.0-6.0.1`，versionCode `6`
- UI：按 `flutter_miuix` / Miuix Skill 的 HyperOS 风格组件组织；本地 Skill 指南位于 `.claude/skills/flutter-miuix/`。

## 技术栈
- 应用层：Flutter / Dart（界面、交互、状态）。
- 原生性能层：Rust crate（`rust/`），按 Flutter 官方 FFI 文档通过 `dart:ffi` 绑定 C ABI 静态符号；Rust 内部完成帧队列、底栏位置 EMA 平滑、Peer 去重与消息 ID 计数。
- Android 壳：Kotlin FlutterActivity；Gradle 在构建时执行 Cargo，把 Android cdylib 拷贝到 jniLibs 并随 APK 打包。
- 官方依据：Flutter Native interop / Bind to native code using FFI；平台通道适合序列化消息，FFI 适合大帧数据直连低延迟调用。

## 功能范围
- 分享页在同一 Wi-Fi 下通过 TCP Socket 直连，支持收发文本聊天消息与文件；接收文件保存到应用文档目录的 `received_share` 子目录。
- 控制页内的主控端、被控端仅保留配对入口占位，标题标注“暂不支持”；屏幕投屏与触控远程控制延后。
- 被控端生成 6 位数字验证码，主控端输入验证码配对；端点信息随局域网 UDP 广播交换。
- 局域网连接会话预留屏幕帧通道；触控事件通道暂不启用。
- 同账号设备分享作为后续可选方案，当前先不接入账号体系。

## 模块
- `lib/pair`：验证码生成与校验。
- `lib/network`：连接会话、局域网端点发现、聊天与文件传输会话（`share_session.dart`、`share_message.dart`）。
- `lib/capture`：屏幕采集入口。
- `lib/core` / `rust`：Rust 原生帧队列、底栏平滑、Peer 去重与消息 ID FFI；`notification_controller.dart` 负责分享消息系统通知；`bug_report.dart` 负责运行日志收集与原生反馈对话框调用。

## 权限边界
系统签名应用才可获得平台级输入注入权限；普通 debug 签名包只能运行界面与配对流程，不能真正跨界面注入触摸。真机 ROM 签名环境需单独配置平台密钥。

## 当前构建状态
- Flutter 3.50.1 stable、Dart 3.14.0、Rust 1.100.1 已在本环境安装验证；Rust Android cdylib 已随 APK 打包到 arm64-v8a 与 armeabi-v7a。
- 0.0.1.7 起使用 release 构建；APK 使用独立 `android/app/release.jks` 签名。
- Release APK 元数据：applicationId `com.example.remotecontrol`；versionCode `22`；versionName `ALPHA-0.0.2.2-261203.0.1`；minSdk 24；targetSdk 35；ABI `arm64-v8a`、`armeabi-v7a`。
- Debug 构建覆盖：applicationId `com.example.remotecontrol.debug`；versionCode `6`；versionName `BETA-0.1.0.0-6.0.1`；后续仅递增后缀第一个构建版本号；使用 Android 默认 debug 签名。

## 小米开放平台适配（本版已合入代码与清单配置）
- 入口：https://dev.mi.com/xiaomihyperos/app-develop ；文档中心：https://dev.mi.com/xiaomihyperos/documentation
- 权限按需申请：定位、蓝牙连接、蓝牙扫描只在配对/连接操作触发；通知权限只在开启后台分享时触发；拒绝后保留系统设置入口和用途说明。
- 通知渠道与前台服务：`RemoteControlService` 建立 `echotone_remote_control` 后台分享通知；`echotone_share_messages` 渠道在应用后台时推送收到的文本或文件消息；MediaProjection 令牌与真实投屏采集仍待后续接入。
- 大屏/多窗口连续性：`resizeableActivity`、完整 `configChanges`、`alwaysRetainTaskState` 与 `allow_multiple_resumed_activities`，保证旋转、分屏和多任务切换不重建界面状态。
- 刘海/水滴/挖孔安全区：Activity 使用 `windowLayoutInDisplayCutoutMode="shortEdges"`，内容沿挖孔区域布局；页面层沿用 `SafeArea` 处理系统边距。
- 桌面部件：`ShareAppWidgetProvider` 点击回到应用分享入口，配套 `res/xml/share_app_widget.xml` 与 `res/layout/share_app_widget.xml`；实时会话状态刷新仍待后续接入。
- 待真机补充：分屏拖拽、旋转连续性、状态栏通知展示、平板字体与触控密度、挖孔横屏避让、硬件外设与厂商使用规范走查。

## 权限说明（当前包）
- 已声明 WiFi/网络状态、定位（局域网发现辅助）、蓝牙连接与扫描、通知权限、前台服务、MediaProjection。
- 运行时权限由 `lib/core/permission_guard.dart` 按具体业务动作申请；厂商 ROM 的特殊行为待真机核对。

## 本版已完成
- 0.0.2.0 / BETA 4.0.1：压缩控制页顶部留白；清除底栏标签残留下划线；修正输入框占位文字与已输入文字重叠；本机端点在分享列表置顶并标注“（本机）”且不可点按；远端端点显示机型；消息收发区分蓝色发出气泡与灰白接收气泡；消息列表随剩余空间自适应并跟随键盘上推；分享与控制建立连接前均需弹窗确认；本机读取机型、Android ID 与可获取的 IMEI 并组合稳定设备标识；验证码与生成时间持久化，后台被杀后 10 分钟内恢复显示，到期自动切换星号遮罩；未被连接时再次生成冷却 15 分钟，被连接导致失效后冷却 2 分钟；后台收到分享文本或文件消息时推送系统通知；Rust 承担底栏位置 EMA 平滑、Peer HashSet 去重与自增消息 ID。
- 0.0.1.9 / BETA 3.0.1：底栏拖拽时胶囊实时跟随手指，新定位前清掉上一次弹簧残留速度，避免长按偶发直接跳到目标；松手归位使用和点按切换一致的弹簧速率，并按落点选中页面；反馈通道返回值按布尔类型解析，避免手动反馈触发类型转换报错；分享会话启动前台服务并持有 Wi-Fi 锁，让局域网分享在后台继续留存；MaterialApp 补齐浅色、深色主题与系统模式适配。
- 0.0.1.8 / BETA 2.0.1：补齐按需权限申请、通知渠道与前台服务骨架、multi-resume 元数据、桌面部件点击入口与 HyperOS 适配核验清单；应用回到前台时重新绑定 UDP 发现端口，避免后台回收 socket 后广播报错。
- 0.0.1.7：切换为 release 构建并配置独立 release keystore；本地路径相关标识统一为 `Qikexing/Xingchenwang/com.example.remotecontrol`；当前 debug 签名不沿用。
- 0.0.1.6：微调玻璃导航底栏的垂直位置并收窄底栏宽度；控制页标题改为“控制设备（暂不支持）”；分享页支持关闭本机分享并恢复初始状态；接入 MiSans，并将标题与验证码字重统一到 SemiBold。
- 0.0.1.5：异常/崩溃运行日志环形缓冲；安卓原生 AlertDialog 反馈弹窗，支持复制日志与分享完整日志；“我的”页提供手动反馈入口。
- 界面统一按 Miuix Skill 的 Flutter `flutter_miuix` 组件规范组织；底栏使用 `MiuixGlassNavigationBar` 玻璃悬浮导航组件，带选中指示胶囊。

## 字体说明
- 应用内置 Xiaomi HyperOS 官方 MiSans 的 Regular、Medium、Semibold 三个字重，字体来源：https://hyperos.mi.com/font/ 。
- 官方许可协议与版权声明随字体副本一并保留；未对字体字形或字体组件进行改编。

## 后续版本计划
- 分享页消息输入框的输入法弹起高度、窗口尺寸变化和边距适配，按 HyperOS 文档与真机复核。
- 系统级 ANR / 原生卡死信号需在真机 ROM 侧继续观察；Flutter 侧当前承接未捕获异常日志与手动反馈入口。

## 未完成
- 分享会话的真实双机握手认证、断线重连与传输进度完善。
- MediaCodec 编码、网络屏幕帧传输、解码渲染闭环。
- 真机投屏帧率、聊天文件传输稳定性与触控延迟实测。
- HyperOS 真机上的窗口尺寸、状态栏通知、桌面部件点击跳转复核。
