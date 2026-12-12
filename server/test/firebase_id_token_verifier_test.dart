import 'package:lore_server/src/auth/firebase_id_token_verifier.dart';
import 'package:lore_server/src/auth/token_verifier.dart';
import 'package:pointycastle/asymmetric/api.dart' show RSAPublicKey;
import 'package:test/test.dart';

import 'test_auth.dart';

void main() {
  const project = 'lore-test-project';
  const securetokenIss = 'https://securetoken.google.com/$project';
  final now = DateTime.utc(2026, 12, 12, 12);

  FirebaseIdTokenVerifier verifier({
    final DateTime Function()? clock,
  }) =>
      FirebaseIdTokenVerifier(
        projectId: project,
        keySource: FakeKeySource(<String, RSAPublicKey>{
          'test-key-1': TestRsa.publicKey,
        }),
        clock: clock ?? () => now,
      );

  Map<String, dynamic> claims({
    final String iss = securetokenIss,
    final String aud = project,
    final String sub = 'uid-abc',
    final int? exp,
    final int? nbf,
  }) =>
      <String, dynamic>{
        'iss': iss,
        'aud': aud,
        'sub': sub,
        'iat': now.millisecondsSinceEpoch ~/ 1000,
        'exp': exp ??
            now.add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000,
        if (nbf != null) 'nbf': nbf,
      };

  group('FirebaseIdTokenVerifier', () {
    test('accepts a correctly-signed securetoken-issued token', () async {
      final token = TestRsa.signJwt(claims: claims());
      final verified = await verifier().verify(token);
      expect(verified.userId, 'uid-abc');
      expect(verified.claims['aud'], project);
    });

    test('accepts the accounts.google.com issuer', () async {
      final token = TestRsa.signJwt(claims: claims(iss: 'accounts.google.com'));
      expect((await verifier().verify(token)).userId, 'uid-abc');
    });

    test('rejects a token whose signature does not match', () async {
      final token = TestRsa.signJwt(claims: claims());
      final parts = token.split('.');
      // Flip one character of the signature (safe base64url char).
      final sig = parts[2];
      final tamperedSig =
          '${sig.substring(0, sig.length - 2)}${sig.endsWith('A') ? 'B' : 'A'}A';
      final tampered = '${parts[0]}.${parts[1]}.$tamperedSig';
      await expectLater(
        verifier().verify(tampered),
        throwsA(
          isA<AuthException>()
              .having((final e) => e.code, 'code', 'invalid_token'),
        ),
      );
    });

    test('rejects an expired token', () async {
      final token = TestRsa.signJwt(
        claims: claims(
            exp: now
                    .subtract(const Duration(minutes: 10))
                    .millisecondsSinceEpoch ~/
                1000),
      );
      await expectLater(
        verifier().verify(token),
        throwsA(
          isA<AuthException>()
              .having((final e) => e.code, 'code', 'token_expired'),
        ),
      );
    });

    test('rejects a token for the wrong audience (other project)', () async {
      final token = TestRsa.signJwt(claims: claims(aud: 'other-project'));
      await expectLater(
        verifier().verify(token),
        throwsA(isA<AuthException>()
            .having((final e) => e.message, 'message', contains('aud'))),
      );
    });

    test('rejects a foreign issuer', () async {
      final token =
          TestRsa.signJwt(claims: claims(iss: 'https://evil.example.com'));
      await expectLater(
        verifier().verify(token),
        throwsA(isA<AuthException>()
            .having((final e) => e.message, 'message', contains('iss'))),
      );
    });

    test('rejects alg=none', () async {
      final token = TestRsa.signJwt(claims: claims(), alg: 'none');
      await expectLater(
        verifier().verify(token),
        throwsA(isA<AuthException>()
            .having((final e) => e.message, 'message', contains('RS256'))),
      );
    });

    test('rejects a kid we have no key for', () async {
      final token = TestRsa.signJwt(claims: claims(), kid: 'unknown-kid');
      await expectLater(
        verifier().verify(token),
        throwsA(isA<AuthException>()
            .having((final e) => e.message, 'message', contains('kid'))),
      );
    });

    test('rejects an empty sub', () async {
      final token = TestRsa.signJwt(claims: claims(sub: ''));
      await expectLater(
        verifier().verify(token),
        throwsA(isA<AuthException>()
            .having((final e) => e.message, 'message', contains('sub'))),
      );
    });

    test('rejects malformed tokens', () async {
      for (final junk in <String>['', 'abc', 'a.b', 'a.b.c.d']) {
        await expectLater(
          verifier().verify(junk),
          throwsA(isA<AuthException>()),
          reason: 'should reject "$junk"',
        );
      }
    });

    test('accepts a token expired within the clock skew', () async {
      final token = TestRsa.signJwt(
        claims: claims(
            exp: now
                    .subtract(const Duration(seconds: 30))
                    .millisecondsSinceEpoch ~/
                1000),
      );
      expect((await verifier().verify(token)).userId, 'uid-abc');
    });
  });
}
