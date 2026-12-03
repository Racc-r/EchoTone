# 构建产物

## APK 清单

> 本次 `ALPHA-0.0.2.3-261203.0.1` / `BETA-0.1.0.0-7.0.1` APK 已上传对应 GitHub Release；普通 Git 树中不保存 APK 文件。

| 类型 | 文件 | versionCode | versionName | 大小（字节） | SHA-256 |
| --- | --- | --- | --- | --- | --- |
| Release | `apks/同频-EchoTone-ALPHA-0.0.2.3-261203.0.1.apk` | 23 | `ALPHA-0.0.2.3-261203.0.1` | 66,844,266 | `86248fb85fb054c94c9f17faa1a387d74b4805d3751df4b40eb3e4a698e916bd` |
| Debug | `apks/同频-EchoTone-BETA-0.1.0.0-7.0.1-debug.apk` | 7 | `BETA-0.1.0.0-7.0.1` | 182,020,193 | `3938a927a36b92bf93921a92eeba29a73dc323ec2b43ec0c54082392dc655cc9` |

## 校验说明

- Release APK 使用项目独立 Release 签名，证书 DN 为 `CN=EchoTone, OU=Mobile App, O=EchoTone, L=Shenyang, ST=Liaoning, C=CN`；Debug APK 使用 Android 默认 Debug 签名。
- 两个 APK 均包含 `arm64-v8a`、`armeabi-v7a` 原生 Rust 库；`x86_64` 仅包含 Flutter 运行库。
- 源码、测试与 Gradle/Rust 配置位于仓库根目录；本地 SDK 路径和签名凭据不纳入版本控制。
- Release 源码同步到 `Racc-r/EchoTone`；Debug 源码同步到私有仓库 `Racc-r/EchoTone_debug`；本次 APK 仅保留在本地。
