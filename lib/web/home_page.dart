import 'dart:convert';

import 'theme.dart';

/// The search page served at `/`.
///
/// It is the main face of the service: search, inspect the index, preview a
/// TTML with word-level timing, copy it, or download it. Everything below is
/// server-rendered shell + `/assets/home.js`; there is no build step.
String renderHomePage({
  required bool authEnabled,
  required String indexState,
  required int indexEntries,
  Map<String, int> sourceCounts = const {},
  String? indexBuiltAt,
  String? indexError,
}) {
  final ready = indexEntries > 0;
  final statusClass = ready ? '' : 'warn';
  final statusText = ready ? '索引就绪' : '索引加载中';
  final builtAtAttr = indexBuiltAt == null
      ? ''
      : ' data-built-at="${_escape(indexBuiltAt)}"';
  final sourceMeta = _sourceMeta(sourceCounts);
  final tokenBlock = authEnabled
      ? '''
        <label class="field token-field">
          <span class="field-label">访问 Token</span>
          <input class="input" id="token" autocomplete="off" spellcheck="false"
                 placeholder="sha256(username + password + base url)">
        </label>'''
      : '';
  final errorNote = indexError == null || indexError.isEmpty
      ? ''
      : '<span class="status-pill bad"><span class="dot"></span>索引快照未更新</span>';

  return '''
<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<meta name="theme-color" content="#f5f5f7" media="(prefers-color-scheme: light)">
<meta name="theme-color" content="#000000" media="(prefers-color-scheme: dark)">
<title>Lain TTML · 逐词歌词搜索</title>
<link rel="icon" href="/assets/favicon.svg" type="image/svg+xml">
<link rel="stylesheet" href="/assets/app.css">
</head>
<body>
<div class="ambient" aria-hidden="true"></div>
${renderHeader(active: 'home', trailing: '''
  <span class="status-pill $statusClass" title="$indexState">
    <span class="dot"></span>$statusText
    ${ready ? '<span class="pill-divider"></span>${_escape(_compact(indexEntries))} 首' : ''}
  </span>
  $errorNote
''')}
<main class="container page-pad">
  <section class="hero">
    <p class="eyebrow"><span class="dot"></span>AMLL TTML DB · 逐词时间轴</p>
    <h1>把每一句歌词，<br><span class="gradient-text">落在准确的时间上。</span></h1>
    <p class="lede">
      在 <strong>${_escape(_compact(indexEntries))}</strong> 首逐词歌词里搜索，
      预览真实的时间轴效果，然后一键复制或下载 TTML。
    </p>
    <form class="search-card" id="search-form" autocomplete="off">
      <div class="search-field">
        ${uiIcon('search')}
        <input id="query" type="search" enterkeyhint="search" autocomplete="off"
               placeholder="歌名、艺人、专辑或任意关键词" aria-label="搜索歌词">
        <kbd>/</kbd>
        <button class="btn btn-primary" type="submit" id="search-button">
          ${uiIcon('search')}<span>搜索</span>
        </button>
      </div>
      <div class="search-options">
        <div class="field grow">
          <span class="field-label">音源</span>
          <div class="segmented" id="source-filter" role="tablist" aria-label="音源筛选">
            <button type="button" class="active" data-source="">全部</button>
            <button type="button" data-source="ncm">网易云</button>
            <button type="button" data-source="qq">QQ 音乐</button>
            <button type="button" data-source="am">Apple Music</button>
            <button type="button" data-source="spotify">Spotify</button>
          </div>
        </div>
        <label class="field id-field">
          <span class="field-label">精确音源 ID</span>
          <input class="input" id="source-id" inputmode="text" autocomplete="off"
                 spellcheck="false" placeholder="如 186016">
        </label>
        $tokenBlock
      </div>
      <div class="search-hints">
        <span>支持歌名 / 艺人 / 专辑，也可以直接粘贴音源 ID。</span>
        <button class="link-btn" type="button" id="copy-api">复制调用命令</button>
      </div>
    </form>
    <div class="suggestions" id="suggestions">
      <span>试试</span>
      <button class="chip" type="button" data-query="晴天 周杰伦">晴天 · 周杰伦</button>
      <button class="chip" type="button" data-query="夜に駆ける YOASOBI">夜に駆ける · YOASOBI</button>
      <button class="chip" type="button" data-query="Lemon 米津玄師">Lemon · 米津玄師</button>
      <button class="chip" type="button" data-query="孤勇者 陈奕迅">孤勇者 · 陈奕迅</button>
    </div>
    <div class="index-meta" id="index-meta"$builtAtAttr>
      <span class="meta-item"><span class="meta-dot"></span><strong>${_escape(_compact(indexEntries))}</strong> 首歌词</span>
      $sourceMeta
      <span class="meta-item" id="snapshot-date">快照 —</span>
    </div>
  </section>

  <section class="results-section" aria-live="polite">
    <div class="section-head">
      <h2 id="results-title">搜索结果</h2>
      <div class="section-meta" id="results-meta">输入关键词开始，或直接粘贴音源 ID</div>
    </div>
    <div class="results-grid" id="results"></div>
    <div class="empty-state" id="results-empty">
      <div class="empty-icon">${uiIcon('sparkle')}</div>
      <h3>从一首歌开始</h3>
      <p>歌词来自 AMLL TTML DB，每一行都带有逐词时间轴。搜索后可以预览、复制或下载 TTML。</p>
    </div>
    <div class="load-more-row">
      <button class="btn btn-secondary" type="button" id="load-more" hidden>
        ${uiIcon('arrow')}<span>加载更多</span>
      </button>
    </div>
  </section>
</main>

${renderFooter()}

<div class="sheet-backdrop" id="sheet" aria-hidden="true">
  <div class="sheet" role="dialog" aria-modal="true" aria-labelledby="sheet-title">
    <div class="sheet-head">
      <div class="sheet-heading">
        <div class="sheet-kicker" id="sheet-badges"></div>
        <h2 class="sheet-title" id="sheet-title">歌词预览</h2>
        <p class="sheet-sub" id="sheet-sub"></p>
      </div>
      <button class="btn-icon" type="button" id="sheet-close" aria-label="关闭预览">
        ${uiIcon('close')}
      </button>
    </div>
    <div class="sheet-toolbar">
      <div class="segmented" id="view-switch" role="tablist" aria-label="预览模式">
        <button type="button" class="active" data-view="visual">可视化</button>
        <button type="button" data-view="raw">TTML 原文</button>
      </div>
      <div class="sheet-actions">
        <button class="btn btn-secondary btn-sm" type="button" id="sheet-copy" disabled>
          ${uiIcon('copy')}<span>复制歌词</span>
        </button>
        <button class="btn btn-primary btn-sm" type="button" id="sheet-download" disabled>
          ${uiIcon('download')}<span>下载 .ttml</span>
        </button>
      </div>
    </div>
    <div class="sheet-body" id="sheet-body">
      <div class="sheet-loading" id="sheet-loading">
        <div class="spinner"></div>
        <span>正在获取 TTML…</span>
      </div>
      <div id="sheet-raw" hidden></div>
      <div id="sheet-visual" hidden></div>
    </div>
  </div>
</div>
<div class="toast-stack" id="toast-stack"></div>

<script>window.LAIN_CONFIG = ${_jsonForScript({'authEnabled': authEnabled, 'indexEntries': indexEntries, 'indexState': indexState})};</script>
<script src="/assets/app.js"></script>
<script src="/assets/home.js"></script>
</body>
</html>
''';
}

