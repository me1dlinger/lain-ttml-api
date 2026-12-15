import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import 'app_config.dart';
import 'model/source.dart';
import 'router/response.dart';
import 'shared/api_key_auth.dart';
import 'shared/service_info.dart';
import 'service/admin_settings.dart';
import 'service/index_scheduler.dart';
import 'service/index_store.dart';
import 'service/index_updater.dart';
import 'service/rate_limiter.dart';
import 'service/request_log.dart';
import 'service/search_service.dart';
import 'service/ttml_service.dart';
import 'web/admin_page.dart';
import 'web/common_js.dart';
import 'web/docs_page.dart';
import 'web/home_page.dart';
import 'web/login_page.dart';
import 'web/theme.dart';

/// The HTTP application: index + search + TTML delivery.
class LainTtmlApi {
  LainTtmlApi._(
    this.config,
    this.store,
    this.ttml,
    this.search,
    this.auth,
    this.limiter,
    this.settingsStore,
    this.updater,
    this.loginLimiter,
    this.requestLog,
  );

  factory LainTtmlApi({
    required AppConfig config,
    IndexStore? store,
    TtmlService? ttml,
    ApiKeyAuth? auth,
    RateLimiter? limiter,
    AdminSettingsStore? settingsStore,
    IndexUpdater? updater,
    RateLimiter? loginLimiter,
    RequestLogStore? requestLog,
  }) {
    final indexStore = store ?? IndexStore(config: config);
    final adminSettings =
        settingsStore ??
        AdminSettingsStore(file: File(config.adminSettingsPath));
    return LainTtmlApi._(
      config,
      indexStore,
      ttml ?? TtmlService(config: config, store: indexStore),
      SearchService(indexStore),
      auth ?? ApiKeyAuth(key: config.apiKey, cookiePrefix: 'lain_ttml'),
      limiter ?? RateLimiter(limit: config.rateLimitPerMinute),
      adminSettings,
      updater ??
          IndexUpdater(
            config: config,
            store: indexStore,
            settingsStore: adminSettings,
          ),
      loginLimiter ?? RateLimiter(limit: 10),
      requestLog ??
          (config.requestLogEnabled && config.requestLogPath.isNotEmpty
              ? RequestLogStore(
                  file: File(config.requestLogPath),
                  retentionDays: config.requestLogRetentionDays,
                )
              : null),
    );
  }

  final AppConfig config;
  final IndexStore store;
  final TtmlService ttml;
  final SearchService search;
  final ApiKeyAuth auth;
  final RateLimiter limiter;
  final AdminSettingsStore settingsStore;
  final IndexUpdater updater;
  final RateLimiter loginLimiter;
  final RequestLogStore? requestLog;

  IndexScheduler? _scheduler;

  final _startedAt = DateTime.now();

  Future<void> start() async {
    await settingsStore.load();
    await store.start();
    await requestLog?.open();
    _scheduler = IndexScheduler(updater: updater, settingsStore: settingsStore)
      ..reschedule();
  }

  void dispose() {
    _scheduler?.dispose();
    store.dispose();
    requestLog?.close();
  }

  Handler get handler {
    final router = Router()
      ..get('/assets/app.css', (Request request) => _asset(appCss, 'text/css'))
      ..get(
        '/assets/app.js',
        (Request request) => _asset(appJs, 'application/javascript'),
      )
      ..get(
        '/assets/home.js',
        (Request request) => _asset(homeJs, 'application/javascript'),
      )
      ..get(
        '/assets/admin.js',
        (Request request) => _asset(adminJs, 'application/javascript'),
      )
      ..get(
        '/assets/docs.js',
        (Request request) => _asset(docsJs, 'application/javascript'),
      )
      ..get('/assets/favicon.svg', _favicon)
      ..get('/favicon.svg', _favicon)
      ..get('/', _homePage)
      ..get('/admin', _adminPage)
      ..get('/docs', _docsPage)
      ..get('/health', _health)
      ..get('/api/stats', (Request request) => _guarded(request, _stats))
      ..post('/api/auth/login', _authLogin)
      ..post('/api/auth/logout', _authLogout)
      ..get('/api/auth/session', _authSession)
      ..get(
        '/api/admin/settings',
        (Request request) => _authGuarded(request, _adminGetSettings),
      )
      ..put(
        '/api/admin/settings',
        (Request request) => _authGuarded(request, _adminPutSettings),
      )
      ..post(
        '/api/admin/index/refresh',
        (Request request) => _authGuarded(request, _adminRefresh),
      )
      ..post(
        '/api/admin/index/cancel',
        (Request request) => _authGuarded(request, _adminCancel),
      )
      ..get(
        '/api/admin/index/status',
        (Request request) => _authGuarded(request, _adminStatus),
      )
      ..get(
        '/api/admin/logs',
        (Request request) => _authGuarded(request, _adminLogs),
      )
      ..get('/api/search', (Request request) => _guarded(request, _search))
      ..get('/api/resolve', (Request request) => _guarded(request, _resolve))
      ..get(
        '/api/lyric/<source>/<id>',
        (Request request, String source, String id) =>
            _guarded(request, (req) => _lyricJson(req, source, id)),
      )
      ..get(
        '/api/ttml/<source>/<id>',
        (Request request, String source, String id) =>
            _ttmlRaw(request, source, id),
      );
    return const Pipeline()
        .addMiddleware(_cors())
        .addMiddleware(_requestLogging())
        .addMiddleware(_errors())
        .addHandler(router.call);
  }

