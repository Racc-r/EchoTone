# 同频 EchoTone Android 应用（Debug）

## 版本
- Debug：versionName `BETA-0.1.0.0-6.0.1`，versionCode `6`
- 本仓库仅保存 Debug 版本；Release 版本位于仓库 `Racc-r/EchoTone`。
- UI：按 `flutter_miuix` / Miuix Skill 的 HyperOS 风格组件组织；本地 Skill 指南位于 `.claude/skills/flutter-miuix/`。

## 技术栈
- 应用层：Flutter / Dart（界面、交互、状态）。
- 原生性能层：Rust crate（`rust/`），按 Flutter 官方 FFI 文档通过 `dart:ffi` 绑定 C ABI 静态符号；Rust 内部完成帧队列、底栏位置 EMA 平滑、Peer 去重与消息 ID 计数。
- Android 壳：Kotlin FlutterActivity；Gradle 在构建时执行 Cargo，把 Android cdylib 拷贝到 jniLibs 并随 APK 打包。

## 当前构建状态
- Flutter 3.50.1 stable、Dart 3.14.0、Rust 1.100.1 已在本环境安装验证；Rust Android cdylib 已随 APK 打包到 arm64-v8a 与 armeabi-v7a。
- Debug 构建覆盖：applicationId `com.example.remotecontrol.debug`；versionCode `6`；versionName `BETA-0.1.0.0-6.0.1`；使用 Android 默认 Debug 签名。
- 本仓库不保存 Release APK；Release 产物与对应配置以 `EchoTone` 仓库为准。

## 未完成
- 分享会话的真实双机握手认证、断线重连与传输进度完善。
- MediaCodec 编码、网络屏幕帧传输、解码渲染闭环。
- 真机投屏帧率、聊天文件传输稳定性与触控延迟实测。
- HyperOS 真机上的窗口尺寸、状态栏通知、桌面部件点击跳转复核。
