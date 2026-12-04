import 'dart:async';

import 'package:lain_ttml_api/service/ttml_service.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  late TtmlService service;
  var fetches = 0;

  setUp(() async {
    final store = await storeWith(fixtureEntries);
    fetches = 0;
    service = TtmlService(
      config: store.config,
      store: store,
      fetch: (uri, {String? bearerToken}) async {
        fetches++;
        if (uri.path.endsWith('/ncm2.ttml')) {
          return const TtmlFetchResult(404, []);
        }
        return TtmlFetchResult(200, '<tt>lyrics</tt>'.codeUnits);
      },
    );
  });

  test('a TTML is fetched once and then served from cache', () async {
    final first = await service.load('ncm', 'ncm1');
    expect(first.body, '<tt>lyrics</tt>');
    expect(first.cached, isFalse);
    expect(first.path, 'ncm-lyrics/ncm1.ttml');

    final second = await service.load('ncm', 'ncm1');
    expect(second.cached, isTrue);
    expect(fetches, 1);
  });

  test('concurrent loads share one upstream request', () async {
    final results = await Future.wait([
      service.load('ncm', 'ncm1'),
      service.load('ncm', 'ncm1'),
      service.load('ncm', 'ncm1'),
    ]);
    expect(results, hasLength(3));
    expect(fetches, 1);
  });

  test('a fallback upstream is used when the primary has no file', () async {
    final store = await storeWith(
      fixtureEntries,
      fallbackBases: ['https://fallback.example/amll'],
    );
    final service = TtmlService(
      config: store.config,
      store: store,
      fetch: (uri, {String? bearerToken}) async {
        if (uri.host == 'fallback.example') {
          return TtmlFetchResult(200, '<tt>fallback</tt>'.codeUnits);
        }
        return const TtmlFetchResult(404, []);
      },
    );
    final payload = await service.load('ncm', 'ncm1');
    expect(payload.body, '<tt>fallback</tt>');
    expect(payload.cached, isFalse);
  });

  test('a missing upstream file is a 404', () {
    expect(
      () => service.load('ncm', 'ncm2'),
      throwsA(isA<TtmlException>().having((e) => e.status, 'status', 404)),
    );
  });

  test('an unknown index entry is a 404', () {
    expect(
      () => service.load('ncm', 'nope'),
      throwsA(isA<TtmlException>().having((e) => e.status, 'status', 404)),
    );
  });

  test('an invalid id or source is a 400', () {
    expect(
      () => service.load('ncm', '../etc/passwd'),
      throwsA(isA<TtmlException>().having((e) => e.status, 'status', 400)),
    );
    expect(
      () => service.load('nope', 'ncm1'),
      throwsA(isA<TtmlException>().having((e) => e.status, 'status', 400)),
    );
  });
}
