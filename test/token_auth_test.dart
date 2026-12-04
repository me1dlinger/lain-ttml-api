import 'package:lain_ttml_api/service/token_auth.dart';
import 'package:test/test.dart';

void main() {
  test('a disabled auth accepts anything', () {
    final auth = TokenAuth(username: '', password: '', publicBaseUrl: '');
    expect(auth.enabled, isFalse);
    expect(auth.accepts(null, 'http://192.168.1.2:8383'), isTrue);
  });

  test('the token is sha256(username + password + base url)', () {
    final auth = TokenAuth(
      username: 'lain',
      password: 'secret',
      publicBaseUrl: '',
    );
    final token = auth.tokenFor('http://192.168.1.2:8383');
    expect(token, hasLength(64));
    expect(
      auth.accepts(token, 'http://192.168.1.2:8383'),
      isTrue,
    );
    expect(
      auth.accepts(token, 'http://10.0.0.5:8383'),
      isFalse,
    );
  });

  test('a configured public base url is accepted as well as the origin', () {
    final auth = TokenAuth(
      username: 'lain',
      password: 'secret',
      publicBaseUrl: 'https://ttml.example.com',
    );
    expect(
      auth.accepts(
        auth.tokenFor('https://ttml.example.com'),
        'http://192.168.1.2:8383',
      ),
      isTrue,
    );
    expect(
      auth.accepts(
        auth.tokenFor('http://192.168.1.2:8383'),
        'http://192.168.1.2:8383',
      ),
      isTrue,
    );
  });

  test('missing or wrong tokens are rejected', () {
    final auth = TokenAuth(
      username: 'lain',
      password: 'secret',
      publicBaseUrl: '',
    );
    expect(auth.accepts(null, 'http://host'), isFalse);
    expect(auth.accepts('', 'http://host'), isFalse);
    expect(auth.accepts('deadbeef', 'http://host'), isFalse);
  });

  test('a trailing slash variant of the base url is accepted', () {
    final auth = TokenAuth(
      username: 'u',
      password: 'p',
      publicBaseUrl: 'https://ttml.example.com/',
    );
    final token = auth.tokenFor('https://ttml.example.com');
    expect(auth.accepts(token, 'http://lan:8383'), isTrue);
  });
}
