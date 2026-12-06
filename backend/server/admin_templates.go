package main

// adminTemplates 是后台控制台的全部页面模板（登录 + 布局 + 六个业务页）。
const adminTemplates = `
{{define "login"}}<!doctype html>
<html lang="zh-CN"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>登录 · EchoTone 控制台</title>
<style>
:root{--bg:#0a0f1c;--panel:#111a2e;--line:#1e2a44;--ink:#e6ecff;--muted:#8494b8;--accent:#4f8cff;--bad:#f87171}
*{box-sizing:border-box}
body{margin:0;min-height:100vh;display:grid;place-items:center;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI","PingFang SC","Microsoft YaHei",sans-serif;background:radial-gradient(1200px 600px at 20% -10%,#16264d 0%,transparent 60%),var(--bg);color:var(--ink)}
form{width:min(380px,92vw);background:var(--panel);border:1px solid var(--line);border-radius:16px;padding:28px}
h1{margin:0 0 4px;font-size:20px}
p.sub{margin:0 0 22px;color:var(--muted);font-size:13px}
label{display:block;font-size:12px;color:var(--muted);margin:14px 0 6px}
input{width:100%;padding:11px 12px;border-radius:10px;border:1px solid var(--line);background:#0c1426;color:var(--ink);font-size:14px;outline:none}
input:focus{border-color:var(--accent)}
button{width:100%;margin-top:22px;padding:11px;border-radius:10px;border:0;background:var(--accent);color:#fff;font-size:14px;font-weight:600;cursor:pointer}
.err{margin-top:14px;color:var(--bad);font-size:13px;min-height:18px}
</style></head><body>
<form method="post" action="login">
<h1>EchoTone 控制台</h1>
<p class="sub">账号与中继服务 · 管理入口</p>
<label>管理员</label><input name="user" autocomplete="username" required autofocus>
<label>密码</label><input name="pass" type="password" autocomplete="current-password" required>
<button type="submit">登录</button>
<div class="err">{{.Error}}</div>
</form>
</body></html>{{end}}

{{define "layout"}}<!doctype html>
<html lang="zh-CN"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>{{.Title}} · EchoTone 控制台</title>
<style>
:root{--bg:#0a0f1c;--panel:#111a2e;--panel2:#0d1526;--line:#1e2a44;--ink:#e6ecff;--muted:#8494b8;--accent:#4f8cff;--ok:#34d399;--warn:#fbbf24;--bad:#f87171}
*{box-sizing:border-box}
body{margin:0;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI","PingFang SC","Microsoft YaHei",sans-serif;background:var(--bg);color:var(--ink)}
.app{display:grid;grid-template-columns:220px 1fr;min-height:100vh}
aside{background:var(--panel2);border-right:1px solid var(--line);padding:20px 14px;display:flex;flex-direction:column;gap:18px}
.brand{font-size:17px;font-weight:700;letter-spacing:.4px;padding:0 8px}
.brand span{display:block;font-size:11px;color:var(--muted);font-weight:500;margin-top:3px;letter-spacing:1px}
nav{display:flex;flex-direction:column;gap:4px}
nav a{color:var(--muted);text-decoration:none;font-size:14px;padding:9px 10px;border-radius:10px}
nav a:hover{background:#14203a;color:var(--ink)}
nav a.on{background:#17264a;color:#fff;font-weight:600}
aside .foot{margin-top:auto;display:flex;flex-direction:column;gap:8px;padding:0 8px}
main{padding:24px 26px 40px;max-width:1240px}
header.top{display:flex;align-items:baseline;justify-content:space-between;gap:16px;margin-bottom:20px;flex-wrap:wrap}
h1{font-size:21px;margin:0}
h2{font-size:15px;margin:26px 0 12px;color:var(--muted);font-weight:600}
.muted{color:var(--muted);font-size:12px}
.grid{display:grid;gap:14px}
.kpis{grid-template-columns:repeat(auto-fit,minmax(150px,1fr))}
.two{grid-template-columns:repeat(auto-fit,minmax(320px,1fr))}
.card{background:var(--panel);border:1px solid var(--line);border-radius:14px;padding:16px 18px}
.card .k{color:var(--muted);font-size:12px}
.card .v{font-size:26px;font-weight:700;margin-top:6px;font-variant-numeric:tabular-nums}
.card-h{display:flex;justify-content:space-between;align-items:center;font-size:13px;color:var(--muted);margin-bottom:10px}
.card-h b{color:var(--ink);font-size:14px}
table{width:100%;border-collapse:collapse;font-size:13px}
th,td{padding:10px 12px;border-bottom:1px solid var(--line);text-align:left;vertical-align:middle}
th{color:var(--muted);font-weight:600;font-size:12px;background:var(--panel2)}
tr:last-child td{border-bottom:none}
.wrap{background:var(--panel);border:1px solid var(--line);border-radius:14px;overflow:auto}
.tag{display:inline-block;padding:2px 9px;border-radius:999px;font-size:11px;font-weight:600}
.ok{background:rgba(52,211,153,.14);color:var(--ok)}
.off{background:rgba(132,148,184,.14);color:var(--muted)}
.bad{background:rgba(248,113,113,.14);color:var(--bad)}
.warn{background:rgba(251,191,36,.14);color:var(--warn)}
button{border:1px solid var(--line);background:#14203a;color:var(--ink);border-radius:8px;padding:6px 10px;font-size:12px;cursor:pointer}
button:hover{border-color:var(--accent)}
button.danger{color:var(--bad);border-color:rgba(248,113,113,.35)}
button.ghost{background:transparent}
button.link{background:none;border:none;color:var(--accent);padding:0}
form.inline{display:inline}
code{background:#0c1426;border:1px solid var(--line);padding:2px 6px;border-radius:6px;font-size:12px}
.bar{height:8px;border-radius:999px;background:#0c1426;overflow:hidden;margin:8px 0 12px}
.bar i{display:block;height:100%;background:linear-gradient(90deg,#4f8cff,#34d399)}
.bar.warn i{background:linear-gradient(90deg,#fbbf24,#f87171)}
.row{display:flex;gap:18px;flex-wrap:wrap}
.mini{display:flex;flex-direction:column;gap:3px;font-size:12px;color:var(--muted)}
.mini b{color:var(--ink);font-size:13px;font-variant-numeric:tabular-nums}
.spark{width:100%;height:78px;display:block}
.axis{display:flex;justify-content:space-between;color:var(--muted);font-size:11px;margin-top:6px}
input[type=search],input[type=text],input[type=password],select{background:#0c1426;border:1px solid var(--line);color:var(--ink);border-radius:8px;padding:7px 10px;font-size:13px;outline:none}
input:focus,select:focus{border-color:var(--accent)}
.toolbar{display:flex;gap:10px;align-items:center;margin-bottom:12px;flex-wrap:wrap}
.empty{padding:26px;text-align:center;color:var(--muted);font-size:13px}
@media (max-width:860px){.app{grid-template-columns:1fr}aside{flex-direction:row;align-items:center;flex-wrap:wrap}aside .foot{margin-top:0}}
</style></head><body>
<div class="app">
<aside>
  <div class="brand">EchoTone<span>账号与中继控制台</span></div>
  <nav>
    <a href="./" class="{{if eq .Page "dashboard"}}on{{end}}">概览</a>
    <a href="users" class="{{if eq .Page "users"}}on{{end}}">用户</a>
    <a href="devices" class="{{if eq .Page "devices"}}on{{end}}">设备</a>
    <a href="relay" class="{{if eq .Page "relay"}}on{{end}}">中继</a>
    <a href="audit" class="{{if eq .Page "audit"}}on{{end}}">审计</a>
    <a href="system" class="{{if eq .Page "system"}}on{{end}}">系统</a>
  </nav>
  <div class="foot">
    <div class="muted">管理员：{{.Admin}}</div>
    <form method="post" action="logout"><button class="ghost" type="submit">退出登录</button></form>
  </div>
</aside>
<main>
<header class="top"><h1>{{.Title}}</h1><div class="muted">EchoTone 服务 v{{.Version}} · 每 5 秒自动刷新</div></header>

{{if eq .Page "dashboard"}}
<div class="grid kpis">
  <div class="card"><div class="k">注册用户</div><div class="v" data-stat="users">{{.Data.users}}</div></div>
  <div class="card"><div class="k">登记设备</div><div class="v" data-stat="devices">{{.Data.devices}}</div></div>
  <div class="card"><div class="k">在线设备</div><div class="v" data-stat="online">{{.Data.online}}</div></div>
  <div class="card"><div class="k">中继待命</div><div class="v" data-stat="relayReady">{{.Data.relayReady}}</div></div>
  <div class="card"><div class="k">中继房间</div><div class="v" data-stat="rooms">{{.Data.rooms}}</div></div>
  <div class="card"><div class="k">有效会话</div><div class="v" data-stat="sessions">{{.Data.sessions}}</div></div>
  <div class="card"><div class="k">累计请求</div><div class="v" data-stat="requests">{{.Data.counters.requests}}</div></div>
  <div class="card"><div class="k">运行时长</div><div class="v">{{dur .Data.uptime}}</div></div>
</div>

<div class="grid two" style="margin-top:14px">
  <div class="card">
    <div class="card-h"><span>最近 24 小时请求量</span><b>{{sum .Stats "requests"}}</b></div>
    {{sparkline (series .Stats "requests") 520 78 "#4f8cff"}}
    <div class="axis"><span>24 小时前</span><span>现在</span></div>
  </div>
  <div class="card">
    <div class="card-h"><span>最近 24 小时登录 / 注册</span><b>{{sum .Stats "logins"}} / {{sum .Stats "registrations"}}</b></div>
    {{sparkline (series .Stats "logins") 520 78 "#34d399"}}
    <div class="axis"><span>登录</span><span>失败 {{sum .Stats "loginFails"}} 次</span></div>
  </div>
  <div class="card">
    <div class="card-h"><span>最近 24 小时中继流量</span><b>{{bytes (sum .Stats "relayBytes")}}</b></div>
    {{sparkline (series .Stats "relayBytes") 520 78 "#fbbf24"}}
    <div class="axis"><span>中继会话 {{sum .Stats "relaySessions"}} 次</span><span>拒绝 {{.Data.counters.relayRejects}} 次</span></div>
  </div>
  <div class="card">
    <div class="card-h"><span>本机负载</span><b id="host-cpu">{{pctf .Data.host.CPUPercent}}%</b></div>
    <div class="bar"><i id="bar-cpu" style="width:{{pctf .Data.host.CPUPercent}}%"></i></div>
    <div class="row">
      <div class="mini"><span>内存</span><b id="host-mem">{{ubytes .Data.host.MemUsed}} / {{ubytes .Data.host.MemTotal}}</b></div>
      <div class="mini"><span>负载</span><b id="host-load">{{pctf .Data.host.Load1}} {{pctf .Data.host.Load5}} {{pctf .Data.host.Load15}}</b></div>
      <div class="mini"><span>网络</span><b id="host-net">↓ {{ubytes .Data.host.NetRx}}/s ↑ {{ubytes .Data.host.NetTx}}/s</b></div>
    </div>
  </div>
</div>

<h2>最近审计</h2>
<div class="wrap"><table>
<tr><th>时间</th><th>动作</th><th>操作者</th><th>对象</th><th>结果</th><th>来源</th></tr>
{{range .Audit}}<tr>
<td class="muted">{{fmtTime (div .At 1000)}}</td><td><code>{{.Action}}</code></td><td>{{.Actor}}</td><td>{{short .Target 24}}</td>
<td>{{if eq .Result "ok"}}<span class="tag ok">成功</span>{{else if eq .Result "denied"}}<span class="tag warn">拒绝</span>{{else}}<span class="tag bad">失败</span>{{end}}</td>
<td class="muted">{{.IP}}</td>
</tr>{{else}}<tr><td colspan="6" class="empty">暂无记录</td></tr>{{end}}
</table></div>

<h2>最近注册</h2>
<div class="wrap"><table>
<tr><th>用户名</th><th>昵称</th><th>注册时间</th><th>最后登录</th><th>状态</th></tr>
{{range first8 .Users}}<tr>
<td>{{.Username}}</td><td>{{.Nickname}}</td><td class="muted">{{fmtTime .CreatedAt}}</td>
<td class="muted">{{fmtAgo .LastLoginAt}}</td>
<td>{{if .Disabled}}<span class="tag bad">已禁用</span>{{else}}<span class="tag ok">正常</span>{{end}}</td>
</tr>{{else}}<tr><td colspan="5" class="empty">暂无用户</td></tr>{{end}}
</table></div>
{{end}}

{{if eq .Page "users"}}
<div class="toolbar">
  <input type="search" id="filter" placeholder="搜索用户名 / 昵称 / IP" oninput="filterRows(this.value)">
  <span class="muted">共 {{len .Rows}} 个账号</span>
</div>
<div class="wrap"><table id="rows">
<tr><th>用户名</th><th>昵称</th><th>设备</th><th>在线</th><th>会话</th><th>注册时间</th><th>最后登录</th><th>来源 IP</th><th>状态</th><th>操作</th></tr>
{{range .Rows}}<tr>
<td>{{.User.Username}}</td><td>{{.User.Nickname}}</td><td>{{.Devices}}</td><td>{{.Online}}</td><td>{{.Sessions}}</td>
<td class="muted">{{fmtTime .User.CreatedAt}}</td>
<td class="muted">{{fmtAgo .User.LastLoginAt}}</td>
<td class="muted">{{.User.LastLoginIP}}</td>
<td>{{if .User.Disabled}}<span class="tag bad">已禁用</span>{{else}}<span class="tag ok">正常</span>{{end}}</td>
<td>
<form class="inline" method="post" action="users">
  <input type="hidden" name="csrf" value="{{$.CSRF}}"><input type="hidden" name="id" value="{{.User.ID}}">
  {{if .User.Disabled}}<input type="hidden" name="action" value="enable"><button>恢复</button>
  {{else}}<input type="hidden" name="action" value="disable"><button class="danger">禁用</button>{{end}}
</form>
<form class="inline" method="post" action="users" onsubmit="return promptPassword(this)">
  <input type="hidden" name="csrf" value="{{$.CSRF}}"><input type="hidden" name="id" value="{{.User.ID}}">
  <input type="hidden" name="action" value="reset_password"><input type="hidden" name="password" value="">
  <button>重置密码</button>
</form>
<form class="inline" method="post" action="users" onsubmit="return confirm('清除该账号的全部登录态？')">
  <input type="hidden" name="csrf" value="{{$.CSRF}}"><input type="hidden" name="id" value="{{.User.ID}}">
  <input type="hidden" name="action" value="logout_all"><button>强制下线</button>
</form>
<form class="inline" method="post" action="users" onsubmit="return confirm('删除账号及其设备、会话？不可恢复。')">
  <input type="hidden" name="csrf" value="{{$.CSRF}}"><input type="hidden" name="id" value="{{.User.ID}}">
  <input type="hidden" name="action" value="delete"><button class="danger">删除</button>
</form>
</td></tr>{{else}}<tr><td colspan="10" class="empty">还没有用户</td></tr>{{end}}
</table></div>
{{end}}

{{if eq .Page "devices"}}
<div class="wrap"><table>
<tr><th>设备 ID</th><th>归属账号</th><th>机型</th><th>平台</th><th>名称</th><th>在线</th><th>中继</th><th>最后心跳</th><th></th></tr>
{{range .Rows}}<tr>
<td><code>{{short .Device.ID 22}}</code></td><td>{{.Owner}}</td><td>{{.Device.Model}}</td><td>{{.Device.Platform}}</td><td>{{.Device.Name}}</td>
<td>{{if .Online}}<span class="tag ok">在线</span>{{else}}<span class="tag off">离线</span>{{end}}</td>
<td>{{if .Relay}}<span class="tag ok">待命</span>{{else}}<span class="tag off">—</span>{{end}}</td>
<td class="muted">{{fmtAgo .Device.LastSeen}}</td>
<td><form class="inline" method="post" action="devices" onsubmit="return confirm('删除该设备并清掉它的登录态？')">
<input type="hidden" name="csrf" value="{{$.CSRF}}"><input type="hidden" name="id" value="{{.Device.ID}}"><input type="hidden" name="action" value="delete">
<button class="danger">删除</button></form></td>
</tr>{{else}}<tr><td colspan="9" class="empty">还没有登记设备</td></tr>{{end}}
</table></div>
{{end}}

{{if eq .Page "relay"}}
<div class="grid kpis" style="margin-bottom:14px">
  <div class="card"><div class="k">累计中继会话</div><div class="v">{{.Counters.relaySessions}}</div></div>
  <div class="card"><div class="k">被拒绝连接</div><div class="v">{{.Counters.relayRejects}}</div></div>
  <div class="card"><div class="k">上行流量</div><div class="v">{{bytes .Counters.relayBytesIn}}</div></div>
  <div class="card"><div class="k">下行流量</div><div class="v">{{bytes .Counters.relayBytesOut}}</div></div>
</div>
<div class="wrap"><table>
<tr><th>房间</th><th>状态</th><th>主机设备</th><th>归属账号</th><th>接入设备</th><th>时长</th><th>上行</th><th>下行</th><th></th></tr>
{{range .Rows}}<tr>
<td><code>{{.Room.ID}}</code></td>
<td>{{if eq .Room.State "paired"}}<span class="tag ok">已配对</span>{{else}}<span class="tag warn">等待接入</span>{{end}}</td>
<td><code>{{short .Room.HostDevice 18}}</code></td><td>{{.Owner}}</td>
<td>{{if .Room.ClientDevice}}<code>{{short .Room.ClientDevice 18}}</code>{{else}}<span class="muted">—</span>{{end}}</td>
<td>{{dur .Room.Seconds}}</td><td>{{bytes .Room.BytesIn}}</td><td>{{bytes .Room.BytesOut}}</td>
<td><form class="inline" method="post" action="relay" onsubmit="return confirm('断开该中继房间？')">
<input type="hidden" name="csrf" value="{{$.CSRF}}"><input type="hidden" name="id" value="{{.Room.HostDevice}}"><input type="hidden" name="action" value="kick">
<button class="danger">断开</button></form></td>
</tr>{{else}}<tr><td colspan="9" class="empty">当前没有中继房间</td></tr>{{end}}
</table></div>
{{end}}

{{if eq .Page "audit"}}
<div class="toolbar">
  <form method="get" action="audit" class="inline">
    <input type="text" name="action" value="{{.Filter}}" placeholder="按动作前缀过滤，如 auth.login">
    <button type="submit">筛选</button>
  </form>
  {{if .Filter}}<a class="muted" href="audit">清除筛选</a>{{end}}
</div>
<div class="wrap"><table>
<tr><th>时间</th><th>动作</th><th>操作者</th><th>对象</th><th>结果</th><th>来源 IP</th><th>客户端</th><th>备注</th></tr>
{{range .Entries}}<tr>
<td class="muted">{{fmtTime (div .At 1000)}}</td><td><code>{{.Action}}</code></td><td>{{.Actor}}</td><td>{{short .Target 26}}</td>
<td>{{if eq .Result "ok"}}<span class="tag ok">成功</span>{{else if eq .Result "denied"}}<span class="tag warn">拒绝</span>{{else}}<span class="tag bad">失败</span>{{end}}</td>
<td class="muted">{{.IP}}</td><td class="muted">{{short .UA 40}}</td><td class="muted">{{short .Detail 40}}</td>
</tr>{{else}}<tr><td colspan="8" class="empty">暂无记录</td></tr>{{end}}
</table></div>
{{end}}

{{if eq .Page "system"}}
<div class="grid two">
  <div class="card">
    <div class="card-h"><span>主机</span><b>{{.Host.Host}}</b></div>
    <div class="row">
      <div class="mini"><span>内核</span><b>{{.Host.Kernel}}</b></div>
      <div class="mini"><span>CPU 核数</span><b>{{.Host.Cores}}</b></div>
      <div class="mini"><span>运行时长</span><b>{{dur .Host.Uptime}}</b></div>
    </div>
    <div class="card-h" style="margin-top:14px"><span>CPU</span><b>{{pctf .Host.CPUPercent}}%</b></div>
    <div class="bar"><i style="width:{{pctf .Host.CPUPercent}}%"></i></div>
    <div class="card-h"><span>内存</span><b>{{ubytes .Host.MemUsed}} / {{ubytes .Host.MemTotal}}</b></div>
    <div class="bar"><i style="width:{{pct .Host.MemUsed .Host.MemTotal}}%"></i></div>
    <div class="card-h"><span>Swap</span><b>{{ubytes .Host.SwapUsed}} / {{ubytes .Host.SwapTotal}}</b></div>
    <div class="bar warn"><i style="width:{{pct .Host.SwapUsed .Host.SwapTotal}}%"></i></div>
  </div>
  <div class="card">
    <div class="card-h"><span>磁盘</span><b>{{len .Host.Disks}} 个挂载点</b></div>
    {{range .Host.Disks}}
    <div class="card-h" style="margin-top:10px"><span>{{.Mount}}</span><b>{{ubytes .Used}} / {{ubytes .Total}}</b></div>
    <div class="bar"><i style="width:{{pct .Used .Total}}%"></i></div>
    {{end}}
    <div class="card-h" style="margin-top:14px"><span>网络（实时速率）</span><b>↓ {{ubytes .Host.NetRx}}/s ↑ {{ubytes .Host.NetTx}}/s</b></div>
    <div class="card-h"><span>负载</span><b>{{pctf .Host.Load1}} / {{pctf .Host.Load5}} / {{pctf .Host.Load15}}</b></div>
  </div>
</div>
<h2>服务信息</h2>
<div class="wrap"><table>
<tr><th>项</th><th>值</th></tr>
<tr><td>服务版本</td><td><code>v{{.Version}}</code></td></tr>
<tr><td>进程运行时长</td><td>{{dur .Uptime}}</td></tr>
<tr><td>数据目录</td><td><code>{{.DataDir}}</code></td></tr>
<tr><td>对外入口</td><td><code>https://{{.Relay.PublicHost}}</code></td></tr>
<tr><td>中继端口</td><td><code>{{.Relay.PublicPort}}</code></td></tr>
<tr><td>房间上限</td><td>{{.Relay.MaxRooms}}（单账号 {{.Relay.MaxRoomsPerUser}}）</td></tr>
<tr><td>空闲超时</td><td>{{durf .Relay.IdleTimeout}}</td></tr>
</table></div>
{{end}}
</main>
</div>
<script>
function setText(id, value){const el=document.getElementById(id);if(el&&value!==undefined&&value!==null)el.textContent=value;}
function fmtBytes(v){const u=['B','KB','MB','GB','TB'];let i=0;let n=v;while(n>=1024&&i<u.length-1){n/=1024;i++;}return n.toFixed(i===0?0:1)+' '+u[i];}
function filterRows(q){const rows=document.querySelectorAll('#rows tr');q=(q||'').toLowerCase();rows.forEach((r,i)=>{if(i===0)return;r.style.display=r.textContent.toLowerCase().includes(q)?'':'none';});}
function promptPassword(form){const p=prompt('输入新密码（8-72 位）');if(!p)return false;if(p.length<8){alert('密码至少 8 位');return false;}form.querySelector('input[name=password]').value=p;return true;}
async function refresh(){
  try{
    const res=await fetch('api/stats',{credentials:'same-origin',cache:'no-store'});
    if(!res.ok)return;
    const d=await res.json();
    document.querySelectorAll('[data-stat]').forEach(el=>{
      const k=el.getAttribute('data-stat');
      const v=(k in d)?d[k]:(d.counters&&d.counters[k]);
      if(v!==undefined&&v!==null)el.textContent=v;
    });
    if(d.host){
      setText('host-cpu',d.host.cpuPercent.toFixed(1)+'%');
      const bar=document.getElementById('bar-cpu');if(bar)bar.style.width=Math.min(100,d.host.cpuPercent)+'%';
      setText('host-mem',fmtBytes(d.host.memUsed)+' / '+fmtBytes(d.host.memTotal));
      setText('host-load',d.host.load1.toFixed(2)+' '+d.host.load5.toFixed(2)+' '+d.host.load15.toFixed(2));
      setText('host-net','↓ '+fmtBytes(d.host.netRx)+'/s ↑ '+fmtBytes(d.host.netTx)+'/s');
    }
  }catch(e){}
}
setInterval(refresh,5000);
</script>
</body></html>{{end}}
`
