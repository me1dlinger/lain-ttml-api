import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:lain_ttml_api/app_config.dart';
import 'package:lain_ttml_api/service/admin_settings.dart';
import 'package:lain_ttml_api/service/index_store.dart';
import 'package:lain_ttml_api/service/index_updater.dart';
import 'package:lain_ttml_api/service/upstream.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'fixtures.dart';

List<int> indexBytes() => gzip.encode(
  utf8.encode(
    jsonEncode({
      'format': 1,
      'builtAt': '2026-01-01T00:00:00.000Z',
      'sourceCommit': 'fixture',
      'entries': [
        {
          's': 'ncm',
          'i': '1',
          'n': 'Title',
          'a': ['Artist'],
          'al': 'Album',
          'x': {'ncm': '1'},
        },
      ],
    }),
  ),
);

void main() {
  late Directory dir;
  late AppConfig config;
  late IndexStore store;
  late AdminSettingsStore settings;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('index-updater');
    config = testConfig(dir);
    store = IndexStore(config: config, autoRefresh: false);
    settings = AdminSettingsStore(file: File(config.adminSettingsPath));
  });

  test('the release path downloads and applies the prebuilt index', () async {
    final updater = IndexUpdater(
      config: config,
      store: store,
      settingsStore: settings,
      fetchBytes: (uri, {String? bearerToken}) async =>
          UpstreamResponse(200, indexBytes()),
    );

    final job = await updater.refresh(source: 'release');
    expect(job.state, IndexJobState.success);
    expect(job.entries, 1);
    expect(store.length, 1);
    expect(store.byTtml('ncm', '1'), isNotNull);
    expect(settings.settings.lastResult, 'success');
    expect(settings.settings.lastEntries, 1);
    expect(
      File(p.join(config.cacheDir, 'amll-index.json.gz')).existsSync(),
      isTrue,
    );
  });

  test('an upstream failure becomes a failed job, not an exception', () async {
    final updater = IndexUpdater(
      config: config,
      store: store,
      settingsStore: settings,
      fetchBytes: (uri, {String? bearerToken}) async =>
          const UpstreamResponse(502, []),
    );

    final job = await updater.refresh(source: 'release');
    expect(job.state, IndexJobState.failed);
    expect(job.message, contains('502'));
    expect(settings.settings.lastResult, startsWith('failed'));
    // The previous index (empty) is untouched.
    expect(store.length, 0);
  });

  test(
    'the amll-db path downloads, extracts, rebuilds and cleans up',
    () async {
      var downloaded = 0;
      final updater = IndexUpdater(
        config: config,
        store: store,
        settingsStore: settings,
        download:
            (
              uri,
              target, {
              String? bearerToken,
              DownloadCancelToken? cancelToken,
              void Function(int received, int? totalBytes)? onProgress,
            }) async {
              target.parent.createSync(recursive: true);
              target.writeAsBytesSync([1, 2, 3]);
              downloaded++;
              onProgress?.call(3, 3);
              return 3;
            },
        extract: (zip, destination) async {
          final lyrics = Directory(
            p.join(destination.path, 'amll-ttml-db-main', 'ncm-lyrics'),
          )..createSync(recursive: true);
          File(p.join(lyrics.path, '7.ttml')).writeAsStringSync(
            '<tt><head><metadata>'
            '<amll:meta key="musicName" value="Rebuilt"/>'
            '<amll:meta key="artists" value="Someone"/>'
            '</metadata></head></tt>',
          );
        },
      );

      final job = await updater.refresh(source: 'amll-db');
      expect(job.state, IndexJobState.success, reason: job.message);
      expect(job.entries, 1);
      expect(downloaded, 1);
      expect(store.length, 1);
      expect(store.byTtml('ncm', '7')?.title, 'Rebuilt');
      // The 300MB archive and its extracted tree are removed after the build.
      expect(
        File(p.join(config.cacheDir, 'amll-db.zip')).existsSync(),
        isFalse,
      );
      expect(
        Directory(p.join(config.cacheDir, 'amll-db-extract')).existsSync(),
        isFalse,
      );
    },
  );

  test('a second refresh while one is running is rejected', () async {
    final updater = IndexUpdater(
      config: config,
      store: store,
      settingsStore: settings,
      fetchBytes: (uri, {String? bearerToken}) async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        return UpstreamResponse(200, indexBytes());
      },
    );
    updater.start(source: 'release');
    expect(
      () => updater.refresh(source: 'release'),
      throwsA(isA<StateError>()),
    );
  });

  test('cancel stops a hanging download and ends the job cancelled', () async {
    final started = Completer<void>();
    final updater = IndexUpdater(
      config: config,
      store: store,
      settingsStore: settings,
      download:
          (
            uri,
            target, {
            String? bearerToken,
            DownloadCancelToken? cancelToken,
            void Function(int received, int? totalBytes)? onProgress,
          }) {
            final completer = Completer<int>();
            cancelToken?.onCancel(() {
              if (!completer.isCompleted) {
                completer.completeError(const DownloadCancelledException());
              }
            });
            if (!started.isCompleted) {
              started.complete();
            }
            return completer.future;
          },
    );

    final job = updater.start(source: 'amll-db');
    expect(job.state, IndexJobState.running);
    expect(updater.running, isTrue);
    await started.future;

    final cancelled = updater.cancel();
    expect(cancelled, isNotNull);
    expect(cancelled!.state, IndexJobState.cancelled);
    expect(cancelled.phase, '已停止');
    expect(cancelled.finishedAt, isNotNull);
    expect(cancelled.message, '已停止');
    expect(updater.running, isFalse);
    expect(updater.job.state, IndexJobState.cancelled);
    expect(updater.job.toJson()['state'], 'cancelled');

    // The refresh future unwinds after the cancelled downloader throws.
    for (var i = 0; i < 100 && updater.busy; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(updater.busy, isFalse);
    expect(settings.settings.lastResult, 'cancelled');
    // A second cancel has no running job to stop.
    expect(updater.cancel(), isNull);
  });

  test('a failed download resumes from the partial file on retry', () async {
    var attempts = 0;
    final resumeFrom = <int>[];
    var zipLengthDuringExtract = 0;
    final phases = <String>[];
    late final IndexUpdater updater;
    updater = IndexUpdater(
      config: config,
      store: store,
      settingsStore: settings,
      onChanged: () => phases.add(updater.job.phase),
      download:
          (
            uri,
            target, {
            String? bearerToken,
            DownloadCancelToken? cancelToken,
            void Function(int received, int? totalBytes)? onProgress,
          }) async {
            attempts++;
            resumeFrom.add(target.existsSync() ? target.lengthSync() : 0);
            target.parent.createSync(recursive: true);
            if (attempts == 1) {
              target.writeAsBytesSync(List.filled(500, 7));
              onProgress?.call(500, 1000);
              throw const DownloadTimeoutException('下载在 30 秒内没有新数据');
            }
            target.writeAsBytesSync(List.filled(500, 7), mode: FileMode.append);
            onProgress?.call(1000, 1000);
            return 1000;
          },
      extract: (zip, destination) async {
        zipLengthDuringExtract = zip.lengthSync();
        final lyrics = Directory(
          p.join(destination.path, 'amll-ttml-db-main', 'ncm-lyrics'),
        )..createSync(recursive: true);
        File(p.join(lyrics.path, '7.ttml')).writeAsStringSync(
          '<tt><head><metadata>'
          '<amll:meta key="musicName" value="Rebuilt"/>'
          '</metadata></head></tt>',
        );
      },
    );

    final job = await updater.refresh(source: 'amll-db');
    expect(attempts, 2);
    expect(resumeFrom, [0, 500]);
    expect(zipLengthDuringExtract, 1000);
    expect(job.state, IndexJobState.success, reason: job.message);
    expect(phases.any((phase) => phase.contains('第 2/3 次')), isTrue);
  });
}
