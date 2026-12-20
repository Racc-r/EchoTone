# EchoTone Android 应用

## 版本
- Release：versionName `ALPHA-0.0.2.3-261203.0.1`，versionCode `23`
- Debug：versionName `BETA-0.1.0.0-51.0.1`，versionCode `51`
- UI：按 `flutter_miuix` / Miuix Skill 的 HyperOS 风格组件组织；本地 Skill 指南位于 `.claude/skills/flutter-miuix/`。

## 技术栈
- 应用层：Flutter / Dart（界面、交互、状态）。
- 原生性能层：Rust crate（`rust/`），按 Flutter 官方 FFI 文档通过 `dart:ffi` 绑定 C ABI 静态符号；Rust 内部完成帧队列、底栏位置 EMA 平滑、Peer 去重与消息 ID 计数。
- Android 壳：Kotlin FlutterActivity；Gradle 在构建时执行 Cargo，把 Android cdylib 拷贝到 jniLibs 并随 APK 打包。
- 官方依据：Flutter Native interop / Bind to native code using FFI；平台通道适合序列化消息，FFI 适合大帧数据直连低延迟调用。

## 功能范围
- 分享页在同一 Wi-Fi 下按端点 IP:端口通过 TCP Socket 直连，支持收发文本聊天消息与文件；接收文件保存到应用文档目录的 `received_share` 子目录。
- 控制页内的主控端、被控端仅保留配对入口占位；屏幕投屏与触控远程控制延后。
- 控制配对仍由被控端生成 6 位数字验证码，主控端输入验证码校验；端点信息随局域网 UDP 广播交换。
- 局域网分享会话预留屏幕帧通道；触控事件通道暂不启用。

## 模块
- `lib/pair`：验证码生成与校验。
- `lib/network`：连接会话、局域网端点发现、聊天与文件传输会话（`share_session.dart`、`share_message.dart`）。
- `lib/ui`：共享卡片、柔光玻璃面板、气泡、响应式页面骨架和动效曲线等 UI 规范组件。
- `lib/capture`：屏幕采集入口。
- `lib/core` / `rust`：Rust 原生帧队列、底栏平滑、Peer 去重与消息 ID FFI；`notification_controller.dart` 负责分享消息系统通知；`bug_report.dart` 负责运行日志收集与原生反馈对话框调用。

## 权限边界
系统签名应用才可获得平台级输入注入权限；普通 debug 签名包只能运行界面与配对流程，不能真正跨界面注入触摸。真机 ROM 签名环境需单独配置平台密钥。

## 当前构建状态
- Flutter 3.50.1 stable、Dart 3.14.0、Rust 1.100.1 已在本环境安装验证；Rust Android cdylib 已随 APK 打包到 arm64-v8a 与 armeabi-v7a。
- 0.0.1.7 起使用 release 构建；APK 使用独立 `android/app/release.jks` 签名。
- Release 构建配置：applicationId `com.qikexing.echotone`；versionCode `23`；versionName `ALPHA-0.0.2.3-261203.0.1`；minSdk 24；targetSdk 37；ABI `arm64-v8a`、`armeabi-v7a`。
- Debug 构建覆盖：applicationId `com.qikexing.echotone.debug`；versionCode `51`；versionName `BETA-0.1.0.0-51.0.1`；后续仅递增后缀第一个构建版本号；使用 Android 默认 debug 签名。
- 前端源码留在 `main`，后端源码分别留在三个后端分支；各分支保持独立，不执行分支合并；后端能力仍未在界面正式接线。

## 小米澎湃OS 适配（对照开放平台官方标准实现）
- 官方入口：https://dev.mi.com/xiaomihyperos/app-develop ；文档中心：https://dev.mi.com/xiaomihyperos/documentation
- 适配依据：
  - 大屏应用 UX 体验标准：https://dev.mi.com/xiaomihyperos/documentation/detail?pId=2040
  - 大屏适配技术指南：https://dev.mi.com/xiaomihyperos/documentation/detail?pId=2043
  - 平板适配说明：https://dev.mi.com/xiaomihyperos/documentation/detail?pId=1287
  - Activity Embedding 适配：https://dev.mi.com/xiaomihyperos/documentation/detail?pId=1613

