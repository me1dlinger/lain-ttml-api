import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../app_config.dart';
import '../model/source.dart';
import 'admin_settings.dart';
import 'index_builder.dart';
import 'index_store.dart';
import 'upstream.dart';

enum IndexJobState { idle, running, success, failed, cancelled }

/// One index refresh attempt, surfaced to the admin page and to `/health`.
class IndexJob {
  const IndexJob({
    this.state = IndexJobState.idle,
    this.phase = '',
    this.source,
    this.startedAt,
    this.finishedAt,
    this.message,
    this.entries,
    this.bytes,
    this.totalBytes,
    this.percent,
    this.speedBps,
    this.elapsedMs,
  });

  final IndexJobState state;
  final String phase;
  final String? source;
  final DateTime? startedAt;
  final DateTime? finishedAt;
  final String? message;
  final int? entries;

  /// Bytes downloaded in the current (or last) attempt.
  final int? bytes;

  /// Total archive size when the upstream sent a content-length.
  final int? totalBytes;

  /// Download percentage (0-100) when [totalBytes] is known.
  final int? percent;

  /// Download speed of the current attempt, bytes per second.
  final int? speedBps;

  /// Milliseconds since the job started.
  final int? elapsedMs;

  Map<String, Object?> toJson() => {
    'state': state.name,
    'phase': phase,
    if (source != null) 'source': source,
    if (startedAt != null) 'startedAt': startedAt!.toIso8601String(),
    if (finishedAt != null) 'finishedAt': finishedAt!.toIso8601String(),
    if (message != null) 'message': message,
    if (entries != null) 'entries': entries,
    'bytes': bytes ?? 0,
    if (totalBytes != null) 'totalBytes': totalBytes,
    if (percent != null) 'percent': percent,
    'speedBps': speedBps ?? 0,
    'elapsedMs': elapsedMs ?? 0,
  };
}

typedef BytesFetcher =
    Future<UpstreamResponse> Function(Uri uri, {String? bearerToken});
typedef FileDownloader =
    Future<int> Function(
      Uri uri,
      File target, {
      String? bearerToken,
      DownloadCancelToken? cancelToken,
      void Function(int received, int? totalBytes)? onProgress,
    });
typedef ZipExtractor = Future<void> Function(File zip, Directory destination);

/// Runs index refreshes: either the cheap "download the prebuilt index release"
/// path or the full "download AMLL TTML DB and rebuild locally" path.
///
/// Only one refresh runs at a time; the admin page polls [job] for progress.
class IndexUpdater {
  IndexUpdater({
    required this.config,
    required this.store,
    required this.settingsStore,
    this.onChanged,
    BytesFetcher? fetchBytes,
    FileDownloader? download,
    ZipExtractor? extract,
  }) : _fetchBytes = fetchBytes ?? httpGetBytes,
       _download = download ?? _defaultDownload,
       _extract = extract ?? _unzip;

  final AppConfig config;
  final IndexStore store;
  final AdminSettingsStore settingsStore;
  final void Function()? onChanged;

  final BytesFetcher _fetchBytes;
  final FileDownloader _download;
  final ZipExtractor _extract;

  IndexJob _job = const IndexJob();
  Timer? _progressTimer;
  DownloadCancelToken? _cancelToken;
  bool _active = false;

  int _bytes = 0;
  int? _totalBytes;
  double _speed = 0;
  int _lastBytes = 0;
  DateTime _lastSpeedAt = DateTime.now();
  String _downloadLabel = '下载 AMLL TTML DB';
  bool _downloading = false;

  IndexJob get job => _job;

  /// True while a job is running or still unwinding after a cancel.
  bool get busy => _active;

  bool get running => _job.state == IndexJobState.running;

  static Future<int> _defaultDownload(
    Uri uri,
    File target, {
    String? bearerToken,
    DownloadCancelToken? cancelToken,
    void Function(int received, int? totalBytes)? onProgress,
  }) => downloadToFile(
    uri,
    target,
    bearerToken: bearerToken,
    cancelToken: cancelToken,
    onProgress: onProgress,
  );