  // ---- pages ---------------------------------------------------------------

  Response _html(String html) => Response.ok(
    html,
    headers: {
      'Content-Type': 'text/html; charset=utf-8',
      'Cache-Control': 'no-cache',
      'Access-Control-Allow-Origin': '*',
    },
  );

  Response _asset(String body, String mime) => Response.ok(
    body,
    headers: {
      'Content-Type': '$mime; charset=utf-8',
      'Cache-Control': 'public, max-age=60',
      'Access-Control-Allow-Origin': '*',
    },
  );

  Response _favicon(Request request) => Response.ok(
    faviconSvg,
    headers: {
      'Content-Type': 'image/svg+xml; charset=utf-8',
      'Cache-Control': 'public, max-age=86400',
    },
  );

  /// Pages are gated on the server: without a valid session the visitor gets
  /// the login card instead of a flash of the console underneath it.
  Response _page(Request request, Response Function() render) {
    if (!auth.isAuthenticated(request)) {
      return _html(renderLoginPage(returnTo: _returnTarget(request)));
    }
    final renewal = auth.renewalCookies(request);
    final response = render();
    return renewal.isEmpty ? response : _withCookies(response, renewal);
  }

  String _returnTarget(Request request) {
    final uri = request.requestedUri;
    if (uri.path.isEmpty) return '/';
    return uri.hasQuery ? '${uri.path}?${uri.query}' : uri.path;
  }

  Response _homePage(Request request) {
    return _page(
      request,
      () => _html(
        renderHomePage(
          indexState: store.state,
          indexEntries: store.length,
          sourceCounts: store.sourceCounts,
          indexBuiltAt: store.builtAt?.toIso8601String(),
          indexError: store.error,
        ),
      ),
    );
  }

  Response _adminPage(Request request) {
    return _page(
      request,
      () => _html(
        renderAdminPage(
          apiKeyIsDefault: config.apiKeyIsDefault,
          indexState: store.state,
          indexEntries: store.length,
        ),
      ),
    );
  }

  Response _docsPage(Request request) {
    final file = File('docs/API.md');
    if (!file.existsSync()) {
      return Response.notFound(
        'API 文档位于仓库的 docs/API.md',
        headers: {'Content-Type': 'text/plain; charset=utf-8'},
      );
    }
    final markdown = file.readAsStringSync();
    if (param(request, 'raw') == '1') {
      return _page(
        request,
        () => Response.ok(
          markdown,
          headers: {
            'Content-Type': 'text/markdown; charset=utf-8',
            'Cache-Control': 'no-cache',
          },
        ),
      );
    }
    return _page(
      request,
      () => _html(
        renderDocsPage(
          markdown: markdown,
          version: serviceVersion,
          indexEntries: store.length,
        ),
      ),
    );
  }

  Response _health(Request request) {
    final ready = store.ready;
    return jsonResponse(
      envelope({
        'status': ready ? 'ok' : 'warming',
        'version': serviceVersion,
        'uptimeSeconds': DateTime.now().difference(_startedAt).inSeconds,
        'index': _indexInfo(),
        'job': updater.job.toJson(),
      }),
      status: 200,
    );
  }

  Map<String, Object?> _indexInfo() => {
    'ready': store.ready,
    'entries': store.length,
    'sources': store.sourceCounts,
    'builtAt': store.builtAt?.toIso8601String(),
    'sourceCommit': store.sourceCommit,
    'state': store.state,
    'loadedFrom': store.loadedFrom,
    'loadedAt': store.loadedAt?.toIso8601String(),
    'snapshotBytes': store.snapshotBytes,
    if (store.error != null) 'error': store.error,
    'refreshMinutes': config.indexRefreshInterval.inMinutes,
  };

