import 'dart:convert';

import 'package:crypto/crypto.dart';

/// The optional token scheme, identical to the `ncm-comment-api` one so the app
/// can share the code that computes it.
///
/// When a username or password is configured, every API request must carry
/// `?token=` equal to `sha256(username + password + base url that was called)`.
///
/// The base URL is either [publicBaseUrl] (set it when the server is reachable
/// under a name clients use) or the origin the request arrived on, which makes
/// a LAN address and a public address both work without extra configuration.
class TokenAuth {
  TokenAuth({
    required this.username,
    required this.password,
    required this.publicBaseUrl,
  });

  final String username;
  final String password;
  final String publicBaseUrl;

  bool get enabled => username.isNotEmpty || password.isNotEmpty;

  String tokenFor(String baseUrl) => sha256
      .convert(utf8.encode('$username$password$baseUrl'))
      .toString();

  /// The token accepted for a request that arrived at [origin], or null when
  /// auth is disabled.
  String? expectedToken(String origin) {
    if (!enabled) {
      return null;
    }
    return tokenFor(publicBaseUrl.isNotEmpty ? publicBaseUrl : origin);
  }

  /// Whether [provided] is acceptable for a request that arrived at [origin].
  bool accepts(String? provided, String origin) {
    if (!enabled) {
      return true;
    }
    if (provided == null || provided.isEmpty) {
      return false;
    }
    final bases = <String>{
      if (publicBaseUrl.isNotEmpty) publicBaseUrl,
      if (publicBaseUrl.isNotEmpty)
        publicBaseUrl.replaceFirst(RegExp(r'/+$'), ''),
      origin,
      '$origin/',
    };
    for (final base in bases) {
      if (provided == tokenFor(base)) {
        return true;
      }
    }
    return false;
  }
}
