import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/asymmetric/api.dart';
import 'package:pointycastle/export.dart'
    show PublicKeyParameter, RSASigner, SHA256Digest;

import 'signing_key_source.dart';
import 'token_verifier.dart';

/// Verifies Firebase ID tokens: Google-signed RS256 JWTs.
///
/// Checks performed (Firebase Admin SDK parity, v1 subset):
/// * exactly three compact-JWS parts, header `alg` is exactly `RS256`
///   (`none` and MAC algs are rejected outright);
/// * signature verifies against the Google cert/JWK for the header `kid`
///   (via [SigningKeySource] — injectable, cached in production);
/// * `iss` ∈ {`accounts.google.com`, `https://securetoken.google.com/<pid>`};
/// * `aud` == the Firebase project id;
/// * `exp`/`nbf` hold within [clockSkew];
/// * `sub` is a non-empty string ≤ 128 chars — this is the userId the
///   routes bind writes to.
///
/// Deliberately NOT checked in v1: `auth_time` freshness and `firebase`
/// claims (sign-in strength) — documented in docs/openapi.yaml.
class FirebaseIdTokenVerifier implements TokenVerifier {
  FirebaseIdTokenVerifier({
    required this.projectId,
    required this.keySource,
    this.clockSkew = const Duration(minutes: 1),
    final DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// The OAuth client / Firebase project the audience must match.
  final String projectId;
  final SigningKeySource keySource;
  final Duration clockSkew;
  final DateTime Function() _clock;

  static const String googleIssuer = 'accounts.google.com';

  Set<String> get allowedIssuers =>
      <String>{googleIssuer, 'https://securetoken.google.com/$projectId'};

  @override
  Future<VerifiedToken> verify(final String jwt) async {
    final parts = jwt.split('.');
    if (parts.length != 3) {
      throw AuthException.invalid('not a compact JWS');
    }
    final Map<String, dynamic> header = _decodeJsonSegment(parts[0]);
    if (header['alg'] != 'RS256') {
      throw AuthException.invalid('alg must be RS256, got ${header['alg']}');
    }
    final kid = header['kid'];
    if (kid is! String || kid.isEmpty) {
      throw AuthException.invalid('header has no kid');
    }

    final Map<String, dynamic> claims = _decodeJsonSegment(parts[1]);

    // Signature is verified BEFORE any claim is interpreted.
    final RSAPublicKey key;
    try {
      final fetched = await keySource.keyForKid(kid);
      if (fetched == null) {
        throw AuthException.invalid('unknown signing key kid "$kid"');
      }
      key = fetched;
    } on AuthException {
      rethrow;
    } on Exception catch (e) {
      throw AuthException.invalid('signing keys unavailable: $e');
    }
    final signingInput =
        Uint8List.fromList(utf8.encode('${parts[0]}.${parts[1]}'));
    final signature =
        RSASignature(base64Url.decode(base64Url.normalize(parts[2])));
    final signer = RSASigner(SHA256Digest(), '0609608648016503040201')
      ..init(false, PublicKeyParameter<RSAPublicKey>(key));
    var signatureOk = false;
    try {
      signatureOk = signer.verifySignature(signingInput, signature);
    } on Exception {
      signatureOk = false; // tampered signature: pointycastle rejects the block
    }
    if (!signatureOk) {
      throw AuthException.invalid('signature does not match kid "$kid"');
    }

    _checkTemporalClaims(claims, _clock().toUtc());

    final iss = claims['iss'];
    if (iss is! String || !allowedIssuers.contains(iss)) {
      throw AuthException.invalid('iss "$iss" not accepted');
    }
    final aud = claims['aud'];
    final audOk = aud is String
        ? aud == projectId
        : (aud is List && aud.contains(projectId));
    if (!audOk) {
      throw AuthException.invalid('aud "$aud" != project "$projectId"');
    }
    final sub = claims['sub'];
    if (sub is! String || sub.isEmpty || sub.length > 128) {
      throw AuthException.invalid('sub must be a non-empty String ≤ 128 chars');
    }
    return VerifiedToken(userId: sub, claims: claims);
  }

  void _checkTemporalClaims(
      final Map<String, dynamic> claims, final DateTime now) {
    final skew = clockSkew.inSeconds;
    final exp = claims['exp'];
    if (exp is! int) {
      throw AuthException.invalid('exp claim missing or not numeric');
    }
    if (now.isAfter(DateTime.fromMillisecondsSinceEpoch((exp + skew) * 1000,
        isUtc: true))) {
      throw AuthException(401, 'token_expired', 'ID token expired.');
    }
    final nbf = claims['nbf'];
    if (nbf is int &&
        now.isBefore(DateTime.fromMillisecondsSinceEpoch((nbf - skew) * 1000,
            isUtc: true))) {
      throw AuthException.invalid('token not valid yet (nbf)');
    }
  }

  Map<String, dynamic> _decodeJsonSegment(final String segment) {
    try {
      final decoded =
          utf8.decode(base64Url.decode(base64Url.normalize(segment)));
      final json = jsonDecode(decoded);
      if (json is! Map<String, dynamic>) {
        throw const FormatException('segment is not a JSON object');
      }
      return json;
    } on FormatException catch (e) {
      throw AuthException.invalid('unparseable segment: ${e.message}');
    }
  }
}
