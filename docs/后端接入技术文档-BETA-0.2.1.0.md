# EchoTone 前端 BETA-0.2.1.0 后端接入技术文档

- 前端版本：`BETA-0.2.1.0-270103.0.1` / `versionCode 210`
- 前端代码基线：公开仓 `1ef4b0f` / 私有仓 `dea61c6`（2027-01-03）
- 适用日期：2027-01-03
- 范围：问题反馈记录、系统通知（软件内通知）、系统通知提醒/推送、官方公告、近期更新、注册协议、连接记录账号留存、版本自动检测时序。
- 本文档描述前端已实现的接口契约和交互行为；后端尚未实现的接口需要按本文补齐。

## 1. 通用约定

- API 前缀：`https://echotone.xingchenwang.cn/api/v1`。
- 认证：需要账号的接口使用 `Authorization: Bearer <token>`；管理接口沿用现有后台认证。
- 请求和响应均为 JSON。成功响应必须是 JSON 对象（不能是裸数组）；列表放在 `items`（或文档中列出的兼容键）内。
- 错误响应沿用现有格式：`{"error": "可以展示给用户的中文错误"}`。
- 时间建议使用 ISO 8601（例如 `2027-01-03T04:30:00Z`）；前端也兼容毫秒/秒级时间戳。
- 前端的未读通知轮询间隔为 30 秒，只在后端账号登录且应用在前台运行时执行。
- 前端在接口未部署或网络失败时的兜底行为：
  - 反馈记录、系统通知：显示空状态/错误重试；
  - 官方公告、近期更新：使用应用内置的旧公告内容临时展示；
  - 注册协议：继续展示内置协议正文；没有版本号时不会弹出更新确认；
  - 连接记录：不回退到旧版全局缓存；本地账号默认不保留，后端账号登录后从服务端恢复。

## 2. 问题反馈记录与处理进度

### 2.1 记录列表

`GET /feedback/reports`（需要账号 token）

响应示例：

```json
{
  "items": [
    {
      "id": "fb_123",
      "categoryName": "应用卡顿问题",
      "description": "切换页面时掉帧",
      "problemTime": "2027-01-02 20:10",
      "status": "processing",
      "statusLabel": "处理中",
      "progressNote": "已记录，正在排查触发的页面",
      "createdAt": "2027-01-02T12:10:00Z",
      "updatedAt": "2027-01-03T04:20:00Z",
      "unread": true,
      "replies": [
        {
          "id": "fr_001",
          "content": "感谢反馈，已记录该问题，处理进展会继续更新。",
          "authorName": "EchoTone 官方",
          "createdAt": "2027-01-03T04:20:00Z"
        }
      ]
    }
  ],
  "unreadCount": 1
}
```

字段说明：

- `replies` 是**官方回复的独立列表**，不能把回复塞进“备注”字段；它对应后台独立的回复记录。
- `progressNote`（也兼容 `progress`、`latestProgress`）是处理进展附注，前端显示在状态标签之后；可以留空。
- `status` 建议值及前端显示：
  - `pending` / `待处理`
  - `processing` / `处理中`
  - `resolved` / `已解决`
  - `ignored` / **`暂不处理`**（禁止再向用户显示“已忽略”）
- 前端会把后台旧标签“已忽略”兼容显示为“暂不处理”；后台新数据请直接使用 `暂不处理`。
- `unread` 表示这条反馈是否有未读进展。产生新进展/回复时置为 true；在反馈记录页批量标记已读后置为 false。
- `statusLabel` 可由后台下发；为空时前端按 `status` 自动映射。
- 列表默认按更新时间倒序；响应中必须包含 `unreadCount`，用于设置页“查看反馈记录”按钮红点。

### 2.2 标记反馈已读

`POST /feedback/reports/read`（需要账号 token）

```json
{"ids": ["fb_123"]}
```

响应：

```json
{"unreadCount": 0}
```

- 前端进入反馈记录页时，会把当前列表中 `unread=true` 的反馈 id 提交。
- 后台应将这些反馈的未读状态清零；关联的系统通知是否同时已读由后台按自己的通知模型处理。
- 响应 `unreadCount` 会直接更新前端红点。

