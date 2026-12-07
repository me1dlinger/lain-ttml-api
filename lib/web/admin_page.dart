import 'dart:convert';

import 'theme.dart';

/// The admin console. `/admin` renders a key gate until the browser proves it
/// knows `ADMIN_KEY`; the dashboard itself is a thin viewer over
/// `/api/admin/index/status` so every number is also available to scripts.
String renderAdminPage({
  required bool authenticated,
  required bool adminKeyIsDefault,
  required bool apiAuthEnabled,
  required String indexState,
  required int indexEntries,
}) {
  final body = authenticated
      ? _dashboard(
          adminKeyIsDefault: adminKeyIsDefault,
          indexState: indexState,
          indexEntries: indexEntries,
        )
      : _login();
  return '''
<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<meta name="theme-color" content="#f5f5f7" media="(prefers-color-scheme: light)">
<meta name="theme-color" content="#000000" media="(prefers-color-scheme: dark)">
<title>${authenticated ? '索引管理' : '管理登录'} · Lain TTML</title>
<link rel="icon" href="/assets/favicon.svg" type="image/svg+xml">
<link rel="stylesheet" href="/assets/app.css">
</head>
<body>
${renderHeader(active: 'admin', trailing: authenticated ? '''
  <span class="status-pill"><span class="dot"></span>已登录</span>
''' : '''
  <span class="status-pill plain">${uiIcon('lock')}受保护</span>
''')}
$body
${renderFooter()}
<div class="toast-stack" id="toast-stack"></div>
<script>window.LAIN_ADMIN = ${_jsonForScript({'authenticated': authenticated, 'adminKeyIsDefault': adminKeyIsDefault, 'apiAuthEnabled': apiAuthEnabled, 'indexState': indexState, 'indexEntries': indexEntries})};</script>
<script src="/assets/app.js"></script>
<script src="/assets/admin.js"></script>
</body>
</html>
''';
}

String _login() =>
    '''
<main class="login-wrap">
  <section class="login-card" id="login-card">
    <div class="login-mark">${uiIcon('lock')}</div>
    <h1>管理登录</h1>
    <form class="login-form" id="login-form">
      <label class="field">
        <span class="field-label">管理密钥</span>
        <input class="input" id="admin-key" type="password" autocomplete="current-password"
               spellcheck="false" autofocus>
      </label>
      <div class="login-error" id="login-error"></div>
      <button class="btn btn-primary" type="submit" id="login-button">
        ${uiIcon('lock')}<span>登录</span>
      </button>
    </form>
  </section>
</main>
''';

