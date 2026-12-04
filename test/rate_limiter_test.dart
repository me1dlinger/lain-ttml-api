import 'package:lain_ttml_api/service/rate_limiter.dart';
import 'package:test/test.dart';

void main() {
  test('allows up to the limit in one window', () {
    final limiter = RateLimiter(limit: 3, window: const Duration(minutes: 1));
    expect(limiter.check('ip'), isNull);
    expect(limiter.check('ip'), isNull);
    expect(limiter.check('ip'), isNull);
    expect(limiter.check('ip'), isNotNull);
  });

  test('keys are independent', () {
    final limiter = RateLimiter(limit: 1, window: const Duration(minutes: 1));
    expect(limiter.check('a'), isNull);
    expect(limiter.check('a'), isNotNull);
    expect(limiter.check('b'), isNull);
  });

  test('the window resets', () async {
    final limiter = RateLimiter(
      limit: 1,
      window: const Duration(milliseconds: 60),
    );
    expect(limiter.check('ip'), isNull);
    expect(limiter.check('ip'), isNotNull);
    await Future<void>.delayed(const Duration(milliseconds: 90));
    expect(limiter.check('ip'), isNull);
  });
}