  // ---- api ----------------------------------------------------------------

  Future<Response> _stats(Request request) async {
    return jsonResponse(
      envelope({
        'service': serviceSlug,
        'version': serviceVersion,
        'uptimeSeconds': DateTime.now().difference(_startedAt).inSeconds,
        'index': _indexInfo(),
        'job': updater.job.toJson(),
        'ttml': {
          'rawBase': config.rawBase,
          'mirror': config.mirrorPrefix.isEmpty ? null : config.mirrorPrefix,
          'cacheTtlHours': config.ttmlCacheTtl.inHours,
          'cacheDir': config.cacheDir,
        },
      }),
      status: 200,
    );
  }

  Future<Response> _search(Request request) async {
    final query = param(request, 'q') ?? param(request, 'query');
    final title = param(request, 'title');
    final artist = param(request, 'artist');
    final album = param(request, 'album');
    final source = param(request, 'source');
    final sourceId = param(request, 'sourceId') ?? param(request, 'source_id');
    if (query == null && title == null && artist == null && sourceId == null) {
      return failure(400, 'missing q / title / artist / sourceId');
    }
    if (source != null && !isAmllSource(source)) {
      return failure(400, 'unknown source "$source"');
    }
    final limit = intParam(request, 'limit', fallback: 20, min: 1, max: 100);
    final offset = intParam(
      request,
      'offset',
      fallback: 0,
      min: 0,
      max: 100000,
    );
    final result = search.search(
      query: query,
      title: title,
      artist: artist,
      album: album,
      source: source,
      sourceId: sourceId,
      limit: limit,
      offset: offset,
    );
    return jsonResponse(
      envelope({
        'total': result.total,
        'limit': limit,
        'offset': offset,
        'items': [for (final hit in result.items) _hitJson(hit)],
      }),
      status: 200,
    );
  }

  Future<Response> _resolve(Request request) async {
    final query = param(request, 'q') ?? param(request, 'query');
    final title = param(request, 'title');
    final artist = param(request, 'artist');
    final album = param(request, 'album');
    final source = param(request, 'source');
    final sourceId = param(request, 'sourceId') ?? param(request, 'source_id');
    if (source != null && !isAmllSource(source)) {
      return failure(400, 'unknown source "$source"');
    }
    final result = search.search(
      query: query,
      title: title,
      artist: artist,
      album: album,
      source: source,
      sourceId: sourceId,
      limit: 5,
    );
    final best = result.items.isEmpty ? null : result.items.first;
    return jsonResponse(
      envelope({
        'total': result.total,
        'best': best == null ? null : _hitJson(best, includeTtmlUrl: true),
        'candidates': [
          for (final hit in result.items) _hitJson(hit, includeTtmlUrl: true),
        ],
      }),
      status: 200,
    );
  }

  Map<String, Object?> _hitJson(SearchHit hit, {bool includeTtmlUrl = false}) {
    final json = hit.toJson();
    if (includeTtmlUrl) {
      json['ttmlUrl'] = '/api/ttml/${hit.entry.source}/${hit.entry.sourceId}';
      json['lyricUrl'] = '/api/lyric/${hit.entry.source}/${hit.entry.sourceId}';
    }
    return json;
  }

  Future<Response> _lyricJson(Request request, String source, String id) async {
    final payload = await ttml.load(
      source,
      id,
      bypassCache: boolParam(request, 'refresh', fallback: false),
    );
    return jsonResponse(
      envelope({
        'source': payload.source,
        'ttmlId': payload.id,
        'path': payload.path,
        'cached': payload.cached,
        'ttml': payload.body,
      }),
      status: 200,
    );
  }

  Future<Response> _ttmlRaw(Request request, String source, String id) async {
    final authFailure = _checkAuth(request);
    if (authFailure != null) {
      return authFailure;
    }
    final retryAfter = limiter.check(clientAddress(request));
    if (retryAfter != null) {
      return failure(
        429,
        'rate limited',
      ).change(headers: {'Retry-After': '$retryAfter'});
    }
    if (!store.ready) {
      return failure(503, 'index is not ready');
    }
    final payload = await ttml.load(
      source,
      id,
      bypassCache: boolParam(request, 'refresh', fallback: false),
    );
    return Response.ok(
      payload.body,
      headers: {
        'Content-Type': 'application/ttml+xml; charset=utf-8',
        'Access-Control-Allow-Origin': '*',
        'Cache-Control': 'public, max-age=86400',
        'X-TTML-Cache': payload.cached ? 'hit' : 'miss',
        'x-powered-by': 'lain-ttml-api server',
      },
    );
  }

