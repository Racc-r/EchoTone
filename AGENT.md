# EchoTone 前端协作说明

本文件用于指导 AI 助手和后续开发者在 EchoTone Flutter/Android 前端仓库中工作。Debug 与 Release 前端仓使用同一份说明；如两个仓库的权限边界不同，以“仓库边界”一节为准。

## 1. 项目范围

- 本工程是 EchoTone 的 Flutter 前端与 Android 壳工程，包含局域网分享、文件传输、投屏与远程控制、账号与反馈等界面和通道。
- 公开 Release 前端仓只保存前端代码、前端配置、文档和必要的前端构建脚本。
- 前端项目采用 Apache License 2.0；新增第三方依赖或代码前确认其许可证与 Apache-2.0 兼容。
- 后端服务、后端 API、密钥、证书私钥、后端构建产物不进入公开 Release 前端仓；后端代码按用户指定的私有后端仓和分支管理。
- 私有 Debug 前端仓用于同步 Debug 前端代码和 Debug 构建资产；未明确要求时，不把后端实现、API 或密钥带入前端仓。
- 不要提交以下本地文件，除非用户当轮明确要求：
  - `android/app/key.properties`、`android/app/release.jks`、`android/app/release-credentials.txt`
  - `android/local.properties`、SDK 路径、签名密码、Token 或其他凭据
  - 本地 `backend/` 目录、APK 构建产物、`rust/target/`、`build/`
- 公开 README 以用户可见的前端能力和更新日志为主；不保留后端实现介绍，更新日志除外。

## 2. 工作方式

- EchoTone 的代码修改、校验、构建、上传和同步由当前主代理直接完成；除非用户当轮明确要求委派，否则不默认交给子代理。
- 用户分段、断断续续发送需求时，中途不要回复或开始收尾；等整段需求完整后再统一执行和答复。
- UI/UX 修改必须精准执行用户指定的字体、间距、动画、文案、跳转和边距；不要顺手重构未提及的界面。
- 优先复用项目自有组件、`flutter_miuix` 本地 Skill、MIUI/HyperOS 官方适配文档和现有页面结构。已有界面未被点名时不要更换视觉体系。
- 除公告弹窗确认按钮关闭点按触感反馈外，其他 `EchoButton` 保留默认 `HapticFeedback`。
- 玻璃材质、转场、弹窗动画和品牌图片按用户指定分支与范围处理；未点名的旧分支不要删除，品牌图片不进入 `main`。

## 3. 常用验证命令

在 Flutter 工具链已配置的环境中，优先使用项目现有工具链；若当前 shell 找不到 Flutter、Android SDK 或 JDK，先从本机已安装位置补齐环境变量。

```bash
flutter analyze <修改过的 dart 文件>
flutter test <相关测试文件>
flutter build apk --debug --no-pub
flutter build apk --release --no-pub
```

- 修改 Dart 逻辑后，至少运行相关测试和针对性 `flutter analyze`。
- 修改 Kotlin、Gradle、原生通道或 Rust FFI 后，至少完成对应 Debug 或 Release APK 编译。
- 不要对整个文件执行无意义的 `dart format`；只格式化本次改动涉及的代码段，避免产生大量无关 diff。
- 构建后若 `android/app/src/main/jniLibs/*/libremote_control_native.so` 发生变化，先确认它是否由本次 Rust 源码改动或构建配置产生；只有预期的原生库更新才提交。
- 真机专属行为（投屏画面、手势、弱网断开、后台留存、厂商 ROM 权限等）在没有真机验证时必须明确标注“待真机验收”，不能声称已验证。

## 4. 版本、公告与打包