### 2.3 后台处理进度与回复（建议实现）

建议在现有反馈后台增加以下动作接口（路径可按后台风格调整，但语义必须保留）：

`POST /admin/api/feedback/reports/{id}/progress`

```json
{
  "status": "resolved",
  "statusLabel": "已解决",
  "progressNote": "已修复并随下个版本发布",
  "reply": "问题已修复，感谢您的反馈。"
}
```

约束：

- `progressNote` 只放进度说明，**不要用“备注”字段承载官方回复**。
- `reply` 非空时必须在独立的回复表新增一条回复记录，并出现在列表的 `replies` 数组里。
- 回复和进展应在一次后台提交中保存（事务）；不能只保存进展而丢掉回复。
- 进展或回复保存成功后：
  1. 更新该反馈的 `updatedAt` 和 `unread=true`；
  2. 为该用户创建一条系统通知（软件内通知）；
  3. 按第 4 节的配置发送手机系统推送；
  4. 通知点击路径使用 `/feedback/records`，通知标题/正文可包含反馈分类和最新进展摘要。
- “暂不处理”仍应给用户通知，状态文案必须是“暂不处理”，不能显示为“已忽略”。
- 如果一次提交同时包含进展和回复，可以生成一条合并通知，也可以分别生成；前端都会从 `/notifications` 读取。

### 2.4 建议数据表

```sql
-- 现有 feedback_reports 表应补字段（如果尚未存在）
ALTER TABLE feedback_reports ADD COLUMN IF NOT EXISTS status TEXT NOT NULL DEFAULT 'pending';
ALTER TABLE feedback_reports ADD COLUMN IF NOT EXISTS progress_note TEXT NOT NULL DEFAULT '';
ALTER TABLE feedback_reports ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT now();
ALTER TABLE feedback_reports ADD COLUMN IF NOT EXISTS user_read_at TIMESTAMPTZ;

CREATE TABLE IF NOT EXISTS feedback_replies (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  report_id UUID NOT NULL REFERENCES feedback_reports(id) ON DELETE CASCADE,
  author_id UUID,
  author_name TEXT NOT NULL DEFAULT 'EchoTone 官方',
  content TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
```

## 3. 系统通知（软件内通知）

### 3.1 列表

`GET /notifications`（需要账号 token）

```json
{
  "items": [
    {
      "id": "ntf_100",
      "title": "反馈有新进展",
      "body": "您提交的“应用卡顿问题”已解决。",
      "pagePath": "/feedback/records",
      "pushTitle": "反馈有新进展",
      "pushBody": "您提交的“应用卡顿问题”已解决。",
      "createdAt": "2027-01-03T04:20:00Z",
      "unread": true
    }
  ],
  "unreadCount": 1
}
```

- `pagePath` 是用户点击后要打开的页面路径；字段名兼容 `routePath`、`route`、`path`、`link`，推荐统一用 `pagePath`。
- 后台配置的页面路径只应使用第 8 节列出的支持路径。
- `pushTitle`/`pushBody`（也可嵌套在 `push` 对象内）是后台配置的手机系统通知文案；前端在前台轮询生成手机系统提醒时优先使用它们，未配置时回退到 `title`/`body`。
- 列表按发布时间倒序；建议最多返回最近 100 条，未读项排在前面或在列表中有未读标识。
- 前端“我的”页“系统通知”入口红点使用 `unreadCount`；系统通知页中每条未读也有红点。

### 3.2 标记已读

`POST /notifications/read`（需要账号 token）

全量已读：

```json
{"all": true}
```

指定已读：

```json
{"ids": ["ntf_100"]}
```

响应：`{"unreadCount": 0}`。

- 前端打开系统通知页后会请求全量已读；返回值用于清除“我的”页红点。

### 3.3 后台发布系统通知

建议后台接口：`POST /admin/api/notifications`

