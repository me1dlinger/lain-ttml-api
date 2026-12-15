/* Static GitHub Pages client for lain-ttml-api.
 *
 * There is no backend here: the index is downloaded from the repository and
 * TTML files are fetched from AMLL's public mirrors. Search and grouping run
 * entirely in the browser.
 */
(function () {
  'use strict';

  const L = window.Lain;
  const $ = L.$;
  const $$ = L.$$;
  const escapeHtml = L.escapeHtml;
  const formatNumber = L.formatNumber;
  const formatBytes = L.formatBytes;
  const formatDuration = L.formatDuration;
  const formatMatch = L.formatMatch;
  const sourceLabel = L.sourceLabel;
  const toast = L.toast;
  const copyText = L.copyText;
  const downloadText = L.downloadText;
  const downloadFilename = L.downloadFilename;
  const formatDateShort = L.formatDateShort;

  // Edit these two constants when forking to another account/repository.
  const INDEX_API = 'https://api.github.com/repos/me1dlinger/lain-ttml-api/commits/main';
  const INDEX_URLS = [
    'https://raw.githubusercontent.com/me1dlinger/lain-ttml-api/main/data/amll-index.json.gz',
    'https://cdn.jsdelivr.net/gh/me1dlinger/lain-ttml-api@main/data/amll-index.json.gz',
    './data/amll-index.json.gz',
  ];
  const TTML_BASES = [
    'https://cdn.jsdelivr.net/gh/amll-dev/amll-ttml-db@main',
    'https://raw.githubusercontent.com/amll-dev/amll-ttml-db/main',
  ];
  const SOURCE_DIRS = {
    ncm: 'ncm-lyrics',
    qq: 'qq-lyrics',
    am: 'am-lyrics',
    spotify: 'spotify-lyrics',
  };
  const SOURCE_ORDER = ['ncm', 'qq', 'am', 'spotify'];

  const statusEl = $('#index-status');
  const queryInput = $('#query');
  const sourceIdInput = $('#source-id');
  const resultsEl = $('#results');
  const emptyEl = $('#results-empty');
  const metaEl = $('#results-meta');
  const loadMoreBtn = $('#load-more');
  const sheet = $('#sheet');
  const sheetLoading = $('#sheet-loading');
  const sheetRaw = $('#sheet-raw');
  const sheetVisual = $('#sheet-visual');
  const sheetCopy = $('#sheet-copy');
  const sheetDownload = $('#sheet-download');

  const state = {
    ready: false,
    entries: [],
    builtAt: null,
    sourceCommit: '',
    groups: [],
    groupMap: new Map(),
    hits: 0,
    visible: 20,
    searched: false,
    sheetItem: null,
    sheetText: '',
    view: 'visual',
    apiBase: '',
    apiKey: '',
    playback: null,
  };
  const ttmlCache = new Map();

  // Optional API mode: when an API base and key are configured, search and
  // TTML go through the Lain service instead of the local index.
  const KEY_STORAGE = 'lain-ttml-api-key';
  const BASE_STORAGE = 'lain-ttml-api-base';
  const KEY_DB = 'lain-ttml-site';
  const KEY_STORE = 'keys';
  const KEY_ID = 'api-key';

  function encryptedStorageAvailable() {
    return !!(window.crypto && window.crypto.subtle && window.indexedDB);
  }

  function openKeyDb() {
    return new Promise((resolve, reject) => {
      const request = indexedDB.open(KEY_DB, 1);
      request.onupgradeneeded = () => {
        if (!request.result.objectStoreNames.contains(KEY_STORE)) {
          request.result.createObjectStore(KEY_STORE);
        }
      };
      request.onsuccess = () => resolve(request.result);
      request.onerror = () => reject(request.error);
    });
  }

  async function idbGet(key) {
    const db = await openKeyDb();
    return new Promise((resolve, reject) => {
      const request = db.transaction(KEY_STORE, 'readonly').objectStore(KEY_STORE).get(key);
      request.onsuccess = () => resolve(request.result);
      request.onerror = () => reject(request.error);
    });
  }

  async function idbPut(key, value) {
    const db = await openKeyDb();
    return new Promise((resolve, reject) => {
      const request = db.transaction(KEY_STORE, 'readwrite').objectStore(KEY_STORE).put(value, key);
      request.onsuccess = () => resolve();
      request.onerror = () => reject(request.error);
    });
  }

  async function idbDelete(key) {
    const db = await openKeyDb();
    return new Promise((resolve, reject) => {
      const request = db.transaction(KEY_STORE, 'readwrite').objectStore(KEY_STORE).delete(key);
      request.onsuccess = () => resolve();
      request.onerror = () => reject(request.error);
    });
  }

  function toBase64(buffer) {
    const bytes = new Uint8Array(buffer);
    let binary = '';
    for (const byte of bytes) binary += String.fromCharCode(byte);
    return btoa(binary);
  }

  function fromBase64(value) {
    const binary = atob(String(value || ''));
    const bytes = new Uint8Array(binary.length);
    for (let i = 0; i < binary.length; i += 1) bytes[i] = binary.charCodeAt(i);
    return bytes;
  }

  async function readStoredKey() {
    if (!encryptedStorageAvailable()) return localStorage.getItem(KEY_STORAGE) || '';
    const raw = localStorage.getItem(KEY_STORAGE);
    if (!raw) return '';
    try {
      const record = JSON.parse(raw);
      const cryptoKey = await idbGet(KEY_ID);
      if (!cryptoKey) return '';
      const plain = await window.crypto.subtle.decrypt(
        { name: 'AES-GCM', iv: fromBase64(record.iv) },
        cryptoKey,
        fromBase64(record.data),
      );
      return new TextDecoder().decode(plain);
    } catch (_) {
      return '';
    }
  }

  async function saveStoredKey(key) {
    if (!encryptedStorageAvailable()) {
      localStorage.setItem(KEY_STORAGE, key);
      return;
    }
    let cryptoKey = await idbGet(KEY_ID);
    if (!cryptoKey) {
      cryptoKey = await window.crypto.subtle.generateKey(
        { name: 'AES-GCM', length: 256 },
        false,
        ['encrypt', 'decrypt'],
      );
      await idbPut(KEY_ID, cryptoKey);
    }
    const iv = window.crypto.getRandomValues(new Uint8Array(12));
    const data = await window.crypto.subtle.encrypt(
      { name: 'AES-GCM', iv },
      cryptoKey,
      new TextEncoder().encode(key),
    );
    localStorage.setItem(KEY_STORAGE, JSON.stringify({
      v: 1,
      iv: toBase64(iv),
      data: toBase64(data),
    }));
  }

  async function clearStoredKey() {
    localStorage.removeItem(BASE_STORAGE);
    localStorage.removeItem(KEY_STORAGE);
    try {
      await idbDelete(KEY_ID);
    } catch (_) {
      // The database may never have been created.
    }
  }

  function apiMode() {
    return !!(state.apiBase && state.apiKey);
  }

  function apiUrl(path, params) {
    const url = new URL(state.apiBase.replace(/\/+$/, '') + path);
    Object.entries(params || {}).forEach(([name, value]) => {
      if (value !== '' && value != null) url.searchParams.set(name, value);
    });
    return url.toString();
  }

  async function apiRequest(path, params) {
    let response;
    try {
      response = await fetch(apiUrl(path, params), {
        headers: { 'X-API-Key': state.apiKey },
        credentials: 'omit',
      });
    } catch (_) {
      throw new Error('无法连接 API，请检查地址与网络');
    }
    let payload = null;
    try {
      payload = await response.json();
    } catch (_) {
      // Non-JSON responses are handled below.
    }
    if (!response.ok || !payload || payload.code !== 200) {
      const error = new Error((payload && payload.msg) || ('HTTP ' + response.status));
      error.status = response.status;
      error.code = payload ? payload.code : 0;
      throw error;
    }
    return payload.body;
  }

  function apiEntry(item) {
    const source = String(item.source || '');
    const ttmlId = String(item.ttmlId || '');
    return {
      source,
      ttmlId,
      title: String(item.title || ''),
      artists: Array.isArray(item.artists) ? item.artists.map(String) : [],
      album: String(item.album || ''),
      ids: item.ids && typeof item.ids === 'object' ? item.ids : {},
      author: String(item.author || ''),
      ttmlPath: String(item.ttmlPath || '') || (SOURCE_DIRS[source] || source) + '/' + ttmlId + '.ttml',
    };
  }

  async function runApiSearch(query, sourceId, source, seq) {
    const params = { limit: 100 };
    if (query) params.q = query;
    if (sourceId) params.sourceId = sourceId;
    if (source) params.source = source;
    try {
      const body = await apiRequest('/api/search', params);
      if (seq !== searchSeq) return;
      const items = Array.isArray(body && body.items) ? body.items : [];
      state.hits = Number(body && body.total) || items.length;
      state.groups = [];
      state.groupMap = new Map();
      addToGroups(items.map((item) => ({
        entry: apiEntry(item),
        score: Number(item.score) || 0,
        match: String(item.match || ''),
      })));
      if (!state.groups.length) {
        resultsEl.innerHTML = '';
        showEmpty('没有结果', '换一个关键词，或使用音源 ID。');
        loadMoreBtn.hidden = true;
        updateMeta();
        return;
      }
      renderGroups(true);
    } catch (error) {
      if (seq !== searchSeq) return;
      state.groups = [];
      state.groupMap = new Map();
      state.hits = 0;
      resultsEl.innerHTML = '';
      loadMoreBtn.hidden = true;
      if (error.status === 403) {
        metaEl.textContent = '请求被拒绝';
        showEmpty('密钥无效', '在「密钥」中填写有效的 API 密钥。', L.ICONS.alert);
      } else {
        metaEl.textContent = '请求失败';
        showEmpty('API 请求失败', error.message || '检查 API 地址与网络。', L.ICONS.alert);
      }
    }
  }

  function updateKeyButton() {
    $('#key-button').classList.toggle('configured', !!state.apiKey);
    $('#key-button').title = state.apiKey ? 'API 密钥（已配置）' : '配置 API 密钥';
  }

  function openKeyPanel() {
    $('#key-error').textContent = '';
    $('#key-panel').hidden = false;
    $('#key-button').setAttribute('aria-expanded', 'true');
    $('#api-key').focus();
  }

  function closeKeyPanel() {
    $('#key-panel').hidden = true;
    $('#key-button').setAttribute('aria-expanded', 'false');
  }

  async function loadKeySettings() {
    state.apiBase = localStorage.getItem(BASE_STORAGE) || '';
    state.apiKey = await readStoredKey();
    if (state.apiBase) $('#api-base').value = state.apiBase;
    if (state.apiKey) $('#api-key').value = state.apiKey;
    updateKeyButton();
  }

  async function saveKeyPanel() {
    const base = $('#api-base').value.trim().replace(/\/+$/, '');
    const key = $('#api-key').value.trim();
    const errorEl = $('#key-error');
    errorEl.textContent = '';
    if (!base) {
      errorEl.textContent = '填写 API 地址';
      return;
    }
    if (!/^https?:\/\/.+/i.test(base)) {
      errorEl.textContent = 'API 地址需以 http:// 或 https:// 开头';
      return;
    }
    if (!key) {
      errorEl.textContent = '填写 API 密钥';
      return;
    }
    const button = $('#key-save');
    button.disabled = true;
    try {
      let response;
      try {
        response = await fetch(base + '/api/stats', {
          headers: { 'X-API-Key': key },
          credentials: 'omit',
        });
      } catch (_) {
        errorEl.textContent = '无法连接 API，检查地址与网络';
        return;
      }
      if (response.status === 403) {
        errorEl.textContent = '密钥不正确';
        return;
      }
      if (!response.ok) {
        errorEl.textContent = 'API 返回 HTTP ' + response.status;
        return;
      }
      await saveStoredKey(key);
      localStorage.setItem(BASE_STORAGE, base);
      state.apiBase = base;
      state.apiKey = key;
      state.ready = true;
      updateKeyButton();
      setStatus('', 'API 已连接');
      if (!state.searched) {
        metaEl.textContent = '输入关键词或音源 ID';
        showEmpty('输入关键词搜索', '可搜索歌名、艺人、专辑或音源 ID。');
      }
      closeKeyPanel();
      toast('密钥已保存');
      if (state.searched) runSearch();
    } catch (_) {
      errorEl.textContent = '保存失败，浏览器存储不可用';
    } finally {
      button.disabled = false;
    }
  }

  async function switchToLocal() {
    if (!state.entries.length) {
      state.ready = false;
      const ready = await loadIndex();
      if (!ready) return;
    } else {
      state.ready = true;
      setStatus('', '索引就绪', state.entries.length, true);
      renderIndexMeta();
    }
    if (queryInput.value.trim() || sourceIdInput.value.trim()) runSearch();
    else resetHome();
  }

  function fetchWithTimeout(url, timeout, cache) {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), timeout);
    const options = { signal: controller.signal };
    if (cache) options.cache = cache;
    return fetch(url, options).finally(() => clearTimeout(timer));
  }

  async function decodeIndex(buffer) {
    const bytes = new Uint8Array(buffer);
    if (bytes[0] === 0x1f && bytes[1] === 0x8b) {
      if (!('DecompressionStream' in window)) {
        throw new Error('当前浏览器不支持 gzip 解压');
      }
      const stream = new Blob([buffer]).stream().pipeThrough(new DecompressionStream('gzip'));
      return JSON.parse(await new Response(stream).text());
    }
    return JSON.parse(new TextDecoder().decode(bytes));
  }

  async function fetchIndex(url) {
    const response = await fetchWithTimeout(url, 20000, 'no-cache');
    if (!response.ok) {
      throw new Error('HTTP ' + response.status);
    }
    const payload = await decodeIndex(await response.arrayBuffer());
    if (!payload || !Array.isArray(payload.entries) || !payload.entries.length) {
      throw new Error('索引为空');
    }
    return payload;
  }

  function entryFromJson(item) {
    const source = String(item.s || '');
    return {
      source,
      ttmlId: String(item.i || ''),
      title: String(item.n || ''),
      artists: Array.isArray(item.a) ? item.a.map(String) : [],
      album: String(item.al || ''),
      ids: item.x && typeof item.x === 'object' ? item.x : {},
      author: String(item.u || ''),
      ttmlPath: (SOURCE_DIRS[source] || (source + '-lyrics')) + '/' + String(item.i || '') + '.ttml',
    };
  }

  function setStatus(tone, text, count, withSnapshot) {
    statusEl.className = 'status-pill ' + (tone || '');
    let html = '<span class="dot"></span><span class="status-label">' + escapeHtml(text) + '</span>';
    if (count != null) {
      html += '<span class="pill-divider"></span>' + formatNumber(count) + ' 首';
    }
    if (withSnapshot && state.builtAt) {
      html += '<span class="pill-divider"></span><span class="status-snapshot">快照 ' +
        escapeHtml(formatDateShort(state.builtAt)) + '</span>';
    }
    statusEl.innerHTML = html;
  }

  function renderIndexMeta() {
    const counts = {};
    for (const entry of state.entries) {
      counts[entry.source] = (counts[entry.source] || 0) + 1;
    }
    const sourceBits = SOURCE_ORDER.filter((source) => counts[source])
      .map((source) => '<span class="meta-item"><span class="meta-dot source-' + source + '"></span>' +
        escapeHtml(sourceLabel(source)) + ' <strong>' + formatNumber(counts[source]) + '</strong></span>');
    $('#index-meta').innerHTML = sourceBits.join('');
  }

  function showEmpty(title, message, icon) {
    emptyEl.innerHTML = '<div class="empty-icon">' + (icon || L.ICONS.search) + '</div>' +
      '<h3>' + escapeHtml(title) + '</h3><p>' + escapeHtml(message) + '</p>';
    emptyEl.hidden = false;
  }

  async function indexUrls() {
    const urls = [];
    try {
      const response = await fetchWithTimeout(INDEX_API, 8000, 'no-cache');
      if (response.ok) {
        const commit = await response.json();
        if (commit && commit.sha) {
          urls.push('https://cdn.jsdelivr.net/gh/me1dlinger/lain-ttml-api@' +
            commit.sha + '/data/amll-index.json.gz');
        }
      }
    } catch (_) {
      // Fall back to the branch URLs below.
    }
    return urls.concat(INDEX_URLS);
  }

  async function loadIndex() {
    setStatus('warn', '索引加载中');
    metaEl.textContent = '正在加载索引';
    try {
      let payload = null;
      let lastError = null;
      for (const url of await indexUrls()) {
        try {
          payload = await fetchIndex(url);
          break;
        } catch (error) {
          lastError = error;
        }
      }
      if (!payload) throw lastError || new Error('索引不可用');
      state.entries = payload.entries.map(entryFromJson);
      state.builtAt = payload.builtAt || null;
      state.sourceCommit = payload.sourceCommit || '';
      state.ready = true;
      setStatus('', '索引就绪', state.entries.length, true);
      renderIndexMeta();
      metaEl.textContent = '输入关键词或音源 ID';
      showEmpty('输入关键词搜索', '可搜索歌名、艺人、专辑或音源 ID。');
      return true;
    } catch (error) {
      state.ready = false;
      setStatus('bad', '索引加载失败');
      metaEl.textContent = '索引不可用';
      showEmpty('索引加载失败', '请检查网络后刷新页面。', L.ICONS.alert);
      toast('索引加载失败', 'error');
      return false;
    }
  }

  function normalize(value) {
    return String(value == null ? '' : value).toLowerCase().replace(/[\u3000\s]+/g, ' ').trim();
  }

  function queryScore(entry, q) {
    const title = normalize(entry.title);
    const artists = normalize(entry.artists.join(' / '));
    const album = normalize(entry.album);
    if (title === q) return { score: 120, reason: 'title-exact' };
    if (title.startsWith(q)) return { score: 100, reason: 'title-prefix' };
    if (title.includes(q)) {
      return { score: 60 + 30 * (q.length / Math.max(title.length, 1)), reason: 'title-contains' };
    }
    const haystack = title + ' ' + artists + ' ' + album;
    if (haystack.includes(q)) return { score: 50, reason: 'query' };
    const tokens = q.split(' ').filter(Boolean);
    if (tokens.length && tokens.every((token) => haystack.includes(token))) {
      return { score: 30, reason: 'query-tokens' };
    }
    return null;
  }

  function search(query, sourceId, source) {
    const q = normalize(query);
    const sid = String(sourceId || '').trim();
    const hits = [];
    for (const entry of state.entries) {
      if (source && entry.source !== source) continue;
      let score = 0;
      let reason = '';
      if (sid) {
        const ownId = entry.ids[entry.source] || entry.ttmlId;
        if (ownId === sid) {
          score = 1000;
          reason = 'source-id';
        } else if (entry.ttmlId === sid || Object.values(entry.ids).includes(sid)) {
          score = 900;
          reason = 'source-id-other';
        }
      }
      if (!score && q) {
        const match = queryScore(entry, q);
        if (match) {
          score = match.score;
          reason = match.reason;
        }
      }
      if (score) hits.push({ entry, score, match: reason });
    }
    hits.sort((a, b) => b.score - a.score || a.entry.title.localeCompare(b.entry.title));
    return hits;
  }

  function groupKey(item) {
    const title = normalize(item.title);
    const artists = item.artists.map(normalize).filter(Boolean).sort().join('/');
    return title ? title + '|' + artists : (item.source || '') + ':' + (item.ttmlId || '');
  }

  function selectedItem(group) {
    return group.sources[group.selectedSource] || group.entries[0];
  }

  function addToGroups(hits) {
    for (const hit of hits) {
      const item = Object.assign({}, hit.entry, { match: hit.match, score: hit.score });
      const key = groupKey(item);
      let group = state.groupMap.get(key);
      if (!group) {
        group = {
          key,
          title: item.title || '(无标题)',
          artists: item.artists || [],
          album: item.album || '',
          entries: [],
          sources: {},
          selectedSource: item.source || '',
          match: item.match || '',
          score: Number(item.score) || 0,
        };
        state.groups.push(group);
        state.groupMap.set(key, group);
      }
      group.entries.push(item);
      const source = item.source || 'unknown';
      const current = group.sources[source];
      if (!current || Number(item.score) > Number(current.score)) {
        group.sources[source] = item;
      }
      if (!group.album && item.album) group.album = item.album;
      if (Number(item.score) > group.score) {
        group.score = Number(item.score);
        group.match = item.match || group.match;
      }
      if (!group.selectedSource) group.selectedSource = source;
    }
  }

  function idsHtml(item) {
    const ids = Object.entries(item.ids || {}).slice(0, 4);
    if (!ids.length) return '';
    return ids.map(([key, value]) =>
      '<button class="id-chip" type="button" data-action="use-id" data-source-key="' + escapeHtml(key) +
      '" data-id="' + escapeHtml(value) + '" title="用这个 ID 精确搜索"><b>' + escapeHtml(key) +
      '</b>' + escapeHtml(value) + '</button>').join('');
  }

  function sourceSwitchHtml(group) {
    const sources = SOURCE_ORDER.filter((source) => group.sources[source]);
    Object.keys(group.sources).forEach((source) => {
      if (!sources.includes(source)) sources.push(source);
    });
    return '<div class="source-switch" role="tablist" aria-label="音源">' + sources.map((source) => {
      const active = source === group.selectedSource;
      return '<button class="source-badge ' + escapeHtml(source) + (active ? ' active' : '') +
        '" type="button" data-action="select-source" data-source="' + escapeHtml(source) +
        '" aria-pressed="' + (active ? 'true' : 'false') + '">' +
        L.ICONS.music + escapeHtml(sourceLabel(source)) + '</button>';
    }).join('') + '</div>';
  }

  function variantLabel(group) {
    if (group.entries.length <= 1) return formatMatch(selectedItem(group).match);
    return Object.keys(group.sources).length + ' 个音源 · ' + group.entries.length + ' 个条目';
  }

  function cardHtml(group, index, animate) {
    const item = selectedItem(group);
    if (!item) return '';
    const title = escapeHtml(group.title || '(无标题)');
    const artists = group.artists.map(escapeHtml).join(' / ');
    const album = escapeHtml(group.album || '');
    const path = escapeHtml(item.ttmlPath || '');
    const match = escapeHtml(formatMatch(group.match || item.match));
    const score = Number(group.score);
    return '<article class="result-card' + (animate ? '' : ' no-animation') +
      '" data-index="' + index + '"' +
      (animate ? ' style="animation-delay:' + Math.min(index, 8) * 35 + 'ms"' : '') + '>' +
      '<div class="card-top">' + sourceSwitchHtml(group) +
        '<span class="match-chip">' + match + (Number.isFinite(score) ? ' · ' + Math.round(score) : '') + '</span>' +
      '</div>' +
      '<h3 class="card-title" title="' + title + '">' + title + '</h3>' +
      '<p class="card-artists">' + (artists || '未知艺人') + '</p>' +
      '<p class="card-album">' + (album || '未知专辑') + '</p>' +
      '<div class="id-row">' + idsHtml(item) + '</div>' +
      '<div class="card-actions">' +
        '<button class="btn btn-primary btn-sm" type="button" data-action="preview">' +
          L.ICONS.play + '<span>预览歌词</span></button>' +
        '<button class="btn-icon" type="button" data-action="copy" title="复制 TTML 歌词" aria-label="复制 TTML 歌词">' + L.ICONS.copy + '</button>' +
        '<button class="btn-icon" type="button" data-action="download" title="下载 TTML 文件" aria-label="下载 TTML 文件">' + L.ICONS.download + '</button>' +
      '</div>' +
      '<div class="card-footnote"><span class="path-text" title="' + path + '">' + path + '</span>' +
        '<span>' + escapeHtml(variantLabel(group)) + '</span></div>' +
      '</article>';
  }

  function updateMeta() {
    if (!state.searched) {
      metaEl.textContent = state.ready ? '输入关键词或音源 ID' : '索引不可用';
      return;
    }
    let message = '共 <strong>' + formatNumber(state.hits) + '</strong> 个条目，聚合为 <strong>' +
      formatNumber(state.groups.length) + '</strong> 首';
    if (state.visible < state.groups.length) {
      message += '，已显示 <strong>' + formatNumber(state.visible) + '</strong> 首';
    }
    metaEl.innerHTML = message;
  }

  function renderGroups(animate) {
    const groups = state.groups.slice(0, state.visible);
    resultsEl.innerHTML = groups.map((group, index) => cardHtml(group, index, animate)).join('');
    emptyEl.hidden = groups.length > 0;
    loadMoreBtn.hidden = state.visible >= state.groups.length;
    updateMeta();
  }

  function updateCard(card, group) {
    const item = selectedItem(group);
    if (!item) return;
    $$('[data-action="select-source"]', card).forEach((button) => {
      const active = button.dataset.source === group.selectedSource;
      button.classList.toggle('active', active);
      button.setAttribute('aria-pressed', active ? 'true' : 'false');
    });
    const idRow = card.querySelector('.id-row');
    if (idRow) idRow.innerHTML = idsHtml(item);
    const path = item.ttmlPath || '';
    const pathEl = card.querySelector('.path-text');
    if (pathEl) {
      pathEl.textContent = path;
      pathEl.title = path;
    }
    const note = card.querySelector('.card-footnote span:last-child');
    if (note) note.textContent = variantLabel(group);
  }

  function activeSource() {
    const button = $('#source-filter button.active');
    return button ? button.dataset.source || '' : '';
  }

  function setSource(source) {
    state.source = source || '';
    $$('#source-filter button').forEach((button) => {
      button.classList.toggle('active', (button.dataset.source || '') === source);
    });
  }

  function resetHome() {
    searchSeq += 1;
    state.query = '';
    state.sourceId = '';
    state.searched = false;
    state.visible = 20;
    state.hits = 0;
    state.groups = [];
    state.groupMap = new Map();
    resultsEl.innerHTML = '';
    loadMoreBtn.hidden = true;
    metaEl.textContent = '输入关键词或音源 ID';
    showEmpty('输入关键词搜索', '可搜索歌名、艺人、专辑或音源 ID。');
    if (sheet.classList.contains('open')) closePreview();
    history.replaceState(null, '', location.pathname);
  }

  let searchSeq = 0;

  async function runSearch() {
    if (!state.ready && !apiMode()) {
      return;
    }
    const query = queryInput.value.trim();
    const sourceId = sourceIdInput.value.trim();
    const source = activeSource();
    if (!query && !sourceId) {
      resetHome();
      return;
    }
    const seq = ++searchSeq;
    state.query = query;
    state.sourceId = sourceId;
    state.source = source;
    state.searched = true;
    state.visible = 20;
    state.groups = [];
    state.groupMap = new Map();
    if (apiMode()) {
      await runApiSearch(query, sourceId, source, seq);
      return;
    }
    const hits = search(query, sourceId, source);
    state.hits = hits.length;
    addToGroups(hits);
    if (!state.groups.length) {
      resultsEl.innerHTML = '';
      emptyEl.hidden = false;
      showEmpty('没有结果', '换一个关键词，或使用音源 ID。');
      loadMoreBtn.hidden = true;
      updateMeta();
      return;
    }
    renderGroups(true);
  }

  async function getTTML(item) {
    const key = item.source + ':' + item.ttmlId;
    if (ttmlCache.has(key)) return ttmlCache.get(key);
    if (apiMode()) {
      let response;
      try {
        response = await fetch(
          apiUrl('/api/ttml/' + encodeURIComponent(item.source) + '/' + encodeURIComponent(item.ttmlId)),
          { headers: { 'X-API-Key': state.apiKey }, credentials: 'omit' },
        );
      } catch (_) {
        throw new Error('无法连接 API，请检查地址与网络');
      }
      if (response.status === 403) throw new Error('密钥无效，请在「密钥」中更新');
      if (!response.ok) throw new Error('TTML 获取失败，请稍后重试');
      const apiText = await response.text();
      ttmlCache.set(key, apiText);
      return apiText;
    }
    const attempts = TTML_BASES.map(async (base) => {
      const response = await fetchWithTimeout(base + '/' + item.ttmlPath, 12000);
      if (!response.ok) throw new Error('HTTP ' + response.status);
      return response.text();
    });
    try {
      const text = await Promise.any(attempts);
      ttmlCache.set(key, text);
      return text;
    } catch (_) {
      throw new Error('TTML 获取失败，请稍后重试');
    }
  }

  async function copyItem(item) {
    try {
      const text = await getTTML(item);
      const ok = await copyText(text);
      toast(ok ? '已复制' : '复制失败', ok ? 'success' : 'error');
    } catch (error) {
      toast(error.message || '获取歌词失败', 'error');
    }
  }

  async function downloadItem(item) {
    try {
      const text = await getTTML(item);
      downloadText(text, downloadFilename(item, 'ttml'));
      toast('开始下载');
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
    const group = state.groups[Number(card.dataset.index)];
    if (!group) return;
    const action = actionEl.dataset.action;
    if (action === 'select-source') {
      group.selectedSource = actionEl.dataset.source || '';
      updateCard(card, group);
      return;
    }
    const item = selectedItem(group);
    if (!item) return;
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
      runSearch();
    }
  });

  // ---------- preview ----------
  function setSheetChrome(item) {
    $('#sheet-title').textContent = item.title || '(无标题)';
    $('#sheet-sub').textContent = [item.artists && item.artists.length ? item.artists.join(' / ') : null,
      item.album, sourceLabel(item.source)].filter(Boolean).join(' · ');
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
        roman: roman.replace(/\s+/g, ' ').trim(),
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
      lines,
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
      sheetVisual.innerHTML = '<div class="stage-empty">TTML 里没有可解析的逐行歌词，切换到「原文」查看。</div>';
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
      wordEls: $$('.word', scroller),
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
      if (time >= line.begin && time < Math.max(line.end, line.begin + 0.001)) {
        active = i;
        break;
      }
      if (time >= line.end) active = -1;
    }
    if (active === -1) {
      for (let i = data.lines.length - 1; i >= 0; i--) {
        if (time >= data.lines[i].begin) {
          active = i;
          break;
        }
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
    playback.current = Math.min(Math.max(time, 0), playback.data.duration || time);
    playback.last = 0;
    updatePlayback(playback.current, true);
  }

  function togglePlayback() {
    const playback = state.playback;
    if (!playback) return;
    if (playback.playing) {
      stopPlayback();
      return;
    }
    if (!playback.data.duration) {
      toast('这份 TTML 没有可用的时间轴', 'info');
      return;
    }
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

  // ---------- events ----------
  $('#search-form').addEventListener('submit', (event) => {
    event.preventDefault();
    clearTimeout(liveTimer);
    runSearch();
  });
  $('#source-filter').addEventListener('click', (event) => {
    const button = event.target.closest('[data-source]');
    if (!button) return;
    setSource(button.dataset.source || '');
    if (queryInput.value.trim() || sourceIdInput.value.trim()) runSearch();
    else resetHome();
  });
  let liveTimer = null;
  const scheduleSearch = () => {
    clearTimeout(liveTimer);
    if (!queryInput.value.trim() && !sourceIdInput.value.trim()) {
      resetHome();
      return;
    }
    liveTimer = setTimeout(runSearch, 250);
  };
  let composing = false;
  queryInput.addEventListener('compositionstart', () => { composing = true; });
  queryInput.addEventListener('compositionend', () => {
    composing = false;
    scheduleSearch();
  });
  queryInput.addEventListener('input', () => {
    if (!composing) scheduleSearch();
  });
  sourceIdInput.addEventListener('input', scheduleSearch);
  sourceIdInput.addEventListener('keydown', (event) => {
    if (event.key === 'Enter') {
      event.preventDefault();
      runSearch();
    }
  });
  $('#suggestions').addEventListener('click', (event) => {
    const chip = event.target.closest('[data-query]');
    if (!chip) return;
    queryInput.value = chip.dataset.query;
    sourceIdInput.value = '';
    setSource('');
    runSearch();
  });
  loadMoreBtn.addEventListener('click', () => {
    state.visible += 20;
    renderGroups(false);
  });
  sheetCopy.addEventListener('click', async () => {
    if (!state.sheetText) return;
    const ok = await copyText(state.sheetText);
    toast(ok ? '已复制' : '复制失败', ok ? 'success' : 'error');
  });
  sheetDownload.addEventListener('click', () => {
    if (!state.sheetText || !state.sheetItem) return;
    downloadText(state.sheetText, downloadFilename(state.sheetItem, 'ttml'));
    toast('开始下载');
  });
  $('#view-switch').addEventListener('click', (event) => {
    const button = event.target.closest('[data-view]');
    if (button) setView(button.dataset.view);
  });
  $('#sheet-close').addEventListener('click', closePreview);
  sheet.addEventListener('click', (event) => {
    if (event.target === sheet) closePreview();
  });
  $('#key-button').addEventListener('click', () => {
    if ($('#key-panel').hidden) openKeyPanel();
    else closeKeyPanel();
  });
  $('#key-close').addEventListener('click', closeKeyPanel);
  $('#key-save').addEventListener('click', saveKeyPanel);
  $('#key-panel').addEventListener('keydown', (event) => {
    if (event.key === 'Enter' && event.target.tagName === 'INPUT') {
      event.preventDefault();
      saveKeyPanel();
    }
  });
  $('#key-clear').addEventListener('click', async () => {
    await clearStoredKey();
    state.apiBase = '';
    state.apiKey = '';
    $('#api-base').value = '';
    $('#api-key').value = '';
    $('#key-error').textContent = '';
    updateKeyButton();
    closeKeyPanel();
    toast('已清除密钥');
    await switchToLocal();
  });
  document.addEventListener('click', (event) => {
    if ($('#key-panel').hidden) return;
    if (event.target.closest('#key-panel') || event.target.closest('#key-button')) return;
    closeKeyPanel();
  });
  document.addEventListener('keydown', (event) => {
    if (event.key === 'Escape' && !$('#key-panel').hidden) closeKeyPanel();
    if (event.key === 'Escape' && sheet.classList.contains('open')) closePreview();
    if (event.key === '/' && !/^(INPUT|TEXTAREA|SELECT)$/.test(document.activeElement.tagName)) {
      event.preventDefault();
      queryInput.focus();
    }
  });

  // A refresh always starts from a blank homepage; search is live and does
  // not keep query state in the URL.
  history.replaceState(null, '', location.pathname);
  loadKeySettings().then(async () => {
    if (apiMode()) {
      state.ready = true;
      setStatus('', 'API 已连接');
      metaEl.textContent = '输入关键词或音源 ID';
      showEmpty('输入关键词搜索', '可搜索歌名、艺人、专辑或音源 ID。');
      if (queryInput.value.trim() || sourceIdInput.value.trim()) runSearch();
      return;
    }
    const ready = await loadIndex();
    if (!ready) return;
    if (queryInput.value.trim() || sourceIdInput.value.trim()) runSearch();
    else resetHome();
  });
})();
