import 'dart:io';

import 'package:lain_ttml_api/service/admin_settings.dart';
import 'package:test/test.dart';

void main() {
  test('defaults are used before anything was saved', () async {
    final dir = Directory.systemTemp.createTempSync('admin-settings');
    final store = AdminSettingsStore(file: File('${dir.path}/settings.json'));
    await store.load();
    expect(store.settings.autoRefresh, isFalse);
    expect(store.settings.intervalHours, 24);
    expect(store.settings.source, 'release');
  });

  test('settings survive a save/load round trip', () async {
    final dir = Directory.systemTemp.createTempSync('admin-settings');
    final file = File('${dir.path}/settings.json');
    final store = AdminSettingsStore(file: file);
    store.settings
      ..autoRefresh = true
      ..intervalHours = 6
      ..source = 'amll-db'
      ..lastRunAt = DateTime.utc(2026, 1, 2, 3, 4, 5)
      ..lastSource = 'release'
      ..lastResult = 'success'
      ..lastEntries = 12707;
    await store.save();

    final reloaded = AdminSettingsStore(file: file);
    await reloaded.load();
    expect(reloaded.settings.autoRefresh, isTrue);
    expect(reloaded.settings.intervalHours, 6);
    expect(reloaded.settings.source, 'amll-db');
    expect(reloaded.settings.lastRunAt, DateTime.utc(2026, 1, 2, 3, 4, 5));
    expect(reloaded.settings.lastEntries, 12707);
  });

  test('a corrupt file falls back to defaults instead of crashing', () async {
    final dir = Directory.systemTemp.createTempSync('admin-settings');
    final file = File('${dir.path}/settings.json')
      ..writeAsStringSync('{not json');
    final store = AdminSettingsStore(file: file);
    await store.load();
    expect(store.settings.intervalHours, 24);
  });
}
