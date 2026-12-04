import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../app_config.dart';
import '../model/lyric_entry.dart';

/// The AMLL index the server searches.
///
/// The repository ships a small snapshot (a gzip of every TTML's metadata, not
/// the TTML themselves), which is loaded at startup so the API answers
/// immediately. In the background the snapshot is refreshed from [indexUrl],
/// which the `sync-index` workflow of this repository keeps current.
class IndexStore {
  IndexStore({
    required this.config,
    http.Client? client,
    this.autoRefresh = true,
  }) : _client = client ?? http.Client();

  final AppConfig config;

  /// Tests build an index from a fixture and do not want a background refresh.
  final bool autoRefresh;

  final http.Client _client;

  List<LyricEntry> _entries = const [];
  Map<String, LyricEntry> _byKey = const {};
  DateTime? builtAt;
  String? sourceCommit;
  String? error;
  String state = 'starting';

  /// Where the currently applied snapshot came from, when it came from disk.
  String? loadedFrom;

  /// When the current snapshot was applied.
  DateTime? loadedAt;

  /// Size of the applied snapshot, in bytes.
  int? snapshotBytes;
  Future<void>? _refreshInFlight;
  Timer? _timer;

  bool get ready => _entries.isNotEmpty;

  int get length => _entries.length;

  List<LyricEntry> get entries => _entries;

  LyricEntry? byTtml(String source, String id) => _byKey['$source:$id'];

  Map<String, int> get sourceCounts {
    final counts = <String, int>{};
    for (final entry in _entries) {
      counts[entry.source] = (counts[entry.source] ?? 0) + 1;
    }
    return counts;
  }

  Future<void> start() async {
    await _loadLocal();
    if (autoRefresh) {
      unawaited(_refresh());
      _timer = Timer.periodic(
        config.indexRefreshInterval,
        (_) => unawaited(_refresh()),
      );
    }
  }

  void dispose() {
    _timer?.cancel();
    _client.close();
  }

  Future<void> _loadLocal() async {
    final candidates = [
      File(config.bundledIndexPath),
      File(p.join(config.cacheDir, 'amll-index.json.gz')),
    ];
    for (final file in candidates) {
      if (!await file.exists()) {
        continue;
      }
      try {
        final bytes = await file.readAsBytes();
        await _apply(bytes);
        state = 'local:${file.path}';
        loadedFrom = file.path;
        loadedAt = DateTime.now();
        snapshotBytes = bytes.length;
        return;
      } catch (e) {
        error = 'local index ${file.path}: $e';
      }
    }
    state = 'empty';
  }

  Future<void> _refresh() {
    final existing = _refreshInFlight;
    if (existing != null) {
      return existing;
    }
    final future = _downloadAndApply();
    _refreshInFlight = future;
    return future.whenComplete(() => _refreshInFlight = null);
  }

  Future<void> _downloadAndApply() async {
    try {
      final response = await _client
          .get(
            Uri.parse(config.indexUrl),
            headers: {
              'Accept': 'application/gzip, application/json',
              if (config.githubToken.isNotEmpty)
                'Authorization': 'Bearer ${config.githubToken}',
            },
          )
          .timeout(const Duration(seconds: 90));
      if (response.statusCode != 200) {
        throw StateError('index answered ${response.statusCode}');
      }
      await _apply(response.bodyBytes);
      loadedFrom = 'remote:${config.indexUrl}';
      loadedAt = DateTime.now();
      snapshotBytes = response.bodyBytes.length;
      final cacheFile = File(p.join(config.cacheDir, 'amll-index.json.gz'));
      await cacheFile.parent.create(recursive: true);
      await cacheFile.writeAsBytes(response.bodyBytes, flush: true);
      state = 'fresh';
      error = null;
    } catch (e) {
      // The bundled snapshot keeps the server usable offline; only record why
      // the refresh did not happen.
      error = 'refresh: $e';
      if (!ready) {
        state = 'empty';
      }
    }
  }

  /// Replaces the index with [bytes] (gzip or plain JSON) and optionally
  /// persists the snapshot, which is how a refresh from the admin page or the
  /// scheduler lands. Returns the number of entries applied.
  Future<int> applyBytes(List<int> bytes, {File? persistTo}) async {
    await _apply(bytes);
    if (persistTo != null) {
      await persistTo.parent.create(recursive: true);
      await persistTo.writeAsBytes(bytes, flush: true);
      loadedFrom = persistTo.path;
    } else {
      loadedFrom = 'memory';
    }
    loadedAt = DateTime.now();
    snapshotBytes = bytes.length;
    state = 'updated';
    return _entries.length;
  }

  Future<void> _apply(List<int> bytes) async {
    final decoded = bytes.length >= 2 && bytes[0] == 0x1f && bytes[1] == 0x8b
        ? gzip.decode(bytes)
        : bytes;
    final raw = jsonDecode(utf8.decode(decoded));
    if (raw is! Map) {
      throw const FormatException('index is not an object');
    }
    final rawEntries = raw['entries'];
    if (rawEntries is! List) {
      throw const FormatException('index has no entries');
    }
    final entries = <LyricEntry>[];
    for (final item in rawEntries) {
      if (item is Map) {
        entries.add(LyricEntry.fromJson(Map<String, dynamic>.from(item)));
      }
    }
    if (entries.isEmpty) {
      throw const FormatException('index entries are empty');
    }
    final byKey = <String, LyricEntry>{};
    for (final entry in entries) {
      byKey[entry.key] = entry;
    }
    _entries = List.unmodifiable(entries);
    _byKey = byKey;
    final built = raw['builtAt'];
    builtAt = built is String ? DateTime.tryParse(built) : null;
    sourceCommit = '${raw['sourceCommit'] ?? ''}';
  }
}
