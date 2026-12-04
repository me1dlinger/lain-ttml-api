/// The single page the server serves at `/`.
///
/// It exists so the service can be inspected and tested in a browser without
/// another client: search by anything, preview the TTML, copy the CURL of the
/// API calls the page makes. It is plain HTML + a little JS, no build step.
String renderHomePage({
  required bool authEnabled,
  required String indexState,
  required int indexEntries,
}) {
  final authBlock = authEnabled
      ? '''
      <label class="token">Token
        <input id="token" autocomplete="off" placeholder="sha256(username+password+base url)">
      </label>'''
      : '';
  return '''
<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Lain TTML API</title>
<style>
  :root { color-scheme: dark; --bg:#0d1117; --panel:#161b22; --line:#30363d;
          --text:#e6edf3; --muted:#8b949e; --accent:#58a6ff; }
  * { box-sizing: border-box; }
  body { margin:0; padding:24px 16px 64px; background:var(--bg); color:var(--text);
         font:15px/1.55 -apple-system, "Segoe UI", "Noto Sans SC", sans-serif; }
  main { max-width: 900px; margin: 0 auto; }
  h1 { font-size:22px; margin:0 0 4px; }
  .sub { color:var(--muted); margin:0 0 20px; font-size:13px; }
  .sub code { background:var(--panel); padding:1px 5px; border-radius:4px; }
  form { display:flex; gap:8px; flex-wrap:wrap; margin-bottom:12px; }
  input[type=text], input:not([type]) { flex:1 1 220px; min-width:0; }
  input { background:var(--panel); color:var(--text); border:1px solid var(--line);
          border-radius:8px; padding:10px 12px; font-size:14px; }
  button { background:var(--accent); color:#04121f; border:0; border-radius:8px;
           padding:10px 18px; font-weight:600; font-size:14px; cursor:pointer; }
  button.ghost { background:transparent; color:var(--text); border:1px solid var(--line); }
  .row { display:flex; gap:8px; align-items:center; flex-wrap:wrap; margin-bottom:8px; }
  .token { color:var(--muted); font-size:12px; display:flex; gap:6px; align-items:center;
           flex:1 1 100%; }
  .token input { flex:1; }
  #status { color:var(--muted); font-size:13px; min-height:20px; }
  ul { list-style:none; padding:0; margin:12px 0; }
  li { background:var(--panel); border:1px solid var(--line); border-radius:10px;
       padding:12px 14px; margin-bottom:8px; }
  li h3 { margin:0 0 4px; font-size:15px; }
  li p { margin:0; color:var(--muted); font-size:13px; }
  .id { font-family:ui-monospace, SFMono-Regular, Menlo, monospace; font-size:12px;
        color:var(--accent); }
  .actions { margin-top:8px; display:flex; gap:8px; }
  .actions button { padding:6px 12px; font-size:12px; }
  pre { background:#010409; border:1px solid var(--line); border-radius:10px;
        padding:12px; overflow:auto; max-height:420px; font-size:12px;
        white-space:pre-wrap; word-break:break-word; }
  .mono { font-family:ui-monospace, SFMono-Regular, Menlo, monospace; }
  a { color:var(--accent); }
</style>
</head>
<body>
<main>
  <h1>Lain TTML API</h1>
  <p class="sub">
    数据来源 <a href="https://github.com/amll-dev/amll-ttml-db">AMLL TTML DB</a> ·
    索引 <span class="mono">$indexEntries</span> 条 · 状态 <span class="mono">$indexState</span>
    · 接口文档 <a href="/docs">/docs</a> · <a href="/admin">索引管理</a>
  </p>
  <form id="form">
    <input id="q" placeholder="歌名 / 艺人 / 任意关键词" autocomplete="off">
    <button type="submit">搜索</button>
  </form>
  <div class="row">
    <label class="mono" style="font-size:12px;color:var(--muted)">
      精确 ID：<input id="sid" placeholder="如 1987638572" style="width:150px">
    </label>
    <select id="source">
      <option value="">全部音源</option>
      <option value="ncm">NetEase</option>
      <option value="qq">QQ Music</option>
      <option value="am">Apple Music</option>
      <option value="spotify">Spotify</option>
    </select>
    $authBlock
  </div>
  <div id="status"></div>
  <ul id="results"></ul>
  <pre id="preview" hidden></pre>
</main>
<script>
const \$ = (id) => document.getElementById(id);
const tokenInput = \$('token');
if (tokenInput) tokenInput.value = localStorage.getItem('lainToken') || '';
function params() {
  const p = new URLSearchParams();
  const q = \$('q').value.trim();
  const sid = \$('sid').value.trim();
  const source = \$('source').value;
  const token = tokenInput ? tokenInput.value.trim() : '';
  if (q) p.set('q', q);
  if (sid) p.set('sourceId', sid);
  if (source) p.set('source', source);
  if (token) p.set('token', token);
  return p;
}
async function search(event) {
  if (event) event.preventDefault();
  const p = params();
  const status = \$('status');
  \$('results').innerHTML = '';
  \$('preview').hidden = true;
  if (!p.toString()) { status.textContent = '输入歌名或 ID'; return; }
  status.textContent = '搜索中…';
  try {
    const response = await fetch('/api/search?' + p.toString());
    const data = await response.json();
    if (data.code !== 200) { status.textContent = data.msg; return; }
    const body = data.body;
    status.textContent = '共 ' + body.total + ' 条，显示 ' + body.items.length + ' 条';
    for (const item of body.items) {
      const li = document.createElement('li');
      li.innerHTML =
        '<h3>' + escapeHtml(item.title || '(无标题)') + '</h3>' +
        '<p>' + escapeHtml(item.artists.join(' / ')) +
        (item.album ? ' · ' + escapeHtml(item.album) : '') + '</p>' +
        '<p>' + escapeHtml(item.sourceLabel) + ' · <span class="id">' +
        escapeHtml(item.source) + ':' + escapeHtml(item.ttmlId) +
        '</span> · score ' + item.score + '</p>' +
        '<div class="actions"><button class="ghost">预览 TTML</button>' +
        '<a href="/api/ttml/' + encodeURIComponent(item.source) + '/' +
        encodeURIComponent(item.ttmlId) + (p.get('token') ? '?token=' +
        encodeURIComponent(p.get('token')) : '') +
        '" target="_blank">下载</a></div>';
      li.querySelector('button').onclick = () => preview(item, p.get('token'));
      \$('results').appendChild(li);
    }
  } catch (e) {
    status.textContent = '请求失败：' + e;
  }
}
async function preview(item, token) {
  const pre = \$('preview');
  pre.hidden = false;
  pre.textContent = '加载中…';
  const url = '/api/ttml/' + encodeURIComponent(item.source) + '/' +
      encodeURIComponent(item.ttmlId) + (token ? '?token=' + encodeURIComponent(token) : '');
  try {
    const response = await fetch(url);
    pre.textContent = await response.text();
  } catch (e) {
    pre.textContent = '加载失败：' + e;
  }
}
function escapeHtml(text) {
  return String(text).replace(/[&<>"']/g, (c) =>
    ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
}
\$('form').addEventListener('submit', search);
if (tokenInput) tokenInput.addEventListener('change', () =>
  localStorage.setItem('lainToken', tokenInput.value.trim()));
</script>
</body>
</html>
''';
}
