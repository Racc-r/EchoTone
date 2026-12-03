# 构建产物

## APK 清单

| 类型 | 文件 | versionCode | versionName | SHA-256 |
| --- | --- | --- | --- | --- |
| Release | `apks/同频-EchoTone-v0.0.2.2.apk` | 22 | `ALPHA-0.0.2.2-261203.0.1` | `16580d2968770ca0313946866d69934f90bfed1ef2cb90e024a9998177967ee9` |
| Debug | `apks/同频-EchoTone-BETA-0.1.0.0-6.0.1-debug.apk` | 6 | `BETA-0.1.0.0-6.0.1` | `4c1c507a4c96838832edc680b17a20a88c1601c1d560a8830e3a8efdeaa98837` |

## 校验说明

- Release APK 使用项目 Release 签名；Debug APK 使用 Android 默认 Debug 签名。
- 两个 APK 均包含 `arm64-v8a`、`armeabi-v7a` 原生 Rust 库；`x86_64` 仅包含 Flutter 运行库。
- 源码、测试与 Gradle/Rust 配置位于仓库根目录；本地 SDK 路径和签名凭据不纳入版本控制。
- Release 产物同步到 `Racc-r/EchoTone`；Debug 产物同步到私有仓库 `Racc-r/EchoTone_debug`。