  // ---- admin --------------------------------------------------------------

  Future<Response> _authLogin(Request request) async {
    final retryAfter = loginLimiter.check(clientAddress(request));
    if (retryAfter != null) {
      return failure(
        429,
        'too many login attempts',
      ).change(headers: {'Retry-After': '$retryAfter'});
    }
    Object? raw;
    try {
      raw = jsonDecode(await request.readAsString());
    } catch (_) {
      return failure(400, 'body must be JSON');
    }
    if (raw is! Map) {
      return failure(400, 'body must be a JSON object');
    }
    final key = raw['key']?.toString().trim() ?? '';
    final remember = raw['remember'] == true;
    if (key.isEmpty) {
      return failure(400, 'key is required');
    }
    if (!auth.verifyKey(key)) {
      return failure(401, 'invalid api key');
    }
    final expiresAt = DateTime.now().add(auth.sessionTtl).toUtc();
    return _withCookies(
      jsonResponse(
        envelope({
          'authenticated': true,
          'expiresAt': expiresAt.toIso8601String(),
        }),
        status: 200,
      ),
      auth.loginCookies(request, remember: remember),
    );
  }

  Future<Response> _authLogout(Request request) async {
    return _withCookies(
      jsonResponse(envelope({'authenticated': false}), status: 200),
      auth.logoutCookies(),
    );
  }

  Future<Response> _authSession(Request request) async {
    final expiry = auth.sessionExpiryOf(request);
    if (expiry != null) {
      return jsonResponse(
        envelope({
          'authenticated': true,
          'expiresAt': expiry.toIso8601String(),
        }),
        status: 200,
      );
    }
    if (auth.rememberExpiryOf(request) != null) {
      final renewed = DateTime.now().add(auth.sessionTtl).toUtc();
      return _withCookies(
        jsonResponse(
          envelope({
            'authenticated': true,
            'expiresAt': renewed.toIso8601String(),
          }),
          status: 200,
        ),
        auth.renewalCookies(request),
      );
    }
    return jsonResponse(envelope({'authenticated': false}), status: 401);
  }

  Response _withCookies(Response response, List<String> cookies) =>
      response.change(headers: {'set-cookie': cookies});

  Future<Response> _adminGetSettings(Request request) async {
    return jsonResponse(envelope(await _adminStatusBody()), status: 200);
  }

  Future<Response> _adminPutSettings(Request request) async {
    Object? raw;
    try {
      raw = jsonDecode(await request.readAsString());
    } catch (_) {
      return failure(400, 'body must be JSON');
    }
    if (raw is! Map) {
      return failure(400, 'body must be a JSON object');
    }
    final settings = settingsStore.settings;
    final autoRefresh = raw['autoRefresh'];
    if (autoRefresh != null && autoRefresh is! bool) {
      return failure(400, 'autoRefresh must be a boolean');
    }
    final interval = raw['intervalHours'];
    if (interval != null && interval is! int) {
      return failure(400, 'intervalHours must be an integer');
    }
    if (interval is int && (interval < 1 || interval > 24 * 30)) {
      return failure(400, 'intervalHours must be 1..720');
    }
    final source = raw['source'];
    if (source != null && !IndexUpdater.isKnownSource('$source')) {
      return failure(400, 'source must be release or amll-db');
    }
    if (autoRefresh is bool) {
      settings.autoRefresh = autoRefresh;
    }
    if (interval is int) {
      settings.intervalHours = interval;
    }
    if (source != null) {
      settings.source = '$source';
    }
    await settingsStore.save();
    _scheduler?.reschedule();
    return jsonResponse(envelope(await _adminStatusBody()), status: 200);
  }

  Future<Response> _adminRefresh(Request request) async {
    if (updater.busy) {
      return jsonResponse(
        envelope(
          {'job': updater.job.toJson()},
          code: 409,
          msg: 'a refresh is already running',
        ),
        status: 409,
      );
    }
    final requested = param(request, 'source') ?? settingsStore.settings.source;
    if (!IndexUpdater.isKnownSource(requested)) {
      return failure(400, 'source must be release or amll-db');
    }
    final job = updater.start(source: requested);
    return jsonResponse(
      envelope({'job': job.toJson()}, code: 202, msg: 'refresh started'),
      status: 202,
    );
  }

