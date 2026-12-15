import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:lore_server/src/auth/signing_key_source.dart';
import 'package:lore_server/src/auth/token_verifier.dart';
import 'package:pointycastle/api.dart';
import 'package:pointycastle/asymmetric/api.dart';
import 'package:pointycastle/export.dart'
    show
        FortunaRandom,
        KeyParameter,
        ParametersWithRandom,
        PrivateKeyParameter,
        RSASigner,
        RSAKeyGenerator,
        RSAKeyGeneratorParameters,
        SHA256Digest;

/// Locally-generated RSA material + JWT signing so auth tests run offline.
/// 2048-bit generation is slow in pure Dart — built once, shared.
class TestRsa {
  TestRsa._();

  static final AsymmetricKeyPair<PublicKey, PrivateKey> _pair = _generate();

  static RSAPublicKey get publicKey => _pair.publicKey as RSAPublicKey;
  static RSAPrivateKey get privateKey => _pair.privateKey as RSAPrivateKey;

  static AsymmetricKeyPair<PublicKey, PrivateKey> _generate() {
    final secureRandom = FortunaRandom();
    final seedSource = Random.secure();
    secureRandom.seed(KeyParameter(Uint8List.fromList(
        List<int>.generate(32, (final _) => seedSource.nextInt(256)))));
    return (RSAKeyGenerator()
          ..init(ParametersWithRandom(
            RSAKeyGeneratorParameters(BigInt.from(65537), 2048, 64),
            secureRandom,
          )))
        .generateKeyPair();
  }

  /// Signs a compact RS256 JWT with [claims]; [alg]/[kid]/tampering let
  /// tests forge exactly what they need.
  static String signJwt({
    required final Map<String, dynamic> claims,
    final String kid = 'test-key-1',
    final String alg = 'RS256',
  }) {
    final header = <String, dynamic>{'alg': alg, 'typ': 'JWT', 'kid': kid};
    final input = '${_b64(header)}.${_b64(claims)}';
    if (alg == 'none') {
      return '$input.${_b64raw(Uint8List(0))}';
    }
    final signer = RSASigner(SHA256Digest(), '0609608648016503040201')
      ..init(true, PrivateKeyParameter<RSAPrivateKey>(privateKey));
    final signature =
        signer.generateSignature(Uint8List.fromList(utf8.encode(input)));
    return '$input.${_b64raw(signature.bytes)}';
  }

  static String _b64(final Map<String, dynamic> json) =>
      _b64raw(Uint8List.fromList(utf8.encode(jsonEncode(json))));

  static String _b64raw(final Uint8List bytes) =>
      base64Url.encode(bytes).replaceAll('=', '');
}

/// [SigningKeySource] over an in-memory kid→key map (no network).
class FakeKeySource implements SigningKeySource {
  FakeKeySource(final Map<String, RSAPublicKey> keys)
      : _keys = Map<String, RSAPublicKey>.of(keys);

  final Map<String, RSAPublicKey> _keys;
  int lookups = 0;

  @override
  Future<RSAPublicKey?> keyForKid(final String kid) async {
    lookups++;
    return _keys[kid];
  }
}

/// [TokenVerifier] for route tests: maps exact bearer strings to user ids.
class FakeTokenVerifier implements TokenVerifier {
  FakeTokenVerifier(final Map<String, String> userIdByToken,
      {final Map<String, Map<String, dynamic>> claimsByToken =
          const <String, Map<String, dynamic>>{}})
      : _userByToken = Map<String, String>.of(userIdByToken),
        _claimsByToken = claimsByToken;

  /// Convenience: token `good-<uid>` verifies as uid `<uid>`.
  factory FakeTokenVerifier.forUsers(final List<String> userIds) =>
      FakeTokenVerifier(<String, String>{
        for (final uid in userIds) 'good-$uid': uid,
      });

  final Map<String, String> _userByToken;
  final Map<String, Map<String, dynamic>> _claimsByToken;

  String tokenFor(final String userId) => 'good-$userId';

  @override
  Future<VerifiedToken> verify(final String jwt) async {
    final userId = _userByToken[jwt];
    if (userId == null) {
      throw AuthException.invalid('unknown test token');
    }
    return VerifiedToken(
        userId: userId,
        claims: <String, dynamic>{
          'sub': userId,
          ...?_claimsByToken[jwt],
        });
  }
}