### 多窗口、旋转与运行连续性
- `resizeableActivity=true`；`configChanges` 覆盖 `orientation`、`screenSize`、`smallestScreenSize`、`screenLayout`、`density`、`uiMode` 等配置；配置变更由 Activity/Flutter 承接，不重建 Activity。
- 布局只读取当前窗口的 `MediaQuery`/`LayoutBuilder` 约束和宽高，不按屏幕整体尺寸或 rotation 状态判断；验证码、会话、消息列表、输入内容和选中页由 State/IndexedStack 保留。
- 分屏、浮窗、横竖屏切换保持页面状态和浏览点位；当前为单 Activity 应用，未接入 Activity Embedding 双 Activity 分屏；如后续需要平板横屏/折叠双窗，再按 pId=1613 引入 Jetpack WindowManager。

### 平板、字体与触控密度
- 页面按窗口宽度断点设置左右边距和内容最大宽度；按钮、卡片、输入框、消息气泡和弹窗不横向拉伸占满屏幕。
- 系统字体缩放限制在安全区间；图标按钮最小触控目标 48dp；聊天输入区在小窗和分屏下保留最大宽度约束。
- 平板横屏且窗口宽度达到断点时，主界面使用 `MiuixNavigationRail` 侧边导航；手机竖屏、窄分屏继续使用底部导航栏；设备与消息二级页复用首页共享的标签栏骨架。

### 挖孔、系统栏与暗色模式
- `windowLayoutInDisplayCutoutMode="shortEdges"` 配合 `SafeArea`/`MediaQuery` 的系统边距和挖孔内边距；横屏左右侧挖孔区域由安全区避让，避免内容被遮挡或操作不可触发。
- 应用以 edge-to-edge 方式承接系统状态栏/导航栏边距；主题跟随系统明暗，暗色模式由 MIUIX/Material 主题切换。

### 通知、外设与厂商规范
- 前台服务通知为 ongoing、service 类别、低优先级；分享消息通知为 message 类别、默认优先级、BigText、自动取消；通知小图标使用白色剪影矢量图。
- 定位、蓝牙连接、蓝牙扫描只在配对/发现操作申请；通知权限只在后台分享场景申请；拒绝后保留系统设置入口和用途说明。
- 物理键盘输入由 Flutter 文本框承接，回车发送消息；鼠标/触摸板点击与滚轮滚动使用 Flutter 默认组件能力；遥控器焦点态、手写笔压感等 L2/L1 能力待真机和后续专项补充。
- 桌面部件：`ShareAppWidgetProvider` 点击回到应用分享入口，配套 `res/xml/share_app_widget.xml` 与 `res/layout/share_app_widget.xml`；实时会话状态刷新仍待后续接入。

### 真机复核项（代码已提供基线，需在 HyperOS 设备上确认表现）
- 分屏拖拽与窗口尺寸连续变化、旋转后页面状态和浏览点位、通知栏前台/消息通知展示、平板字体档位与触控密度、横屏挖孔避让、厂商 ROM 后台留存/电池策略和外设连接行为。

## 权限说明（当前包）
- 已声明 WiFi/网络状态、定位（局域网发现辅助）、Nearby Wi-Fi 设备（不获取位置）、Android 17 本地网络访问权限、蓝牙连接与扫描、通知权限、前台服务、MediaProjection。
- 运行时权限由 `lib/core/permission_guard.dart` 按具体业务动作申请；厂商 ROM 的特殊行为待真机核对。

