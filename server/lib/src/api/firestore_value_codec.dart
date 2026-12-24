/// Firestore REST value/document codecs.
///
/// Ported from the app's `lib/repo/firestore_rest_repo.dart` so the server
/// writes EXACTLY the document shapes the Flutter app reads (collections
/// `artifacts` / `remarks` / `favorites`; fields `name`, `md5`, `sha256`,
/// `path`, `artifactMd5`, `userId`, `text`, `createdAt`).
library;

import 'dart:convert';
import 'dart:math';

Map<String, dynamic> encodeFields(final Map<String, Object?> fields) {
  return <String, dynamic>{
    for (final entry in fields.entries) entry.key: encodeValue(entry.value),
  };
}

Map<String, dynamic> encodeValue(final Object? value) {
  if (value == null) return <String, dynamic>{'nullValue': null};
  if (value is String) return <String, dynamic>{'stringValue': value};
  if (value is bool) return <String, dynamic>{'booleanValue': value};
  if (value is int) return <String, dynamic>{'integerValue': '$value'};
  if (value is double) return <String, dynamic>{'doubleValue': value};
  if (value is DateTime) {
    return <String, dynamic>{
      'timestampValue': value.toUtc().toIso8601String(),
    };
  }
  throw ArgumentError('cannot encode Firestore value: ${value.runtimeType}');
}

/// REST `fields` map → plain Dart map (nullValue → null, timestamps →
/// [DateTime]). Unknown encodings are dropped rather than guessed.
Map<String, dynamic>? decodeFields(final Map<String, dynamic>? fields) {
  if (fields == null) return null;
  final out = <String, dynamic>{};
  for (final entry in fields.entries) {
    final value = entry.value as Map<String, dynamic>;
    if (value.containsKey('nullValue')) {
      out[entry.key] = null;
    } else if (value.containsKey('stringValue')) {
      out[entry.key] = value['stringValue'];
    } else if (value.containsKey('integerValue')) {
      out[entry.key] = int.tryParse(value['integerValue'] as String);
    } else if (value.containsKey('doubleValue')) {
      out[entry.key] = value['doubleValue'];
    } else if (value.containsKey('booleanValue')) {
      out[entry.key] = value['booleanValue'];
    } else if (value.containsKey('timestampValue')) {
      out[entry.key] = DateTime.parse(value['timestampValue'] as String);
    }
  }
  return out;
}

/// `projects/p/databases/(default)/documents/remarks/abc` → `abc`.
String documentId(final Map<String, dynamic> doc) {
  final name = doc['name'] as String? ?? '';
  return name.substring(name.lastIndexOf('/') + 1);
}

Map<String, dynamic> fieldEquals(
  final String fieldPath,
  final Object? value,
) =>
    <String, dynamic>{
      'fieldFilter': <String, dynamic>{
        'field': <String, dynamic>{'fieldPath': fieldPath},
        'op': 'EQUAL',
        'value': encodeValue(value),
      },
    };

/// Firestore-style auto id (20 URL-safe chars), matching the app's ids.
String generateFirestoreId() {
  const alphabet =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
  final random = Random.secure();
  return String.fromCharCodes(Iterable.generate(
      20, (final _) => alphabet.codeUnitAt(random.nextInt(alphabet.length))));
}

/// Decodes a JWT payload's claims WITHOUT verifying the signature.
///
/// Only ever used after a successful signature verification or in tests —
/// exported so the auth layer can share the base64url/JSON decoding.
Map<String, dynamic> decodeJwtClaims(final String idToken) {
  final parts = idToken.split('.');
  if (parts.length != 3) {
    throw FormatException('not a compact JWS: expected 3 dot-separated parts');
  }
  return jsonDecode(
          utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))))
      as Map<String, dynamic>;
}