  Future<Response> _adminCancel(Request request) async {
    final job = updater.cancel();
    if (job == null) {
      return jsonResponse(
        envelope(
          {'job': updater.job.toJson()},
          code: 409,
          msg: 'no refresh is running',
        ),
        status: 409,
      );
    }
    return jsonResponse(
      envelope({'job': job.toJson()}, code: 202, msg: 'refresh cancelled'),
      status: 202,
    );
  }

  Future<Response> _adminStatus(Request request) async {
    return jsonResponse(envelope(await _adminStatusBody()), status: 200);
  }

  Future<Response> _adminLogs(Request request) async {
    final limit = intParam(request, 'limit', fallback: 50, min: 1, max: 200);
    final offset = intParam(
      request,
      'offset',
      fallback: 0,
      min: 0,
      max: 1000000,
    );
    final q = param(request, 'q');
    final status = param(request, 'status');
    if (status != null &&
        !RegExp(r'^[1-5]xx$').hasMatch(status) &&
        int.tryParse(status) == null) {
      return failure(400, 'status must be an HTTP code or 2xx..5xx');
    }
    final rawMethod = param(request, 'method')?.toUpperCase();
    if (rawMethod != null &&
        !const [
          'GET',
          'POST',
          'PUT',
          'DELETE',
          'OPTIONS',
        ].contains(rawMethod)) {
      return failure(400, 'method must be an HTTP method');
    }
    bool? ok;
    final rawOk = param(request, 'ok');
    if (rawOk != null) {
      if (const ['1', 'true', 'yes'].contains(rawOk.toLowerCase())) {
        ok = true;
      } else if (const ['0', 'false', 'no'].contains(rawOk.toLowerCase())) {
        ok = false;
      } else {
        return failure(400, 'ok must be true or false');
      }
    }
    DateTime? since;
    final rawSince = param(request, 'since');
    if (rawSince != null) {
      since = DateTime.tryParse(rawSince);
      if (since == null) {
        return failure(400, 'since must be an ISO-8601 timestamp');
      }
    }
    if (requestLog == null) {
      return jsonResponse(
        envelope({
          'enabled': false,
          'items': const [],
          'total': 0,
          'limit': limit,
          'offset': offset,
          'summary': {
            'total': 0,
            'success': 0,
            'failed': 0,
            'successRate': 0.0,
            'avgDurationMs': 0.0,
            'maxDurationMs': 0,
          },
        }),
        status: 200,
      );
    }
    return jsonResponse(
      envelope(
        requestLog!.query(
          limit: limit,
          offset: offset,
          q: q,
          status: status,
          method: rawMethod,
          ok: ok,
          since: since,
        ),
      ),
      status: 200,
    );
  }

  /// Everything the admin dashboard shows. Kept in one place so the page and
  /// any script call the same status shape.
  Future<Map<String, Object?>> _adminStatusBody() async {
    final cache = await ttml.cacheStats();
    final settings = settingsStore.settings;
    final now = DateTime.now();
    return {
      'settings': settings.toJson(),
      'job': updater.job.toJson(),
      'index': _indexInfo(),
      'server': {
        'service': serviceSlug,
        'version': serviceVersion,
        'startedAt': _startedAt.toIso8601String(),
        'now': now.toIso8601String(),
        'uptimeSeconds': now.difference(_startedAt).inSeconds,
        'port': config.port,
        'authEnabled': auth.enabled,
        'apiKeyIsDefault': config.apiKeyIsDefault,
        'rateLimitPerMinute': config.rateLimitPerMinute,
        'ttmlCacheTtlHours': config.ttmlCacheTtl.inHours,
        'rawBase': config.rawBase,
        'mirrorPrefix': config.mirrorPrefix,
        'fallbackBases': config.ttmlFallbackBases,
        'platform': Platform.operatingSystem,
        'dartVersion': Platform.version.split(' ').first,
        'cacheDir': config.cacheDir,
        'requestLogEnabled': requestLog?.enabled ?? false,
        'requestLogPath': config.requestLogPath,
        'requestLogRetentionDays': config.requestLogRetentionDays,
      },
      'cache': {
        'ttmlFiles': cache.files,
        'ttmlBytes': cache.bytes,
        'bySource': cache.bySource,
        'memoryEntries': cache.memoryEntries,
        'cacheDir': config.cacheDir,
        'indexBytes': store.snapshotBytes,
      },
      'schedule': {
        'enabled': settings.autoRefresh,
        'autoRefresh': settings.autoRefresh,
        'intervalHours': settings.intervalHours,
        'source': settings.source,
        'nextRunAt': _scheduler?.nextRunAt?.toIso8601String(),
        'lastRunAt': settings.lastRunAt?.toIso8601String(),
        'lastSource': settings.lastSource,
        'lastResult': settings.lastResult,
        'lastEntries': settings.lastEntries,
      },
      'sources': [
        for (final source in amllSources)
          {
            'id': source,
            'label': amllSourceLabel(source),
            'entries': store.sourceCounts[source] ?? 0,
          },
      ],
    };
  }

