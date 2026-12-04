import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../app_config.dart';
import '../model/source.dart';
import 'index_store.dart';

/// A fetched TTML file, served either from the disk cache or upstream.
class TtmlPayload {
  const TtmlPayload({
    required this.source,
    required this.id,
    required this.body,
    required this.cached,
    required this.path,
  });

  final String source;
  final String id;
  final String body;

  /// True when the bytes came from the local cache instead of upstream.
  final bool cached;

  /// AMLL repository path (`ncm-lyrics/<id>.ttml`).
  final String path;
}

/// What the TTML cache currently holds, shown on the admin page.
class TtmlCacheStats {
  const TtmlCacheStats({
    required this.files,
    required this.bytes,
    required this.bySource,
    required this.memoryEntries,
  });

  final int files;
  final int bytes;
  final Map<String, int> bySource;
  final int memoryEntries;

  Map<String, Object?> toJson() => {
    'files': files,
    'bytes': bytes,
    'bySource': bySource,
    'memoryEntries': memoryEntries,
  };
}

class TtmlException implements Exception {
  TtmlException(this.status, this.message);

  final int status;
  final String message;

  @override
  String toString() => 'TtmlException($status): $message';
}

/// The result of one upstream request, kept tiny so tests can inject a fake.
class TtmlFetchResult {
  const TtmlFetchResult(this.statusCode, this.bytes);

  final int statusCode;
  final List<int> bytes;
}

typedef TtmlFetch =
    Future<TtmlFetchResult> Function(Uri uri, {String? bearerToken});

/// Loads TTML files from AMLL TTML DB on demand and caches them.
///
/// The database repository is ~512 MB, so the server never mirrors it: a file
/// is fetched from GitHub raw (or a configured mirror) the first time it is
/// asked for, written to `cache/ttml/<source>/<id>.ttml`, and served from there
/// afterwards. Concurrent requests for the same file share one fetch.
class TtmlService {
  TtmlService({
    required this.config,
    required this.store,
    TtmlFetch? fetch,
    this.memoryCacheSize = 32,
  }) : _fetch = fetch ?? _httpFetch;

  final AppConfig config;
  final IndexStore store;
  final TtmlFetch _fetch;
  final int memoryCacheSize;

  final _memory = <String, TtmlPayload>{};
  final _inFlight = <String, Future<TtmlPayload>>{};
  TtmlCacheStats? _statsCache;
  DateTime? _statsCachedAt;

  static final _idPattern = RegExp(r'^[A-Za-z0-9_.-]{1,80}$');

  Future<TtmlPayload> load(
    String source,
    String id, {
    bool bypassCache = false,
  }) {
    if (!isAmllSource(source)) {
      throw TtmlException(400, 'unknown source "$source"');
    }
    if (!_idPattern.hasMatch(id)) {
      throw TtmlException(400, 'invalid id "$id"');
    }
    final key = '$source:$id';
    final existing = _inFlight[key];
    if (existing != null) {
      return existing;
    }
    final future = _load(source, id, bypassCache: bypassCache);
    _inFlight[key] = future;
    return future.whenComplete(() => _inFlight.remove(key));
  }

  Future<TtmlPayload> _load(
    String source,
    String id, {
    required bool bypassCache,
  }) async {
    final entry = store.byTtml(source, id);
    if (entry == null) {
      throw TtmlException(
        404,
        'no TTML for $source/$id in the AMLL index '
        '(it may not be in the database yet)',
      );
    }
    final path = entry.ttmlPath;
    final cacheFile = File(p.join(config.cacheDir, 'ttml', source, '$id.ttml'));

    if (!bypassCache) {
      final memory = _memory[path];
      if (memory != null) {
        return TtmlPayload(
          source: source,
          id: id,
          body: memory.body,
          cached: true,
          path: path,
        );
      }
      if (await cacheFile.exists()) {
        final age = DateTime.now().difference(
          (await cacheFile.stat()).modified,
        );
        if (age <= config.ttmlCacheTtl) {
          final body = await cacheFile.readAsString();
          final payload = TtmlPayload(
            source: source,
            id: id,
            body: body,
            cached: true,
            path: path,
          );
          _remember(path, payload);
          return payload;
        }
      }
    }

    final result = await _fetchFromUpstreams(path);
    final body = utf8.decode(result.bytes, allowMalformed: true);
    await cacheFile.parent.create(recursive: true);
    final temp = File('${cacheFile.path}.tmp');
    await temp.writeAsString(body, flush: true);
    await temp.rename(cacheFile.path);
    final payload = TtmlPayload(
      source: source,
      id: id,
      body: body,
      cached: false,
      path: path,
    );
    _remember(path, payload);
    return payload;
  }

