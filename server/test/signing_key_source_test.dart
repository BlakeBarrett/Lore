import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lore_server/lore_server.dart';
import 'package:test/test.dart';

import 'test_auth.dart';

void main() {
  final jwksUri = Uri.parse('https://certs.example/keys');

  String b64urlBigInt(final BigInt value) {
    var bytes = _bigIntBytes(value);
    if (bytes.isNotEmpty && bytes[0] == 0) bytes = bytes.sublist(1);
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  group('GoogleCertificateKeySource (JWKS)', () {
    test('parses RSA keys and caches across lookups', () async {
      var calls = 0;
      final source = GoogleCertificateKeySource(
        endpoint: jwksUri,
        client: MockClient((final _) async {
          calls++;
          return http.Response(
              jsonEncode(<String, dynamic>{
                'keys': <dynamic>[
                  <String, dynamic>{
                    'kty': 'RSA',
                    'use': 'sig',
                    'kid': 'k1',
                    'alg': 'RS256',
                    'n': b64urlBigInt(TestRsa.publicKey.modulus!),
                    'e': b64urlBigInt(TestRsa.publicKey.exponent!),
                  },
                  <String, dynamic>{
                    'kty': 'EC', // ignored
                    'kid': 'k2',
                  },
                ],
              }),
              200);
        }),
      );

      final key = await source.keyForKid('k1');
      expect(key, isNotNull);
      expect(key!.modulus, TestRsa.publicKey.modulus);
      expect(key.exponent, TestRsa.publicKey.exponent);
      expect(await source.keyForKid('k2'), isNull);
      expect(await source.keyForKid('k1'), isNotNull);
      expect(calls, 1, reason: 'certificate set must be fetched once');
    });

    test('unknown kid does not hammer the endpoint (throttled retry)',
        () async {
      var calls = 0;
      final source = GoogleCertificateKeySource(
        endpoint: jwksUri,
        client: MockClient((final _) async {
          calls++;
          return http.Response(
              jsonEncode(<String, dynamic>{
                'keys': <dynamic>[
                  <String, dynamic>{
                    'kty': 'RSA',
                    'kid': 'k1',
                    'n': b64urlBigInt(TestRsa.publicKey.modulus!),
                    'e': b64urlBigInt(TestRsa.publicKey.exponent!),
                  },
                ],
              }),
              200);
        }),
      );
      expect(await source.keyForKid('k2'), isNull); // fetch 1: only k1 known
      expect(await source.keyForKid('k2'), isNull); // retry throttled (1 min)
      expect(calls, 1);
    });

    test('fetch failure with an empty cache surfaces a StateError', () async {
      final source = GoogleCertificateKeySource(
        endpoint: jwksUri,
        client: MockClient((final _) async => http.Response('nope', 500)),
      );
      await expectLater(source.keyForKid('k1'), throwsA(isA<StateError>()));
    });
  });

  group('rsaPublicKeyFromX509Pem', () {
    test('extracts the RSA key from a versioned certificate', () {
      final pem = _buildSelfSignedCertPem(withVersion: true);
      final key = rsaPublicKeyFromX509Pem(pem);
      expect(key.modulus, TestRsa.publicKey.modulus);
      expect(key.exponent, TestRsa.publicKey.exponent);
    });

    test('extracts the RSA key from a version-less certificate', () {
      final pem = _buildSelfSignedCertPem(withVersion: false);
      final key = rsaPublicKeyFromX509Pem(pem);
      expect(key.modulus, TestRsa.publicKey.modulus);
      expect(key.exponent, TestRsa.publicKey.exponent);
    });

    test('cert-map endpoint populates the cache', () async {
      final source = GoogleCertificateKeySource(
        endpoint: jwksUri,
        client: MockClient((final _) async => http.Response(
            jsonEncode(<String, String>{
              'k1': _buildSelfSignedCertPem(withVersion: true),
            }),
            200)),
      );
      final key = await source.keyForKid('k1');
      expect(key?.modulus, TestRsa.publicKey.modulus);
    });
  });
}

// ---------------------------------------------------------------- DER bits
// A minimal hand-built x509 DER (enough for the SubjectPublicKeyInfo walk).

List<int> _der(final int tag, final List<int> value) {
  final length = value.length;
  final lengthBytes = <int>[];
  if (length < 128) {
    lengthBytes.add(length);
  } else if (length < 256) {
    lengthBytes.addAll(<int>[0x81, length]);
  } else {
    lengthBytes.addAll(<int>[0x82, (length >> 8) & 0xFF, length & 0xFF]);
  }
  return <int>[tag, ...lengthBytes, ...value];
}

List<int> _derSeq(final List<List<int>> elements) =>
    _der(0x30, elements.expand((final e) => e).toList());

List<int> _derInt(final BigInt value) {
  final magnitude = _bigIntBytes(value);
  final bytes = (magnitude.isNotEmpty && (magnitude[0] & 0x80) != 0)
      ? <int>[0, ...magnitude]
      : magnitude;
  return _der(0x02, bytes);
}

List<int> _derBitString(final List<int> contents) =>
    _der(0x03, <int>[0, ...contents]); // 0 unused bits

List<int> _derOid(final List<int> body) => _der(0x06, body);

/// 1.2.840.113549.1.1.1 (rsaEncryption).
const List<int> _rsaOid = <int>[
  0x2A,
  0x86,
  0x48,
  0x86,
  0xF7,
  0x0D,
  0x01,
  0x01,
  0x01
];

String _buildSelfSignedCertPem({required final bool withVersion}) {
  final spki = _derSeq(<List<int>>[
    _derSeq(<List<int>>[
      _derOid(_rsaOid),
      <int>[0x05, 0x01, 0x00]
    ]), // NULL
    _derBitString(_derSeq(<List<int>>[
      _derInt(TestRsa.publicKey.modulus!),
      _derInt(TestRsa.publicKey.exponent!),
    ])),
  ]);
  final tbsElements = <List<int>>[
    if (withVersion) _der(0xA0, _derInt(BigInt.two)), // [0] EXPLICIT version
    _derInt(BigInt.one), // serial
    _derSeq(<List<int>>[_derOid(_rsaOid)]), // signature algo
    _derSeq(const <List<int>>[]), // issuer (placeholder)
    _derSeq(
        <List<int>>[_derInt(BigInt.zero), _derInt(BigInt.zero)]), // validity
    _derSeq(const <List<int>>[]), // subject (placeholder)
    spki,
  ];
  final cert = _derSeq(<List<int>>[
    _derSeq(tbsElements),
    _derSeq(<List<int>>[_derOid(_rsaOid)]), // signatureAlgorithm
    _derBitString(List<int>.filled(8, 0)), // fake signatureValue
  ]);
  final b64 = base64.encode(cert);
  return '-----BEGIN CERTIFICATE-----\n$b64\n-----END CERTIFICATE-----';
}

List<int> _bigIntBytes(final BigInt value) {
  final bytes = <int>[];
  var v = value;
  if (v == BigInt.zero) return <int>[0];
  while (v > BigInt.zero) {
    bytes.insert(0, (v & BigInt.from(0xFF)).toInt());
    v = v >> 8;
  }
  return bytes;
}