- `versionCode`、`versionName` 和打包日期必须以用户当轮明确指令或 `android/app/build.gradle.kts` 的当前配置为准；未明确时先询问，不要自行递增。
- Debug 版本按用户指定的 Debug 规则递增；Release 版本通常形如 `BETA-<主版本段>-<YYMMDD>.<当日序号>`，末尾当日序号不是补丁号。
- 用户要求打包时，默认同时构建 Debug 与 Release，除非当轮明确只构建其中一个，或明确要求仅发附件、不上传。
- Debug APK 构建完成后，按既有偏好上传到私有 Debug GitHub Release；上传时保留旧资产，不覆盖、不删除历史 APK。
- Release APK 的公开 GitHub Release、公告弹窗和更新日志必须单独确认。用户未提供公告或更新日志内容时，不擅自填写、不创建公开 Release。
- GitHub Release 标题必须以“版本现已发布”结尾：公开仓使用 `EchoTone <version>版本现已发布`，Debug 仓使用 `EchoTone Debug <version>版本现已发布`；Git tag 仍只使用版本号。
- Debug 公告默认沿用上一版正文且不询问；Release 公告每次都要单独确认。用户明确要求沿用旧公告时，只更新公告头部版本号，保留旧正文。
- 未明确要求发版或打包时，改动留在当前迭代；README 中待发版内容合并为“下一版”，不要拆成多个未发版条目。
- APK 是构建产物，不提交到 Git；上传资产和本地文件路径只在用户需要时报告。
- 后续新构建的 APK 文件名统一为 `EchoTone-<versionName>.apk`，不再追加日期、修复说明或 release/debug 长后缀；已发布的历史资产不重命名、不删除，除非用户当轮明确要求处理。

## 5. Git 与双仓同步

- 前端代码、配置、文档等改动默认同时同步到：
  - 公开 Release 前端仓 `Racc-r/EchoTone`
  - 私有 Debug 前端仓 `Racc-r/EchoTone_debug`
- 用户明确只改一边、暂不推送或只做本地构建时，按当轮指令执行。
- 提交前检查 `git status`、`git diff --check` 和暂存范围；不要把未跟踪的 `backend/`、密钥、APK 或无关构建产物加入提交。
- 普通 Git 推送遇到凭据问题时，使用本机已认证的 GitHub CLI 或临时认证 URL；不要把 Token 写入文件、日志、提交信息或最终回复。
- 不合并后端分支到公开前端分支，不把后端源码推送到公开前端仓。

## 6. 局域网分享与投屏注意事项

- 分享会话的连接、认证、断线重连、退避定时器和生命周期状态必须保持一致：
  - 切后台时暂停自动重连，回前台后再按规则尝试。
  - 进程被清理或进入 detached 后不继续自动重连。
  - 用户手动关闭分享、停止主机或主动断开后，不自动重连；下次主动开启或连接时再恢复。
- 主控端主动结束控制连接时，应在关闭 Socket 前发送应用层 `connection_closed` 帧；被控端只有收到该显式手动结束帧后才清除同 IP 自动信任、分享自动接受和信任主机。普通弱网导致的 TCP 断开仍保留短暂宽限与自动恢复。
- 分享“设备与消息”二级页的文件保存、清理和拒绝反馈应使用该页面自己的 `MiuixSnackbarHost`，不要挂到首页全局 Snackbar Host，避免二级页不可见或层级错位。
- 文件发送和接收写入需要跟踪活动 IO；关闭分享时可等待短暂时间，再清理明确属于分享功能的应用私有缓存：
  - 接收缓存：应用文档目录下的 `received_share`
  - 上传选择缓存：临时目录下的 `file_picker`
- 已保存到系统 Download 目录的用户文件不属于缓存，不能删除；保存成功提示应展示实际保存路径，Android 10+ 优先使用原生回传的绝对路径。
- 投屏黑屏、比例不适配、弱网断开和横滑手势问题，应优先核对真实显示尺寸、输出格式、解码器配置、背压、心跳超时、Socket 错误、重连和原始指针事件；不要仅凭日志猜测根因。
- 接收端要检查视频帧序号连续性；发现序号缺口、解码器重建、分辨率变化或纹理重建后，应在收到下一个 IDR 前丢弃尚未送入 MediaCodec 的 P/B 帧并请求关键帧，避免参考链断裂后输出黑块、花屏或乱码。已经进入 MediaCodec 输入队列且位于缺口之前的连续帧不要盲目 `flush()`。
- 投屏触控坐标必须按被控端实际显示区域和方向换算，避免把横滑误判为点击。

## 7. 完成标准

一次任务完成后，最终回复应简要说明：

- 改了哪些文件或行为；
- 运行了哪些分析、测试或构建；
- 提交和同步到了哪些仓库；
- 生成的 APK、Release 或附件状态；
- 仍需真机验收、用户确认或后续处理的事项。

没有成功执行的步骤不能标记为完成；被中断的构建、上传或测试要说明当前状态和恢复方式。
