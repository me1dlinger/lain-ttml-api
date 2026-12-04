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

  test('the amll-db path downloads, extracts, rebuilds and cleans up', () async {
    var downloaded = 0;
    final updater = IndexUpdater(
      config: config,
      store: store,
      settingsStore: settings,
      download: (uri, target, {String? bearerToken, onProgress}) async {
        target.parent.createSync(recursive: true);
        target.writeAsBytesSync([1, 2, 3]);
        downloaded++;
        onProgress?.call(3);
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
    expect(job.state, IndexJobState.success);
    expect(job.entries, 1);
    expect(downloaded, 1);
    expect(store.length, 1);
    expect(store.byTtml('ncm', '7')?.title, 'Rebuilt');
    // The 300MB archive and its extracted tree are removed after the build.
    expect(File(p.join(config.cacheDir, 'amll-db.zip')).existsSync(), isFalse);
    expect(
      Directory(p.join(config.cacheDir, 'amll-db-extract')).existsSync(),
      isFalse,
    );
  });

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
}