## 本版已完成
- BETA 51.0.1（versionCode 51）：登录页验证码/用户名密码双模式切换及字段过渡动画；注册页错误提示就近显示，确认密码空闲 3 秒自动比对一致性；密码框支持明文切换；未登录拦截先跳转登录页再提示；修复 ScaffoldMessenger 无后代 Scaffold 的报错。
- BETA 50.0.1（versionCode 50）：未登录可正常浏览各页面，仅功能按钮拦截并跳转注册页提示需注册后使用；注册与登录改为手机号/邮箱 + 验证码方式，后端接口与字段预留；注册页新增确认密码并校验与密码一致；账号服务器连接异常提示改为“网络异常，请稍后再试”；未登录隐藏个人资料入口，登录后原登录账号位置显示“个人资料”入口按钮。
- BETA 49.0.1（versionCode 49）：新增独立注册协议页面，登录与注册页展示协议勾选，协议页不强制阅读到底；进入“我的”页自动跳转登录/注册流程，注册按钮置于登录按钮下方；未登录时拦截其他功能 Tab，账号卡片不再进入二级资料页，另设个人资料入口；控制会话断线按指数退避自动重连；原生通道与 FFI 不可用时弹出 Flutter 公告同款提示弹窗，不再静默降级。
- BETA 48.0.1（versionCode 48）：调整屏幕采集时序，先取得授权投影再启动采集前台服务；Android 14+ 使用默认显示配置，退出单应用窗口共享；移除会员档位、会员 Tab 与会员说明；好友入口和登录账号二级页标题微调下移。
- BETA 47.0.1（versionCode 47）：SnackBar 改用主页 Miuix SnackBar，不再走 ScaffoldMessenger；屏幕采集授权结果刷新 UI；未接入应用列表/使用情况收集权限。
- BETA 46.0.1（versionCode 46）：修复无 Scaffold 时 SnackBar 断言；未开启无障碍前先引导开启权限，返回后再生成验证码；账号登录二级页与好友入口标题放大。
- BETA 45.0.1（versionCode 45）：账号登录与好友入口改为卡片内垂直居中，标题字号放大一档；问题反馈保持靠左不变。
- BETA 44.0.1（versionCode 44）：控制会话复用配对 TCP 连接，不再重复绑定 47821；无障碍已开启仅弹一次 Toast，不常驻状态卡片；验证码徽标改为弹性换行，消除右侧 0.5px 溢出。
- BETA 43.0.1（versionCode 43）：接入独立控制会话（TCP 47821）与无障碍手势注入；主控端投屏预览与全屏页采集点击、滑动并按 0–1 归一化坐标上报；被控端提供无障碍服务状态查询与系统设置引导，原生层按当前显示区域实时换算像素。
- BETA 42.0.1（versionCode 42）：在 41.0.1 基础上递增 Debug 版本号，界面、功能与其他源码状态保持不变。
- BETA 41.0.1（versionCode 41）：在 40.0.1 非玻璃基线基础上递增 Debug 版本号，界面、功能与其他源码状态保持不变。
- BETA 40.0.1（versionCode 40）：移除合并入 main 的自定义液态玻璃外壳、玻璃框、玻璃材质及相关页面与组件，恢复合并前原始非玻璃导航与页面；清除机型识别相关代码，页面背景颜色保留。
- BETA 36.0.1（versionCode 36）：移除隔离的玻璃按钮、玻璃分段控件、玻璃返回按钮与玻璃反馈/公告弹窗；保留底栏/侧边导航切换页面时的横向淡入滑动过渡。导航切换不触发触感，普通 EchoButton 保留默认点按触感，公告确认按钮保持无触感；原生反馈日志入口保留。回归校验为 18 个 Flutter 测试、7 个 Rust 测试通过，Go 服务端构建通过，静态分析保留 7 条基线 info。
- BETA 35.0.1（versionCode 35）：纳入液态玻璃操作按钮、主控/被控玻璃分段控件与导航切换过渡，二级页使用玻璃返回按钮；公告弹窗保留缩放淡入动画。反馈日志入口仍使用原有原生对话框，未替换为玻璃反馈弹窗；品牌图片、启动器图标与其他品牌素材不进入前端源码树。回归校验为 19 个 Flutter 测试、7 个 Rust 测试通过，Go 服务端构建通过，静态分析保留 11 条基线 info。
- BETA 34.0.1（versionCode 34）：递增 Debug 版本号；保留 33.0.1 的条件式柔光玻璃底栏与 MIUIX surface 页面背景层级，其余功能与源码状态不变。回归校验为 18 个 Flutter 测试、7 个 Rust 测试通过，Go 服务端构建通过，静态分析保留 7 条基线 info。
- BETA 33.0.1（versionCode 33）：恢复早期条件式柔光玻璃底栏，主页面背景使用 MIUIX surface 色，使纯白导航胶囊与页面底色形成层级；修复登录页空表单 SnackBar 缺少 Scaffold 祖先的断言崩溃，用户名或密码为空时登录按钮保持不可点；为投屏采集、接收投屏与主控连接补齐开始/停止状态切换，接收预览可进入独立投屏页面；解码器准备增加重复点击重入保护，并将会话帧接到投屏编解码控制器。回归校验为 18 个 Flutter 测试、7 个 Rust 测试通过，Go 服务端构建通过，静态分析保留 7 条基线 info。
- BETA 32.0.1（versionCode 32）：浅色底栏采用近不透明白色柔光玻璃，白色基底为 `0xF5FFFFFF`，模糊半径调整为 26dp，保留轻微背景透出；深色模式沿用默认深色玻璃材质。回归校验为 18 个 Flutter 测试、7 个 Rust 测试通过，Go 服务端构建通过，静态分析保留 7 条基线 info。
- BETA 31.0.1（versionCode 31）：浅色底栏基底改为不透明白色，模糊半径调整为 20dp，深色模式沿用默认深色玻璃材质。回归校验为 18 个 Flutter 测试、7 个 Rust 测试通过，Go 服务端构建通过，静态分析保留 7 条基线 info。
- BETA 30.0.1（versionCode 30）：前端 `main` 不再保留后端源码，后端服务端、客户端接入层与证书分别归属三个后端分支，打包时再合并四个分支；浅色底栏以亮白色为基底，保留 15dp 轻度玻璃模糊，深色模式沿用默认深色玻璃材质。回归校验为 18 个 Flutter 测试、7 个 Rust 测试通过，Go 服务端构建通过，静态分析保留 7 条基线 info。
- BETA 29.0.1（versionCode 29）：浅色底栏改为高透明白色奶白底色，保留轻微透明玻璃质感；模糊半径调整为 15dp，深色模式沿用默认深色玻璃材质。回归校验为 18 个 Flutter 测试、7 个 Rust 测试通过，Go 服务端构建通过，静态分析保留 7 条基线 info。
- BETA 28.0.1（versionCode 28）：底栏沿用 MIUIX 默认浅色玻璃配色，去掉遮挡背景的不透明白色填充，模糊半径独立调整为 28dp；会员档位标签紧邻会员标题排列，账号与会员共用的进入箭头加宽；分享页首个 Tab 由“设备”改为“局域网”。回归校验为 18 个 Flutter 测试、7 个 Rust 测试通过，Go 服务端构建通过，静态分析保留 7 条基线 info。
- BETA 27.0.1（versionCode 27）：补齐 Android 17 本地网络运行时权限通道，局域网 UDP 发现延迟到权限就绪后启动，避免广播发送触发 EPERM。底栏改为稳定的纯白近不透明材质，保留 8dp 轻度模糊，不再在两种玻璃状态间切换；分享页“远程”与“消息”Tab 交换顺序；个人资料二级页的好友 Tab 替换为会员 Tab，“我的”页保留独立好友二级页入口；会员档位行与账号卡片共用右侧进入箭头。回归校验为 18 个 Flutter 测试、7 个 Rust 测试通过，Go 服务端构建通过，静态分析保留 7 条基线 info。
- BETA 26.0.1（versionCode 26）：底栏自动识别下方是否存在可滚动内容：无内容压底栏时使用更纯白实色填充；有内容接触时启用轻度玻璃，保留较小模糊半径与纯白底色。新增账号登录二级页、账号名与唯一用户 ID 展示、个人资料/好友二级页和会员档位入口；页面状态与可见组件属于前端，账号、唯一 ID、资料持久化、好友关系、会员订单状态、中继转发与文件审核服务归入后端。分享二级页新增“远程”Tab，远程仅允许好友连接与聊天；远程文件上传仅限年度会员，月度会员不可上传，局域网传输不区分会员。局域网文件审核在前端执行，远程文件审核由后端执行；违规文件显示红色感叹号并可查看拦截原因。屏幕采集调整为先启动前台服务，再获取 MediaProjection、准备编码器并挂载投影。公告内容不可滚动时确认按钮默认可用；内容较长需要滚动时才要求阅读到底部。后端提供应用版本发布信息接口，前端进入“我的”页后静默检测并弹窗提醒。回归校验为 18 个 Flutter 测试、7 个 Rust 测试通过，Go 服务端构建通过，静态分析保留 7 条基线 info。
- BETA 25.0.1（versionCode 25）：按 MIUIX 玻璃导航规范改为条件接入背景采样：页面内容未接触底栏区域时，导航保持纯白实色填充；存在可滚动内容进入底栏区域时，才连接 backdrop 启用柔光玻璃。页面原有透明 Material 与分层背景保持不变。编译与目标 SDK 适配 Android 17（API 37），并声明本地网络访问权限；Android 15（API 35）以下的 Material 降级导航判断保持不变。公告正文沿用 Debug 上一版，仅同步头部版本号。回归校验为 18 个 Flutter 测试、7 个 Rust 测试通过，Go 服务端构建通过，静态分析保留 5 条基线 info。
- BETA 24.0.1（versionCode 24）：恢复页面原有透明 Material 与分层背景，不再用主题背景色包裹导航背景采样子树；底栏自身保留浅色白色 / 深色兜底色并叠加柔光玻璃；保留低快照像素比、玻璃 shader 预热与 32dp 模糊半径，降低滚动闪烁。Android 15（API 35）以下的 Material 降级导航保持不变。公告正文沿用 Debug 上一版，仅同步头部版本号。回归校验为 18 个 Flutter 测试、7 个 Rust 测试通过，Go 服务端构建通过，静态分析保留 5 条基线 info。
- BETA 23.0.1（versionCode 23）：稳定悬浮玻璃底栏的底色与背景采样：捕获树补齐不透明背景、降低快照像素比并预热玻璃 shader；底栏保留原浅色白色 / 深色兜底色，在该底色之上叠加柔光玻璃；导航材质模糊半径调至 32dp，减少滚动时背景快速移动造成的闪烁。Android 15（API 35）以下的 Material 降级导航保持不变。公告正文沿用 Debug 上一版，仅同步头部版本号。回归校验为 18 个 Flutter 测试、7 个 Rust 测试通过，Go 服务端构建通过，静态分析保留 5 条基线 info。
- BETA 22.0.1（versionCode 22）：控制页、分享页与“我的”页为悬浮玻璃导航加大滚动终点预留；恢复导航选中图标自动切换为主色蓝色高亮；接入导航背景采样 backdrop，按 `flutter_miuix` OS4 玻璃材质补齐柔光玻璃底栏；删除公告内开发阶段不稳定提示段；后端源码保留在私有 Debug 仓库，未回退。Android 15（API 35）以下的 Material 降级导航保持不变。公告正文沿用 Debug 上一版，仅同步头部版本号。回归校验为 18 个 Flutter 测试、7 个 Rust 测试通过，Go 服务端构建通过，静态分析保留 5 条基线 info。
- BETA 21.0.1（versionCode 21）：高版本底部导航直接悬浮覆盖在内容层之上，不预留导航底衬；导航图标、间距与选中胶囊高亮沿用 Alpha 版玻璃导航外观；删除开发提示及控制页、登录卡片中的“暂不支持”文案；后端源码保留在私有 Debug 仓库，未回退。Android 15（API 35）以下的 Material 降级导航保持不变。公告正文沿用 Debug 上一版，仅同步头部版本号。回归校验为 18 个 Flutter 测试、7 个 Rust 测试通过，Go 服务端构建通过，静态分析保留 5 条基线 info。
- BETA 20.0.1（versionCode 20）：继续保留原有 Glass 悬浮导航、选中胶囊、图标与文字；清除导航下方额外预留的底衬间距和页面底部重复安全区留白，Android 15（API 35）以下的 Material 降级导航保持不变。公告正文沿用 Debug 上一版，仅同步头部版本号。回归校验为 18 个 Flutter 测试、7 个 Rust 测试通过，Go 服务端构建通过，静态分析保留 5 条基线 info。
- BETA 19.0.1（versionCode 19）：底部导航改回 Scaffold 固定导航槽，移除内容层与导航之间的 Stack 浮层占位和各面板底部预留空白；恢复原有 Glass 悬浮导航与选中胶囊，图标文字及 Android 15（API 35）以下的 Material 降级导航保持不变。回归校验为 18 个 Flutter 测试、7 个 Rust 测试通过，Go 服务端构建通过，静态分析保留 5 条基线 info。
- BETA 18.0.1（versionCode 18）：Android 15（API 35）以下机型自动切换标准 Material 底部导航、侧边导航与纯色面板，规避旧玻璃/悬浮导航在 Android 13 等低版本机型上的显示异常；局域网发现补充 Nearby Wi-Fi 设备权限声明与运行时申请。竖屏控制页、分享页内容超出视口时正常滚动，内容不足时不响应空滑或回弹；横屏控制页、我的页标题随页面滚动，竖屏标题保持固定。回归校验为 18 个 Flutter 测试、7 个 Rust 测试通过，Go 服务端构建通过，静态分析保留 5 条基线 info。
- BETA 17.0.1（versionCode 17）：修复横屏切换标签时分享页纵向空间不足导致的底部溢出；侧边导航改为纯文字标签，避免图标裁切。Go 服务端源码、Dart 中继接入层、账号/会话代码与公开证书继续作为 Flutter assets 打进 Debug APK。回归校验为 5 个 Flutter Widget 测试、7 个 Rust 测试通过，静态分析保留 5 条基线 info。
- BETA 16.0.1（versionCode 16）：保留验证码本地持久化与重启恢复；本次启动手动生成前界面显示星号，生成后的验证码在重启后仍继续显示，直到 10 分钟失效。分享局域网会话改为只按端点 IP:端口与本机身份识别，不再使用验证码握手；验证码配对只保留在控制流程。后端服务端源码、Dart 客户端接入层与公开证书作为 assets 打包进 Debug APK；后端能力仍未在应用界面正式接线，也未部署或完成跨网真机验证。回归校验为 15 个 Flutter 测试、7 个 Rust 测试通过，静态分析保留 7 条基线 info。
- BETA 15.0.1 源码迭代：合并私有 Debug PR #1「后端源码接入 + 设备与消息二级页修复」；纳入 Go 账号 API、会话令牌、设备心跳、设备归属校验、bbolt 存储、管理后台、WebSocket 中继与 Dart 客户端接入层；消息面板改为跟随会话变更刷新，使连接状态、消息列表和输入框可用状态同步更新。后端暂未在应用界面正式接线，也未部署或完成跨网真机验证。
- BETA 14.0.1（versionCode 14）：继承 13.0.1 的整套 UI 校准与既有业务能力，全局文本样式统一去除设备页、消息页与“我的”页残留文字下划线；导航框架、自适应断点、配对握手、聊天文件会话、权限串行队列与 Rust 帧管线保持不变；回归校验为 14 个 Flutter 测试、7 个 Rust 测试通过，静态分析仅保留基线一致的 6 条 info。
- BETA 13.0.1（versionCode 13）：在整套 UI 与图标推翻重做的基础上，按澎湃记 UI 规范与 `flutter_miuix` Skill 完成校准：控件与芯片圆角、导航图标刻度、浅色卡片阴影、玻璃面板无 backdrop 时的语义色降级填充；键盘内边距与消息滚动回顶归入空间类动画。导航框架、自适应断点、配对握手、聊天文件会话、权限串行队列与 Rust 帧管线保持不变；回归校验为 14 个 Flutter 测试、7 个 Rust 测试通过，静态分析仅保留基线一致的 6 条 info。
- BETA 12.0.1（versionCode 12）：整套 UI 与图标推翻重做——设计系统、页面布局、卡片、气泡、输入栏、导航与页面图标及选中/禁用状态视觉重新组织；设备发现、聊天会话、控制占位、分享主页、工作台、“我的”、公告弹窗全覆盖。导航框架、横竖屏/分屏自适应、配对握手、聊天文件会话、权限串行队列与 Rust 帧管线保持不变；修复消息输入框缺少 Material 祖先导致的 FlutterError；公告确认按钮仍关闭点按触感，其他按钮保留默认触感。
- BETA 11.0.1（versionCode 11）：UI 全量精致化重构——字号层级、字重、行高、间距、圆角、卡片阴影/描边与明暗语义色统一收进 `EchoUiSpec`，页面复用同一套视觉 token；设备列表卡片补齐空态等待发现、未配对/局域网、已连接、本机禁用四种状态；消息会话页重写收发分色气泡、文件卡片、传输进度条、时间戳、输入栏与空态；导航与页面图标统一为线性风格，导航框架、自适应适配与既有业务流程保持不变。投屏帧管线向 Rust 下沉：有界帧队列（上限 30、满员丢弃最旧）、帧序号与毫秒时间戳元数据、分片槽位重组与乱序补片、待重组/就绪帧上限与重置淘汰；Dart/平台通道仅保留协议桥接、FFI 封装与 native 缺失时的 Dart 兜底；既有 MethodChannel 名称、JSON 帧头字段、分片 framing 与公开 Dart 类签名保持不变；Rust 侧补充 7 个单元测试。
- BETA 10.0.1：公告弹窗确认按钮关闭点按触感反馈，其余按钮保留默认触感反馈；权限请求进入串行队列，消除 `PermissionHandler.PermissionManager` 并发请求冲突；输入法 inset 监听隔离到独立组件，避免键盘弹起时整页卡片与会话树跟随重建；用户拒绝屏幕采集时静默返回，不弹出问题或日志反馈提示；采集链路补充 MediaProjection 前台服务类型、投影回调注册与原生编解码异常回传，加固授权采集和接收投屏入口的稳定性；页面标题、标签栏与分组卡片间距按 `EchoUiSpec` 与 Miuix 导航规范统一；反馈弹窗的反馈、复制日志、关闭按钮保留。
- BETA 9.0.1：把 UI 规范中 Compose 专属机制用 Flutter 等价复刻到 `lib/ui/echo_ui.dart`：统一 `EchoCard` 卡片层级与明暗主题阴影；`EchoGlassPanel` 作为柔光玻璃操作表面，复用 `flutter_miuix` OS4 玻璃材质、描边和阴影，不重写模糊着色器；抽出 `EchoBubble` 气泡；拆分效果类与空间类动效曲线；聊天消息与局域网设备列表补齐稳定列表 key。消息输入栏改为玻璃面板，README 同步记录本轮已完成项。
- BETA 8.0.1：修复启动阶段 Flutter bindings 初始化 Zone 与 `runApp` 所在 Zone 不一致导致的 Zone mismatch；按小米大屏 UX 体验标准完成平板横屏侧边导航适配，宽屏横屏切换为 Navigation Rail，竖屏与窄分屏保留底部导航；性能优化方面，TCP 分片缓冲解析完成且确有新消息后才刷新界面，局域网网卡广播地址改为缓存复用，消息列表保留上限避免持续增长，设备列表按需构建，并清理未引用的触控注入占位类、未使用 FFI 绑定与账号占位控制器；“我的”页标题固定在顶部并与其他页面对齐，页面卡片区域单独滚动，移除标题与列表底部多余留白；分享会话补齐验证码握手认证（hello/challenge/auth/auth_ok/auth_fail），认证通过前忽略业务帧，已认证连接断开后按指数退避自动重连；文件改为分块流式收发，接收侧先建立占位消息并实时更新收发进度，文件气泡展示传输百分比；投屏码流帧按 JSON 分片头加二进制载荷传输，支持分片重组、乱序补片与帧缓冲上限；本轮接通 MediaProjection 授权 Intent、编码器输出帧回调到已认证局域网 Socket、解码器输出到 Flutter 纹理 Surface，并保留编码/解码 HandlerThread、VirtualDisplay 与纹理注册生命周期；冒烟测试补齐横屏侧边导航与竖屏底部导航视口切换校验。
- 0.0.2.0 / BETA 4.0.1：压缩控制页顶部留白；清除底栏标签残留下划线；修正输入框占位文字与已输入文字重叠；本机端点在分享列表置顶并标注“（本机）”且不可点按；远端端点显示机型；消息收发区分蓝色发出气泡与灰白接收气泡；消息列表随剩余空间自适应并跟随键盘上推；分享与控制建立连接前均需弹窗确认；本机读取机型、Android ID 与可获取的 IMEI 并组合稳定设备标识；验证码与生成时间持久化，后台被杀后 10 分钟内恢复显示，到期自动切换星号遮罩；未被连接时再次生成冷却 15 分钟，被连接导致失效后冷却 2 分钟；后台收到分享文本或文件消息时推送系统通知；Rust 承担底栏位置 EMA 平滑、Peer HashSet 去重与自增消息 ID。
- 0.0.1.9 / BETA 3.0.1：底栏拖拽时胶囊实时跟随手指，新定位前清掉上一次弹簧残留速度，避免长按偶发直接跳到目标；松手归位使用和点按切换一致的弹簧速率，并按落点选中页面；反馈通道返回值按布尔类型解析，避免手动反馈触发类型转换报错；分享会话启动前台服务并持有 Wi-Fi 锁，让局域网分享在后台继续留存；MaterialApp 补齐浅色、深色主题与系统模式适配。
- 0.0.1.8 / BETA 2.0.1：补齐按需权限申请、通知渠道与前台服务骨架、multi-resume 元数据、桌面部件点击入口与 HyperOS 适配核验清单；应用回到前台时重新绑定 UDP 发现端口，避免后台回收 socket 后广播报错。
- 0.0.1.7：切换为 release 构建并配置独立 release keystore；本地路径相关标识统一为 `Qikexing/Xingchenwang/com.qikexing.echotone`；当前 debug 签名不沿用。
- 0.0.1.6：微调玻璃导航底栏的垂直位置并收窄底栏宽度；控制页标题改为“控制设备（暂不支持）”；分享页支持关闭本机分享并恢复初始状态；接入 MiSans，并将标题与验证码字重统一到 SemiBold。
- 0.0.1.5：异常/崩溃运行日志环形缓冲；安卓原生 AlertDialog 反馈弹窗，支持复制日志与分享完整日志；“我的”页提供手动反馈入口。
- 界面统一按 Miuix Skill 的 Flutter `flutter_miuix` 组件规范组织；底栏使用 `MiuixGlassNavigationBar` 玻璃悬浮导航组件，带选中指示胶囊。

## 字体说明
- 应用内置 Xiaomi HyperOS 官方 MiSans 的 Regular、Medium、Semibold 三个字重，字体来源：https://hyperos.mi.com/font/ 。
- 官方许可协议与版权声明随字体副本一并保留；未对字体字形或字体组件进行改编。

## 后续版本计划
- 分享页消息输入框的输入法弹起高度、窗口尺寸变化和边距适配，按 HyperOS 文档与真机复核。
- 系统级 ANR / 原生卡死信号需在真机 ROM 侧继续观察；Flutter 侧当前承接未捕获异常日志与手动反馈入口。

## 未完成
- 编码—传输—解码—渲染闭环已接入原生桥接；剩余真机投屏帧率、聊天文件传输稳定性与触控延迟实测。
- HyperOS 真机上的窗口尺寸、状态栏通知、桌面部件点击跳转复核。
