# 构建产物

## APK 清单

> 本次 `ALPHA-0.0.2.3-261203.0.1` 已在本地构建 Release APK；APK 未上传 GitHub，普通 Git 树中不保存 APK 文件。

| 类型 | 文件 | versionCode | versionName | 大小（字节） | SHA-256 |
| --- | --- | --- | --- | --- | --- |
| Release | `apks/同频-EchoTone-ALPHA-0.0.2.3-261203.0.1.apk` | 23 | `ALPHA-0.0.2.3-261203.0.1` | 66,844,258 | `0eac058d3a76ef8295f97f5e6559d7feafb602e42385ab29c516fcff80aef63d` |

## 校验说明

- Release APK 使用项目独立 Release 签名，证书 DN 为 `CN=EchoTone, OU=Mobile App, O=EchoTone, L=Shenyang, ST=Liaoning, C=CN`。
- APK 包含 `arm64-v8a`、`armeabi-v7a` 原生 Rust 库；`x86_64` 仅包含 Flutter 运行库。
- 源码、测试与 Gradle/Rust 配置位于仓库根目录；本地 SDK 路径和签名凭据不纳入版本控制。
- 本仓库不保存 Debug APK；Debug 源码位于私有仓库 `Racc-r/EchoTone_debug`。
