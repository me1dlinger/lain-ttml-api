import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:lain_ttml_api/app.dart';
import 'package:lain_ttml_api/service/admin_settings.dart';
import 'package:lain_ttml_api/service/index_updater.dart';
import 'package:lain_ttml_api/service/ttml_service.dart';
import 'package:lain_ttml_api/service/upstream.dart';
import 'package:lain_ttml_api/shared/service_info.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  late LainTtmlApi api;
  late Completer<void> downloadStarted;

  setUp(() async {
    final store = await storeWith(fixtureEntries);
    downloadStarted = Completer<void>();
    final settings = AdminSettingsStore(
      file: File(store.config.adminSettingsPath),
    );
    final updater = IndexUpdater(
      config: store.config,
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
            if (!downloadStarted.isCompleted) {
              downloadStarted.complete();
            }
            final completer = Completer<int>();
            cancelToken?.onCancel(() {
              if (!completer.isCompleted) {
                completer.completeError(const DownloadCancelledException());
              }
            });
            return completer.future;
          },
    );
    api = LainTtmlApi(
      config: store.config,
      store: store,
      settingsStore: settings,
      updater: updater,
      ttml: TtmlService(
        config: store.config,
        store: store,
        fetch: (uri, {String? bearerToken}) async =>
            TtmlFetchResult(200, '<tt>ok</tt>'.codeUnits),
      ),
    );
    await api.start();
  });

  const keyed = {'x-api-key': testApiKey};

  Future<Response> get(
    String path, {
    String? cookie,
    Map<String, String>? headers,
  }) async => api.handler(
    Request(
      'GET',
      Uri.parse('http://localhost$path'),
      headers: {'cookie': ?cookie, ...?headers},
    ),
  );

  Future<Response> sendResponse(
    String method,
    String path, {
    Object? body,
    String? cookie,
    Map<String, String>? headers,
  }) async {
    return api.handler(
      Request(
        method,
        Uri.parse('http://localhost$path'),
        body: body == null ? null : jsonEncode(body),
        headers: {
          'content-type': 'application/json',
          'cookie': ?cookie,
          ...?headers,
        },
      ),
    );
  }

  Future<Map<String, dynamic>> getJson(
    String path, {
    String? cookie,
    Map<String, String>? headers,
  }) async {
    final response = await get(path, cookie: cookie, headers: headers);
    return jsonDecode(await response.readAsString()) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> send(
    String method,
    String path, {
    Object? body,
    String? cookie,
    Map<String, String>? headers,
  }) async {
    final response = await sendResponse(
      method,
      path,
      body: body,
      cookie: cookie,
      headers: headers,
    );
    return jsonDecode(await response.readAsString()) as Map<String, dynamic>;
  }

  List<String> setCookies(Response response) =>
      response.headersAll['set-cookie'] ?? const [];

  Future<String> login({bool remember = false}) async {
    final response = await sendResponse(
      'POST',
      '/api/auth/login',
      body: {'key': testApiKey, 'remember': remember},
    );
    expect(response.statusCode, 200);
    final cookies = setCookies(response);
    expect(cookies, isNotEmpty);
    final session = cookies.firstWhere(
      (cookie) => cookie.startsWith('lain_ttml_session='),
    );
    return session.split(';').first;
  }

  Future<String> rememberCookie() async {
    final response = await sendResponse(
      'POST',
      '/api/auth/login',
      body: {'key': testApiKey, 'remember': true},
    );
    final cookies = setCookies(response);
    final remember = cookies.firstWhere(
      (cookie) => cookie.startsWith('lain_ttml_remember='),
    );
    return remember.split(';').first;
  }

  test('/health reports a ready index without a key', () async {
    final body = await getJson('/health');
    expect(body['code'], 200);
    final payload = body['body'] as Map<dynamic, dynamic>;
    expect(payload['status'], 'ok');
    expect(payload['version'], serviceVersion);
    expect((payload['index'] as Map<dynamic, dynamic>)['ready'], isTrue);
  });

  test(
    '/api/search is a 403 with the documented envelope without a key',
    () async {
      final response = await get('/api/search?title=晴天');
      expect(response.statusCode, 403);
      final body = jsonDecode(await response.readAsString());
      expect(body['code'], 403);
      expect(body['msg'], 'invalid api key');
      expect(body['body'], isNull);
    },
  );

  test('/api/search accepts the key as header, bearer and query', () async {
    final header = await getJson('/api/search?title=晴天', headers: keyed);
    expect(header['code'], 200);
    expect((header['body'] as Map<dynamic, dynamic>)['total'], 2);

    final bearer = await getJson(
      '/api/search?title=晴天',
      headers: {'authorization': 'Bearer $testApiKey'},
    );
    expect(bearer['code'], 200);

    final query = await getJson('/api/search?title=晴天&api_key=$testApiKey');
    expect(query['code'], 200);
  });

  test('a wrong key is rejected', () async {
    final header = await getJson(
      '/api/search?title=晴天',
      headers: {'x-api-key': 'wrong'},
    );
    expect(header['code'], 403);
    expect(header['msg'], 'invalid api key');
  });

  test('/api/search without any query is a 400', () async {
    final body = await getJson('/api/search', headers: keyed);
    expect(body['code'], 400);
  });

  test('/api/resolve returns a best match with ttml urls', () async {
    final body = await getJson(
      '/api/resolve?source=ncm&sourceId=ncm1',
      headers: keyed,
    );
    final payload = body['body'] as Map<dynamic, dynamic>;
    final best = payload['best'] as Map<dynamic, dynamic>;
    expect(best['source'], 'ncm');
    expect(best['ttmlUrl'], '/api/ttml/ncm/ncm1');
  });

  test('/api/ttml serves the raw TTML with the right content type', () async {
    final response = await get('/api/ttml/ncm/ncm1', headers: keyed);
    expect(response.statusCode, 200);
    expect(response.headers['content-type'], contains('ttml'));
    expect(await response.readAsString(), '<tt>ok</tt>');
  });

  test('/api/lyric wraps the TTML in the envelope', () async {
    final body = await getJson('/api/lyric/ncm/ncm1', headers: keyed);
    final payload = body['body'] as Map<dynamic, dynamic>;
    expect(payload['ttml'], '<tt>ok</tt>');
    expect(payload['path'], 'ncm-lyrics/ncm1.ttml');
  });

  test('every page shows the login card without a session', () async {
    for (final path in ['/', '/admin', '/docs', '/docs?raw=1']) {
      final response = await get(path);
      expect(response.statusCode, 200, reason: path);
      expect(
        response.headers['content-type'],
        contains('text/html'),
        reason: path,
      );
      final html = await response.readAsString();
      expect(html, contains('id="login-form"'), reason: path);
      expect(html, contains('/api/auth/login'), reason: path);
      expect(html, contains('switch-track'), reason: path);
      expect(html, isNot(contains('accent-color')), reason: path);
      expect(html, isNot(contains('data-source="ncm"')), reason: path);
    }
  });

  test('a session opens every page', () async {
    final cookie = await login();

    final home = await get('/', cookie: cookie);
    final html = await home.readAsString();
    expect(html, contains('data-source="ncm"'));
    expect(html, isNot(contains('id="login-form"')));
    expect(html, isNot(contains('id="api-key"')));

    final docs = await get('/docs', cookie: cookie);
    final docsHtml = await docs.readAsString();
    expect(docsHtml, contains('接口文档'));
    expect(docsHtml, contains('id="docs-source"'));
    expect(docsHtml, contains('/api/search'));

    final raw = await get('/docs?raw=1', cookie: cookie);
    expect(raw.headers['content-type'], contains('text/markdown'));
    expect(await raw.readAsString(), contains('# lain-ttml-api 接口文档'));
  });

  test('/assets and /favicon.svg are public', () async {
    final css = await get('/assets/app.css');
    expect(css.statusCode, 200);
    expect(css.headers['content-type'], contains('text/css'));
    expect(await css.readAsString(), contains('--accent'));

    final homeJs = await get('/assets/home.js');
    expect(homeJs.statusCode, 200);
    expect(await homeJs.readAsString(), contains('/api/search'));

    final assetFavicon = await get('/assets/favicon.svg');
    expect(assetFavicon.statusCode, 200);
    expect(assetFavicon.headers['content-type'], contains('image/svg+xml'));

    final favicon = await get('/favicon.svg');
    expect(favicon.statusCode, 200);
    expect(await favicon.readAsString(), contains('<svg'));
  });

  test(
    '/admin without a session renders the login page, not the console',
    () async {
      final response = await get('/admin');
      expect(response.statusCode, 200);
      final html = await response.readAsString();
      expect(html, contains('访问密钥'));
      expect(html, contains('id="login-form"'));
      expect(html, contains('/api/auth/login'));
      expect(html, isNot(contains('id="stat-entries"')));
    },
  );

  test('login rejects a wrong key with 401', () async {
    final wrong = await sendResponse(
      'POST',
      '/api/auth/login',
      body: {'key': 'not-the-key'},
    );
    expect(wrong.statusCode, 401);
    expect(jsonDecode(await wrong.readAsString())['msg'], 'invalid api key');
  });

  test(
    'login sets the session cookie and the optional remember cookie',
    () async {
      final response = await sendResponse(
        'POST',
        '/api/auth/login',
        body: {'key': testApiKey, 'remember': true},
      );
      expect(response.statusCode, 200);
      final body =
          jsonDecode(await response.readAsString()) as Map<String, dynamic>;
      expect((body['body'] as Map<dynamic, dynamic>)['authenticated'], isTrue);
      final cookies = setCookies(response);
      expect(cookies, hasLength(2));
      expect(cookies.first, contains('lain_ttml_session='));
      expect(cookies.first, contains('HttpOnly'));
      expect(cookies.last, contains('lain_ttml_remember='));

      final noRemember = await sendResponse(
        'POST',
        '/api/auth/login',
        body: {'key': testApiKey, 'remember': false},
      );
      expect(setCookies(noRemember), hasLength(1));
    },
  );

  test('the session cookie opens /admin and the read APIs', () async {
    final cookie = await login();
    final page = await get('/admin', cookie: cookie);
    expect(page.statusCode, 200);
    final html = await page.readAsString();
    expect(html, contains('索引管理'));
    expect(html, contains('id="stat-entries"'));
    expect(html, contains('id="rebuild-dialog"'));

    final status = await getJson('/api/admin/index/status', cookie: cookie);
    expect(status['code'], 200);
    final search = await getJson('/api/search?title=晴天', cookie: cookie);
    expect(search['code'], 200);
  });

  test('/api/auth/session reports the session and 401 without one', () async {
    final anonymous = await get('/api/auth/session');
    expect(anonymous.statusCode, 401);
    final anonymousBody = jsonDecode(await anonymous.readAsString());
    expect(
      (anonymousBody['body'] as Map<dynamic, dynamic>)['authenticated'],
      isFalse,
    );

    final cookie = await login();
    final session = await get('/api/auth/session', cookie: cookie);
    expect(session.statusCode, 200);
    final body =
        jsonDecode(await session.readAsString()) as Map<String, dynamic>;
    expect((body['body'] as Map<dynamic, dynamic>)['authenticated'], isTrue);
    expect((body['body'] as Map<dynamic, dynamic>)['expiresAt'], isNotNull);
  });

  test('logout clears both cookies', () async {
    final response = await sendResponse('POST', '/api/auth/logout');
    expect(response.statusCode, 200);
    final cookies = setCookies(response);
    expect(
      cookies.where((cookie) => cookie.contains('Max-Age=0')),
      hasLength(2),
    );
    expect(
      cookies.any((cookie) => cookie.startsWith('lain_ttml_session=')),
      isTrue,
    );
    expect(
      cookies.any((cookie) => cookie.startsWith('lain_ttml_remember=')),
      isTrue,
    );
  });

  test('tampered and expired session tokens are rejected', () async {
    final apiKeyAuth = api.auth;
    final expired = apiKeyAuth.issueToken(
      const Duration(seconds: -1),
      scope: 'session',
    );
    for (final cookie in [
      'lain_ttml_session=abc.def',
      'lain_ttml_session=$expired',
    ]) {
      final search = await get('/api/search?title=晴天', cookie: cookie);
      expect(search.statusCode, 403);
      final page = await get('/admin', cookie: cookie);
      final html = await page.readAsString();
      expect(html, contains('id="login-form"'));
      expect(html, isNot(contains('id="stat-entries"')));
    }
  });

  test(
    'a valid remember cookie renews the session on the page response',
    () async {
      final cookie = await rememberCookie();
      final page = await get('/admin', cookie: cookie);
      expect(page.statusCode, 200);
      expect(await page.readAsString(), contains('id="stat-entries"'));
      final renewed = setCookies(page);
      expect(
        renewed.any(
          (value) =>
              value.startsWith('lain_ttml_session=') &&
              !value.contains('Max-Age=0'),
        ),
        isTrue,
      );
    },
  );

  test('the keyed admin API reports rich status', () async {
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
    expect(server['version'], serviceVersion);
    expect(server['uptimeSeconds'], isA<int>());
    expect(server['startedAt'], isNotNull);
    expect(server['apiKeyIsDefault'], isFalse);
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
  });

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

  test(
    'admin APIs reject an anonymous request with the auth envelope',
    () async {
      final status = await getJson('/api/admin/index/status');
      expect(status['code'], 403);
      expect(status['msg'], 'invalid api key');
      final settings = await getJson('/api/admin/settings');
      expect(settings['code'], 403);
      final refresh = await send('POST', '/api/admin/index/refresh');
      expect(refresh['code'], 403);
      final cancel = await send('POST', '/api/admin/index/cancel');
      expect(cancel['code'], 403);
    },
  );

  test('refresh without a source uses the stored settings source', () async {
    final cookie = await login();
    final saved = await send(
      'PUT',
      '/api/admin/settings',
      body: {'source': 'amll-db'},
      cookie: cookie,
    );
    expect(saved['code'], 200);
    final started = await send(
      'POST',
      '/api/admin/index/refresh',
      cookie: cookie,
    );
    expect(started['code'], 202);
    final job = (started['body'] as Map)['job'] as Map;
    expect(job['source'], 'amll-db');
    await downloadStarted.future;
    final cancelled = await send(
      'POST',
      '/api/admin/index/cancel',
      cookie: cookie,
    );
    expect(cancelled['code'], 202);
  });

  test(
    'POST /api/admin/index/cancel is 202 while running, 409 when idle',
    () async {
      final cookie = await login();

      final idle = await send(
        'POST',
        '/api/admin/index/cancel',
        cookie: cookie,
      );
      expect(idle['code'], 409);
      expect(idle['msg'], 'no refresh is running');

      final started = await sendResponse(
        'POST',
        '/api/admin/index/refresh?source=amll-db',
        cookie: cookie,
      );
      expect(started.statusCode, 202);
      await downloadStarted.future;

      final running = await getJson('/api/admin/index/status', cookie: cookie);
      final runningJob = (running['body'] as Map)['job'] as Map;
      expect(runningJob['state'], 'running');
      expect(runningJob['phase'], isNotEmpty);

      final cancelled = await sendResponse(
        'POST',
        '/api/admin/index/cancel',
        cookie: cookie,
      );
      expect(cancelled.statusCode, 202);
      final payload =
          jsonDecode(await cancelled.readAsString()) as Map<String, dynamic>;
      expect(payload['code'], 202);
      final job = (payload['body'] as Map)['job'] as Map;
      expect(job['state'], 'cancelled');
      expect(job['phase'], '已停止');
      expect(job['message'], '已停止');
      expect(job['finishedAt'], isNotNull);

      final after = await getJson('/api/admin/index/status', cookie: cookie);
      final afterJob = (after['body'] as Map)['job'] as Map;
      expect(afterJob['state'], 'cancelled');

      final again = await send(
        'POST',
        '/api/admin/index/cancel',
        cookie: cookie,
      );
      expect(again['code'], 409);
    },
  );

  test('API requests are recorded and visible in the admin log API', () async {
    await getJson('/api/search?title=晴天', headers: keyed);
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
        (item) => (item as Map<dynamic, dynamic>)['path'] != '/api/admin/logs',
      ),
      isTrue,
    );
    final filtered = await getJson(
      '/api/admin/logs?q=search&status=2xx&method=GET&ok=true',
      cookie: cookie,
    );
    final filteredPayload = filtered['body'] as Map<dynamic, dynamic>;
    expect(filteredPayload['total'], greaterThanOrEqualTo(1));
  });

  test('the request log drops credentials from the query string', () async {
    final response = await get(
      '/api/stats?api_key=$testApiKey&token=abc&note=keep',
      headers: keyed,
    );
    expect(response.statusCode, 200);
    final rows = api.requestLog!.query(limit: 5);
    final queries = [
      for (final item in rows['items'] as List)
        '${(item as Map<dynamic, dynamic>)['query']}',
    ];
    expect(queries.any((query) => query.contains('api_key')), isFalse);
    expect(queries.any((query) => query.contains('token')), isFalse);
    expect(queries.any((query) => query.contains('note=keep')), isTrue);
  });

  test('the key from X-API-Key also opens the admin API', () async {
    final response = await get('/api/admin/index/status', headers: keyed);
    expect(response.statusCode, 200);
    final body =
        jsonDecode(await response.readAsString()) as Map<String, dynamic>;
    expect(body['code'], 200);
  });
}