String _dashboard({
  required bool adminKeyIsDefault,
  required String indexState,
  required int indexEntries,
}) =>
    '''
<main class="container container-wide page-pad">
  <section class="admin-hero">
    <div>
      <h1>索引管理</h1>
      <p>索引状态、刷新任务与更新计划。</p>
    </div>
    <div class="admin-actions">
      ${adminKeyIsDefault ? '<span class="status-pill warn"><span class="dot"></span>默认密钥</span>' : '<span class="status-pill"><span class="dot"></span>自定义密钥</span>'}
      <button class="btn btn-secondary" type="button" id="refresh-release">
        ${uiIcon('refresh')}<span>更新索引</span>
      </button>
      <button class="btn btn-primary" type="button" id="rebuild">
        ${uiIcon('layers')}<span>全量重建</span>
      </button>
      <button class="btn-icon" type="button" id="logout" title="退出管理会话" aria-label="退出管理会话">
        ${uiIcon('logout')}
      </button>
    </div>
  </section>

  <section class="stat-grid" aria-label="索引概览">
    <article class="stat-card">
      <div class="stat-label">${uiIcon('database')}索引条目</div>
      <div class="stat-value" id="stat-entries">${_compact(indexEntries)}</div>
      <div class="stat-sub" id="stat-entries-sub">状态 ${_escape(indexState)}</div>
    </article>
    <article class="stat-card">
      <div class="stat-label">${uiIcon('layers')}音源</div>
      <div class="stat-value" id="stat-sources">—</div>
      <div class="stat-sub" id="stat-sources-sub">等待读取索引信息</div>
    </article>
    <article class="stat-card">
      <div class="stat-label">${uiIcon('clock')}运行时长</div>
      <div class="stat-value" id="stat-uptime">—</div>
      <div class="stat-sub" id="stat-uptime-sub">服务启动时间</div>
    </article>
    <article class="stat-card">
      <div class="stat-label">${uiIcon('server')}缓存</div>
      <div class="stat-value" id="stat-cache">—</div>
      <div class="stat-sub" id="stat-cache-sub">按需下载的 TTML</div>
    </article>
  </section>

  <div class="admin-grid">
    <section class="panel">
      <div class="panel-head">
        <h2>索引快照</h2>
        <span class="hint" id="index-ready">—</span>
      </div>
      <div class="info-list" id="index-info">
        <div class="info-row"><span class="info-key">加载中</span><span class="info-val">—</span></div>
      </div>
    </section>
    <section class="panel">
      <div class="panel-head">
        <h2>服务与时间</h2>
        <span class="hint" id="server-clock">—</span>
      </div>
      <div class="info-list" id="server-info">
        <div class="info-row"><span class="info-key">加载中</span><span class="info-val">—</span></div>
      </div>
    </section>
  </div>

  <div class="admin-grid">
    <section class="panel">
      <div class="panel-head">
        <h2>自动更新计划</h2>
        <span class="hint" id="schedule-state">读取中</span>
      </div>
      <div class="schedule-grid">
        <label class="field schedule-toggle">
          <span class="switch-label">自动刷新索引</span>
          <span class="switch">
            <input type="checkbox" id="auto-refresh">
            <span class="switch-track"><span class="switch-thumb"></span></span>
          </span>
        </label>
        <label class="field">
          <span class="field-label">间隔</span>
          ${_dropdown(id: 'interval-hours', value: '24', ariaLabel: '自动刷新间隔', options: const {'1': '每 1 小时', '3': '每 3 小时', '6': '每 6 小时', '12': '每 12 小时', '24': '每 24 小时', '72': '每 3 天', '168': '每 7 天', '720': '每 30 天'})}
        </label>
        <label class="field schedule-source-field">
          <span class="field-label">数据源</span>
          ${_dropdown(id: 'schedule-source', value: 'release', ariaLabel: '索引数据源', options: const {'release': '预构建索引（Release，快）', 'amll-db': 'AMLL TTML DB 全量重建（慢）'})}
        </label>
      </div>
      <div class="schedule-actions">
        <span class="schedule-next" id="schedule-next">—</span>
        <button class="btn btn-secondary btn-sm" type="button" id="save-settings">
          ${uiIcon('check')}<span>保存</span>
        </button>
      </div>
      <p class="panel-note" id="schedule-note">尚未运行自动更新。</p>
    </section>

    <section class="panel">
      <div class="panel-head">
        <h2>最近任务</h2>
        <span class="hint" id="job-updated">—</span>
      </div>
      <div class="job-banner">
        <span class="job-icon" id="job-icon">${uiIcon('clock')}</span>
        <div class="job-copy">
          <div class="job-title" id="job-title">等待任务</div>
          <div class="job-sub" id="job-sub">尚未运行更新</div>
        </div>
        <span class="job-pill" id="job-pill">空闲</span>
      </div>
      <div class="progress" id="job-progress"><span></span></div>
      <div class="info-list" id="job-info">
        <div class="info-row"><span class="info-key">加载中</span><span class="info-val">—</span></div>
      </div>
    </section>
  </div>

  <div class="admin-grid">
    <section class="panel">
      <div class="panel-head">
        <h2>音源分布</h2>
        <span class="hint" id="source-total">—</span>
      </div>
      <div class="source-bars" id="source-bars"></div>
    </section>
    <section class="panel">
      <div class="panel-head">
        <h2>缓存与文件</h2>
        <span class="hint">运行时数据</span>
      </div>
      <div class="info-list" id="cache-info">
        <div class="info-row"><span class="info-key">加载中</span><span class="info-val">—</span></div>
      </div>
    </section>
  </div>

  <section class="panel log-panel">
    <div class="panel-head">
      <h2>请求日志</h2>
      <span class="hint" id="log-summary">—</span>
    </div>
    <div class="log-filters">
      <input class="input" id="log-q" type="search" autocomplete="off"
             placeholder="路径 / IP / 查询词">
      ${_dropdown(id: 'log-status', ariaLabel: '状态码筛选', options: const {'': '全部状态', '2xx': '2xx', '3xx': '3xx', '4xx': '4xx', '5xx': '5xx'})}
      ${_dropdown(id: 'log-method', ariaLabel: '请求方法筛选', options: const {'': '全部方法', 'GET': 'GET', 'POST': 'POST', 'PUT': 'PUT', 'DELETE': 'DELETE'})}
      ${_dropdown(id: 'log-ok', ariaLabel: '成功状态筛选', options: const {'': '全部结果', 'true': '成功', 'false': '失败'})}
      ${_dropdown(id: 'log-window', ariaLabel: '时间范围筛选', options: const {'': '全部时间', '60': '最近 1 小时', '1440': '最近 24 小时', '10080': '最近 7 天'})}
      <button class="btn btn-secondary btn-sm" type="button" id="log-refresh">刷新</button>
    </div>
    <div class="log-table-wrap">
      <table class="log-table">
        <thead>
          <tr>
            <th>时间</th>
            <th>方法</th>
            <th>接口</th>
            <th>IP</th>
            <th>状态</th>
            <th>耗时</th>
          </tr>
        </thead>
        <tbody id="log-rows"></tbody>
      </table>
    </div>
    <div class="log-footer">
      <span id="log-count">—</span>
      <div class="log-pager">
        <button class="btn btn-secondary btn-sm" type="button" id="log-prev" disabled>上一页</button>
        <button class="btn btn-secondary btn-sm" type="button" id="log-next" disabled>下一页</button>
      </div>
    </div>
  </section>

  <div class="admin-footer">
    <span><span class="live-dot"></span><span id="live-state">每 5 秒刷新</span></span>
    <span>管理 API 支持 <code style="font-family:var(--font-mono)">X-Admin-Key</code> · <a href="/docs">接口文档</a></span>
  </div>
</main>

<div class="dialog-backdrop" id="rebuild-dialog" aria-hidden="true">
  <div class="dialog" role="dialog" aria-modal="true" aria-labelledby="rebuild-title">
    <div class="dialog-icon">${uiIcon('alert')}</div>
    <h3 id="rebuild-title">全量重建索引？</h3>
    <p>将下载 AMLL TTML DB（约 300MB）并在本机重建索引。重建期间搜索使用当前索引。</p>
    <div class="dialog-actions">
      <button class="btn btn-secondary" type="button" id="rebuild-cancel">取消</button>
      <button class="btn btn-primary" type="button" id="rebuild-confirm">开始重建</button>
    </div>
  </div>
</div>
''';

