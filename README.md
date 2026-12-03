# 同频 EchoTone Android 应用

## 版本
- Release：versionName `ALPHA-0.0.2.1-261203.0.1`，versionCode `21`
- Debug：versionName `BETA-0.1.0.0-5.0.1`，versionCode `5`
- UI：按 `flutter_miuix` / Miuix Skill 的 HyperOS 风格组件组织；本地 Skill 指南位于 `.claude/skills/flutter-miuix/`。

## 技术栈
- 应用层：Flutter / Dart（界面、交互、状态）。
- 原生性能层：Rust crate（`rust/`），按 Flutter 官方 FFI 文档通过 `dart:ffi` 绑定 C ABI 静态符号；Rust 内部完成帧队列、底栏位置 EMA 平滑、Peer 去重与消息 ID 计数。
- Android 壳：Kotlin FlutterActivity；Gradle 在构建时执行 Cargo，把 Android cdylib 拷贝到 jniLibs 并随 APK 打包。

## 功能范围
- 分享页在同一 Wi-Fi 下通过 TCP Socket 直连，支持收发文本聊天消息与文件；接收文件保存到应用文档目录的 `received_share` 子目录。
- 控制页内的主控端、被控端仅保留配对入口占位，标题标注“暂不支持”；屏幕投屏与触控远程控制延后。
- 被控端生成 6 位数字验证码，主控端输入验证码配对；端点信息随局域网 UDP 广播交换。
- 局域网连接会话预留屏幕帧通道；触控事件通道暂不启用。
- 同账号设备分享作为后续可选方案，当前先不接入账号体系。

## 权限边界
系统签名应用才可获得平台级输入注入权限；普通 debug 签名包只能运行界面与配对流程，不能真正跨界面注入触摸。真机 ROM 签名环境需单独配置平台密钥。

## 构建状态
- Flutter / Dart / Rust Android cdylib 已随 APK 打包到 arm64-v8a 与 armeabi-v7a。
- Release APK 使用项目 Release 签名；Debug APK 使用 Android 默认 Debug 签名。
- 本地 SDK 路径和签名凭据不纳入版本控制。

## 后续计划
- 分享页消息输入框的输入法弹起高度、窗口尺寸变化和边距适配，按 HyperOS 文档与真机复核。
- 真实投屏帧传输、解码渲染闭环、断线重连与传输进度完善。
- HyperOS 真机上的窗口尺寸、状态栏通知、桌面部件点击跳转复核。