  // ---- guards -------------------------------------------------------------

  Future<Response> _guarded(
    Request request,
    Future<Response> Function(Request request) body,
  ) async {
    final authFailure = _checkAuth(request);
    if (authFailure != null) {
      return authFailure;
    }
    final retryAfter = limiter.check(clientAddress(request));
    if (retryAfter != null) {
      return failure(
        429,
        'rate limited',
      ).change(headers: {'Retry-After': '$retryAfter'});
    }
    if (!store.ready) {
      return failure(503, 'index is not ready');
    }
    return body(request);
  }

  Future<Response> _authGuarded(
    Request request,
    Future<Response> Function(Request request) body,
  ) async {
    final authFailure = _checkAuth(request);
    if (authFailure != null) {
      return authFailure;
    }
    final retryAfter = limiter.check(clientAddress(request));
    if (retryAfter != null) {
      return failure(
        429,
        'rate limited',
      ).change(headers: {'Retry-After': '$retryAfter'});
    }
    return body(request);
  }

  Response? _checkAuth(Request request) {
    if (!auth.enabled) {
      return null;
    }
    if (!auth.isAuthenticated(request)) {
      return failure(403, 'invalid api key');
    }
    return null;
  }

  // ---- middleware ---------------------------------------------------------

  Middleware _cors() {
    return (inner) => (request) async {
      if (request.method == 'OPTIONS') {
        return Response.ok('', headers: apiHeaders);
      }
      final response = await inner(request);
      return response.change(
        headers: {
          ...response.headersAll,
          'Access-Control-Allow-Origin': '*',
          'Access-Control-Allow-Methods': 'GET, POST, PUT, OPTIONS',
          'Access-Control-Allow-Headers': '*',
        },
      );
    };
  }

  Middleware _requestLogging() {
    return (inner) => (request) async {
      final path = request.requestedUri.path;
      final shouldLog =
          path.startsWith('/api/') &&
          !path.startsWith('/api/admin/') &&
          !path.startsWith('/api/auth/');
      final watch = Stopwatch()..start();
      Response response;
      try {
        response = await inner(request);
      } catch (_) {
        watch.stop();
        _writeRequestLog(request, 500, watch.elapsedMilliseconds);
        rethrow;
      }
      watch.stop();
      if (shouldLog) {
        _writeRequestLog(
          request,
          response.statusCode,
          watch.elapsedMilliseconds,
        );
      }
      return response;
    };
  }

  void _writeRequestLog(Request request, int status, int durationMs) {
    final log = requestLog;
    if (log == null || !log.enabled) {
      return;
    }
    final path = request.requestedUri.path;
    if (!path.startsWith('/api/') ||
        path.startsWith('/api/admin/') ||
        path.startsWith('/api/auth/')) {
      return;
    }
    final params =
        Map<String, String>.from(request.requestedUri.queryParameters)
          ..remove('token')
          ..remove('key')
          ..remove('api_key')
          ..remove('apikey');
    var query = params.isEmpty ? '' : Uri(queryParameters: params).query;
    if (query.length > 500) {
      query = query.substring(0, 500);
    }
    try {
      log.record(
        at: DateTime.now(),
        method: request.method,
        path: path,
        query: query,
        ip: clientAddress(request),
        status: status,
        durationMs: durationMs,
        userAgent: request.headers['user-agent'] ?? '',
      );
    } catch (e) {
      stderr.writeln('[lain-ttml-api] request log failed: $e');
    }
  }

  Middleware _errors() {
    return (inner) => (request) async {
      try {
        return await inner(request);
      } on TtmlException catch (e) {
        return failure(e.status, e.message);
      } catch (e, stack) {
        stderr.writeln('[lain-ttml-api] ${request.requestedUri}: $e\n$stack');
        return failure(500, 'internal error');
      }
    };
  }
}