String _dropdown({
  required String id,
  required Map<String, String> options,
  String value = '',
  String? ariaLabel,
}) {
  final selectedKey = options.containsKey(value) ? value : options.keys.first;
  final selectedLabel = options[selectedKey]!;
  final items = options.entries.map((entry) {
    final active = entry.key == selectedKey;
    return '<button class="dropdown-option${active ? ' active' : ''}" type="button"'
        ' role="option" data-value="${_escape(entry.key)}"'
        ' aria-selected="${active ? 'true' : 'false'}">'
        '${_escape(entry.value)}</button>';
  }).join();
  return '''
<div class="dropdown" data-dropdown>
  <input type="hidden" id="$id" value="${_escape(selectedKey)}">
  <button class="dropdown-trigger" type="button" aria-haspopup="listbox"
          aria-expanded="false"${ariaLabel == null ? '' : ' aria-label="${_escape(ariaLabel)}"'}>
    <span class="dropdown-label">${_escape(selectedLabel)}</span>
    ${uiIcon('chevron')}
  </button>
  <div class="dropdown-menu" role="listbox" hidden>$items</div>
</div>
''';
}

String _compact(int value) {
  if (value >= 10000) {
    final compact = value / 10000;
    return '${compact.toStringAsFixed(compact >= 100 ? 0 : 1)} 万';
  }
  final text = value.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < text.length; i++) {
    if (i > 0 && (text.length - i) % 3 == 0) {
      buffer.write(',');
    }
    buffer.write(text[i]);
  }
  return buffer.toString();
}