  static Future<void> _unzip(File zip, Directory destination) async {
    final result = await Process.run('unzip', [
      '-q',
      '-o',
      zip.path,
      '-d',
      destination.path,
    ]);
    if (result.exitCode != 0) {
      throw ProcessException(
        'unzip',
        ['-q', '-o', zip.path, '-d', destination.path],
        '${result.stderr}'.trim(),
        result.exitCode,
      );
    }
  }

  /// Starts a refresh (does not wait) and returns the running job.
  IndexJob start({String? source}) {
    unawaited(refresh(source: source));
    return _job;
  }

  /// Stops the running job. Returns null when nothing is running.
  IndexJob? cancel() {
    if (!running) {
      return null;
    }
    _cancelToken?.cancel();
    _progressTimer?.cancel();
    _progressTimer = null;
    _downloading = false;
    _speed = 0;
    final now = DateTime.now();
    _job = IndexJob(
      state: IndexJobState.cancelled,
      phase: '已停止',
      source: _job.source,
      startedAt: _job.startedAt,
      finishedAt: now,
      message: '已停止',
      bytes: _bytes,
      totalBytes: _totalBytes,
      percent: _percent(),
      speedBps: 0,
      elapsedMs: _elapsedMs(),
    );
    _notify();
    return _job;
  }

  /// Refreshes the index. [source] is `release` or `amll-db`; defaults to the
  /// admin setting.
  Future<IndexJob> refresh({String? source}) async {
    if (_active) {
      throw StateError('a refresh is already running');
    }
    final which = source ?? settingsStore.settings.source;
    if (which != 'release' && which != 'amll-db') {
      throw ArgumentError('unknown index source "$which"');
    }
    _active = true;
    _cancelToken = DownloadCancelToken();
    _bytes = 0;
    _totalBytes = null;
    _speed = 0;
    _lastBytes = 0;
    _lastSpeedAt = DateTime.now();
    _downloading = false;
    _downloadLabel = '下载 AMLL TTML DB';
    _job = IndexJob(
      state: IndexJobState.running,
      phase: '准备',
      source: which,
      startedAt: DateTime.now(),
      bytes: 0,
      speedBps: 0,
      elapsedMs: 0,
    );
    _progressTimer?.cancel();
    _progressTimer = Timer.periodic(
      const Duration(milliseconds: 250),
      (_) => _publish(),
    );
    _notify();

    try {
      final entries = which == 'amll-db'
          ? await _rebuildFromAmllDb()
          : await _refreshFromRelease();
      _cancelToken?.throwIfCancelled();
      final now = DateTime.now();
      _job = IndexJob(
        state: IndexJobState.success,
        phase: '完成',
        source: which,
        startedAt: _job.startedAt,
        finishedAt: now,
        entries: entries,
        bytes: _bytes,
        totalBytes: _totalBytes,
        percent: _percent(),
        speedBps: 0,
        elapsedMs: _elapsedMs(),
      );
      settingsStore.settings
        ..lastRunAt = now
        ..lastSource = which
        ..lastResult = 'success'
        ..lastEntries = entries;
      await settingsStore.save();
    } on DownloadCancelledException {
      _markCancelled(which);
      await settingsStore.save();
    } catch (e) {
      if (_cancelToken?.isCancelled ?? false) {
        _markCancelled(which);
        await settingsStore.save();
      } else {
        final now = DateTime.now();
        _job = IndexJob(
          state: IndexJobState.failed,
          phase: '失败',
          source: which,
          startedAt: _job.startedAt,
          finishedAt: now,
          message: '$e',
          bytes: _bytes,
          totalBytes: _totalBytes,
          percent: _percent(),
          speedBps: 0,
          elapsedMs: _elapsedMs(),
        );
        settingsStore.settings
          ..lastRunAt = now
          ..lastSource = which
          ..lastResult = 'failed: $e';
        await settingsStore.save();
      }
    } finally {
      _progressTimer?.cancel();
      _progressTimer = null;
      _downloading = false;
      _active = false;
      _cancelToken = null;
      _notify();
    }
    return _job;
  }

