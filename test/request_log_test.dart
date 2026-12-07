import 'dart:io';

import 'package:lain_ttml_api/service/request_log.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;
  late RequestLogStore store;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('request-log');
    store = RequestLogStore(file: File('${dir.path}/requests.sqlite3'));
    await store.open();
  });

  tearDown(() {
    store.close();
    dir.deleteSync(recursive: true);
  });

  test('records and filters API requests', () {
    store.record(
      at: DateTime.utc(2026, 1, 1, 10),
      method: 'GET',
      path: '/api/search',
      query: 'q=晴天',
      ip: '192.0.2.1',
      status: 200,
      durationMs: 12,
    );
    store.record(
      at: DateTime.utc(2026, 1, 1, 10, 1),
      method: 'GET',
      path: '/api/ttml/ncm/186016',
      query: '',
      ip: '192.0.2.2',
      status: 404,
      durationMs: 30,
    );
    store.record(
      at: DateTime.utc(2026, 1, 1, 10, 2),
      method: 'POST',
      path: '/api/resolve',
      query: 'source=ncm',
      ip: '192.0.2.1',
      status: 500,
      durationMs: 5,
    );

    final all = store.query(limit: 2);
    expect(all['enabled'], isTrue);
    expect(all['total'], 3);
    expect((all['items'] as List), hasLength(2));
    final summary = all['summary'] as Map<String, Object?>;
    expect(summary['success'], 1);
    expect(summary['failed'], 2);

    expect((store.query(q: 'ttml')['total'] as int), 1);
    expect((store.query(status: '4xx')['total'] as int), 1);
    expect((store.query(status: '500')['total'] as int), 1);
    expect((store.query(method: 'POST')['total'] as int), 1);
    expect((store.query(ok: false)['total'] as int), 2);
    expect(
      (store.query(since: DateTime.utc(2026, 1, 1, 10, 1))['total'] as int),
      2,
    );
  });

  test('prunes rows older than the retention window on reopen', () async {
    store.record(
      at: DateTime.now().subtract(const Duration(days: 3)),
      method: 'GET',
      path: '/api/search',
      query: '',
      ip: '192.0.2.1',
      status: 200,
      durationMs: 1,
    );
    store.close();

    final reopened = RequestLogStore(
      file: File('${dir.path}/requests.sqlite3'),
      retentionDays: 1,
    );
    await reopened.open();
    expect((reopened.query()['total'] as int), 0);
    reopened.close();
    store = RequestLogStore(file: File('${dir.path}/requests.sqlite3'));
  });
}