String _escape(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');

String _jsonForScript(Object? value) =>
    jsonEncode(value).replaceAll('<', r'\u003c').replaceAll('>', r'\u003e');

/// Page script, served as `/assets/admin.js`.
String get adminJs => r'''
(function () {
  'use strict';
  const L = window.Lain;
  const { $, $$, escapeHtml, toast, requestJSON, formatNumber, formatBytes, formatDate,
    relativeTime, formatUptime, formatDuration, sourceLabel } = L;
  const config = window.LAIN_ADMIN || {};

  // ---- login gate ----
  if (!config.authenticated) {
    const form = $('#login-form');
    const input = $('#admin-key');
    const errorEl = $('#login-error');
    const button = $('#login-button');
    const card = $('#login-card');
    let busy = false;
    form.addEventListener('submit', async (event) => {
      event.preventDefault();
      if (busy) return;
      const key = input.value.trim();
      if (!key) {
        errorEl.textContent = '请输入管理密钥';
        input.focus();
        return;
      }
      busy = true;
      button.disabled = true;
      errorEl.textContent = '';
      const original = button.innerHTML;
      button.innerHTML = '<span class="spinner" style="width:15px;height:15px;border-width:2px"></span><span>验证中…</span>';
      try {
        await requestJSON('/api/admin/login', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ key })
        });
        location.reload();
      } catch (error) {
        errorEl.textContent = error.code === 429 ? '尝试过于频繁，请稍后再试' : (error.message || '密钥不正确');
        card.classList.remove('shake');
        void card.offsetWidth;
        card.classList.add('shake');
        input.select();
      } finally {
        busy = false;
        button.disabled = false;
        button.innerHTML = original;
      }
    });
    input.addEventListener('input', () => { errorEl.textContent = ''; });
    return;
  }

  // ---- dashboard ----
  const state = {
    status: null,
    loading: false,
    redirecting: false,
    dirty: false,
    fastTimer: null,
    lastJobState: null,
    logOffset: 0,
    logTotal: 0,
    logLoading: false
  };

  const els = {
    entries: $('#stat-entries'), entriesSub: $('#stat-entries-sub'),
    sources: $('#stat-sources'), sourcesSub: $('#stat-sources-sub'),
    uptime: $('#stat-uptime'), uptimeSub: $('#stat-uptime-sub'),
    cache: $('#stat-cache'), cacheSub: $('#stat-cache-sub'),
    indexInfo: $('#index-info'), serverInfo: $('#server-info'), cacheInfo: $('#cache-info'),
    indexReady: $('#index-ready'), serverClock: $('#server-clock'),
    jobIcon: $('#job-icon'), jobTitle: $('#job-title'), jobSub: $('#job-sub'),
    jobPill: $('#job-pill'), jobProgress: $('#job-progress'), jobInfo: $('#job-info'),
    jobUpdated: $('#job-updated'),
    sourceBars: $('#source-bars'), sourceTotal: $('#source-total'),
    autoRefresh: $('#auto-refresh'), interval: $('#interval-hours'), source: $('#schedule-source'),
    scheduleState: $('#schedule-state'), scheduleNext: $('#schedule-next'), scheduleNote: $('#schedule-note'),
    saveSettings: $('#save-settings'), refreshRelease: $('#refresh-release'), rebuild: $('#rebuild'),
    logout: $('#logout'), dialog: $('#rebuild-dialog'), liveState: $('#live-state'),
    logQ: $('#log-q'), logStatus: $('#log-status'), logMethod: $('#log-method'),
    logOk: $('#log-ok'), logWindow: $('#log-window'), logRefresh: $('#log-refresh'),
    logRows: $('#log-rows'), logCount: $('#log-count'), logSummary: $('#log-summary'),
    logPrev: $('#log-prev'), logNext: $('#log-next')
  };

  function row(key, valueHtml, options) {
    const opts = options || {};
    return '<div class="info-row"><span class="info-key">' + escapeHtml(key) + '</span>' +
      '<span class="info-val' + (opts.sans ? ' sans' : '') + '">' + valueHtml + '</span></div>';
  }

  function val(value, fallback) {
    if (value === null || value === undefined || value === '') return escapeHtml(fallback === undefined ? '—' : fallback);
    return escapeHtml(String(value));
  }

  function dateValue(value) {
    if (!value) return '—';
    return escapeHtml(formatDate(value)) + ' <span class="muted">· ' + escapeHtml(relativeTime(value)) + '</span>';
  }

  function stateLabel(value) {
    const state = String(value || '');
    if (state.startsWith('local:')) return '本地快照';
    if (state === 'fresh') return '远端快照已更新';
    if (state === 'updated') return '已应用新快照';
    if (state === 'starting') return '启动中';
    if (state === 'empty') return '空索引';
    return state || '未知';
  }

  function jobStateLabel(jobState) {
    return { idle: '空闲', running: '进行中', success: '已完成', failed: '失败' }[jobState] || jobState || '空闲';
  }

  function jobTitle(jobState) {
    return { idle: '等待任务', running: '正在更新索引', success: '索引更新完成', failed: '索引更新失败' }[jobState] || '等待任务';
  }

  function render(data) {
    const index = data.index || {};
    const server = data.server || {};
    const settings = data.settings || {};
    const schedule = data.schedule || {};
    const job = data.job || {};
    const cache = data.cache || {};
    const sources = Array.isArray(data.sources) ? data.sources : [];
    const counts = index.sources || {};
    const totalEntries = Number(index.entries) || 0;

    els.entries.textContent = formatNumber(totalEntries);
    els.entriesSub.textContent = index.ready ? '索引已就绪' : ('状态：' + stateLabel(index.state));
    els.sources.textContent = String(sources.filter((item) => Number(item.entries) > 0).length || Object.keys(counts).length);
    const sourceBits = sources.filter((item) => Number(item.entries) > 0)
      .slice(0, 3).map((item) => L.sourceShort(item.id) + ' ' + formatNumber(item.entries));
    els.sourcesSub.textContent = sourceBits.length ? sourceBits.join(' · ') : '暂无音源数据';
    els.uptime.textContent = formatUptime(server.uptimeSeconds);
    els.uptimeSub.textContent = server.startedAt ? '启动于 ' + L.formatDateShort(server.startedAt) : '服务启动时间';

    const cacheFiles = Number(cache.ttmlFiles) || 0;
    const cacheBytes = Number(cache.ttmlBytes) || 0;
    els.cache.textContent = formatNumber(cacheFiles);
    els.cacheSub.textContent = formatBytes(cacheBytes);

    els.indexReady.innerHTML = index.ready
      ? '<span class="status-pill" style="padding:3px 8px"><span class="dot"></span>索引就绪</span>'
      : '<span class="status-pill warn" style="padding:3px 8px"><span class="dot"></span>索引未就绪</span>';
    els.serverClock.textContent = server.now ? '服务时间 ' + formatDate(server.now) : '—';

    const commit = index.sourceCommit ? String(index.sourceCommit) : '';
    const commitHtml = commit
      ? '<a href="https://github.com/amll-dev/amll-ttml-db/commit/' + encodeURIComponent(commit) + '" target="_blank" rel="noopener">' + escapeHtml(commit.slice(0, 12)) + '</a>'
      : '—';
    els.indexInfo.innerHTML =
      row('索引条数', '<strong>' + formatNumber(totalEntries) + '</strong> 条') +
      row('索引构建时间', dateValue(index.builtAt)) +
      row('AMLL DB 提交', commitHtml) +
      row('索引状态', val(stateLabel(index.state))) +
      row('快照大小', formatBytes(index.snapshotBytes)) +
      row('快照位置', val(index.loadedFrom)) +
      row('载入时间', dateValue(index.loadedAt)) +
      row('自动刷新间隔', Number(index.refreshMinutes) ? ('每 ' + formatNumber(Math.round(Number(index.refreshMinutes) / 60)) + ' 小时') : '—') +
      (index.error ? row('最近错误', '<span style="color:var(--danger)">' + escapeHtml(index.error) + '</span>') : '');

    els.serverInfo.innerHTML =
      row('服务版本', val((server.service || 'lain-ttml-api') + ' · ' + (server.version || ''))) +
      row('运行时长', val(formatUptime(server.uptimeSeconds))) +
      row('启动时间', dateValue(server.startedAt)) +
      row('服务时间', dateValue(server.now)) +
      row('监听端口', val(server.port)) +
      row('对外地址', val(server.publicBaseUrl, '未设置')) +
      row('API 鉴权', server.authEnabled ? '已启用' : '未启用') +
      row('管理密钥', server.adminKeyIsDefault ? '默认密钥' : '自定义密钥') +
      row('限流', Number(server.rateLimitPerMinute) + ' 次 / 分钟') +
      row('上游地址', val(server.rawBase)) +
      row('镜像前缀', val(server.mirrorPrefix, '未设置')) +
      row('备用上游', Array.isArray(server.fallbackBases) && server.fallbackBases.length
        ? server.fallbackBases.map(escapeHtml).join('<br>')
        : '未设置') +
      row('歌词缓存 TTL', Number(server.ttmlCacheTtlHours) + ' 小时') +
      row('运行时', val((server.platform || '') + ' · Dart ' + (server.dartVersion || '')));

    els.cacheInfo.innerHTML =
      row('TTML 文件', formatNumber(cacheFiles) + ' 个') +
      row('磁盘占用', formatBytes(cacheBytes)) +
      row('内存缓存', formatNumber(cache.memoryEntries) + ' 条') +
      row('索引快照', formatBytes(index.snapshotBytes)) +
      row('缓存目录', val(server.cacheDir || data.cacheDir));
    const perSource = cache.bySource || {};
    Object.keys(perSource).forEach((key) => {
      els.cacheInfo.insertAdjacentHTML('beforeend', row(sourceLabel(key), formatNumber(perSource[key]) + ' 个文件'));
    });

    // sources
    const max = Math.max(1, ...sources.map((item) => Number(item.entries) || 0));
    els.sourceBars.innerHTML = sources.map((item) => {
      const count = Number(item.entries) || 0;
      const width = Math.max(count > 0 ? 3 : 0, Math.round(count / max * 100));
      return '<div class="source-bar"><span class="name">' + escapeHtml(item.label || sourceLabel(item.id)) + '</span>' +
        '<span class="track"><span class="fill" style="width:' + width + '%"></span></span>' +
        '<span class="count">' + formatNumber(count) + '</span></div>';
    }).join('');
    els.sourceTotal.textContent = '共 ' + formatNumber(totalEntries) + ' 条';

    // job
    const jobState = job.state || 'idle';
    const running = jobState === 'running';
    els.jobIcon.className = 'job-icon ' + jobState;
    els.jobIcon.innerHTML = running ? L.ICONS.refresh : jobState === 'success' ? L.ICONS.check : jobState === 'failed' ? L.ICONS.alert : L.ICONS.clock;
    els.jobTitle.textContent = jobTitle(jobState);
    const phase = job.phase || (jobState === 'idle' ? '尚未运行更新' : '');
    const jobSource = job.source === 'amll-db' ? 'AMLL DB 全量重建'
      : job.source === 'release' ? '预构建索引' : '';
    els.jobSub.textContent = [phase, jobSource].filter(Boolean).join(' · ') || '尚未运行更新';
    els.jobPill.className = 'job-pill ' + jobState;
    els.jobPill.textContent = jobStateLabel(jobState);
    els.jobProgress.className = 'progress' + (running ? ' indeterminate' : '');
    const fill = els.jobProgress.firstElementChild;
    if (running) {
      fill.style.width = '35%';
    } else if (jobState === 'success') {
      fill.style.width = '100%';
    } else {
      fill.style.width = '0%';
    }
    const started = job.startedAt ? new Date(job.startedAt).getTime() : null;
    const finished = job.finishedAt ? new Date(job.finishedAt).getTime() : null;
    const duration = started ? ((finished || Date.now()) - started) / 1000 : null;
    els.jobInfo.innerHTML =
      row('数据源', val(job.source === 'amll-db' ? 'AMLL TTML DB 全量重建' : job.source === 'release' ? '预构建索引（Release）' : job.source)) +
      row('开始时间', dateValue(job.startedAt)) +
      row('完成时间', dateValue(job.finishedAt)) +
      row('耗时', duration === null ? '—' : formatDuration(duration)) +
      row('写入条目', job.entries != null ? formatNumber(job.entries) + ' 条' : '—') +
      (job.message ? row('信息', '<span style="color:var(--danger)">' + escapeHtml(job.message) + '</span>') : '');
    els.jobUpdated.textContent = job.finishedAt ? '完成于 ' + L.formatDateShort(job.finishedAt) : (running ? '进行中' : '—');
    els.refreshRelease.disabled = running;
    els.rebuild.disabled = running;

    // schedule
    if (!state.dirty) {
      els.autoRefresh.checked = !!settings.autoRefresh;
      const interval = Number(settings.intervalHours);
      const known = $$('#interval-hours option').some((option) => Number(option.value) === interval);
      if (known) setDropdownValue(els.interval, String(interval));
      setDropdownValue(els.source, settings.source === 'amll-db' ? 'amll-db' : 'release');
    }
    if (schedule.enabled) {
      els.scheduleState.textContent = '已启用';
      els.scheduleNext.innerHTML = schedule.nextRunAt
        ? '下次运行 <strong>' + escapeHtml(formatDate(schedule.nextRunAt)) + '</strong> · ' + escapeHtml(relativeTime(schedule.nextRunAt))
        : '已启用，等待下次运行';
    } else {
      els.scheduleState.textContent = '已关闭';
      els.scheduleNext.innerHTML = '自动更新已关闭';
    }
    const last = settings.lastRunAt
      ? '最近运行 ' + escapeHtml(formatDate(settings.lastRunAt)) + ' · ' + escapeHtml(relativeTime(settings.lastRunAt)) +
        (settings.lastResult ? ' · ' + escapeHtml(settings.lastResult) : '')
      : '尚未运行自动更新';
    els.scheduleNote.textContent = last + '。';
    els.liveState.textContent = running ? '任务进行中 · 每 2 秒刷新' : '每 5 秒刷新';

    if (running) startFastPoll();
    else stopFastPoll();
  }

  function syncDropdown(input) {
    const dropdown = input.closest('.dropdown');
    if (!dropdown) return;
    const value = input.value;
    const options = $$('.dropdown-option', dropdown);
    const selected = options.find((option) => option.dataset.value === value) || options[0];
    options.forEach((option) => {
      const active = selected && option === selected;
      option.classList.toggle('active', active);
      option.setAttribute('aria-selected', active ? 'true' : 'false');
    });
    const label = dropdown.querySelector('.dropdown-label');
    if (label && selected) label.textContent = selected.textContent;
  }

  function setDropdownValue(input, value) {
    input.value = value;
    syncDropdown(input);
  }

  function closeDropdowns(except) {
    $$('.dropdown.open').forEach((dropdown) => {
      if (dropdown === except) return;
      dropdown.classList.remove('open');
      const trigger = dropdown.querySelector('.dropdown-trigger');
      const menu = dropdown.querySelector('.dropdown-menu');
      if (trigger) trigger.setAttribute('aria-expanded', 'false');
      if (menu) menu.hidden = true;
    });
  }

  function decodedQuery(query) {
    const decode = (value) => {
      try {
        return decodeURIComponent(value.replace(/\+/g, ' '));
      } catch (_) {
        return value;
      }
    };
    return String(query || '').split('&').map((part) => {
      const index = part.indexOf('=');
      if (index < 0) return decode(part);
      return decode(part.slice(0, index)) + '=' + decode(part.slice(index + 1));
    }).join('&');
  }

  function logParams() {
    const params = { limit: 50, offset: state.logOffset };
    const q = els.logQ.value.trim();
    if (q) params.q = q;
    if (els.logStatus.value) params.status = els.logStatus.value;
    if (els.logMethod.value) params.method = els.logMethod.value;
    if (els.logOk.value) params.ok = els.logOk.value;
    const minutes = Number(els.logWindow.value);
    if (minutes) params.since = new Date(Date.now() - minutes * 60000).toISOString();
    return params;
  }

  function renderLogs(data) {
    const items = Array.isArray(data.items) ? data.items : [];
    const summary = data.summary || {};
    const total = Number(data.total) || 0;
    state.logTotal = total;
    if (data.enabled === false) {
      els.logSummary.textContent = '未启用';
      els.logRows.innerHTML = '<tr><td class="log-empty" colspan="6">请求日志未启用</td></tr>';
      els.logCount.textContent = '未启用';
      els.logPrev.disabled = true;
      els.logNext.disabled = true;
      return;
    }
    els.logSummary.textContent = total
      ? '共 ' + formatNumber(total) + ' 条 · 成功率 ' + Number(summary.successRate || 0) + '% · 平均 ' +
        Math.round(Number(summary.avgDurationMs || 0)) + 'ms'
      : '共 0 条';
    if (!items.length) {
      els.logRows.innerHTML = '<tr><td class="log-empty" colspan="6">没有匹配的请求</td></tr>';
    } else {
      els.logRows.innerHTML = items.map((item) => {
        const ok = item.ok === true;
        const duration = Number(item.durationMs) || 0;
        const path = escapeHtml(item.path || '');
        const readable = decodedQuery(item.query);
        const query = readable
          ? '<span class="log-query" title="' + escapeHtml(readable) + '">?' + escapeHtml(readable) + '</span>'
          : '';
        return '<tr>' +
          '<td class="log-time">' + escapeHtml(L.formatDateShort(item.createdAt)) + '</td>' +
          '<td class="log-method">' + escapeHtml(item.method || '') + '</td>' +
          '<td><span class="log-path">' + path + '</span>' + query + '</td>' +
          '<td class="log-ip">' + escapeHtml(item.ip || '') + '</td>' +
          '<td><span class="log-status ' + (ok ? 'ok' : 'bad') + '">' + escapeHtml(String(item.status)) + '</span></td>' +
          '<td class="log-duration' + (duration > 1000 ? ' slow' : '') + '">' + formatNumber(duration) + ' ms</td>' +
          '</tr>';
      }).join('');
    }
    const start = total === 0 ? 0 : state.logOffset + 1;
    const end = Math.min(state.logOffset + 50, total);
    els.logCount.textContent = total ? '第 ' + formatNumber(start) + '–' + formatNumber(end) + ' 条 / 共 ' + formatNumber(total) + ' 条' : '共 0 条';
    els.logPrev.disabled = state.logOffset <= 0;
    els.logNext.disabled = state.logOffset + 50 >= total;
  }

  async function loadLogs() {
    if (state.logLoading || state.redirecting) return;
    state.logLoading = true;
    try {
      const data = await requestJSON('/api/admin/logs', null, logParams());
      renderLogs(data);
    } catch (error) {
      if (error.status === 401 || error.status === 403) {
        state.redirecting = true;
        toast('登录已过期', 'error');
        setTimeout(() => { location.href = '/admin'; }, 700);
        return;
      }
      els.logSummary.textContent = '读取失败';
      toast(error.message || '请求日志读取失败', 'error');
    } finally {
      state.logLoading = false;
    }
  }

  function resetLogs() {
    state.logOffset = 0;
    loadLogs();
  }

  async function loadStatus() {
    if (state.loading || state.redirecting) return;
    state.loading = true;
    try {
      const data = await requestJSON('/api/admin/index/status');
      state.status = data;
      render(data);
    } catch (error) {
      if (error.status === 401 || error.status === 403) {
        state.redirecting = true;
        toast('登录已过期', 'error');
        setTimeout(() => { location.href = '/admin'; }, 700);
        return;
      }
      els.liveState.textContent = '状态读取失败：' + (error.message || '未知错误');
      toast(error.message || '读取状态失败', 'error');
    } finally {
      state.loading = false;
    }
  }

  function startFastPoll() {
    if (state.fastTimer) return;
    state.fastTimer = setInterval(loadStatus, 2000);
  }

  function stopFastPoll() {
    if (!state.fastTimer) return;
    clearInterval(state.fastTimer);
    state.fastTimer = null;
  }

  async function startRefresh(source) {
    try {
      await requestJSON('/api/admin/index/refresh', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' }
      }, { source });
      toast(source === 'amll-db' ? '重建已开始' : '更新已开始');
      await loadStatus();
      startFastPoll();
    } catch (error) {
      toast(error.message || '无法开始更新', 'error');
    }
  }

  async function saveSettings() {
    const payload = {
      autoRefresh: els.autoRefresh.checked,
      intervalHours: Number(els.interval.value),
      source: els.source.value
    };
    els.saveSettings.disabled = true;
    try {
      await requestJSON('/api/admin/settings', {
        method: 'PUT',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(payload)
      });
      state.dirty = false;
      els.saveSettings.classList.add('btn-secondary');
      els.saveSettings.classList.remove('btn-primary');
      toast('计划已保存');
      await loadStatus();
    } catch (error) {
      toast(error.message || '保存失败', 'error');
    } finally {
      els.saveSettings.disabled = false;
    }
  }

  els.refreshRelease.addEventListener('click', () => startRefresh('release'));
  els.rebuild.addEventListener('click', () => {
    els.dialog.classList.add('open');
    els.dialog.setAttribute('aria-hidden', 'false');
  });
  $('#rebuild-cancel').addEventListener('click', () => {
    els.dialog.classList.remove('open');
    els.dialog.setAttribute('aria-hidden', 'true');
  });
  els.dialog.addEventListener('click', (event) => {
    if (event.target === els.dialog) {
      els.dialog.classList.remove('open');
      els.dialog.setAttribute('aria-hidden', 'true');
    }
  });
  $('#rebuild-confirm').addEventListener('click', () => {
    els.dialog.classList.remove('open');
    els.dialog.setAttribute('aria-hidden', 'true');
    startRefresh('amll-db');
  });
  els.saveSettings.addEventListener('click', saveSettings);
  const markDirty = () => {
    state.dirty = true;
    els.scheduleState.textContent = '有未保存更改';
    els.saveSettings.classList.remove('btn-secondary');
    els.saveSettings.classList.add('btn-primary');
  };
  [els.autoRefresh, els.interval, els.source].forEach((element) => {
    element.addEventListener('change', markDirty);
  });
  els.logout.addEventListener('click', async () => {
    try {
      await requestJSON('/api/admin/logout', { method: 'POST' });
    } catch (_) { /* the cookie is cleared server-side even if parsing fails */ }
    location.href = '/admin';
  });
  document.addEventListener('keydown', (event) => {
    if (event.key === 'Escape' && els.dialog.classList.contains('open')) {
      els.dialog.classList.remove('open');
      els.dialog.setAttribute('aria-hidden', 'true');
    }
  });

  document.addEventListener('click', (event) => {
    const trigger = event.target.closest('.dropdown-trigger');
    if (trigger) {
      event.preventDefault();
      const dropdown = trigger.closest('.dropdown');
      const willOpen = !dropdown.classList.contains('open');
      closeDropdowns(dropdown);
      dropdown.classList.toggle('open', willOpen);
      trigger.setAttribute('aria-expanded', willOpen ? 'true' : 'false');
      const menu = dropdown.querySelector('.dropdown-menu');
      if (menu) menu.hidden = !willOpen;
      return;
    }
    const option = event.target.closest('.dropdown-option');
    if (option) {
      const dropdown = option.closest('.dropdown');
      const input = dropdown.querySelector('input[type="hidden"]');
      if (!input) return;
      input.value = option.dataset.value || '';
      syncDropdown(input);
      closeDropdowns();
      input.dispatchEvent(new Event('change', { bubbles: true }));
      return;
    }
    if (!event.target.closest('.dropdown')) closeDropdowns();
  });
  document.addEventListener('keydown', (event) => {
    if (event.key === 'Escape') closeDropdowns();
  });

  let logDebounce = null;
  els.logQ.addEventListener('input', () => {
    clearTimeout(logDebounce);
    logDebounce = setTimeout(resetLogs, 350);
  });
  els.logQ.addEventListener('keydown', (event) => {
    if (event.key === 'Enter') {
      event.preventDefault();
      resetLogs();
    }
  });
  [els.logStatus, els.logMethod, els.logOk, els.logWindow].forEach((element) => {
    element.addEventListener('change', resetLogs);
  });
  els.logRefresh.addEventListener('click', loadLogs);
  els.logPrev.addEventListener('click', () => {
    state.logOffset = Math.max(0, state.logOffset - 50);
    loadLogs();
  });
  els.logNext.addEventListener('click', () => {
    state.logOffset += 50;
    loadLogs();
  });

  loadStatus();
  loadLogs();
  setInterval(loadStatus, 5000);
})();
''';
