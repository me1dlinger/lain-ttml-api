import 'package:lain_ttml_api/web/home_page.dart';
import 'package:test/test.dart';

void main() {
  test('the console searches as you type and starts a refresh blank', () {
    expect(homeJs, contains('compositionstart'));
    expect(homeJs, contains('compositionend'));
    expect(homeJs, contains('setTimeout(() => runSearch({}), 260)'));
    expect(
      homeJs,
      contains("history.replaceState(null, '', location.pathname)"),
    );
    expect(homeJs, isNot(contains('URLSearchParams(location.search)')));
    expect(homeJs, isNot(contains('syncUrl')));
  });

  test('the console can reset to both empty states', () {
    expect(homeJs, contains("showEmpty('输入关键词搜索', '可搜索歌名、艺人、专辑或音源 ID。')"));
    expect(homeJs, contains("showEmpty('没有结果', '换一个关键词，或使用音源 ID。')"));
  });
}
