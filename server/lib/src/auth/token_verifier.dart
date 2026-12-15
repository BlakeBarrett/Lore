/// Bearer-token verification seam for the mutating routes.
///
/// [TokenVerifier] is the seam tests use: production wires up
/// `FirebaseIdTokenVerifier` (Google-signed RS256 JWTs, certs fetched and
/// cached); tests inject a fake — no network, no live Firebase project.
library;

/// A verified bearer token's claims.
class VerifiedToken {
  VerifiedToken({required this.userId, required this.claims});

  /// Firebase Auth uid (the JWT `sub` claim). The HTTP layer treats THIS —
  /// never a body field — as the acting user.
  final String userId;

  final Map<String, dynamic> claims;

  /// True for anonymous-auth sessions (`firebase.sign_in_provider ==
  /// "anonymous"`). Routes that require a REAL account (issuing agent
  /// tokens) refuse these; guests keep read + remark-post rights.
  bool get isAnonymous {
    final firebase = claims['firebase'];
    return firebase is Map<String, dynamic> &&
        firebase['sign_in_provider'] == 'anonymous';
  }

  @override
  String toString() => 'VerifiedToken($userId)';
}

/// Raised when a token is absent, malformed, or fails verification.
/// [status] is the HTTP status the middleware should answer with (401 for
/// anything the client could fix by re-authenticating, 403 for a valid token
/// lacking what the route needs).
class AuthException implements Exception {
  AuthException(this.status, this.code, this.message);

  factory AuthException.missingToken() => AuthException(
      401, 'missing_token', 'Authorization: Bearer <id_token> is required.');

  factory AuthException.invalid(final String reason) =>
      AuthException(401, 'invalid_token', 'Invalid ID token: $reason');

  final int status;
  final String code;
  final String message;

  @override
  String toString() => 'AuthException($status, $code): $message';
}

abstract class TokenVerifier {
  /// Verifies [jwt] and returns its claims, or throws [AuthException].
  Future<VerifiedToken> verify(final String jwt);
}

/// A [TokenVerifier] that refuses everything with 503: used when the server
/// boots without `FIREBASE_PROJECT_ID` (reads keep working; mutations are
/// explicitly unavailable rather than silently open).
class UnconfiguredTokenVerifier implements TokenVerifier {
  const UnconfiguredTokenVerifier();

  @override
  Future<VerifiedToken> verify(final String jwt) async {
    throw AuthException(
        503,
        'auth_unconfigured',
        'The server has no FIREBASE_PROJECT_ID configured, so the auth '
            'surface is disabled.');
  }
}
