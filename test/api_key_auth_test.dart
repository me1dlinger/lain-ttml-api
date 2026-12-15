import 'package:lain_ttml_api/shared/api_key_auth.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  final auth = ApiKeyAuth(key: 'secret-key', cookiePrefix: 'lain_ttml');
  final request = Request(
    'GET',
    Uri.parse('http://localhost/admin'),
  );

  test('verifyKey compares hashes and rejects wrong keys', () {
    expect(auth.verifyKey('secret-key'), isTrue);
    expect(auth.verifyKey('secret-kez'), isFalse);
    expect(auth.verifyKey(''), isFalse);
    expect(ApiKeyAuth(key: '', cookiePrefix: 'x').verifyKey(''), isFalse);
  });

  test('cookie names are prefixed', () {
    expect(auth.sessionCookieName, 'lain_ttml_session');
    expect(auth.rememberCookieName, 'lain_ttml_remember');
  });

  test('issued tokens carry the scope and expire', () {
    final token = auth.issueToken(const Duration(hours: 1), scope: 'session');
    expect(auth.tokenExpiry(token, scope: 'session'), isNotNull);
    expect(auth.tokenExpiry(token, scope: 'remember'), isNull);
    expect(auth.tokenExpiry('$token-x', scope: 'session'), isNull);
    expect(
      auth.tokenExpiry(
        auth.issueToken(const Duration(seconds: -1), scope: 'session'),
        scope: 'session',
      ),
      isNull,
    );
  });

  test('login cookies set the session and optional remember cookie', () {
    final withRemember = auth.loginCookies(request, remember: true);
    expect(withRemember, hasLength(2));
    expect(withRemember.first, contains('lain_ttml_session='));
    expect(withRemember.first, contains('HttpOnly'));
    expect(withRemember.first, contains('SameSite=Lax'));
    expect(withRemember.last, contains('lain_ttml_remember='));

    final without = auth.loginCookies(request, remember: false);
    expect(without, hasLength(1));
    expect(without.first, contains('lain_ttml_session='));
  });

  test('logout cookies expire both names', () {
    final cookies = auth.logoutCookies();
    expect(cookies, hasLength(2));
    expect(cookies.every((cookie) => cookie.contains('Max-Age=0')), isTrue);
  });

  test('credential accepts header, bearer, query and cookies', () {
    Request withHeaders(Map<String, String> headers) => Request(
      'GET',
      Uri.parse('http://localhost/api/search'),
      headers: headers,
    );

    expect(
      auth.isAuthenticated(withHeaders({'x-api-key': 'secret-key'})),
      isTrue,
    );
    expect(
      auth.isAuthenticated(
        withHeaders({'authorization': 'Bearer secret-key'}),
      ),
      isTrue,
    );
    expect(
      auth.isAuthenticated(
        Request(
          'GET',
          Uri.parse('http://localhost/api/search?api_key=secret-key'),
        ),
      ),
      isTrue,
    );
    expect(
      auth.isAuthenticated(withHeaders({'x-api-key': 'wrong'})),
      isFalse,
    );
    expect(auth.isAuthenticated(withHeaders({})), isFalse);

    final session = auth.issueToken(const Duration(hours: 1), scope: 'session');
    expect(
      auth.isAuthenticated(
        withHeaders({'cookie': 'lain_ttml_session=$session'}),
      ),
      isTrue,
    );
  });

  test('renewalCookies renews only when the session is gone but remember lives', () {
    final remember = auth.issueToken(const Duration(days: 1), scope: 'remember');
    final renewed = auth.renewalCookies(
      Request(
        'GET',
        Uri.parse('http://localhost/admin'),
        headers: {'cookie': 'lain_ttml_remember=$remember'},
      ),
    );
    expect(renewed, hasLength(1));
    expect(renewed.first, contains('lain_ttml_session='));

    final session = auth.issueToken(const Duration(hours: 1), scope: 'session');
    expect(
      auth.renewalCookies(
        Request(
          'GET',
          Uri.parse('http://localhost/admin'),
          headers: {'cookie': 'lain_ttml_session=$session'},
        ),
      ),
      isEmpty,
    );
  });
}