String _sourceMeta(Map<String, int> counts) {
  const order = ['ncm', 'qq', 'am', 'spotify'];
  const labels = {
    'ncm': '网易云',
    'qq': 'QQ',
    'am': 'Apple',
    'spotify': 'Spotify',
  };
  final buffer = StringBuffer();
  for (final source in order) {
    final count = counts[source] ?? 0;
    if (count == 0) {
      continue;
    }
    buffer.write(
      '<span class="meta-item"><span class="meta-dot source-$source"></span>'
      '${labels[source]} <strong>${_compact(count)}</strong></span>',
    );
  }
  return buffer.toString();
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

/// Page script, served as `/assets/home.js`.
String get homeJs => r'''
(function () {
  'use strict';
  const L = window.Lain;
  const { $, $$, escapeHtml, toast, copyText, downloadText, downloadFilename, requestJSON,
    fetchTTML, formatMatch, formatNumber, formatBytes, formatDuration, formatDateShort,
    sourceLabel } = L;

  const config = window.LAIN_CONFIG || {};
  const queryInput = $('#query');
  const sourceIdInput = $('#source-id');
  const tokenInput = $('#token');
  const resultsEl = $('#results');
  const emptyEl = $('#results-empty');
  const metaEl = $('#results-meta');
  const loadMoreBtn = $('#load-more');
  const sheet = $('#sheet');
  const sheetBody = $('#sheet-body');
  const sheetLoading = $('#sheet-loading');
  const sheetRaw = $('#sheet-raw');
  const sheetVisual = $('#sheet-visual');
  const sheetCopy = $('#sheet-copy');
  const sheetDownload = $('#sheet-download');

  const state = {
    query: '',
    source: '',
    sourceId: '',
    token: '',
    offset: 0,
    total: 0,
    items: [],
    loading: false,
    searched: false,
    sheetItem: null,
    sheetText: '',
    view: 'visual',
    playback: null
  };
  const ttmlCache = new Map();

  if (tokenInput) {
    tokenInput.value = localStorage.getItem('lainToken') || '';
    state.token = tokenInput.value;
    tokenInput.addEventListener('change', () => {
      state.token = tokenInput.value.trim();
      localStorage.setItem('lainToken', state.token);
      toast('Token 已保存在本机', 'success');
    });
  }

  function currentToken() {
    return tokenInput ? tokenInput.value.trim() : '';
  }

  function activeSource() {
    const button = $('#source-filter button.active');
    return button ? button.dataset.source || '' : '';
  }

  function setSource(source) {
    state.source = source || '';
    $$('#source-filter button').forEach((button) => {
      button.classList.toggle('active', (button.dataset.source || '') === state.source);
    });
  }

  function syncUrl() {
    const params = new URLSearchParams();
    if (state.query) params.set('q', state.query);
    if (state.sourceId) params.set('sid', state.sourceId);
    if (state.source) params.set('source', state.source);
    const next = location.pathname + (params.toString() ? '?' + params.toString() : '');
    history.replaceState(null, '', next);
  }

  function showEmpty(title, message) {
    emptyEl.innerHTML = '<div class="empty-icon">' + L.ICONS.sparkle + '</div>' +
      '<h3>' + escapeHtml(title) + '</h3><p>' + escapeHtml(message) + '</p>';
    emptyEl.hidden = false;
  }

  function showDefaultEmpty() {
    emptyEl.innerHTML = '<div class="empty-icon">' + L.ICONS.sparkle + '</div>' +
      '<h3>从一首歌开始</h3>' +
      '<p>歌词来自 AMLL TTML DB，每一行都带有逐词时间轴。搜索后可以预览、复制或下载 TTML。</p>';
    emptyEl.hidden = false;
  }

  function skeletons(count) {
    resultsEl.innerHTML = new Array(count || 4).fill('<div class="skeleton-card"></div>').join('');
    emptyEl.hidden = true;
  }

  function cardHtml(item, index) {
    const ids = Object.entries(item.ids || {}).slice(0, 4);
    const source = escapeHtml(item.source || '');
    const title = escapeHtml(item.title || '(无标题)');
    const artists = (item.artists || []).map(escapeHtml).join(' / ');
    const album = escapeHtml(item.album || '');
    const path = escapeHtml(item.ttmlPath || '');
    const match = escapeHtml(formatMatch(item.match));
    const score = Number(item.score);
    return '<article class="result-card" data-index="' + index + '" style="animation-delay:' +
      Math.min(index, 8) * 35 + 'ms">' +
      '<div class="card-top">' +
        '<span class="source-badge ' + source + '">' + L.ICONS.music + escapeHtml(sourceLabel(item.source)) + '</span>' +
        '<span class="match-chip">' + match + (Number.isFinite(score) ? ' · ' + Math.round(score) : '') + '</span>' +
      '</div>' +
      '<h3 class="card-title" title="' + title + '">' + title + '</h3>' +
      '<p class="card-artists">' + (artists || '未知艺人') + '</p>' +
      '<p class="card-album">' + (album || '未知专辑') + '</p>' +
      '<div class="id-row">' + ids.map(([key, value]) =>
        '<button class="id-chip" type="button" data-action="use-id" data-source-key="' + escapeHtml(key) +
        '" data-id="' + escapeHtml(value) + '" title="用这个 ID 精确搜索"><b>' + escapeHtml(key) + '</b>' +
        escapeHtml(value) + '</button>').join('') + '</div>' +
      '<div class="card-actions">' +
        '<button class="btn btn-primary btn-sm" type="button" data-action="preview">' +
          L.ICONS.play + '<span>预览歌词</span></button>' +
        '<button class="btn-icon" type="button" data-action="copy" title="复制 TTML 歌词" aria-label="复制 TTML 歌词">' + L.ICONS.copy + '</button>' +
        '<button class="btn-icon" type="button" data-action="download" title="下载 TTML 文件" aria-label="下载 TTML 文件">' + L.ICONS.download + '</button>' +
      '</div>' +
      '<div class="card-footnote"><span class="path-text" title="' + path + '">' + path + '</span>' +
        '<span>' + (item.match ? match : '') + '</span></div>' +
      '</article>';
  }

  function renderItems(items, append) {
    if (!append) resultsEl.innerHTML = '';
    const start = append ? state.items.length - items.length : 0;
    const html = items.map((item, offset) => cardHtml(item, start + offset)).join('');
    resultsEl.insertAdjacentHTML('beforeend', html);
    emptyEl.hidden = true;
  }

  function updateMeta() {
    if (!state.searched) {
      metaEl.textContent = '输入关键词开始，或直接粘贴音源 ID';
      return;
    }
    metaEl.innerHTML = '共 <strong>' + formatNumber(state.total) + '</strong> 条匹配，已显示 ' +
      formatNumber(state.items.length) + ' 条';
  }

  async function runSearch(options) {
    const opts = options || {};
    const query = queryInput.value.trim();
    const sourceId = sourceIdInput.value.trim();
    const source = activeSource();
    if (!query && !sourceId) {
      toast('输入歌名、艺人或音源 ID', 'info');
      queryInput.focus();
      return;
    }
    if (state.loading) return;
    state.query = query;
    state.sourceId = sourceId;
    state.source = source;
    state.loading = true;
    state.searched = true;
    if (!opts.append) {
      state.offset = 0;
      state.items = [];
      skeletons(4);
      resultsEl.setAttribute('aria-busy', 'true');
    }
    updateMeta();
    syncUrl();
    try {
      const body = await requestJSON('/api/search', null, {
        q: query || null,
        sourceId: sourceId || null,
        source: source || null,
        limit: 20,
        offset: state.offset,
        token: currentToken() || null
      });
      const items = body.items || [];
      state.total = body.total || 0;
      state.items = state.items.concat(items);
      state.offset = state.items.length;
      if (state.items.length === 0) {
        resultsEl.innerHTML = '';
        showEmpty('没有找到匹配的歌词', '换一个关键词，或者用音源 ID 精确查找。AMLL TTML DB 也收录了中文、日文与英文歌曲。');
      } else {
        renderItems(items, !!opts.append);
      }
      loadMoreBtn.hidden = state.items.length >= state.total;
      updateMeta();
      if (opts.openFirst && state.items.length > 0) {
        openPreview(state.items[0]);
      }
    } catch (error) {
      if (opts.append && state.items.length) {
        toast(error.message || '加载更多失败', 'error');
        return;
      }
      resultsEl.innerHTML = '';
      loadMoreBtn.hidden = true;
      if (error.status === 403) {
        showEmpty('需要访问 Token', '这个部署开启了 API 鉴权，请在搜索卡片的 Token 输入框里填写后重试。');
      } else if (error.status === 503) {
        showEmpty('索引还在加载', '服务刚启动，索引尚未就绪。稍等几秒后重试。');
      } else {
        showEmpty('搜索失败', error.message || '请稍后重试。');
      }
      metaEl.textContent = '请求未完成';
    } finally {
      state.loading = false;
      resultsEl.removeAttribute('aria-busy');
    }
  }

  async function getTTML(item) {
    const key = item.source + ':' + item.ttmlId;
    if (ttmlCache.has(key)) return ttmlCache.get(key);
    const text = await fetchTTML(item, currentToken());
    ttmlCache.set(key, text);
    return text;
  }

  async function copyItem(item) {
    try {
      const text = await getTTML(item);
      const ok = await copyText(text);
      toast(ok ? '已复制 TTML 歌词' : '复制失败，请打开预览后手动复制', ok ? 'success' : 'error');
    } catch (error) {
      toast(error.message || '获取歌词失败', 'error');
    }
  }

  async function downloadItem(item) {
    try {
      const text = await getTTML(item);
      downloadText(text, downloadFilename(item, 'ttml'));
      toast('已开始下载 .ttml 文件');
    } catch (error) {
      toast(error.message || '下载失败', 'error');
    }
  }

  async function withBusy(button, work) {
    const original = button.innerHTML;
    button.disabled = true;
    button.innerHTML = '<span class="spinner" style="width:15px;height:15px;border-width:2px"></span>';
    try {
      await work();
    } finally {
      button.disabled = false;
      button.innerHTML = original;
    }
  }

  resultsEl.addEventListener('click', (event) => {
    const actionEl = event.target.closest('[data-action]');
    if (!actionEl) return;
    const card = actionEl.closest('.result-card');
    if (!card) return;
    const item = state.items[Number(card.dataset.index)];
    if (!item) return;
    const action = actionEl.dataset.action;
    if (action === 'preview') {
      openPreview(item);
    } else if (action === 'copy') {
      withBusy(actionEl, () => copyItem(item));
    } else if (action === 'download') {
      withBusy(actionEl, () => downloadItem(item));
    } else if (action === 'use-id') {
      queryInput.value = '';
      sourceIdInput.value = actionEl.dataset.id;
      setSource(actionEl.dataset.sourceKey || '');
      runSearch({});
    }
  });

  loadMoreBtn.addEventListener('click', () => {
    if (state.loading) return;
    state.offset = state.items.length;
    runSearch({ append: true });
  });

  // ---------- preview sheet ----------
  function setSheetChrome(item) {
    $('#sheet-title').textContent = item.title || '(无标题)';
    $('#sheet-sub').textContent = [item.artists && item.artists.length ? item.artists.join(' / ') : null,
      item.album, item.sourceLabel || sourceLabel(item.source)].filter(Boolean).join(' · ');
    $('#sheet-badges').innerHTML =
      '<span class="source-badge ' + escapeHtml(item.source) + '">' + L.ICONS.music +
      escapeHtml(sourceLabel(item.source)) + '</span>' +
      '<span class="match-chip">' + escapeHtml(formatMatch(item.match)) + '</span>';
  }

  function openPreview(item) {
    state.sheetItem = item;
    state.sheetText = '';
    state.view = 'visual';
    setSheetChrome(item);
    sheetRaw.hidden = true;
    sheetVisual.hidden = true;
    sheetLoading.hidden = false;
    sheetCopy.disabled = true;
    sheetDownload.disabled = true;
    $$('#view-switch button').forEach((button) => button.classList.toggle('active', button.dataset.view === 'visual'));
    sheet.classList.add('open');
    sheet.setAttribute('aria-hidden', 'false');
    document.body.style.overflow = 'hidden';
    stopPlayback();
    getTTML(item).then((text) => {
      if (state.sheetItem !== item) return;
      state.sheetText = text;
      sheetLoading.hidden = true;
      sheetCopy.disabled = false;
      sheetDownload.disabled = false;
      if (state.view === 'visual') renderVisual(text, item);
      else renderRaw(text);
    }).catch((error) => {
      sheetLoading.hidden = true;
      sheetVisual.hidden = false;
      sheetVisual.innerHTML = '<div class="stage-empty">' + escapeHtml(error.message || '获取 TTML 失败') + '</div>';
      toast(error.message || '获取 TTML 失败', 'error');
    });
  }

  function closePreview() {
    stopPlayback();
    sheet.classList.remove('open');
    sheet.setAttribute('aria-hidden', 'true');
    document.body.style.overflow = '';
    state.sheetItem = null;
  }

  function setView(view) {
    state.view = view;
    $$('#view-switch button').forEach((button) => button.classList.toggle('active', button.dataset.view === view));
    if (!state.sheetText) return;
    if (view === 'raw') {
      stopPlayback();
      renderRaw(state.sheetText);
    } else {
      renderVisual(state.sheetText, state.sheetItem);
    }
  }

  function renderRaw(text) {
    sheetVisual.hidden = true;
    sheetRaw.hidden = false;
    const paragraphs = (text.match(/<p\b/gi) || []).length;
    sheetRaw.innerHTML = '<div class="raw-view">' +
      '<div class="raw-meta"><span>' + formatBytes(new Blob([text]).size) + '</span>' +
      '<span class="dotsep"></span><span>' + formatNumber(text.length) + ' 字符</span>' +
      '<span class="dotsep"></span><span>' + formatNumber(paragraphs) + ' 个歌词段落</span>' +
      '<span class="dotsep"></span><span>' + escapeHtml(state.sheetItem ? state.sheetItem.ttmlPath : '') + '</span></div>' +
      '<pre class="raw-code" id="raw-code"></pre></div>';
    $('#raw-code').textContent = text;
  }

  function parseTime(value) {
    if (value == null) return null;
    const text = String(value).trim();
    if (!text) return null;
    const match = text.match(/^(?:(\d+):)?(\d{1,2}):(\d{1,2}(?:\.\d+)?)$/);
    if (!match) {
      const number = Number(text);
      return Number.isFinite(number) ? number : null;
    }
    return Number(match[1] || 0) * 3600 + Number(match[2]) * 60 + Number(match[3]);
  }

  function tagName(node) {
    return node && node.nodeName ? String(node.nodeName).toLowerCase() : '';
  }

  function roleOf(node) {
    if (!node.getAttribute) return '';
    return node.getAttribute('ttm:role') ||
      node.getAttributeNS('http://www.w3.org/ns/ttml#metadata', 'role') || '';
  }

  function parseTTML(text, item) {
    const doc = new DOMParser().parseFromString(text, 'application/xml');
    if (doc.getElementsByTagName('parsererror').length) {
      throw new Error('TTML 解析失败，切换到原文查看');
    }
    const paragraphs = Array.from(doc.getElementsByTagName('p'));
    const lines = [];
    for (const paragraph of paragraphs) {
      const lineBegin = parseTime(paragraph.getAttribute('begin')) ?? 0;
      const lineEnd = parseTime(paragraph.getAttribute('end')) ?? lineBegin;
      const words = [];
      let translation = '';
      let roman = '';
      const walk = (node) => {
        if (node.nodeType === 3) {
          const value = node.nodeValue || '';
          if (value.trim()) {
            words.push({ text: value, begin: lineBegin, end: lineEnd });
          } else if (value && words.length) {
            words[words.length - 1].text += value;
          }
          return;
        }
        if (node.nodeType !== 1) return;
        const name = tagName(node);
        const role = roleOf(node);
        if (role === 'x-translation') { translation += ' ' + node.textContent; return; }
        if (role === 'x-roman') { roman += ' ' + node.textContent; return; }
        const childSpans = Array.from(node.children || []).filter((child) => tagName(child) === 'span');
        const begin = parseTime(node.getAttribute('begin')) ?? lineBegin;
        const end = parseTime(node.getAttribute('end')) ?? lineEnd;
        if (name === 'span' && childSpans.length === 0) {
          const value = node.textContent || '';
          if (value) words.push({ text: value, begin: begin, end: end });
          return;
        }
        for (const child of Array.from(node.childNodes || [])) walk(child);
      };
      walk(paragraph);
      if (!words.length && translation.trim()) {
        words.push({ text: translation.trim(), begin: lineBegin, end: lineEnd });
        translation = '';
      }
      if (!words.length && !translation.trim() && !roman.trim()) continue;
      lines.push({
        begin: lineBegin,
        end: Math.max(lineEnd, lineBegin),
        words,
        translation: translation.replace(/\s+/g, ' ').trim(),
        roman: roman.replace(/\s+/g, ' ').trim()
      });
    }
    lines.sort((a, b) => a.begin - b.begin || a.end - b.end);
    const body = doc.getElementsByTagName('body')[0];
    let duration = body ? parseTime(body.getAttribute('dur')) : null;
    if (!duration) {
      duration = lines.reduce((max, line) => Math.max(max, line.end), 0);
    }
    const meta = {};
    for (const node of Array.from(doc.getElementsByTagName('amll:meta'))) {
      const key = node.getAttribute('key');
      const value = node.getAttribute('value');
      if (key && value) meta[key] = value;
    }
    return {
      title: meta.musicName || (item && item.title) || '未命名歌词',
      artists: meta.artists || ((item && item.artists || []).join(' / ')),
      album: meta.album || (item && item.album) || '',
      duration: duration || 0,
      lines
    };
  }

  function lineHtml(line, index) {
    const words = line.words.map((word) =>
      '<span class="word" data-start="' + word.begin + '" data-end="' + word.end + '">' +
      escapeHtml(word.text) + '</span>').join('');
    return '<div class="lyric-line" data-line="' + index + '" data-start="' + line.begin +
      '" data-end="' + line.end + '">' +
      '<p class="lyric-main">' + words + '</p>' +
      (line.roman ? '<p class="lyric-roman">' + escapeHtml(line.roman) + '</p>' : '') +
      (line.translation ? '<p class="lyric-sub">' + escapeHtml(line.translation) + '</p>' : '') +
      '</div>';
  }

  function renderVisual(text, item) {
    sheetRaw.hidden = true;
    sheetVisual.hidden = false;
    stopPlayback();
    let data;
    try {
      data = parseTTML(text, item);
    } catch (error) {
      sheetVisual.innerHTML = '<div class="stage-empty">' + escapeHtml(error.message) + '</div>';
      return;
    }
    if (!data.lines.length) {
      sheetVisual.innerHTML = '<div class="stage-empty">TTML 里没有可解析的逐行歌词，切换到「TTML 原文」查看。</div>';
      return;
    }
    const stage = document.createElement('div');
    stage.className = 'lyric-stage';
    stage.innerHTML =
      '<div class="stage-head"><div><h3 class="stage-title">' + escapeHtml(data.title) + '</h3>' +
      '<p class="stage-artist">' + escapeHtml([data.artists, data.album].filter(Boolean).join(' · ')) + '</p></div>' +
      '<span class="stage-badge">' + L.ICONS.music + ' ' + data.lines.length + ' 行 · ' +
      formatDuration(data.duration) + '</span></div>' +
      '<div class="lyrics-scroller" id="lyrics-scroller">' +
      data.lines.map(lineHtml).join('') + '</div>' +
      '<div class="stage-player">' +
      '<button class="play-btn" type="button" id="play-button" aria-label="播放时间轴">' + L.ICONS.play + '</button>' +
      '<span class="time" id="time-current">0:00</span>' +
      '<input class="scrub" id="scrub" type="range" min="0" max="' + Math.max(1, data.duration) +
      '" step="0.01" value="0" aria-label="播放进度">' +
      '<span class="time" id="time-total">' + formatDuration(data.duration) + '</span>' +
      '</div>';
    sheetVisual.innerHTML = '';
    sheetVisual.appendChild(stage);
    const scroller = $('#lyrics-scroller');
    const firstBegin = data.lines[0].begin || 0;
    state.playback = {
      data,
      scroller,
      current: firstBegin,
      playing: false,
      raf: 0,
      last: 0,
      active: -1,
      lineEls: $$('.lyric-line', scroller),
      wordEls: $$('.word', scroller)
    };
    $$('.lyric-line', scroller).forEach((el) => {
      el.addEventListener('click', () => seek(Number(el.dataset.start) || 0));
    });
    $('#play-button').addEventListener('click', togglePlayback);
    $('#scrub').addEventListener('input', (event) => seek(Number(event.target.value)));
    updatePlayback(firstBegin, true);
  }

  function updatePlayback(time, force) {
    const playback = state.playback;
    if (!playback) return;
    const data = playback.data;
    let active = -1;
    for (let i = 0; i < data.lines.length; i++) {
      const line = data.lines[i];
      if (time >= line.begin && time < Math.max(line.end, line.begin + 0.001)) { active = i; break; }
      if (time >= line.end) active = -1;
    }
    if (active === -1) {
      // Before the first line or in an instrumental gap: keep the closest
      // previous line as the visual anchor.
      for (let i = data.lines.length - 1; i >= 0; i--) {
        if (time >= data.lines[i].begin) { active = i; break; }
      }
    }
    if (force || active !== playback.active) {
      playback.active = active;
      playback.lineEls.forEach((el, index) => {
        el.classList.toggle('active', index === active);
        el.classList.toggle('sung', time >= (data.lines[index].end || 0));
      });
      if (active >= 0) {
        const target = playback.lineEls[active];
        const top = target.offsetTop - playback.scroller.clientHeight / 2 + target.offsetHeight / 2;
        playback.scroller.scrollTo({ top: Math.max(0, top), behavior: force ? 'auto' : 'smooth' });
      }
    }
    playback.wordEls.forEach((el) => {
      const begin = Number(el.dataset.start);
      const end = Number(el.dataset.end);
      el.classList.toggle('sung', time >= end);
      el.classList.toggle('active', time >= begin && time < end);
    });
    const scrub = $('#scrub');
    if (scrub) scrub.value = String(Math.min(time, Number(scrub.max)));
    const current = $('#time-current');
    if (current) current.textContent = formatDuration(time);
  }

  function seek(time) {
    const playback = state.playback;
    if (!playback) return;
    playback.current = L.clamp(time, 0, playback.data.duration || time);
    playback.last = 0;
    updatePlayback(playback.current, true);
  }

  function togglePlayback() {
    const playback = state.playback;
    if (!playback) return;
    if (playback.playing) { stopPlayback(); return; }
    if (!playback.data.duration) { toast('这份 TTML 没有可用的时间轴', 'info'); return; }
    if (playback.current >= playback.data.duration - 0.01) playback.current = 0;
    playback.playing = true;
    playback.last = performance.now();
    $('#play-button').innerHTML = L.ICONS.pause;
    $('#play-button').setAttribute('aria-label', '暂停');
    const frame = (now) => {
      if (!playback.playing) return;
      const delta = Math.max(0, (now - playback.last) / 1000);
      playback.last = now;
      playback.current = Math.min(playback.data.duration, playback.current + delta);
      updatePlayback(playback.current, false);
      if (playback.current >= playback.data.duration) {
        stopPlayback();
        return;
      }
      playback.raf = requestAnimationFrame(frame);
    };
    playback.raf = requestAnimationFrame(frame);
  }

  function stopPlayback() {
    const playback = state.playback;
    if (!playback) return;
    playback.playing = false;
    if (playback.raf) cancelAnimationFrame(playback.raf);
    playback.raf = 0;
    const button = $('#play-button');
    if (button) {
      button.innerHTML = L.ICONS.play;
      button.setAttribute('aria-label', '播放时间轴');
    }
  }

  sheetCopy.addEventListener('click', async () => {
    if (!state.sheetText) return;
    const ok = await copyText(state.sheetText);
    toast(ok ? '已复制 TTML 歌词' : '复制失败，请手动选择原文', ok ? 'success' : 'error');
  });
  sheetDownload.addEventListener('click', () => {
    if (!state.sheetText || !state.sheetItem) return;
    downloadText(state.sheetText, downloadFilename(state.sheetItem, 'ttml'));
    toast('已开始下载 .ttml 文件');
  });
  $('#view-switch').addEventListener('click', (event) => {
    const button = event.target.closest('[data-view]');
    if (button) setView(button.dataset.view);
  });
  $('#sheet-close').addEventListener('click', closePreview);
  sheet.addEventListener('click', (event) => {
    if (event.target === sheet) closePreview();
  });

  // ---------- input wiring ----------
  $('#search-form').addEventListener('submit', (event) => {
    event.preventDefault();
    runSearch({});
  });
  $('#source-filter').addEventListener('click', (event) => {
    const button = event.target.closest('[data-source]');
    if (!button) return;
    setSource(button.dataset.source || '');
    if (state.searched) runSearch({});
  });
  sourceIdInput.addEventListener('keydown', (event) => {
    if (event.key === 'Enter') { event.preventDefault(); runSearch({}); }
  });
  $('#suggestions').addEventListener('click', (event) => {
    const chip = event.target.closest('[data-query]');
    if (!chip) return;
    queryInput.value = chip.dataset.query;
    sourceIdInput.value = '';
    setSource('');
    runSearch({});
  });
  $('#copy-api').addEventListener('click', async () => {
    const params = new URLSearchParams();
    if (queryInput.value.trim()) params.set('q', queryInput.value.trim());
    if (sourceIdInput.value.trim()) params.set('sourceId', sourceIdInput.value.trim());
    if (activeSource()) params.set('source', activeSource());
    if (currentToken()) params.set('token', currentToken());
    const url = location.origin + '/api/search' + (params.toString() ? '?' + params.toString() : '');
    const ok = await copyText("curl '" + url + "'");
    toast(ok ? '已复制 curl 调用命令' : '复制失败', ok ? 'success' : 'error');
  });
  document.addEventListener('keydown', (event) => {
    if (event.key === 'Escape' && sheet.classList.contains('open')) closePreview();
    if (event.key === '/' && !/^(INPUT|TEXTAREA|SELECT)$/.test(document.activeElement.tagName)) {
      event.preventDefault();
      queryInput.focus();
    }
  });

  const snapshot = document.getElementById('index-meta');
  if (snapshot && snapshot.dataset.builtAt) {
    const label = $('#snapshot-date');
    if (label) label.textContent = '快照 ' + formatDateShort(snapshot.dataset.builtAt);
  }

  // Restore a search from the URL so a result is shareable.
  const params = new URLSearchParams(location.search);
  if (params.get('q')) queryInput.value = params.get('q');
  if (params.get('sid')) sourceIdInput.value = params.get('sid');
  setSource(params.get('source') || '');
  if (queryInput.value || sourceIdInput.value) {
    runSearch({ openFirst: params.get('open') === '1' });
  }
})();
''';
