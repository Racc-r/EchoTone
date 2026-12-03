# 构建产物

## APK 清单

| 类型 | 文件 | versionCode | versionName | SHA-256 |
| --- | --- | --- | --- | --- |
| Release | `apks/同频-EchoTone-v0.0.2.1.apk` | 21 | `ALPHA-0.0.2.1-261203.0.1` | `e8d538baf6d482e7287fe338ec489d52f74d9425d27451d9c338f7bb809a9d85` |
| Debug | `apks/同频-EchoTone-BETA-0.1.0.0-5.0.1-debug.apk` | 5 | `BETA-0.1.0.0-5.0.1` | `9a84bd76f04e0777751757e8309299b5f603c672ee3293307f86102eff8cda76` |

## 校验说明

- Release APK 使用项目 Release 签名；Debug APK 使用 Android 默认 Debug 签名。
- 两个 APK 均包含 `arm64-v8a`、`armeabi-v7a` 原生 Rust 库；`x86_64` 仅包含 Flutter 运行库。
- 源码、测试与 Gradle/Rust 配置位于仓库根目录；本地 SDK 路径和签名凭据不纳入版本控制。
