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
    await api.start();
  });

  Future<Response> get(String path, {String? cookie}) async => api.handler(
    Request(
      'GET',
      Uri.parse('http://localhost$path'),
      headers: cookie == null ? null : {'cookie': cookie},
    ),
  );

  Future<Response> sendResponse(
    String method,
    String path, {
    Object? body,
    String? cookie,
  }) async {
    final headers = {'content-type': 'application/json'};
    if (cookie != null) {
      headers['cookie'] = cookie;
    }
    return api.handler(
      Request(
        method,
        Uri.parse('http://localhost$path'),
        body: body == null ? null : jsonEncode(body),
        headers: headers,
      ),
    );
  }

  Future<Map<String, dynamic>> getJson(String path, {String? cookie}) async {
    final response = await get(path, cookie: cookie);
    return jsonDecode(await response.readAsString()) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> send(
    String method,
    String path, {
    Object? body,
    String? cookie,
  }) async {
    final response = await sendResponse(
      method,
      path,
      body: body,
      cookie: cookie,
    );
    return jsonDecode(await response.readAsString()) as Map<String, dynamic>;
  }

  /// Logs in and returns the `Cookie` header value for authenticated requests.
  Future<String> login() async {
    final response = await sendResponse(
      'POST',
      '/api/admin/login',
      body: {'key': testAdminKey},
    );
    expect(response.statusCode, 200);
    final setCookie = response.headers['set-cookie'];
    expect(setCookie, isNotNull);
    return setCookie!.split(';').first;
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
    expect(
      (items.first as Map<dynamic, dynamic>)['ttmlPath'],
      contains('-lyrics/'),
    );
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

  test('/ serves the search page', () async {
    final response = await get('/');
    expect(response.statusCode, 200);
    expect(response.headers['content-type'], contains('text/html'));
    final html = await response.readAsString();
    expect(html, contains('Lain TTML'));
    expect(html, contains('data-source="ncm"'));
  });

  test(
    '/docs renders the Markdown documentation and keeps raw access',
    () async {
      final response = await get('/docs');
      expect(response.statusCode, 200);
      expect(response.headers['content-type'], contains('text/html'));
      final html = await response.readAsString();
      expect(html, contains('接口文档'));
      expect(html, contains('id="docs-source"'));
      expect(html, contains('/api/search'));

      final raw = await get('/docs?raw=1');
      expect(raw.statusCode, 200);
      expect(raw.headers['content-type'], contains('text/markdown'));
      expect(await raw.readAsString(), contains('# lain-ttml-api 接口文档'));
    },
  );

  test('/assets serve the stylesheet, scripts and icon', () async {
    final css = await get('/assets/app.css');
    expect(css.statusCode, 200);
    expect(css.headers['content-type'], contains('text/css'));
    expect(await css.readAsString(), contains('--accent'));

    final homeJs = await get('/assets/home.js');
    expect(homeJs.statusCode, 200);
    expect(await homeJs.readAsString(), contains('/api/search'));

    final favicon = await get('/assets/favicon.svg');
    expect(favicon.statusCode, 200);
    expect(favicon.headers['content-type'], contains('image/svg+xml'));
  });

  test('/admin asks for the key before showing the console', () async {
    final response = await get('/admin');
    expect(response.statusCode, 200);
    final html = await response.readAsString();
    expect(html, contains('管理密钥'));
    expect(html, contains('id="login-form"'));
    expect(html, isNot(contains('id="stat-entries"')));
  });

  test('the admin key opens the console and rejects a wrong key', () async {
    final wrong = await sendResponse(
      'POST',
      '/api/admin/login',
      body: {'key': 'not-the-key'},
    );
    expect(wrong.statusCode, 401);
    expect(jsonDecode(await wrong.readAsString())['msg'], 'invalid admin key');

    final cookie = await login();
    final response = await get('/admin', cookie: cookie);
    expect(response.statusCode, 200);
    final html = await response.readAsString();
    expect(html, contains('索引管理'));
    expect(html, contains('id="stat-entries"'));
    expect(html, contains('id="rebuild-dialog"'));
  });

  test('admin APIs are closed without a session', () async {
    final status = await getJson('/api/admin/index/status');
    expect(status['code'], 401);
    final settings = await getJson('/api/admin/settings');
    expect(settings['code'], 401);
    final refresh = await send('POST', '/api/admin/index/refresh');
    expect(refresh['code'], 401);
  });

  test(
    'admin status reports rich index, server, cache and schedule data',
    () async {
      final cookie = await login();
      final body = await getJson('/api/admin/index/status', cookie: cookie);
      expect(body['code'], 200);
      final payload = body['body'] as Map<dynamic, dynamic>;
      expect(payload['settings'], isA<Map<dynamic, dynamic>>());
      expect(payload['job'], isA<Map<dynamic, dynamic>>());
      final index = payload['index'] as Map<dynamic, dynamic>;
      expect(index['entries'], 4);
      expect(index['snapshotBytes'], greaterThan(0));
      expect(index['loadedAt'], isNotNull);
      final server = payload['server'] as Map<dynamic, dynamic>;
      expect(server['version'], '1.1.0');
      expect(server['uptimeSeconds'], isA<int>());
      expect(server['startedAt'], isNotNull);
      expect(server['adminKeyIsDefault'], isFalse);
      final cache = payload['cache'] as Map<dynamic, dynamic>;
      expect(cache['ttmlFiles'], isA<int>());
      expect(cache['ttmlBytes'], isA<int>());
      final schedule = payload['schedule'] as Map<dynamic, dynamic>;
      expect(schedule['enabled'], isFalse);
      final sources = payload['sources'] as List<dynamic>;
      expect(sources, hasLength(4));
      expect(
        (sources.first as Map<dynamic, dynamic>)['label'],
        'NetEase Cloud Music',
      );
    },
  );

  test('PUT /api/admin/settings saves the auto refresh schedule', () async {
    final cookie = await login();
    final body = await send(
      'PUT',
      '/api/admin/settings',
      body: {'autoRefresh': true, 'intervalHours': 6, 'source': 'amll-db'},
      cookie: cookie,
    );
    expect(body['code'], 200);
    final settings =
        (body['body'] as Map<dynamic, dynamic>)['settings']
            as Map<dynamic, dynamic>;
    expect(settings['autoRefresh'], isTrue);
    expect(settings['intervalHours'], 6);
    expect(settings['source'], 'amll-db');

    final status = await getJson('/api/admin/index/status', cookie: cookie);
    final persisted =
        (status['body'] as Map<dynamic, dynamic>)['settings']
            as Map<dynamic, dynamic>;
    expect(persisted['autoRefresh'], isTrue);
  });

  test('PUT /api/admin/settings validates its input', () async {
    final cookie = await login();
    final body = await send(
      'PUT',
      '/api/admin/settings',
      body: {'intervalHours': 0},
      cookie: cookie,
    );
    expect(body['code'], 400);
  });

  test('admin logout clears the session cookie', () async {
    final cookie = await login();
    final session = await getJson('/api/admin/session', cookie: cookie);
    expect((session['body'] as Map<dynamic, dynamic>)['authenticated'], isTrue);

    final logout = await sendResponse(
      'POST',
      '/api/admin/logout',
      cookie: cookie,
    );
    expect(logout.statusCode, 200);
    expect(logout.headers['set-cookie'], contains('Max-Age=0'));
  });

  test(
    'API requests are recorded and available in the admin log API',
    () async {
      await getJson('/api/search?title=晴天');
      final cookie = await login();
      final body = await getJson('/api/admin/logs?limit=10', cookie: cookie);
      final payload = body['body'] as Map<dynamic, dynamic>;
      final items = payload['items'] as List<dynamic>;
      expect(
        items.any(
          (item) => (item as Map<dynamic, dynamic>)['path'] == '/api/search',
        ),
        isTrue,
      );
      expect(
        items.every(
          (item) =>
              (item as Map<dynamic, dynamic>)['path'] != '/api/admin/logs',
        ),
        isTrue,
      );
      final filtered = await getJson(
        '/api/admin/logs?q=search&status=2xx&method=GET&ok=true',
        cookie: cookie,
      );
      final filteredPayload = filtered['body'] as Map<dynamic, dynamic>;
      expect(filteredPayload['total'], greaterThanOrEqualTo(1));
    },
  );

  test('a key from X-Admin-Key also opens the admin API', () async {
    final response = await api.handler(
      Request(
        'GET',
        Uri.parse('http://localhost/api/admin/index/status'),
        headers: {'x-admin-key': testAdminKey},
      ),
    );
    expect(response.statusCode, 200);
    final body =
        jsonDecode(await response.readAsString()) as Map<String, dynamic>;
    expect(body['code'], 200);
  });
}