```json
{
  "title": "官方公告更新",
  "body": "EchoTone 官方公告已更新，点击查看。",
  "pagePath": "/official-announcements",
  "pushTitle": "官方公告更新",
  "pushBody": "EchoTone 官方公告已更新，点击查看。",
  "audience": "all",
  "scheduledAt": null
}
```

- `title` / `body`：软件内系统通知显示和列表保存的内容。
- `pushTitle` / `pushBody`：手机系统通知/推送显示的标题和正文，**必须在配置系统通知时一并配置**。
- `pagePath`：用户点击后的跳转路径。
- 发布时应立即（或按 `scheduledAt`）完成：写入通知记录 → 向目标用户的设备发送系统推送，两条渠道使用同一通知 id 避免重复；客户端再通过轮询读取软件内列表。
- 建议支持 `audience` 为 `all` 或具体用户 id；用户删除后通知关联应级联清理。
- 系统通知必须支持后台配置/发布，前端没有写死任何通知内容。

### 3.4 系统通知提醒/推送

这里有两个不同层次，后端都要支持：

1. **软件内通知**：`GET /notifications` 返回的数据，在“系统通知”二级页展示，带红点；
2. **手机系统通知提醒/推送**：由后端推送或前端轮询后调用 Android 本地通知。

前端当前已实现：

- 30 秒前台轮询 `/notifications`，发现新的未读通知时调用原生系统通知渠道 `echotone_system_notifications`；
- 通知标题/正文使用接口的 `title`/`body`；点击通知携带 `pagePath`，由原生 `open_route` extra 回传给 Flutter 并跳转；
- Android 13+ 若尚未授予 `POST_NOTIFICATIONS`，原生在需要展示系统通知时请求权限，同意后补发当前等待的通知；
- 应用首次加载时只记录已有未读为基线，不会把历史文件全部重复弹出。

后端仍需实现真正的**后台/被杀应用推送**：

- 选择推送通道（FCM、APNs 或国内厂商推送），在后台把 `pushTitle`/`pushBody` 和通知 id、`pagePath` 一起下发；
- 当前 Android 客户端还没有接入第三方推送 SDK，也没有设备 push token 上报接口，因此应用被杀后无法仅靠当前轮询收到推送。
- 建议后续新增 `POST /api/v1/me/push-tokens` 和 `DELETE /api/v1/me/push-tokens`，前端接入推送 SDK 后上报 token；后台把 token 与账号、设备关联后发送。字段可约定为 `{provider, token, deviceId, platform, appVersion}`。
- 在该 SDK 接入完成前，当前前端只能保证应用处于前台时的轮询+本地系统通知提醒；后台不要假设没有任何 push token 也能在应用退出后送达。

## 4. 官方公告与近期更新

### 4.1 官方公告列表

`GET /official-announcements`（可公开，带 token 时按账号可附加已读信息；当前前端不要求已读字段）

```json
{
  "items": [
    {
      "id": "ann_001",
      "title": "EchoTone 官方公告",
      "body": "公告正文……",
      "publishedAt": "2027-01-03T04:00:00Z"
    }
  ]
}
```

- 一条公告对应前端一张卡片；按 `publishedAt` 倒序。
- 正文可为多行纯文本；前端原样展示，不做编辑。
- 没有数据时返回空数组；接口未接入时前端暂时展示内置旧公告并标注兜底。

### 4.2 后台提交官方公告并同时配置通知/推送

建议后台接口：`POST /admin/api/official-announcements`

```json
{
  "title": "EchoTone 官方公告",
  "body": "公告正文……",
  "publishedAt": "2027-01-03T04:00:00Z",
  "notification": {
    "enabled": true,
    "title": "官方公告更新",
    "body": "EchoTone 官方公告已更新，点击查看。",
    "pushTitle": "官方公告更新",
    "pushBody": "EchoTone 官方公告已更新，点击查看。",
    "pagePath": "/official-announcements"
  }
}
```

- 公告保存、系统通知创建、手机推送应在后台同一次发布动作中完成（事务/可靠任务）；用户点通知可直接跳到官方公告列表。
- `notification.enabled=false` 时只发布公告，不创建通知/不推送。
- 其他后台能力（编辑、下线、删除）可自行扩展；前端只读取有效公告列表。
- 前端设置页入口名称为“官方公告”，副标题“查看最新官方公告”，无按钮，整卡可点进入二级页。

