import 'dart:async';
import 'dart:io';

/// One upstream response, kept tiny so tests can inject a fake.
class UpstreamResponse {
  const UpstreamResponse(this.statusCode, this.bytes);

  final int statusCode;
  final List<int> bytes;
}

/// The `PROXY host:port` value for [HttpClient], read from the usual
/// environment variables. Returns null when no proxy is configured.
String? proxyFromEnvironment() {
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

HttpClient _client({Duration timeout = const Duration(seconds: 90)}) {
  final client = HttpClient()..connectionTimeout = timeout;
  final proxy = proxyFromEnvironment();
  if (proxy != null) {
    client.findProxy = (_) => proxy;
  }
  return client;
}

/// GETs [uri] and returns the body as bytes.
Future<UpstreamResponse> httpGetBytes(
  Uri uri, {
  String? bearerToken,
  Duration timeout = const Duration(seconds: 90),
}) async {
  final client = _client(timeout: timeout);
  try {
    final request = await client.getUrl(uri);
    if (bearerToken != null && bearerToken.isNotEmpty) {
      request.headers.set('Authorization', 'Bearer $bearerToken');
    }
    final response = await request.close();
    final bytes = <int>[];
    await for (final chunk in response) {
      bytes.addAll(chunk);
    }
    return UpstreamResponse(response.statusCode, bytes);
  } finally {
    client.close(force: true);
  }
}

/// GETs [uri] and streams the body into [target].
///
/// Streams instead of buffering so the ~300MB AMLL TTML DB zip can be
/// downloaded on a small server without holding it in memory.
Future<int> downloadToFile(
  Uri uri,
  File target, {
  String? bearerToken,
  Duration timeout = const Duration(minutes: 20),
  void Function(int received)? onProgress,
}) async {
  final client = _client(timeout: const Duration(seconds: 90));
  try {
    final request = await client.getUrl(uri).timeout(timeout);
    if (bearerToken != null && bearerToken.isNotEmpty) {
      request.headers.set('Authorization', 'Bearer $bearerToken');
    }
    final response = await request.close().timeout(timeout);
    if (response.statusCode != 200) {
      throw HttpException(
        'upstream answered ${response.statusCode}',
        uri: uri,
      );
    }
    await target.parent.create(recursive: true);
    final sink = target.openWrite();
    var received = 0;
    try {
      await for (final chunk in response.timeout(timeout)) {
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(received);
      }
    } finally {
      await sink.close();
    }
    return received;
  } finally {
    client.close(force: true);
  }
}
