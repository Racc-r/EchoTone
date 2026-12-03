# 构建产物（Release）

## APK 清单

| 类型 | 文件 | versionCode | versionName | SHA-256 |
| --- | --- | --- | --- | --- |
| Release | `apks/同频-EchoTone-v0.0.2.2.apk` | 22 | `ALPHA-0.0.2.2-261203.0.1` | `16580d2968770ca0313946866d69934f90bfed1ef2cb90e024a9998177967ee9` |

## 校验说明

- Release APK 使用项目 Release 签名；签名证书 DN 为 `CN=EchoTone, OU=Mobile App, O=EchoTone, L=Shenyang, ST=Liaoning, C=CN`。
- APK 包含 `arm64-v8a`、`armeabi-v7a` 原生 Rust 库；`x86_64` 仅包含 Flutter 运行库。
- 源码、测试与 Gradle/Rust 配置位于仓库根目录；本地 SDK 路径和签名凭据不纳入版本控制。
- 本仓库不保存 Debug APK；Debug 产物位于私有仓库 `Racc-r/EchoTone_debug`。