  void _markCancelled(String which) {
    final now = DateTime.now();
    _job = IndexJob(
      state: IndexJobState.cancelled,
      phase: '已停止',
      source: which,
      startedAt: _job.startedAt,
      finishedAt: _job.finishedAt ?? now,
      message: '已停止',
      bytes: _bytes,
      totalBytes: _totalBytes,
      percent: _percent(),
      speedBps: 0,
      elapsedMs: _elapsedMs(),
    );
    settingsStore.settings
      ..lastRunAt = now
      ..lastSource = which
      ..lastResult = 'cancelled';
  }

  Future<int> _refreshFromRelease() async {
    _phase('下载索引');
    final response = await withCancellation(
      _fetchBytes(
        Uri.parse(config.indexUrl),
        bearerToken: config.githubToken.isEmpty ? null : config.githubToken,
      ),
      _cancelToken,
    );
    _cancelToken?.throwIfCancelled();
    if (response.statusCode != 200) {
      throw StateError('index answered ${response.statusCode}');
    }
    _phase('应用索引');
    final entries = store.applyBytes(
      response.bytes,
      persistTo: File(p.join(config.cacheDir, 'amll-index.json.gz')),
    );
    _cancelToken?.throwIfCancelled();
    return entries;
  }

  Future<int> _rebuildFromAmllDb() async {
    final zip = File(p.join(config.cacheDir, 'amll-db.zip'));
    await _downloadArchive(zip);

    final extractDir = Directory(p.join(config.cacheDir, 'amll-db-extract'));
    if (await extractDir.exists()) {
      await extractDir.delete(recursive: true);
    }
    _cancelToken?.throwIfCancelled();
    _phase('解压');
    await _extract(zip, extractDir);
    _cancelToken?.throwIfCancelled();

    _phase('解析元数据');
    final repo = await _findRepoDirectory(extractDir);
    final output = File(p.join(config.cacheDir, 'amll-index.json.gz'));
    final result = await buildIndexFromDirectory(
      repo: repo,
      output: output,
      sourceCommit: '',
      onProgress: (files, entries) {
        _cancelToken?.throwIfCancelled();
        _phase('解析元数据 $files 个文件');
      },
    );
    _cancelToken?.throwIfCancelled();

    _phase('应用索引');
    final entries = await store.applyBytes(await output.readAsBytes());
    _cancelToken?.throwIfCancelled();

    // The archive and its thousands of files are only needed during the build.
    await zip.delete();
    await extractDir.delete(recursive: true);
    return entries == 0 ? result.entries : entries;
  }

