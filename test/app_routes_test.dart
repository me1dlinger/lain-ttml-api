import 'dart:convert';

import 'package:lain_ttml_api/app.dart';
import 'package:lain_ttml_api/service/ttml_service.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  late LainTtmlApi api;

  setUp(() async {
    final store = await storeWith(fixtureEntries);
    api = LainTtmlApi(
      config: store.config,
      store: store,
      ttml: TtmlService(
        config: store.config,
        store: store,
        fetch: (uri, {String? bearerToken}) async =>
            TtmlFetchResult(200, '<tt>ok</tt>'.codeUnits),
      ),
    );
  });

  Future<Response> get(String path) async =>
      api.handler(Request('GET', Uri.parse('http://localhost$path')));

  Future<Map<String, dynamic>> getJson(String path) async {
    final response = await get(path);
    return jsonDecode(await response.readAsString()) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> send(
    String method,
    String path, {
    Object? body,
  }) async {
    final response = await api.handler(
      Request(
        method,
        Uri.parse('http://localhost$path'),
        body: body == null ? null : jsonEncode(body),
        headers: {'content-type': 'application/json'},
      ),
    );
    return jsonDecode(await response.readAsString()) as Map<String, dynamic>;
  }

  test('/health reports a ready index', () async {
    final body = await getJson('/health');
    expect(body['code'], 200);
    final payload = body['body'] as Map<dynamic, dynamic>;
    expect(payload['status'], 'ok');
    expect((payload['index'] as Map<dynamic, dynamic>)['ready'], isTrue);
  });

  test('/api/search answers an envelope with items and total', () async {
    final body = await getJson('/api/search?title=晴天');
    expect(body['code'], 200);
    final payload = body['body'] as Map<dynamic, dynamic>;
    expect(payload['total'], 2);
    final items = payload['items'] as List<dynamic>;
    expect(items, hasLength(2));
    expect((items.first as Map<dynamic, dynamic>)['ttmlPath'], contains('-lyrics/'));
  });

  test('/api/search without any query is a 400', () async {
    final body = await getJson('/api/search');
    expect(body['code'], 400);
  });

  test('/api/resolve returns a best match with ttml urls', () async {
    final body = await getJson('/api/resolve?source=ncm&sourceId=ncm1');
    final payload = body['body'] as Map<dynamic, dynamic>;
    final best = payload['best'] as Map<dynamic, dynamic>;
    expect(best['source'], 'ncm');
    expect(best['ttmlUrl'], '/api/ttml/ncm/ncm1');
  });

  test('/api/ttml serves the raw TTML with the right content type', () async {
    final response = await get('/api/ttml/ncm/ncm1');
    expect(response.statusCode, 200);
    expect(response.headers['content-type'], contains('ttml'));
    expect(await response.readAsString(), '<tt>ok</tt>');
  });

  test('/api/lyric wraps the TTML in the envelope', () async {
    final body = await getJson('/api/lyric/ncm/ncm1');
    final payload = body['body'] as Map<dynamic, dynamic>;
    expect(payload['ttml'], '<tt>ok</tt>');
    expect(payload['path'], 'ncm-lyrics/ncm1.ttml');
  });

  test('/admin serves the index management page', () async {
    final response = await get('/admin');
    expect(response.statusCode, 200);
    expect(await response.readAsString(), contains('索引管理'));
  });

  test('/api/admin/index/status reports settings and job', () async {
    final body = await getJson('/api/admin/index/status');
    expect(body['code'], 200);
    final payload = body['body'] as Map<dynamic, dynamic>;
    expect(payload['settings'], isA<Map<dynamic, dynamic>>());
    expect(payload['job'], isA<Map<dynamic, dynamic>>());
    expect((payload['index'] as Map<dynamic, dynamic>)['entries'], 4);
  });

  test('PUT /api/admin/settings saves the auto refresh schedule', () async {
    final body = await send(
      'PUT',
      '/api/admin/settings',
      body: {'autoRefresh': true, 'intervalHours': 6, 'source': 'amll-db'},
    );
    expect(body['code'], 200);
    final settings =
        (body['body'] as Map<dynamic, dynamic>)['settings']
            as Map<dynamic, dynamic>;
    expect(settings['autoRefresh'], isTrue);
    expect(settings['intervalHours'], 6);
    expect(settings['source'], 'amll-db');

    final status = await getJson('/api/admin/index/status');
    final persisted = (status['body'] as Map<dynamic, dynamic>)['settings'] as Map<dynamic, dynamic>;
    expect(persisted['autoRefresh'], isTrue);
  });

  test('PUT /api/admin/settings validates its input', () async {
    final body = await send(
      'PUT',
      '/api/admin/settings',
      body: {'intervalHours': 0},
    );
    expect(body['code'], 400);
  });

  test('/ serves the search page', () async {
    final response = await get('/');
    expect(response.statusCode, 200);
    expect(await response.readAsString(), contains('Lain TTML API'));
  });
}
