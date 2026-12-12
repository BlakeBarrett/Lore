import 'dart:convert';
import 'dart:core';

import 'package:crypto/crypto.dart';

/// MD5 of [byteStream], computed chunk-by-chunk.
///
/// I/O and hashing errors PROPAGATE to the caller (a failed read is not the
/// same event as a hash — swallowing it here let an empty-md5 artifact reach
/// Firestore, where '' became a bogus join key). Callers wrap this in their
/// own error handling; see `LoreController.select`.
Future<String> calculateMD5(final Stream<List<int>> byteStream) async {
  // Public-API replacement for crypto's private DigestSink: the callback
  // fires synchronously when the chunked conversion is closed.
  Digest? digest;
  final sink = ChunkedConversionSink<Digest>.withCallback((final digests) {
    digest = digests.single;
  });
  final input = md5.startChunkedConversion(sink);
  await for (var data in byteStream) {
    input.add(data);
  }
  input.close();
  final hash = digest?.toString();
  if (hash == null) {
    throw StateError('MD5 hashing produced no digest.');
  }
  return hash;
}

String md5SumFor(final String input) {
  final content = utf8.encode(input);
  final digest = md5.convert(content);
  return digest.toString();
}