  /// Downloads the AMLL archive, retrying up to three attempts. A partial file
  /// is kept between attempts so [downloadToFile] can resume with `Range`.
  Future<void> _downloadArchive(File zip) async {
    const maxAttempts = 3;
    final uri = Uri.parse(config.amllDbZipUrl);
    Object? lastError;
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      _cancelToken?.throwIfCancelled();
      if (attempt > 1) {
        await _pauseBeforeRetry(attempt);
      }
      _beginDownload(
        attempt == 1
            ? '下载 AMLL TTML DB'
            : '下载 AMLL TTML DB（第 $attempt/$maxAttempts 次）',
      );
      try {
        await withCancellation(
          _download(
            uri,
            zip,
            bearerToken: config.githubToken.isEmpty ? null : config.githubToken,
            cancelToken: _cancelToken,
            onProgress: _onDownloadProgress,
          ),
          _cancelToken,
        );
        _cancelToken?.throwIfCancelled();
        return;
      } on DownloadCancelledException {
        rethrow;
      } catch (error) {
        lastError = error;
        if (attempt == maxAttempts) {
          break;
        }
      }
    }
    throw DownloadHttpException(
      '下载 AMLL TTML DB 失败（已尝试 $maxAttempts 次）：$lastError',
      uri,
    );
  }

  /// Waits between retries, returning early when the job is cancelled.
  Future<void> _pauseBeforeRetry(int attempt) async {
    final token = _cancelToken;
    final completer = Completer<void>();
    void cancel() {
      if (!completer.isCompleted) {
        completer.completeError(const DownloadCancelledException());
      }
    }

    token?.onCancel(cancel);
    final timer = Timer(Duration(seconds: attempt - 1), () {
      if (!completer.isCompleted) {
        completer.complete();
      }
    });
    try {
      await completer.future;
    } finally {
      timer.cancel();
      if (token != null) {
        token.removeListener(cancel);
      }
    }
  }

  void _onDownloadProgress(int received, int? total) {
    if (!running) {
      return;
    }
    _bytes = received;
    if (total != null && total > 0) {
      _totalBytes = total;
    }
  }

  void _beginDownload(String label) {
    _downloadLabel = label;
    _bytes = 0;
    _totalBytes = null;
    _speed = 0;
    _lastBytes = 0;
    _lastSpeedAt = DateTime.now();
    _downloading = true;
    _job = _runningJob(phase: _downloadPhase());
    _notify();
  }

  /// The zip contains one top directory (`amll-ttml-db-main/`); accept both
  /// shapes so an already extracted checkout also works.
  Future<Directory> _findRepoDirectory(Directory root) async {
    if (await Directory(p.join(root.path, 'ncm-lyrics')).exists()) {
      return root;
    }
    await for (final entity in root.list()) {
      if (entity is Directory &&
          await Directory(p.join(entity.path, 'ncm-lyrics')).exists()) {
        return entity;
      }
    }
    throw StateError('AMLL TTML DB archive has no ncm-lyrics directory');
  }

  void _phase(String value) {
    _downloading = false;
    _speed = 0;
    _job = _runningJob(phase: value);
    _notify();
  }

  /// Recomputes elapsed time and, while downloading, speed and phase; then
  /// publishes a snapshot. Runs on a 250ms ticker so a fast stream does not
  /// rebuild the job for every chunk.
  void _publish() {
    if (!running || _job.startedAt == null) {
      return;
    }
    final now = DateTime.now();
    final elapsedUs = now.difference(_lastSpeedAt).inMicroseconds;
    if (elapsedUs > 0) {
      if (_bytes != _lastBytes) {
        final instant = (_bytes - _lastBytes) * 1000000 / elapsedUs;
        _speed = _speed == 0 ? instant : _speed * 0.6 + instant * 0.4;
      } else if (_downloading) {
        _speed *= 0.5;
      }
      _lastBytes = _bytes;
      _lastSpeedAt = now;
    }
    _job = _runningJob(phase: _downloading ? _downloadPhase() : _job.phase);
    _notify();
  }

  IndexJob _runningJob({required String phase}) => IndexJob(
    state: IndexJobState.running,
    phase: phase,
    source: _job.source,
    startedAt: _job.startedAt,
    bytes: _bytes,
    totalBytes: _totalBytes,
    percent: _percent(),
    speedBps: _speed.round(),
    elapsedMs: _elapsedMs(),
  );

  int? _percent() {
    final total = _totalBytes;
    if (total == null || total <= 0) {
      return null;
    }
    return ((_bytes / total) * 100).round().clamp(0, 100);
  }

  int _elapsedMs() {
    final startedAt = _job.startedAt;
    if (startedAt == null) {
      return 0;
    }
    return DateTime.now().difference(startedAt).inMilliseconds;
  }

  String _downloadPhase() {
    final mb = (_bytes / 1024 / 1024).toStringAsFixed(1);
    final total = _totalBytes;
    if (total != null && total > 0) {
      final totalMb = (total / 1024 / 1024).toStringAsFixed(1);
      return '$_downloadLabel：$mb MB / $totalMb MB';
    }
    if (_bytes > 0) {
      return '$_downloadLabel：$mb MB';
    }
    return _downloadLabel;
  }

  void _notify() {
    onChanged?.call();
  }

  /// The source labels the admin page offers.
  static const sources = ['release', 'amll-db'];

  static bool isKnownSource(String source) => sources.contains(source);
}

/// Convenience for the page: source display names.
String indexSourceLabel(String source) => switch (source) {
  'release' => '预构建索引（Release 资产，快）',
  'amll-db' => 'AMLL TTML DB 全量重建（约 300MB，慢）',
  _ => source,
};

/// Keeps [amllSources] referenced from the page module without importing the
/// model twice.
const adminKnownSources = amllSources;
