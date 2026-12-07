import 'dart:convert';
import 'dart:io';

import 'package:lain_ttml_api/app_config.dart';
import 'package:lain_ttml_api/model/lyric_entry.dart';
import 'package:lain_ttml_api/service/index_store.dart';
import 'package:path/path.dart' as p;

/// The admin key used by every test that needs the console.
const testAdminKey = 'test-admin-key';

/// A config pointed at temporary dirs, for tests that need directories.
AppConfig testConfig(Directory dir, {String? indexUrl}) => AppConfig(
  port: 0,
  bundledIndexPath: p.join(dir.path, 'amll-index.json.gz'),
  indexUrl: indexUrl ?? 'http://127.0.0.1:1/never.gz',
  cacheDir: p.join(dir.path, 'cache'),
  rawBase: 'https://example.invalid/amll',
  mirrorPrefix: '',
  githubToken: '',
  username: '',
  password: '',
  publicBaseUrl: '',
  rateLimitPerMinute: 120,
  ttmlCacheTtl: const Duration(hours: 1),
  indexRefreshInterval: const Duration(hours: 6),
  amllDbZipUrl: 'https://example.invalid/amll-db.zip',
  adminSettingsPath: p.join(dir.path, 'admin-settings.json'),
  adminKey: testAdminKey,
  requestLogPath: p.join(dir.path, 'requests.sqlite3'),
);

/// Builds a store from fixture entries, using a temporary directory as the
/// bundled index so the real data file is never needed in tests.
Future<IndexStore> storeWith(
  List<LyricEntry> entries, {
  List<String> fallbackBases = const [],
}) async {
  final dir = Directory.systemTemp.createTempSync('lain-ttml-api');
  final indexFile = File(p.join(dir.path, 'amll-index.json.gz'));
  final index = {
    'format': 1,
    'builtAt': DateTime.now().toUtc().toIso8601String(),
    'sourceCommit': 'test',
    'entries': [for (final entry in entries) entry.toJson()],
  };
  indexFile.writeAsBytesSync(
    gzip.encode(utf8.encode(jsonEncode(index))),
    flush: true,
  );
  final config = AppConfig(
    port: 0,
    bundledIndexPath: indexFile.path,
    indexUrl: 'http://127.0.0.1:1/never.gz',
    cacheDir: p.join(dir.path, 'cache'),
    rawBase: 'https://example.invalid/amll',
    mirrorPrefix: '',
    githubToken: '',
    username: '',
    password: '',
    publicBaseUrl: '',
    rateLimitPerMinute: 120,
    ttmlCacheTtl: const Duration(hours: 1),
    indexRefreshInterval: const Duration(hours: 6),
    amllDbZipUrl: 'https://example.invalid/amll-db.zip',
    adminSettingsPath: p.join(dir.path, 'admin-settings.json'),
    adminKey: testAdminKey,
    ttmlFallbackBases: fallbackBases,
    requestLogPath: p.join(dir.path, 'requests.sqlite3'),
  );
  final store = IndexStore(config: config, autoRefresh: false);
  await store.start();
  return store;
}

const fixtureEntries = [
  LyricEntry(
    source: 'ncm',
    sourceId: 'ncm1',
    title: '晴天',
    artists: ['周杰伦'],
    album: '叶惠美',
    ids: {'ncm': 'ncm1'},
    author: 'tester',
  ),
  LyricEntry(
    source: 'qq',
    sourceId: 'qqA',
    title: '晴天',
    artists: ['周杰伦'],
    album: '叶惠美',
    ids: {'qq': 'qqA', 'ncm': 'ncm1'},
    author: 'tester',
  ),
  LyricEntry(
    source: 'ncm',
    sourceId: 'ncm2',
    title: '夜曲',
    artists: ['周杰伦'],
    album: '十一月的萧邦',
    ids: {'ncm': 'ncm2'},
  ),
  LyricEntry(
    source: 'am',
    sourceId: 'am9',
    title: 'Idol',
    artists: ['YOASOBI'],
    album: 'Idol',
    ids: {'am': 'am9', 'spotify': 'sp9'},
    author: 'tester',
  ),
];
