/// The admin page: index status, manual refresh, full rebuild, and the
/// automatic refresh schedule.
///
/// It talks to the same `/api/admin/*` endpoints the app/CI could use, so the
/// page is only a viewer: nothing it does is unavailable to a script.
String renderAdminPage({
  required bool authEnabled,
  required String indexState,
  required int indexEntries,
}) {
  final authBlock = authEnabled
      ? '''
      <label class="field">Token
        <input id="token" autocomplete="off" placeholder="sha256(username+password+base url)">
      </label>'''
      : '';
  return '''
<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>索引管理 · Lain TTML API</title>
<style>
  :root { color-scheme: dark; --bg:#0d1117; --panel:#161b22; --line:#30363d;
          --text:#e6edf3; --muted:#8b949e; --accent:#58a6ff; --ok:#3fb950; --bad:#f85149; }
  * { box-sizing: border-box; }
  body { margin:0; padding:24px 16px 64px; background:var(--bg); color:var(--text);
         font:15px/1.55 -apple-system, "Segoe UI", "Noto Sans SC", sans-serif; }
  main { max-width: 820px; margin: 0 auto; }
  h1 { font-size:22px; margin:0 0 4px; }
  h2 { font-size:15px; margin:24px 0 10px; color:var(--muted); font-weight:600; }
  .sub { color:var(--muted); margin:0 0 16px; font-size:13px; }
  a { color:var(--accent); }
  .card { background:var(--panel); border:1px solid var(--line); border-radius:12px;
          padding:14px 16px; margin-bottom:12px; }
  .grid { display:grid; grid-template-columns: 170px 1fr; gap:6px 12px; font-size:14px; }
  .grid dt { color:var(--muted); }
  .grid dd { margin:0; font-family:ui-monospace, SFMono-Regular, Menlo, monospace;
             font-size:13px; word-break:break-all; }
  .row { display:flex; gap:8px; flex-wrap:wrap; align-items:center; margin-top:10px; }
  button { background:var(--accent); color:#04121f; border:0; border-radius:8px;
           padding:9px 16px; font-weight:600; font-size:14px; cursor:pointer; }
  button.ghost { background:transparent; color:var(--text); border:1px solid var(--line); }
  button:disabled { opacity:.5; cursor:default; }
  input { background:var(--bg); color:var(--text); border:1px solid var(--line);
          border-radius:8px; padding:8px 10px; font-size:14px; }
  label.field { color:var(--muted); font-size:12px; display:flex; gap:6px; align-items:center; }
  .status { margin-top:10px; font-size:13px; color:var(--muted); min-height:20px; }
  .ok { color:var(--ok); } .bad { color:var(--bad); }
  .mono { font-family:ui-monospace, SFMono-Regular, Menlo, monospace; font-size:12px; }
  .pill { display:inline-block; padding:2px 8px; border-radius:999px; font-size:12px;
          border:1px solid var(--line); color:var(--muted); }
</style>
</head>
<body>
<main>
  <h1>索引管理</h1>
  <p class="sub">状态初始化：<span class="mono">$indexState</span> ·
     当前索引 <span class="mono">$indexEntries</span> 条 ·
     <a href="/">返回搜索</a> ·
     <a href="/docs">接口文档</a></p>
  <div class="card">
    <dl class="grid" id="info"></dl>
    <div class="status" id="status"></div>
  </div>

  <h2>立即更新</h2>
  <div class="card">
    <p class="sub" style="margin:0">
      预构建索引来自本仓库的 Release 资产（由 GitHub Actions 定期生成），几秒完成；
      全量重建会下载 AMLL TTML DB（约 300MB）并在本机解析元数据，耗时取决于网络。
    </p>
    <div class="row">
      <button id="refreshRelease">更新预构建索引</button>
      <button id="rebuild" class="ghost">全量重建（AMLL DB）</button>
      $authBlock
    </div>
  </div>

  <h2>定时更新</h2>
  <div class="card">
    <div class="row">
      <label class="field">自动更新
        <input type="checkbox" id="autoRefresh">
      </label>
      <label class="field">间隔（小时）
        <input id="interval" type="number" min="1" max="720" style="width:88px">
      </label>
      <label class="field">数据源
        <select id="source" style="background:var(--bg);color:var(--text);
                border:1px solid var(--line);border-radius:8px;padding:8px 10px">
          <option value="release">预构建索引（快）</option>
          <option value="amll-db">AMLL DB 全量重建（慢）</option>
        </select>
      </label>
      <button id="save" class="ghost">保存</button>
    </div>
    <div class="status" id="saved"></div>
  </div>
</main>
<script>
const \$ = (id) => document.getElementById(id);
const tokenInput = \$('token');
if (tokenInput) tokenInput.value = localStorage.getItem('lainToken') || '';
if (tokenInput) tokenInput.addEventListener('change', () =>
  localStorage.setItem('lainToken', tokenInput.value.trim()));

function headers() {
  const h = {'Content-Type': 'application/json'};
  const token = tokenInput ? tokenInput.value.trim() : '';
  if (token) h['Authorization'] = 'Bearer ' + token;
  return h;
}
function queryToken() {
  const token = tokenInput ? tokenInput.value.trim() : '';
  return token ? ('?token=' + encodeURIComponent(token)) : '';
}
function fmt(value) { return value == null || value === '' ? '—' : String(value); }
function escapeHtml(text) {
  return String(text).replace(/[&<>"']/g, (c) =>
    ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
}
let timer = null;
async function load() {
  try {
    const response = await fetch('/api/admin/index/status' + queryToken(),
        {headers: headers()});
    const data = await response.json();
    if (data.code !== 200) {
      \$('status').innerHTML = '<span class="bad">' + escapeHtml(data.msg) + '</span>';
      return;
    }
    const body = data.body;
    const index = body.index || {};
    const job = body.job || {};
    const settings = body.settings || {};
    \$('info').innerHTML =
      '<dt>索引条数</dt><dd>' + fmt(index.entries) + '</dd>' +
      '<dt>索引构建时间</dt><dd>' + fmt(index.builtAt) + '</dd>' +
      '<dt>AMLL DB commit</dt><dd>' + fmt(index.sourceCommit) + '</dd>' +
      '<dt>索引状态</dt><dd>' + escapeHtml(fmt(index.state)) + '</dd>' +
      '<dt>最近刷新</dt><dd>' + escapeHtml(fmt(settings.lastRunAt)) + '</dd>' +
      '<dt>最近结果</dt><dd>' + escapeHtml(fmt(settings.lastResult)) + '</dd>' +
      '<dt>当前任务</dt><dd>' + escapeHtml(job.state || 'idle') +
        (job.phase ? ' · ' + escapeHtml(job.phase) : '') + '</dd>';
    const running = job.state === 'running';
    \$('refreshRelease').disabled = running;
    \$('rebuild').disabled = running;
    if (job.state === 'running') {
      \$('status').textContent = '刷新中：' + (job.phase || '') ;
    } else if (job.state === 'success') {
      \$('status').innerHTML = '<span class="ok">完成</span> · ' +
        (job.entries || '') + ' 条';
    } else if (job.state === 'failed') {
      \$('status').innerHTML = '<span class="bad">失败：' +
        escapeHtml(job.message || '') + '</span>';
    } else {
      \$('status').textContent = '';
    }
    if (\$('autoRefresh').dataset.loaded !== '1') {
      \$('autoRefresh').checked = !!settings.autoRefresh;
      \$('interval').value = settings.intervalHours || 24;
      \$('source').value = settings.source || 'release';
      \$('autoRefresh').dataset.loaded = '1';
    }
  } catch (e) {
    \$('status').innerHTML = '<span class="bad">请求失败：' + escapeHtml(e) + '</span>';
  }
}
async function startRefresh(mode) {
  \$('saved').textContent = '';
  try {
    const response = await fetch('/api/admin/index/refresh' + queryToken() +
        (queryToken() ? '&' : '?') + 'source=' + encodeURIComponent(mode),
        {method: 'POST', headers: headers()});
    const data = await response.json();
    if (data.code !== 200 && data.code !== 202) {
      \$('status').innerHTML = '<span class="bad">' + escapeHtml(data.msg) + '</span>';
    }
    pollFast();
  } catch (e) {
    \$('status').innerHTML = '<span class="bad">请求失败：' + escapeHtml(e) + '</span>';
  }
}
async function saveSettings() {
  const payload = {
    autoRefresh: \$('autoRefresh').checked,
    intervalHours: parseInt(\$('interval').value || '24', 10),
    source: \$('source').value,
  };
  try {
    const response = await fetch('/api/admin/settings' + queryToken(),
        {method: 'PUT', headers: headers(), body: JSON.stringify(payload)});
    const data = await response.json();
    if (data.code !== 200) {
      \$('saved').innerHTML = '<span class="bad">' + escapeHtml(data.msg) + '</span>';
      return;
    }
    \$('saved').innerHTML = '<span class="ok">已保存</span>';
    load();
  } catch (e) {
    \$('saved').innerHTML = '<span class="bad">请求失败：' + escapeHtml(e) + '</span>';
  }
}
function pollFast() {
  if (timer) clearInterval(timer);
  load();
  timer = setInterval(load, 1500);
  setTimeout(() => { if (timer) { clearInterval(timer); timer = null; } }, 120000);
}
\$('refreshRelease').onclick = () => startRefresh('release');
\$('rebuild').onclick = () => startRefresh('amll-db');
\$('save').onclick = saveSettings;
load();
setInterval(load, 5000);
</script>
</body>
</html>
''';
}
