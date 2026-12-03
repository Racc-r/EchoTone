# 构建产物

## APK 清单

> 本次 `ALPHA-0.0.2.3-261203.0.1` / `BETA-0.1.0.0-7.0.1` 未构建或上传 APK；下表保留上一版已留存产物的历史校验信息。

| 类型 | 文件 | versionCode | versionName | SHA-256 |
| --- | --- | --- | --- | --- |
| Debug | `apks/同频-EchoTone-BETA-0.1.0.0-6.0.1-debug.apk` | 6 | `BETA-0.1.0.0-6.0.1` | `4c1c507a4c96838832edc680b17a20a88c1601c1d560a8830e3a8efdeaa98837` |

## 校验说明

- Debug APK 使用 Android 默认 Debug 签名。
- APK 包含 `arm64-v8a`、`armeabi-v7a` 原生 Rust 库；`x86_64` 仅包含 Flutter 运行库。
- 源码、测试与 Gradle/Rust 配置位于仓库根目录；本地 SDK 路径和签名凭据不纳入版本控制。
- 本仓库不保存 Release APK；Release 产物位于仓库 `Racc-r/EchoTone`。
