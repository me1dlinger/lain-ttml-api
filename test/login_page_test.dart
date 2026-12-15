import 'package:lain_ttml_api/web/login_page.dart';
import 'package:test/test.dart';

void main() {
  test('the return target cannot break out of the script block', () {
    final html = renderLoginPage(
      returnTo: '/x</script><script>alert(1)</script>',
    );
    expect(html.contains('</script><script>alert(1)'), isFalse);
    expect(html.contains(r'\u003c/script'), isTrue);
  });

  test('the return target stays same-origin', () {
    expect(renderLoginPage(returnTo: '//evil.example').contains(r'var target = "/";'), isTrue);
  });

  test('the error message is escaped', () {
    final html = renderLoginPage(error: '<img src=x onerror=alert(1)>');
    expect(html.contains('<img src=x'), isFalse);
  });
}
