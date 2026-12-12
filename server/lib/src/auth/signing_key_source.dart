import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:pointycastle/asn1.dart';
import 'package:pointycastle/asymmetric/api.dart';

/// Source of Google's token-signing RSA public keys, indexed by JWS `kid`.
///
/// The seam [FirebaseIdTokenVerifier] uses to obtain verification keys:
/// production fetches (and caches) Google's certificate endpoint; tests
/// inject a fake built from a locally-generated keypair — no network.
abstract class SigningKeySource {
  /// The public key registered for [kid], or null when unknown.
  Future<RSAPublicKey?> keyForKid(final String kid);
}

/// Firebase / Google OIDC signing keys over HTTPS.
///
/// Accepts BOTH response shapes Google serves:
/// * JWKS (`GET /oauth2/v3/certs`): `{"keys":[{"kid","kty":"RSA","n","e"}]}`
/// * kid→x509-PEM map (`robot/v1/metadata/x509/securetoken@system...`), the
///   endpoint the Firebase Admin SDK uses.
///
/// Keys are cached for [ttl]. A fetch failure serves the stale cache (Google
/// rotates keys well before expiry); an unknown [kid] forces a refresh
/// unless the cache was refreshed inside the last minute.
class GoogleCertificateKeySource implements SigningKeySource {
  GoogleCertificateKeySource({
    required this.endpoint,
    final http.Client? client,
    this.ttl = const Duration(hours: 12),
    final DateTime Function()? clock,
  })  : _client = client ?? http.Client(),
        _clock = clock ?? DateTime.now;

  /// Default: Firebase ID tokens' certificate endpoint (the one the Firebase
  /// Admin SDK verifies against). Google-signed `accounts.google.com` JWTs
  /// are verifiable against [googleOidcJwksEndpoint].
  static Uri firebaseIdTokenCertificates =
      Uri.parse('https://www.googleapis.com/robot/v1/metadata/x509/'
          'securetoken%40system.gserviceaccount.com');
  static Uri googleOidcJwksEndpoint =
      Uri.parse('https://www.googleapis.com/oauth2/v3/certs');

  final Uri endpoint;
  final Duration ttl;
  final http.Client _client;
  final DateTime Function() _clock;

  final Map<String, RSAPublicKey> _cache = <String, RSAPublicKey>{};
  DateTime? _fetchedAt;

  @override
  Future<RSAPublicKey?> keyForKid(final String kid) async {
    if (_isStale || !_cache.containsKey(kid)) {
      if (_lastAttempt == null ||
          _clock().toUtc().difference(_lastAttempt!) >
              const Duration(minutes: 1)) {
        await _refresh();
      }
    }
    return _cache[kid];
  }

  /// Test seam: pre-seed a key without any HTTP.
  void inject(final String kid, final RSAPublicKey key) {
    _cache[kid] = key;
    _fetchedAt ??= _clock().toUtc();
  }

  DateTime? _lastAttempt;

  bool get _isStale {
    final at = _fetchedAt;
    return at == null || _clock().toUtc().difference(at) > ttl;
  }

  Future<void> _refresh() async {
    _lastAttempt = _clock().toUtc();
    final http.Response response;
    try {
      response = await _client.get(endpoint);
    } on Exception {
      if (_cache.isNotEmpty) return; // stale-serve on transport failure
      rethrow;
    }
    if (response.statusCode != 200) {
      if (_cache.isNotEmpty) return; // stale-serve
      throw StateError('signing-key fetch failed: HTTP '
          '${response.statusCode} from $endpoint');
    }
    final json = jsonDecode(response.body);
    if (json is Map<String, dynamic> && json['keys'] is List) {
      _parseJwks(json['keys']! as List<dynamic>);
    } else if (json is Map<String, dynamic>) {
      _parseCertMap(json);
    } else {
      throw StateError('unrecognised signing-key payload from $endpoint');
    }
    _fetchedAt = _clock().toUtc();
  }

  void _parseJwks(final List<dynamic> keys) {
    for (final raw in keys) {
      final key = raw as Map<String, dynamic>;
      if (key['kty'] != 'RSA' || key['kid'] is! String) continue;
      final n = _base64UrlBigInt(key['n']! as String);
      final e = _base64UrlBigInt(key['e']! as String);
      _cache[key['kid']! as String] = RSAPublicKey(n, e);
    }
  }

  void _parseCertMap(final Map<String, dynamic> certsByKid) {
    for (final entry in certsByKid.entries) {
      final pem = entry.value;
      if (pem is! String) continue;
      try {
        _cache[entry.key] = rsaPublicKeyFromX509Pem(pem);
      } on Exception {
        // Skip a cert we cannot parse rather than failing the whole set.
      }
    }
  }
}

BigInt _base64UrlBigInt(final String value) {
  final bytes = base64Url.decode(base64Url.normalize(value));
  var result = BigInt.zero;
  for (final byte in bytes) {
    result = (result << 8) | BigInt.from(byte);
  }
  return result;
}

/// x509 PEM certificate → RSA public key, via a minimal walk of
/// `Certificate ::= SEQUENCE { tbsCertificate, … }` down to
/// `subjectPublicKeyInfo → subjectPublicKey (BIT STRING of RSAPublicKey)`.
RSAPublicKey rsaPublicKeyFromX509Pem(final String pem) {
  final body = pem
      .replaceAll('-----BEGIN CERTIFICATE-----', '')
      .replaceAll('-----END CERTIFICATE-----', '')
      .replaceAll(RegExp(r'\s'), '');
  return rsaPublicKeyFromDer(base64.decode(body));
}

/// DER-encoded x509 certificate → RSA public key.
RSAPublicKey rsaPublicKeyFromDer(final Uint8List der) {
  final cert = ASN1Parser(der).nextObject() as ASN1Sequence;
  final tbs = cert.elements![0] as ASN1Sequence;
  final elements = tbs.elements!;
  // [0] EXPLICIT version is optional and shifts subjectPublicKeyInfo by 1.
  final hasVersion = elements[0].tag == 0xA0;
  if (elements.length < (hasVersion ? 7 : 6)) {
    throw const FormatException('truncated tbsCertificate');
  }
  final spki =
      elements[hasVersion ? _spkiIndexWithVersion : _spkiIndexNoVersion]
          as ASN1Sequence;
  final bitString = spki.elements![1] as ASN1BitString;
  final rsaKey = ASN1Parser(Uint8List.fromList(bitString.stringValues!))
      .nextObject() as ASN1Sequence;
  final modulus = (rsaKey.elements![0] as ASN1Integer).integer!;
  final exponent = (rsaKey.elements![1] as ASN1Integer).integer!;
  return RSAPublicKey(modulus, exponent);
}

// tbsCertificate element order: [0]version?, serialNumber, signature,
// issuer, validity, subject, subjectPublicKeyInfo, …
const int _spkiIndexWithVersion = 6;
const int _spkiIndexNoVersion = 5;