### 4.3 近期更新

`GET /app/update-notes?limit=3`（可公开）

```json
{
  "items": [
    {
      "id": "upd_003",
      "versionName": "BETA-0.2.1.0-270103.0.1",
      "title": "近期更新",
      "body": "更新说明……",
      "publishedAt": "2027-01-03T04:00:00Z"
    }
  ]
}
```

- 后台在每次版本更新推送时填写更新说明；前端只取最近 3 条（`limit=3`）。
- 设置页“版本检测”卡片的检测按钮下方新增“查看近期更新”按钮，进入“近期更新”二级页。
- 原来的“更新公告/查看公告内容”入口已改为“官方公告”入口；旧启动更新公告弹窗仍作为版本发布公告保留，与本列表独立。
- 若接口不可用，前端暂时展示内置旧公告并标注本地兜底。

## 5. 注册协议后端化

### 5.1 读取当前协议

`GET /agreements/registration`（可公开）

```json
{
  "version": "2027-01-03",
  "title": "EchoTone用户注册协议",
  "updatedAt": "2027-01-03T00:00:00Z",
  "sections": [
    {"title": "一、协议范围", "items": ["1.1 ……"]}
  ],
  "content": ""
}
```

- `version` 是协议版本标识，后端每次修改正文都必须更换该版本（推荐日期或递增字符串）。
- 前端优先使用 `sections`（按章节标题+条目）渲染；没有章节时使用 `content` 整段正文；两者都为空时显示内置协议。
- 注册流程的协议阅读页会实时使用该接口；接口不可用时继续使用内置协议，不阻塞注册。

### 5.2 用户同意协议

`POST /agreements/registration/accept`（需要账号 token）

```json
{"version": "2027-01-03"}
```

- 前端会在用户进入“我的”页时比较本地已接受版本和接口 `version`。
- 版本不同（或本地没有记录）时弹出“注册协议更新”询问；
  - 点“同意”：保存本地版本并尽力调用本接口；
  - 点“不同意”：自动退出当前账号。
- 只有后端账号会触发该逻辑；本地演示账号不触发。
- 建议后台记录每个用户已同意的协议版本，用于后台审计；前端本地版本用于即时判断。
- 后台修改正文时必须同时递增 `version`，否则用户不会收到重新确认提示。
- 协议修改接口建议：`PUT /admin/api/agreements/registration`，保存版本、标题、章节/正文、更新时间。

## 6. 连接记录与账号留存

### 6.1 留存设置

`GET /me/connection-record-retention`（需要账号 token）

```json
{"enabled": true}
```

`POST /me/connection-record-retention`（需要账号 token）

```json
{"enabled": false}
```

- 服务端用户默认 `enabled=true`；用户关闭后持久化。
- 前端规则：
  - 无账号或本地测试账号：默认关闭，且不写入本地局域网连接记录；
  - 登录后端账号：默认开启，读取服务端 `enabled`；
  - 关闭时：清空本地缓存、停止上传；
  - 开启时：重新拉取服务端记录到本地；
  - 退出登录：清空本地缓存（AccountController 已执行，服务也会在账号变化时清理）。
- 后台用户详情/列表必须显示“用户已关闭连接记录留存”标识（当 `enabled=false`）；前端设置页也会显示开关状态。

### 6.2 连接记录列表

`GET /connection-records?limit=200`（需要账号 token）

```json
{
  "items": [
    {
      "id": "20270103000000_192.168.1.8_outgoing",
      "peerName": "Windows设备",
      "host": "192.168.1.8",
      "port": 47831,
      "source": "lan",
      "direction": "outgoing",
      "connectedAt": "2027-01-03T00:00:00Z"
    }
  ]
}
```

### 6.3 上传连接记录

`POST /connection-records`（需要账号 token）

