import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../app_config.dart';
import '../model/source.dart';
import 'admin_settings.dart';
import 'index_builder.dart';
import 'index_store.dart';
import 'upstream.dart';

enum IndexJobState { idle, running, success, failed }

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
  });

  final IndexJobState state;
  final String phase;
  final String? source;
  final DateTime? startedAt;
  final DateTime? finishedAt;
  final String? message;
  final int? entries;

  Map<String, Object?> toJson() => {
    'state': state.name,
    'phase': phase,
    if (source != null) 'source': source,
    if (startedAt != null) 'startedAt': startedAt!.toIso8601String(),
    if (finishedAt != null) 'finishedAt': finishedAt!.toIso8601String(),
    if (message != null) 'message': message,
    if (entries != null) 'entries': entries,
  };
}

typedef BytesFetcher =
    Future<UpstreamResponse> Function(Uri uri, {String? bearerToken});
typedef FileDownloader =
    Future<int> Function(
      Uri uri,
      File target, {
      String? bearerToken,
      void Function(int received)? onProgress,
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

  IndexJob get job => _job;

  bool get running => _job.state == IndexJobState.running;

  static Future<int> _defaultDownload(
    Uri uri,
    File target, {
    String? bearerToken,
    void Function(int received)? onProgress,
  }) => downloadToFile(
    uri,
    target,
    bearerToken: bearerToken,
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

  /// Refreshes the index. [source] is `release` or `amll-db`; defaults to the
  /// admin setting.
  Future<IndexJob> refresh({String? source}) async {
    if (running) {
      throw StateError('a refresh is already running');
    }
    final which = source ?? settingsStore.settings.source;
    if (which != 'release' && which != 'amll-db') {
      throw ArgumentError('unknown index source "$which"');
    }
    _job = IndexJob(
      state: IndexJobState.running,
      phase: '准备',
      source: which,
      startedAt: DateTime.now(),
    );
    _notify();

    try {
      final entries = which == 'amll-db'
          ? await _rebuildFromAmllDb()
          : await _refreshFromRelease();
      final now = DateTime.now();
      _job = IndexJob(
        state: IndexJobState.success,
        phase: '完成',
        source: which,
        startedAt: _job.startedAt,
        finishedAt: now,
        entries: entries,
      );
      settingsStore.settings
        ..lastRunAt = now
        ..lastSource = which
        ..lastResult = 'success'
        ..lastEntries = entries;
      await settingsStore.save();
    } catch (e) {
      final now = DateTime.now();
      _job = IndexJob(
        state: IndexJobState.failed,
        phase: '失败',
        source: which,
        startedAt: _job.startedAt,
        finishedAt: now,
        message: '$e',
      );
      settingsStore.settings
        ..lastRunAt = now
        ..lastSource = which
        ..lastResult = 'failed: $e';
      await settingsStore.save();
    } finally {
      _progressTimer?.cancel();
      _progressTimer = null;
      _notify();
    }
    return _job;
  }

  Future<int> _refreshFromRelease() async {
    _phase('下载索引');
    final response = await _fetchBytes(
      Uri.parse(config.indexUrl),
      bearerToken: config.githubToken.isEmpty ? null : config.githubToken,
    );
    if (response.statusCode != 200) {
      throw StateError('index answered ${response.statusCode}');
    }
    _phase('应用索引');
    return store.applyBytes(
      response.bytes,
      persistTo: File(p.join(config.cacheDir, 'amll-index.json.gz')),
    );
  }

  Future<int> _rebuildFromAmllDb() async {
    final zip = File(p.join(config.cacheDir, 'amll-db.zip'));
    _phase('下载 AMLL TTML DB（约 300MB）');
    await _download(
      Uri.parse(config.amllDbZipUrl),
      zip,
      bearerToken: config.githubToken.isEmpty ? null : config.githubToken,
      onProgress: (received) {
        final mb = (received / 1024 / 1024).toStringAsFixed(1);
        _phase('下载 AMLL TTML DB：$mb MB');
      },
    );

    final extractDir = Directory(p.join(config.cacheDir, 'amll-db-extract'));
    if (await extractDir.exists()) {
      await extractDir.delete(recursive: true);
    }
    _phase('解压');
    await _extract(zip, extractDir);

    _phase('解析元数据');
    final repo = await _findRepoDirectory(extractDir);
    final output = File(p.join(config.cacheDir, 'amll-index.json.gz'));
    final result = await buildIndexFromDirectory(
      repo: repo,
      output: output,
      sourceCommit: '',
    );

    _phase('应用索引');
    final entries = await store.applyBytes(await output.readAsBytes());

    // The archive and its thousands of files are only needed during the build.
    await zip.delete();
    await extractDir.delete(recursive: true);
    return entries == 0 ? result.entries : entries;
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
    _progressTimer?.cancel();
    _job = IndexJob(
      state: IndexJobState.running,
      phase: value,
      source: _job.source,
      startedAt: _job.startedAt,
    );
    _notify();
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
