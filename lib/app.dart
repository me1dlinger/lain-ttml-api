import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import 'app_config.dart';
import 'model/source.dart';
import 'router/response.dart';
import 'service/admin_settings.dart';
import 'service/index_scheduler.dart';
import 'service/index_store.dart';
import 'service/index_updater.dart';
import 'service/rate_limiter.dart';
import 'service/search_service.dart';
import 'service/token_auth.dart';
import 'service/ttml_service.dart';
import 'web/admin_page.dart';
import 'web/home_page.dart';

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
  );

  factory LainTtmlApi({
    required AppConfig config,
    IndexStore? store,
    TtmlService? ttml,
    TokenAuth? auth,
    RateLimiter? limiter,
    AdminSettingsStore? settingsStore,
    IndexUpdater? updater,
  }) {
    final indexStore = store ?? IndexStore(config: config);
    final adminSettings =
        settingsStore ?? AdminSettingsStore(file: File(config.adminSettingsPath));
    return LainTtmlApi._(
      config,
      indexStore,
      ttml ?? TtmlService(config: config, store: indexStore),
      SearchService(indexStore),
      auth ??
          TokenAuth(
            username: config.username,
            password: config.password,
            publicBaseUrl: config.publicBaseUrl,
          ),
      limiter ?? RateLimiter(limit: config.rateLimitPerMinute),
      adminSettings,
      updater ??
          IndexUpdater(
            config: config,
            store: indexStore,
            settingsStore: adminSettings,
          ),
    );
  }

  final AppConfig config;
  final IndexStore store;
  final TtmlService ttml;
  final SearchService search;
  final TokenAuth auth;
  final RateLimiter limiter;
  final AdminSettingsStore settingsStore;
  final IndexUpdater updater;

  IndexScheduler? _scheduler;

  final _startedAt = DateTime.now();

  Future<void> start() async {
    await settingsStore.load();
    await store.start();
    _scheduler = IndexScheduler(updater: updater, settingsStore: settingsStore)
      ..reschedule();
  }

  void dispose() {
    _scheduler?.dispose();
    store.dispose();
  }

  Handler get handler {
    final router = Router()
      ..get('/', _homePage)
      ..get('/admin', _adminPage)
      ..get('/docs', _docsPage)
      ..get('/health', _health)
      ..get('/api/stats', (Request request) => _guarded(request, _stats))
      ..get(
        '/api/admin/settings',
        (Request request) => _adminGuarded(request, _adminGetSettings),
      )
      ..put(
        '/api/admin/settings',
        (Request request) => _adminGuarded(request, _adminPutSettings),
      )
      ..post(
        '/api/admin/index/refresh',
        (Request request) => _adminGuarded(request, _adminRefresh),
      )
      ..get(
        '/api/admin/index/status',
        (Request request) => _adminGuarded(request, _adminStatus),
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
        .addMiddleware(_errors())
        .addHandler(router.call);
  }

  // ---- pages ---------------------------------------------------------------

  Response _homePage(Request request) {
    final html = renderHomePage(
      authEnabled: auth.enabled,
      indexState: store.state,
      indexEntries: store.length,
    );
    return Response.ok(
      html,
      headers: {
        'Content-Type': 'text/html; charset=utf-8',
        'Access-Control-Allow-Origin': '*',
      },
    );
  }

  Response _adminPage(Request request) {
    final html = renderAdminPage(
      authEnabled: auth.enabled,
      indexState: store.state,
      indexEntries: store.length,
    );
    return Response.ok(
      html,
      headers: {
        'Content-Type': 'text/html; charset=utf-8',
        'Access-Control-Allow-Origin': '*',
      },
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
    return Response.ok(
      file.readAsStringSync(),
      headers: {'Content-Type': 'text/markdown; charset=utf-8'},
    );
  }

  Response _health(Request request) {
    final ready = store.ready;
    return jsonResponse(
      envelope({
        'status': ready ? 'ok' : 'warming',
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
    if (store.error != null) 'error': store.error,
    'refreshMinutes': config.indexRefreshInterval.inMinutes,
  };

  // ---- api ----------------------------------------------------------------

  Future<Response> _stats(Request request) async {
    return jsonResponse(
      envelope({
        'service': 'lain-ttml-api',
        'version': '1.0.0',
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
    final sourceId =
        param(request, 'sourceId') ?? param(request, 'source_id');
    if (query == null &&
        title == null &&
        artist == null &&
        sourceId == null) {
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
    final sourceId =
        param(request, 'sourceId') ?? param(request, 'source_id');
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
      return failure(429, 'rate limited').change(
        headers: {'Retry-After': '$retryAfter'},
      );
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

  Future<Response> _adminGetSettings(Request request) async {
    return jsonResponse(
      envelope({
        'settings': settingsStore.settings.toJson(),
        'job': updater.job.toJson(),
        'index': _indexInfo(),
      }),
      status: 200,
    );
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
    return jsonResponse(
      envelope({
        'settings': settings.toJson(),
        'job': updater.job.toJson(),
        'index': _indexInfo(),
      }),
      status: 200,
    );
  }

  Future<Response> _adminRefresh(Request request) async {
    if (updater.running) {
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

  Future<Response> _adminStatus(Request request) async {
    return jsonResponse(
      envelope({
        'settings': settingsStore.settings.toJson(),
        'job': updater.job.toJson(),
        'index': _indexInfo(),
      }),
      status: 200,
    );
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
      return failure(429, 'rate limited').change(
        headers: {'Retry-After': '$retryAfter'},
      );
    }
    if (!store.ready) {
      return failure(503, 'index is not ready');
    }
    return body(request);
  }

  Future<Response> _adminGuarded(
    Request request,
    Future<Response> Function(Request request) body,
  ) async {
    final authFailure = _checkAuth(request);
    if (authFailure != null) {
      return authFailure;
    }
    final retryAfter = limiter.check(clientAddress(request));
    if (retryAfter != null) {
      return failure(429, 'rate limited').change(
        headers: {'Retry-After': '$retryAfter'},
      );
    }
    return body(request);
  }

  Response? _checkAuth(Request request) {
    if (!auth.enabled) {
      return null;
    }
    final provided = _providedToken(request);
    if (provided == null || provided.isEmpty) {
      return failure(403, 'missing token');
    }
    if (!auth.accepts(provided, request.requestedUri.origin)) {
      return failure(403, 'invalid token');
    }
    return null;
  }

  String? _providedToken(Request request) {
    final fromQuery = param(request, 'token');
    if (fromQuery != null) {
      return fromQuery;
    }
    final header = request.headers['authorization'];
    if (header != null && header.toLowerCase().startsWith('bearer ')) {
      return header.substring(header.indexOf(' ') + 1).trim();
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
          ...response.headers,
          'Access-Control-Allow-Origin': '*',
          'Access-Control-Allow-Methods': 'GET, OPTIONS',
          'Access-Control-Allow-Headers': '*',
        },
      );
    };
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
