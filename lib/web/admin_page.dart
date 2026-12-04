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
      : _login(adminKeyIsDefault: adminKeyIsDefault);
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
<div class="ambient" aria-hidden="true"></div>
${renderHeader(active: 'admin', trailing: authenticated ? '''
  <span class="status-pill"><span class="dot"></span>管理员会话</span>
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

String _login({required bool adminKeyIsDefault}) =>
    '''
<main class="login-wrap">
  <section class="login-card" id="login-card">
    <div class="login-mark">${uiIcon('lock')}</div>
    <h1>管理控制台</h1>
    <p>索引管理需要验证密钥。输入部署时配置的 <code>ADMIN_KEY</code> 才能进入。</p>
    <form class="login-form" id="login-form">
      <label class="field">
        <span class="field-label">管理密钥</span>
        <input class="input" id="admin-key" type="password" autocomplete="current-password"
               spellcheck="false" placeholder="输入 ADMIN_KEY" autofocus>
      </label>
      <div class="login-error" id="login-error"></div>
      <button class="btn btn-primary" type="submit" id="login-button">
        ${uiIcon('lock')}<span>进入控制台</span>
      </button>
    </form>
    <p class="login-foot">
      密钥通过 <code>ADMIN_KEY</code> 环境变量配置${adminKeyIsDefault ? '，当前使用默认值（见 README）' : ''}；
      验证成功后保持 12 小时会话。管理页面不会暴露任何歌词内容，只会修改索引。
    </p>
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
      <p class="eyebrow"><span class="dot"></span>Index Console</p>
      <h1>索引管理</h1>
      <p>查看索引快照、时间信息与运行状态，或者立即刷新 / 全量重建 AMLL 索引。</p>
    </div>
    <div class="admin-actions">
      ${adminKeyIsDefault ? '<span class="status-pill warn" title="通过 ADMIN_KEY 环境变量修改"><span class="dot"></span>默认密钥</span>' : '<span class="status-pill"><span class="dot"></span>自定义密钥</span>'}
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
      <div class="stat-label">${uiIcon('layers')}音源覆盖</div>
      <div class="stat-value" id="stat-sources">—</div>
      <div class="stat-sub" id="stat-sources-sub">等待读取索引信息</div>
    </article>
    <article class="stat-card">
      <div class="stat-label">${uiIcon('clock')}运行时长</div>
      <div class="stat-value" id="stat-uptime">—</div>
      <div class="stat-sub" id="stat-uptime-sub">服务启动时间</div>
    </article>
    <article class="stat-card">
      <div class="stat-label">${uiIcon('server')}歌词缓存</div>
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
          <span class="switch-label">按计划自动刷新索引</span>
          <span class="switch">
            <input type="checkbox" id="auto-refresh">
            <span class="switch-track"><span class="switch-thumb"></span></span>
          </span>
        </label>
        <label class="field">
          <span class="field-label">间隔</span>
          <span class="select-wrap">
            <select class="field-select" id="interval-hours">
              <option value="1">每 1 小时</option>
              <option value="3">每 3 小时</option>
              <option value="6">每 6 小时</option>
              <option value="12">每 12 小时</option>
              <option value="24">每 24 小时</option>
              <option value="72">每 3 天</option>
              <option value="168">每 7 天</option>
              <option value="720">每 30 天</option>
            </select>
            ${uiIcon('chevron')}
          </span>
        </label>
        <label class="field schedule-source-field">
          <span class="field-label">数据源</span>
          <span class="select-wrap">
            <select class="field-select" id="schedule-source">
              <option value="release">预构建索引（Release，快）</option>
              <option value="amll-db">AMLL TTML DB 全量重建（慢）</option>
            </select>
            ${uiIcon('chevron')}
          </span>
        </label>
      </div>
      <div class="schedule-actions">
        <span class="schedule-next" id="schedule-next">—</span>
        <button class="btn btn-secondary btn-sm" type="button" id="save-settings">
          ${uiIcon('check')}<span>保存计划</span>
        </button>
      </div>
      <p class="panel-note" id="schedule-note">自动更新只刷新索引元数据，不会预先下载歌词正文；TTML 仍然按需拉取并缓存。</p>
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

  <div class="admin-footer">
    <span><span class="live-dot"></span><span id="live-state">每 5 秒自动更新</span></span>
    <span>管理 API 需要 <code style="font-family:var(--font-mono)">X-Admin-Key</code> 或登录会话 · <a href="/docs">接口文档</a></span>
  </div>
</main>

<div class="dialog-backdrop" id="rebuild-dialog" aria-hidden="true">
  <div class="dialog" role="dialog" aria-modal="true" aria-labelledby="rebuild-title">
    <div class="dialog-icon">${uiIcon('alert')}</div>
    <h3 id="rebuild-title">全量重建索引？</h3>
    <p>会下载 AMLL TTML DB（约 300MB）并在本机解析全部元数据，耗时取决于网络与磁盘。重建期间搜索仍使用当前索引，完成前不会中断服务。</p>
    <div class="dialog-actions">
      <button class="btn btn-secondary" type="button" id="rebuild-cancel">取消</button>
      <button class="btn btn-primary" type="button" id="rebuild-confirm">开始重建</button>
    </div>
  </div>
</div>
''';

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
    lastJobState: null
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
    logout: $('#logout'), dialog: $('#rebuild-dialog'), liveState: $('#live-state')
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
    els.entriesSub.textContent = index.ready ? '索引已就绪 · 可搜索' : ('状态：' + stateLabel(index.state));
    els.sources.textContent = String(sources.filter((item) => Number(item.entries) > 0).length || Object.keys(counts).length);
    const sourceBits = sources.filter((item) => Number(item.entries) > 0)
      .slice(0, 3).map((item) => L.sourceShort(item.id) + ' ' + formatNumber(item.entries));
    els.sourcesSub.textContent = sourceBits.length ? sourceBits.join(' · ') : '暂无音源数据';
    els.uptime.textContent = formatUptime(server.uptimeSeconds);
    els.uptimeSub.textContent = server.startedAt ? '启动于 ' + L.formatDateShort(server.startedAt) : '服务启动时间';

    const cacheFiles = Number(cache.ttmlFiles) || 0;
    const cacheBytes = Number(cache.ttmlBytes) || 0;
    els.cache.textContent = formatNumber(cacheFiles);
    els.cacheSub.textContent = formatBytes(cacheBytes) + ' · 触发后按需缓存';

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
      row('API 鉴权', server.authEnabled ? 'Token 已启用' : '未启用（开放）') +
      row('管理密钥', server.adminKeyIsDefault ? '默认密钥 · 建议修改' : '自定义密钥') +
      row('限流', Number(server.rateLimitPerMinute) + ' 次 / 分钟') +
      row('上游地址', val(server.rawBase)) +
      row('镜像前缀', val(server.mirrorPrefix, '未设置')) +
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
      if (known) els.interval.value = String(interval);
      els.source.value = settings.source === 'amll-db' ? 'amll-db' : 'release';
    }
    if (schedule.enabled) {
      els.scheduleState.textContent = '已启用';
      els.scheduleNext.innerHTML = schedule.nextRunAt
        ? '下次运行 <strong>' + escapeHtml(formatDate(schedule.nextRunAt)) + '</strong> · ' + escapeHtml(relativeTime(schedule.nextRunAt))
        : '已启用，等待排程';
    } else {
      els.scheduleState.textContent = '已关闭';
      els.scheduleNext.innerHTML = '自动更新已关闭';
    }
    const last = settings.lastRunAt
      ? '最近运行 ' + escapeHtml(formatDate(settings.lastRunAt)) + ' · ' + escapeHtml(relativeTime(settings.lastRunAt)) +
        (settings.lastResult ? ' · ' + escapeHtml(settings.lastResult) : '')
      : '尚未运行过自动更新';
    els.scheduleNote.textContent = last + '。自动更新只刷新索引元数据，不会预先下载歌词正文。';
    els.liveState.textContent = running ? '任务进行中 · 每 2 秒刷新状态' : '每 5 秒自动更新';

    if (running) startFastPoll();
    else stopFastPoll();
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
        toast('管理会话已过期，请重新验证', 'error');
        setTimeout(() => { location.href = '/admin'; }, 700);
        return;
      }
      els.liveState.textContent = '状态读取失败：' + (error.message || '未知错误');
      toast(error.message || '无法读取索引状态', 'error');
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
      toast(source === 'amll-db' ? '全量重建已开始' : '索引更新已开始');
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
      toast('更新计划已保存');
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

  loadStatus();
  setInterval(loadStatus, 5000);
})();
''';
