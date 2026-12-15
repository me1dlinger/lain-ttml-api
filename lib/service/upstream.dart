import 'dart:async';
import 'dart:io';

/// One upstream response, kept tiny so tests can inject a fake.
class UpstreamResponse {
  const UpstreamResponse(this.statusCode, this.bytes);

  final int statusCode;
  final List<int> bytes;
}

/// A download (or any awaitable step) was stopped by the admin console.
class DownloadCancelledException implements Exception {
  const DownloadCancelledException();

  @override
  String toString() => '下载已取消';
}

/// No new bytes arrived within the idle timeout.
class DownloadTimeoutException implements Exception {
  const DownloadTimeoutException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The upstream refused a download (non-200/206 response).
class DownloadHttpException implements Exception {
  const DownloadHttpException(this.message, this.uri);

  final String message;
  final Uri uri;

  @override
  String toString() => message;
}

/// Cancellation handle shared by [IndexUpdater] and [downloadToFile].
///
/// [cancel] closes the attached [HttpClient] with `force: true`, which aborts
/// the in-flight body read, and invokes every registered listener so callers
/// waiting on non-HTTP work can stop too. Cancelling twice is a no-op.
class DownloadCancelToken {
  final List<void Function()> _listeners = [];
  HttpClient? _client;
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  /// Attaches the client whose sockets [cancel] should close.
  void attach(HttpClient client) {
    if (_cancelled) {
      client.close(force: true);
      return;
    }
    _client = client;
  }

  void detach(HttpClient client) {
    if (identical(_client, client)) {
      _client = null;
    }
  }

  /// Runs [listener] on cancellation, immediately when already cancelled.
  void onCancel(void Function() listener) {
    if (_cancelled) {
      listener();
    } else {
      _listeners.add(listener);
    }
  }

  void removeListener(void Function() listener) {
    _listeners.remove(listener);
  }

  void cancel() {
    if (_cancelled) {
      return;
    }
    _cancelled = true;
    final client = _client;
    _client = null;
    client?.close(force: true);
    final listeners = List<void Function()>.of(_listeners);
    _listeners.clear();
    for (final listener in listeners) {
      listener();
    }
  }

  void throwIfCancelled() {
    if (_cancelled) {
      throw const DownloadCancelledException();
    }
  }
}

/// Completes with [work] unless [token] is cancelled first, in which case it
/// fails with [DownloadCancelledException].
///
/// The abandoned [work] keeps running but its result is ignored, so a caller
/// whose downloader cannot abort still leaves the job promptly.
Future<T> withCancellation<T>(Future<T> work, DownloadCancelToken? token) {
  if (token == null) {
    return work;
  }
  if (token.isCancelled) {
    unawaited(work.then<void>((_) {}, onError: (Object _, StackTrace _) {}));
    return Future<T>.error(const DownloadCancelledException());
  }
  final completer = Completer<T>();
  void onCancel() {
    if (!completer.isCompleted) {
      completer.completeError(const DownloadCancelledException());
    }
  }

  token.onCancel(onCancel);
  work.then(
    (value) {
      if (!completer.isCompleted) {
        completer.complete(value);
      }
    },
    onError: (Object error, StackTrace stack) {
      if (!completer.isCompleted) {
        completer.completeError(error, stack);
      }
    },
  );
  return completer.future.whenComplete(() {
    token.removeListener(onCancel);
  });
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
/// downloaded on a small server without holding it in memory. A stalled
/// transfer fails after [idleTimeout] without new bytes instead of hanging
/// until some overall deadline. When [target] already holds a partial file,
/// the request resumes with a `Range` header; a `206` appends, a `200`
/// restarts from scratch.
Future<int> downloadToFile(
  Uri uri,
  File target, {
  String? bearerToken,
  DownloadCancelToken? cancelToken,
  Duration idleTimeout = const Duration(seconds: 30),
  void Function(int received, int? totalBytes)? onProgress,
}) async {
  cancelToken?.throwIfCancelled();
  final client = _client(timeout: const Duration(seconds: 90));
  cancelToken?.attach(client);
  try {
    final resumeFrom = await target.exists() ? await target.length() : 0;
    cancelToken?.throwIfCancelled();

    final request = await client
        .getUrl(uri)
        .timeout(idleTimeout, onTimeout: () => throw _stalled(idleTimeout));
    if (bearerToken != null && bearerToken.isNotEmpty) {
      request.headers.set('Authorization', 'Bearer $bearerToken');
    }
    if (resumeFrom > 0) {
      request.headers.set(HttpHeaders.rangeHeader, 'bytes=$resumeFrom-');
    }
    final response = await request.close().timeout(
      idleTimeout,
      onTimeout: () => throw _stalled(idleTimeout),
    );
    cancelToken?.throwIfCancelled();

    final int start;
    if (response.statusCode == 206) {
      start = resumeFrom;
    } else if (response.statusCode == 200) {
      // The upstream ignored the Range header; overwrite the partial file.
      start = 0;
    } else if (response.statusCode == 416) {
      // The cached partial file no longer matches the upstream archive.
      if (await target.exists()) {
        await target.delete();
      }
      throw DownloadHttpException('续传被拒绝（HTTP 416），已删除临时文件', uri);
    } else {
      throw DownloadHttpException('上游返回 HTTP ${response.statusCode}', uri);
    }

    final contentLength = response.contentLength >= 0
        ? response.contentLength
        : null;
    final totalBytes = contentLength == null ? null : start + contentLength;

    await target.parent.create(recursive: true);
    final sink = target.openWrite(
      mode: start > 0 ? FileMode.append : FileMode.write,
    );
    var received = start;
    onProgress?.call(received, totalBytes);
    try {
      final stream = response.timeout(
        idleTimeout,
        onTimeout: (sink) {
          sink.addError(_stalled(idleTimeout));
          sink.close();
        },
      );
      await for (final chunk in stream) {
        cancelToken?.throwIfCancelled();
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(received, totalBytes);
      }
    } on DownloadCancelledException {
      rethrow;
    } catch (error) {
      if (cancelToken?.isCancelled ?? false) {
        throw const DownloadCancelledException();
      }
      rethrow;
    } finally {
      await sink.close();
    }
    return received;
  } on DownloadCancelledException {
    rethrow;
  } catch (error) {
    if (cancelToken?.isCancelled ?? false) {
      throw const DownloadCancelledException();
    }
    rethrow;
  } finally {
    cancelToken?.detach(client);
    client.close(force: true);
  }
}

DownloadTimeoutException _stalled(Duration idleTimeout) =>
    DownloadTimeoutException('下载在 ${idleTimeout.inSeconds} 秒内没有新数据');