```json
{
  "id": "20270103000000_192.168.1.8_outgoing",
  "peerName": "Windows设备",
  "host": "192.168.1.8",
  "port": 47831,
  "source": "lan",
  "direction": "outgoing",
  "connectedAt": "2027-01-03T00:00:00Z",
  "deviceModel": "Xiaomi 2510DPC44G",
  "platform": "android"
}
```

约定：

- `id` 是前端生成的幂等键；后端按 `id` upsert（同一账号下），避免重试重复记录。
- `source`：`lan`（局域网设备）、`friend`（好友连接）是前端当前可展示的既有类型；后端可以新增其他类型，但前端会忽略并只展示 `lan`/`friend`，其他类型仅后台可见。
- `direction`：`incoming`（对方接入本机）/ `outgoing`（本机连接对方）。
- 记录绑定账号；退出后再次登录时前端将拉取并恢复；后台可按账号查看使用情况、设备型号（可从记录里的 `deviceModel` 或 devices 表取得）。
- 用户关闭留存时不再上传；后台应停止读取/展示新记录并显示“用户已关闭连接记录留存”。是否保留后台历史数据由后台策略决定。
- 上传失败时前端会保留本地记录，在下一次登录/恢复时补传；后台需保证幂等。
- 建议后台表：`connection_records`（user_id、client_record_id、peer_name、host、port、source、direction、connected_at、device_model、platform）及用户字段 `keep_connection_history BOOLEAN DEFAULT true`。

## 7. 版本自动检测时序

- 前端已移除进入“我的”页时的立即检测，改为应用启动后 10 秒再调用现有 `GET /app/release`；检测到更新再弹升级对话框。
- `GET /app/release` 的响应结构不需要改变。
- 后端如果还有主动下发升级提示/系统通知的通道，也必须避免在应用刚进入时立刻弹窗；建议至少延迟到进入软件 10 秒后，或只通过系统通知下发由用户点击。
- 目标：进入软件时不要同时出现更新公告、版本升级等多个弹窗。

## 8. 系统通知页面路径

前端目前支持的后端配置页面路径：

| 页面路径 | 打开的页面 |
| --- | --- |
| `/notifications` 或 `/system-notifications` | 系统通知列表 |
| `/feedback/records` 或 `/feedback-history` | 反馈记录 |
| `/feedback` | 问题反馈入口 |
| `/official-announcements` | 官方公告 |
| `/recent-updates` 或 `/app/updates` | 近期更新 |
| `/settings` | 设置 |
| `/connection-records` 或 `/share-history` | 连接记录 |

- 前端会去掉路径中的查询参数再匹配；需要定位到具体条目的页面（例如某一条公告）目前没有单独支持，后续可扩展。
- 未知路径会进入兜底页“该页面暂不可用”，不会崩溃；后台配置时请只使用上表路径。
- 点击系统通知跳转时，前端会先进入对应页面；从系统通知页点击后也会使用同一路径映射。

## 9. 前端实现与验收对照

已完成的前端改动：

- 设置 → 问题反馈卡片下方新增“查看反馈记录”；记录页展示处理进度、`暂不处理`、单独官方回复和未读红点。
- “我的”页原“好友”入口替换为“系统通知”；好友内容移到分享页原“远程”标签位置，远程内容排在好友下方。
- “我的”页“分享记录”更名为“连接记录”；连接记录支持服务端上传/恢复、账号留存开关和退出清理。
- 设置页顶部新增“低Android版本兼容模式”与“悬浮导航栏”开关；Android 9 及以下强制兼容；兼容模式下关闭新动画、弹窗转为原生转场、隐藏悬浮栏/预测性返回设置、悬浮底栏改经典导航。
- 设置页新增“保留局域网连接记录”开关。
- 设置页“更新公告”改为“官方公告”入口；版本检测按钮下方新增“查看近期更新”。
- 新增官方公告/近期更新/系统通知/反馈记录页面；版本自动检测改为启动后 10 秒。
- 顶部标签栏选中胶囊平滑切换、内容按方向横滑；页面滚动到顶部/底部增加回弹。

建议后端验收顺序：