  /// Primary upstream plus configured fallbacks. The fallback list defaults to
  /// jsDelivr in [AppConfig]; disabling it restores the old single-upstream
  /// behaviour.
  List<Uri> _upstreamUris(String path) {
    String join(String base) =>
        '${base.replaceFirst(RegExp(r'/+$'), '')}/$path';
    final primary = config.mirrorPrefix.isEmpty
        ? join(config.rawBase)
        : '${config.mirrorPrefix}${join(config.rawBase)}';
    final uris = <Uri>[Uri.parse(primary)];
    for (final base in config.ttmlFallbackBases) {
      final uri = Uri.parse(join(base));
      if (!uris.contains(uri)) {
        uris.add(uri);
      }
    }
    return uris;
  }

  /// Races the upstream URLs and returns the first successful response. A slow
  /// GitHub raw connection no longer blocks the request for minutes: another
  /// mirror can answer first, and the whole operation has a hard timeout.
  Future<TtmlFetchResult> _fetchFromUpstreams(String path) {
    final uris = _upstreamUris(path);
    final completer = Completer<TtmlFetchResult>();
    var remaining = uris.length;
    var lastStatus = 0;

    Future<void> attempt(Uri uri, {required bool primary}) async {
      try {
        final result = await _fetch(
          uri,
          bearerToken: primary && config.githubToken.isNotEmpty
              ? config.githubToken
              : null,
        );
        if (result.statusCode == 200) {
          if (!completer.isCompleted) {
            completer.complete(result);
          }
          return;
        }
        lastStatus = result.statusCode;
      } catch (_) {
        lastStatus = 0;
      }
      remaining--;
      if (remaining == 0 && !completer.isCompleted) {
        completer.completeError(
          TtmlException(
            lastStatus == 404 ? 404 : 502,
            lastStatus == 404
                ? 'TTML file $path is missing upstream'
                : 'upstream unavailable for $path',
          ),
        );
      }
    }

    for (var index = 0; index < uris.length; index++) {
      unawaited(attempt(uris[index], primary: index == 0));
    }

    return completer.future.timeout(
      const Duration(seconds: 12),
      onTimeout: () => throw TtmlException(504, 'upstream timed out for $path'),
    );
  }

  /// Scans the on-disk TTML cache. Called by the admin page, not on the hot
  /// request path, so a recursive listing is fine. The result is memoised for a
  /// few seconds because the dashboard polls status regularly.
  Future<TtmlCacheStats> cacheStats({bool force = false}) async {
    final now = DateTime.now();
    final cached = _statsCache;
    final cachedAt = _statsCachedAt;
    if (!force &&
        cached != null &&
        cachedAt != null &&
        now.difference(cachedAt) < const Duration(seconds: 5)) {
      return cached;
    }
    final root = Directory(p.join(config.cacheDir, 'ttml'));
    var files = 0;
    var bytes = 0;
    final bySource = <String, int>{};
    if (await root.exists()) {
      await for (final entity in root.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is! File || !entity.path.endsWith('.ttml')) {
          continue;
        }
        final segments = p.split(entity.path);
        final source = segments.length >= 2
            ? segments[segments.length - 2]
            : 'unknown';
        final stat = await entity.stat();
        files++;
        bytes += stat.size;
        bySource[source] = (bySource[source] ?? 0) + 1;
      }
    }
    final stats = TtmlCacheStats(
      files: files,
      bytes: bytes,
      bySource: bySource,
      memoryEntries: _memory.length,
    );
    _statsCache = stats;
    _statsCachedAt = now;
    return stats;
  }

  void _remember(String path, TtmlPayload payload) {
    _memory.remove(path);
    _memory[path] = payload;
    while (_memory.length > memoryCacheSize) {
      _memory.remove(_memory.keys.first);
    }
  }

  /// Fetches [uri] from upstream. Honours `HTTPS_PROXY` / `HTTP_PROXY`, which
  /// deployments in networks where GitHub raw needs a proxy can set like any
  /// other tool.
  static String? _proxyFromEnvironment() {
    for (final key in const [
      'HTTPS_PROXY',
      'https_proxy',
      'ALL_PROXY',
      'all_proxy',
      'HTTP_PROXY',
      'http_proxy',
    ]) {
      final raw = Platform.environment[key]?.trim();
      if (raw == null || raw.isEmpty) {
        continue;
      }
      final parsed = Uri.tryParse(raw);
      if (parsed == null || parsed.host.isEmpty) {
        continue;
      }
      final port = parsed.port == 0 ? 8080 : parsed.port;
      return 'PROXY ${parsed.host}:$port';
    }
    return null;
  }

  static Future<TtmlFetchResult> _httpFetch(
    Uri uri, {
    String? bearerToken,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    final proxy = _proxyFromEnvironment();
    if (proxy != null) {
      client.findProxy = (_) => proxy;
    }
    try {
      final request = await client
          .getUrl(uri)
          .timeout(const Duration(seconds: 8));
      if (bearerToken != null && bearerToken.isNotEmpty) {
        request.headers.set('Authorization', 'Bearer $bearerToken');
      }
      final response = await request.close().timeout(
        const Duration(seconds: 10),
      );
      final bytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 10))) {
        bytes.addAll(chunk);
      }
      return TtmlFetchResult(response.statusCode, bytes);
    } finally {
      client.close(force: true);
    }
  }
}
