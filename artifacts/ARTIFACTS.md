# 构建产物

## APK 清单

> 本次 `BETA-0.1.0.0-7.0.1` 已在本地构建 Debug APK；APK 未上传 GitHub，普通 Git 树中不保存 APK 文件。

| 类型 | 文件 | versionCode | versionName | 大小（字节） | SHA-256 |
| --- | --- | --- | --- | --- | --- |
| Debug | `apks/同频-EchoTone-BETA-0.1.0.0-7.0.1-debug.apk` | 7 | `BETA-0.1.0.0-7.0.1` | 181,945,380 | `e186d12d80fe70686319c3a6a7d74bf9c0db9fb35642dd4c46e3f5c6e5f8141d` |

## 校验说明

- Debug APK 使用 Android 默认 Debug 签名。
- APK 包含 `arm64-v8a`、`armeabi-v7a` 原生 Rust 库；`x86_64` 仅包含 Flutter 运行库。
- 源码、测试与 Gradle/Rust 配置位于仓库根目录；本地 SDK 路径和签名凭据不纳入版本控制。
- 本仓库不保存 Release APK；Release 源码位于仓库 `Racc-r/EchoTone`。
