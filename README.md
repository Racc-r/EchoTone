# 同频 EchoTone Android 应用

## 版本
- Release：versionName `ALPHA-0.0.2.2-261203.0.1`，versionCode `22`
- 本仓库仅保存 Release 版本；Debug 版本位于私有仓库 `Racc-r/EchoTone_debug`。
- UI：按 `flutter_miuix` / Miuix Skill 的 HyperOS 风格组件组织；本地 Skill 指南位于 `.claude/skills/flutter-miuix/`。

## 技术栈
- 应用层：Flutter / Dart（界面、交互、状态）。
- 原生性能层：Rust crate（`rust/`），按 Flutter 官方 FFI 文档通过 `dart:ffi` 绑定 C ABI 静态符号；Rust 内部完成帧队列、底栏位置 EMA 平滑、Peer 去重与消息 ID 计数。
- Android 壳：Kotlin FlutterActivity；Gradle 在构建时执行 Cargo，把 Android cdylib 拷贝到 jniLibs 并随 APK 打包。

## 功能范围
- 分享页在同一 Wi-Fi 下通过 TCP Socket 直连，支持收发文本聊天消息与文件；接收文件保存到应用文档目录的 `received_share` 子目录。
- 控制页内的主控端、被控端仅保留配对入口占位，标题标注“暂不支持”；屏幕投屏与触控远程控制延后。
- 被控端生成 6 位数字验证码，主控端输入验证码配对；端点信息随局域网 UDP 广播交换。

## 当前构建状态
- Flutter 3.50.1 stable、Dart 3.14.0、Rust 1.100.1 已在本环境安装验证；Rust Android cdylib 已随 APK 打包到 arm64-v8a 与 armeabi-v7a。
- Release APK 元数据：applicationId `com.example.remotecontrol`；versionCode `22`；versionName `ALPHA-0.0.2.2-261203.0.1`；minSdk 24；targetSdk 35；ABI `arm64-v8a`、`armeabi-v7a`。
- 本仓库不保存 Debug APK；Debug 产物与对应配置以 `EchoTone_debug` 仓库为准。

## 未完成
- 分享会话的真实双机握手认证、断线重连与传输进度完善。
- MediaCodec 编码、网络屏幕帧传输、解码渲染闭环。
- 真机投屏帧率、聊天文件传输稳定性与触控延迟实测。
- HyperOS 真机上的窗口尺寸、状态栏通知、桌面部件点击跳转复核。
