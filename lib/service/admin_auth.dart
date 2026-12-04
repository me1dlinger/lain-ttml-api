import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shelf/shelf.dart';

/// Key-based authentication for the admin console.
///
/// `/admin` and every `/api/admin/*` endpoint need the key configured with
/// `ADMIN_KEY` (a usable default ships with the service). Verifying the key
/// issues a short-lived signed session cookie so the page does not ask again on
/// every refresh, while scripts can keep sending the key in `X-Admin-Key`.
///
/// The session is stateless: `"<expiry-ms>.<hmac>"`, signed with a secret
/// derived from the admin key. Restarting the server keeps sessions valid;
/// changing `ADMIN_KEY` invalidates all of them immediately.
class AdminAuth {
  AdminAuth({
    required this.key,
    this.sessionTtl = const Duration(hours: 12),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  static const cookieName = 'lain_admin_session';

  final String key;
  final Duration sessionTtl;
  final DateTime Function() _now;
  late final String _keyHash = sha256.convert(utf8.encode(key)).toString();

  bool get enabled => key.isNotEmpty;

  /// Constant-time key comparison; both sides are hashed so the length of the
  /// expected key is not observable through timing either.
  bool verifyKey(String candidate) {
    if (!enabled) {
      return false;
    }
    final candidateHash = sha256.convert(utf8.encode(candidate)).toString();
    return _constantTimeEquals(candidateHash, _keyHash);
  }

  /// A fresh signed session token.
  String issueSession({DateTime? at}) {
    final expiry = (at ?? _now()).add(sessionTtl).millisecondsSinceEpoch;
    return '$expiry.${_sign(expiry)}';
  }

  /// Expiry of a valid session token, or null when it is missing, malformed,
  /// tampered with or expired.
  DateTime? sessionExpiry(String? token) {
    if (token == null || token.isEmpty) {
      return null;
    }
    final dot = token.indexOf('.');
    if (dot <= 0 || dot == token.length - 1) {
      return null;
    }
    final rawExpiry = token.substring(0, dot);
    final signature = token.substring(dot + 1);
    final expiryMs = int.tryParse(rawExpiry);
    if (expiryMs == null) {
      return null;
    }
    if (!_constantTimeEquals(signature, _sign(expiryMs))) {
      return null;
    }
    final expiry = DateTime.fromMillisecondsSinceEpoch(expiryMs, isUtc: true);
    if (!expiry.isAfter(_now().toUtc())) {
      return null;
    }
    return expiry;
  }

  /// The admin key from a request: explicit header first, then the session
  /// cookie. Returns null when neither opens the console.
  String? credentialFromRequest(Request request) {
    final headerKey = request.headers['x-admin-key']?.trim();
    if (headerKey != null && headerKey.isNotEmpty) {
      return verifyKey(headerKey) ? headerKey : null;
    }
    if (sessionExpiry(_cookieValue(request, cookieName)) != null) {
      return key;
    }
    return null;
  }

  /// Whether [request] carries a valid key or session cookie.
  bool isAuthenticated(Request request) =>
      credentialFromRequest(request) != null;

  /// Expiry of the session cookie on [request], when it is valid.
  DateTime? sessionExpiryFromRequest(Request request) =>
      sessionExpiry(_cookieValue(request, cookieName));

  String setCookie(Request request, String session) {
    final secure = request.requestedUri.scheme == 'https' ? '; Secure' : '';
    return '$cookieName=$session; Path=/; HttpOnly; SameSite=Strict; '
        'Max-Age=${sessionTtl.inSeconds}$secure';
  }

  String clearCookie() =>
      '$cookieName=; Path=/; HttpOnly; SameSite=Strict; Max-Age=0';

  String _sign(int expiryMs) => Hmac(
    sha256,
    utf8.encode('lain-ttml-api/admin-session:$key'),
  ).convert(utf8.encode('admin-session:$expiryMs')).toString();

  static String? _cookieValue(Request request, String name) {
    final header = request.headers['cookie'];
    if (header == null || header.isEmpty) {
      return null;
    }
    for (final part in header.split(';')) {
      final equals = part.indexOf('=');
      if (equals <= 0) {
        continue;
      }
      if (part.substring(0, equals).trim() == name) {
        return Uri.decodeComponent(part.substring(equals + 1).trim());
      }
    }
    return null;
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) {
      return false;
    }
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}
