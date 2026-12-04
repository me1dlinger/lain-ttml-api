import 'package:lain_ttml_api/service/search_service.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  late SearchService search;

  setUp(() async {
    search = SearchService(await storeWith(fixtureEntries));
  });

  test('an exact source id wins', () {
    final result = search.search(source: 'ncm', sourceId: 'ncm1');
    expect(result.total, 1);
    expect(result.items.single.entry.key, 'ncm:ncm1');
    expect(result.items.single.reason, 'source-id');
  });

  test('a source id can match a file indexed under another source', () {
    final result = search.search(source: 'qq', sourceId: 'ncm1');
    expect(result.total, 1);
    expect(result.items.single.entry.key, 'qq:qqA');
    expect(result.items.single.reason, 'source-id-other');
  });

  test('title and artist return every candidate, strongest first', () {
    final result = search.search(title: '晴天', artist: '周杰伦');
    expect(result.total, 2);
    expect(result.items, hasLength(2));
    expect(
      result.items.map((hit) => hit.entry.title),
      everyElement('晴天'),
    );
  });

  test('a free text query matches title or artist', () {
    final result = search.search(query: 'idol');
    expect(result.total, 1);
    expect(result.items.single.entry.key, 'am:am9');
  });

  test('paging is applied after ranking', () {
    final first = search.search(title: '晴天', limit: 1, offset: 0);
    final second = search.search(title: '晴天', limit: 1, offset: 1);
    expect(first.total, 2);
    expect(second.total, 2);
    expect(first.items.single.entry.key, isNot(second.items.single.entry.key));
    expect(search.search(title: '晴天', offset: 9).items, isEmpty);
  });

  test('a miss returns nothing', () {
    final result = search.search(title: '不存在的歌名');
    expect(result.total, 0);
    expect(result.items, isEmpty);
  });

  test('resolve returns the best match only', () {
    final hit = search.resolve(title: '晴天', artist: '周杰伦');
    expect(hit, isNotNull);
    expect(hit!.entry.title, '晴天');
  });
}