1. 先实现反馈列表、处理进度/回复、通知列表和标记已读（前端打开页面即可验证）。
2. 实现后台通知发布接口与推送通道；在应用前台看到新通知后，系统通知出现、红点出现、点击跳到配置路径。
3. 实现官方公告、近期更新、协议接口及后台编辑。
4. 实现连接记录留存设置与 records CRUD，验证登录恢复、退出清空、关闭留存后后台上报“用户已关闭连接记录留存”。
5. 最后与客户端联调后台推送；当前客户端仅在应用运行时轮询，应用被杀后的真正推送还需接入推送 SDK 和 token 上报，双方需另行排期。

## 10. 真实推送的后续配合

为保证后台文档可直接实施，先固定契约：

- 如果采用 FCM：后端发送 notification/data 消息，`data` 至少包含 `notificationId`、`pagePath`、`title`、`body`；点击行为由客户端打开对应路径；
- 如果采用国内厂商推送：后台把同样的字段映射到厂商 payload；
- 需要客户端后续实现：推送 SDK 初始化、通知权限、token 获取与 `POST /api/v1/me/push-tokens` 上报、退登时注销 token、收到推送后写入本地通知/更新红点；
- 后端应保留 `pushTitle`/`pushBody`/`pagePath` 作为配置项，不要在前端或后台硬编码通用文案。

## 11. 接口汇总

| 方法 | 路径 | 认证 | 用途 |
| --- | --- | --- | --- |
| GET | `/feedback/reports` | 账号 | 反馈记录、进度、官方回复、未读数 |
| POST | `/feedback/reports/read` | 账号 | 标记反馈已读 |
| GET | `/notifications` | 账号 | 系统通知列表与未读数 |
| POST | `/notifications/read` | 账号 | 系统通知全部/指定已读 |
| GET | `/official-announcements` | 可选 | 官方公告列表 |
| GET | `/app/update-notes?limit=3` | 可选 | 最近三条更新说明 |
| GET | `/agreements/registration` | 可选 | 当前注册协议版本与内容 |
| POST | `/agreements/registration/accept` | 账号 | 记录同意协议版本 |
| GET | `/me/connection-record-retention` | 账号 | 读取连接记录留存开关 |
| POST | `/me/connection-record-retention` | 账号 | 设置连接记录留存开关 |
| GET | `/connection-records?limit=200` | 账号 | 读取账号连接记录 |
| POST | `/connection-records` | 账号 | 幂等上传连接记录 |
| GET | `/app/release` | 现有 | 版本检测（前端在启动 10 秒后调用） |
| POST | `/feedback/reports` | 账号 | 现有反馈提交接口，保持不变 |

管理端建议接口：

| 方法 | 路径 | 用途 |
| --- | --- | --- |
| POST | `/admin/api/feedback/reports/{id}/progress` | 进度 + 独立回复 + 生成通知/推送 |
| POST | `/admin/api/notifications` | 发布软件内系统通知并配置推送 |
| POST | `/admin/api/official-announcements` | 发布官方公告，可同时配置通知/推送 |
| POST | `/admin/api/app/update-notes` | 发布版本更新说明 |
| PUT | `/admin/api/agreements/registration` | 调整注册协议并更新版本号 |

## 12. 安全与实现注意

- `/feedback/reports`、`/notifications`、`/connection-records`、`/me/connection-record-retention` 必须校验账号归属，不能只按前端传来的 id 查询。
- 后台发布通知、公告、协议、更新说明、反馈进展均需管理员权限；建议写审计日志。
- 涉及反馈日志/连接记录的内容禁止写入服务端日志正文；日志只记录 id、用户、状态和错误。
- 所有推送内容来自后台配置；不要在前端使用未经接口返回的固定通知正文。
- 官方公告和系统通知需要幂等发布（后台重复点击不应产生重复通知和重复推送）。
- 版本检测不是后台在应用启动时主动弹出多个对话框的替代品；请在客户端 10 秒检查与后台提示之间做去重。

以上为前端 BETA-0.2.1.0 对应需要后端适配的完整功能契约。