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

  test('/health reports a ready index', () async {
    final body = await getJson('/health');
    expect(body['code'], 200);
    final payload = body['body'] as Map;
    expect(payload['status'], 'ok');
    expect((payload['index'] as Map)['ready'], isTrue);
  });

  test('/api/search answers an envelope with items and total', () async {
    final body = await getJson('/api/search?title=晴天');
    expect(body['code'], 200);
    final payload = body['body'] as Map;
    expect(payload['total'], 2);
    final items = payload['items'] as List;
    expect(items, hasLength(2));
    expect((items.first as Map)['ttmlPath'], contains('-lyrics/'));
  });

  test('/api/search without any query is a 400', () async {
    final body = await getJson('/api/search');
    expect(body['code'], 400);
  });

  test('/api/resolve returns a best match with ttml urls', () async {
    final body = await getJson('/api/resolve?source=ncm&sourceId=ncm1');
    final payload = body['body'] as Map;
    final best = payload['best'] as Map;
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
    final payload = body['body'] as Map;
    expect(payload['ttml'], '<tt>ok</tt>');
    expect(payload['path'], 'ncm-lyrics/ncm1.ttml');
  });

  test('/ serves the search page', () async {
    final response = await get('/');
    expect(response.statusCode, 200);
    expect(await response.readAsString(), contains('Lain TTML API'));
  });
}
