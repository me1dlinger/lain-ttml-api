import 'package:lain_ttml_api/service/admin_auth.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  test('only the exact key is accepted', () {
    final auth = AdminAuth(key: 'hidden-key');
    expect(auth.verifyKey('hidden-key'), isTrue);
    expect(auth.verifyKey('hidden-ke'), isFalse);
    expect(auth.verifyKey('hidden-key '), isFalse);
    expect(auth.verifyKey(''), isFalse);
  });

  test('a session is valid until it expires', () {
    var now = DateTime.utc(2026, 1, 1, 12);
    final auth = AdminAuth(
      key: 'hidden-key',
      sessionTtl: const Duration(hours: 12),
      now: () => now,
    );
    final token = auth.issueSession();
    expect(auth.sessionExpiry(token), DateTime.utc(2026, 1, 2));
    now = DateTime.utc(2026, 1, 2);
    expect(auth.sessionExpiry(token), isNull);
  });

  test('a tampered session is rejected', () {
    final auth = AdminAuth(key: 'hidden-key');
    final token = auth.issueSession();
    final parts = token.split('.');
    final tampered = '${int.parse(parts.first) + 60000}.${parts.last}';
    expect(auth.sessionExpiry(tampered), isNull);
    expect(auth.sessionExpiry('nonsense'), isNull);
    expect(auth.sessionExpiry('123.'), isNull);
    expect(auth.sessionExpiry(null), isNull);
  });

  test('changing the key invalidates existing sessions', () {
    final first = AdminAuth(key: 'key-one');
    final token = first.issueSession();
    expect(AdminAuth(key: 'key-two').sessionExpiry(token), isNull);
  });

  test('the cookie is HttpOnly, SameSite and host-wide', () {
    final auth = AdminAuth(key: 'hidden-key');
    final request = Request('GET', Uri.parse('https://example.com/admin'));
    final cookie = auth.setCookie(request, 'token');
    expect(cookie, contains('${AdminAuth.cookieName}=token'));
    expect(cookie, contains('HttpOnly'));
    expect(cookie, contains('SameSite=Strict'));
    expect(cookie, contains('Path=/'));
    expect(cookie, contains('Secure'));
    expect(auth.clearCookie(), contains('Max-Age=0'));
  });

  test('a request authenticates by cookie or X-Admin-Key', () {
    final auth = AdminAuth(key: 'hidden-key');
    final token = auth.issueSession();
    final byCookie = Request(
      'GET',
      Uri.parse('http://localhost/admin'),
      headers: {'cookie': 'a=b; ${AdminAuth.cookieName}=$token'},
    );
    expect(auth.isAuthenticated(byCookie), isTrue);
    expect(auth.sessionExpiryFromRequest(byCookie), isNotNull);

    final byHeader = Request(
      'GET',
      Uri.parse('http://localhost/admin'),
      headers: {'x-admin-key': 'hidden-key'},
    );
    expect(auth.isAuthenticated(byHeader), isTrue);

    final denied = Request('GET', Uri.parse('http://localhost/admin'));
    expect(auth.isAuthenticated(denied), isFalse);
  });
}
