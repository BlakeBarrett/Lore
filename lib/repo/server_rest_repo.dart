import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:lore/artifact.dart';
import 'package:lore/lore_console.dart';
import 'package:lore/remark.dart';

/// A failure from the Lore server REST API. Callers decide how to report it;
/// the transport never swallows errors.
class ServerRestLoreException implements Exception {
  ServerRestLoreException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  @override
  String toString() => 'ServerRestLoreException($statusCode): $message';
}

/// Thrown by [ServerRestLoreRepo.postRemark] when no write credential is
/// available. The console maps this to exit 2 without making a network call.
class CliCredentialsMissingException implements Exception {
  const CliCredentialsMissingException();

  @override
  String toString() =>
      'CliCredentialsMissingException: no write credential available';
}

/// Pure-Dart backend for the positional CLI form, speaking the public Lore
/// server REST API (`/v1/artifacts/<md5>` and `/v1/artifacts/<md5>/remarks`).
///
/// F1 implements the anonymous READ side (no credentials are ever attached to
/// lookups). The write side — [postRemark] with its opt-in `name` — lands in
/// F2 together with credential precedence (`LORE_AGENT_TOKEN` → Firebase ID
/// token from the `lore login` session), `LORE_SERVER_URL` + the HTTPS guard,
/// and the 429/exit-code contract.
class ServerRestLoreRepo implements LoreCliFileBackend {
  ServerRestLoreRepo({
    required this.baseUrl,
    final http.Client? client,
    this.credentialProvider,
    final Future<void> Function(Duration)? sleep,
  })  : _client = client ?? http.Client(),
        sleep = sleep ?? _defaultSleep;

  static Future<void> _defaultSleep(final Duration d) => Future.delayed(d);

  /// Credential source for writes only; lookups never consult it. A `null` or
  /// empty result makes [postRemark] throw [CliCredentialsMissingException]
  /// before any network call.
  final Future<String?> Function()? credentialProvider;

  /// Injectable sleep seam for tests (default `Future.delayed`). Only used by
  /// [postRemark]'s 429 retry.
  final Future<void> Function(Duration) sleep;

  /// Origin of the Lore server, e.g. `https://loreapp.xyz` (no trailing
  /// slash). Configurable via `LORE_SERVER_URL` (F2).
  final String baseUrl;

  /// Injectable for tests (`MockClient`).
  final http.Client _client;

  @override
  Future<Artifact?> loadArtifact(final String md5sum) async {
    final response = await _get('/v1/artifacts/$md5sum');
    if (response.statusCode == 404) return null;
    _ensureOk(response);
    final json = _decodeObject(response);
    return Artifact(
      path: _stringOrNull(json['path']) ?? _stringOrNull(json['name']) ?? '',
      md5sum: _stringOrNull(json['md5']) ?? md5sum,
    );
  }

  @override
  Future<List<Remark>> loadRemarks({required final String md5sum}) async {
    final response = await _get('/v1/artifacts/$md5sum/remarks');
    _ensureOk(response);
    final json = _decodeObject(response);
    final rows = json['remarks'];
    if (rows is! List<dynamic>) return const [];
    return [
      for (final row in rows)
        if (row is Map<String, dynamic>) _remarkFromJson(row),
    ];
  }

  @override
  Future<void> postRemark({
    required final String md5sum,
    required final String text,
    final String? name,
  }) async {
    final token = await _credential();
    if (token == null || token.isEmpty) {
      throw const CliCredentialsMissingException();
    }
    final body = <String, dynamic>{'text': text};
    if (name != null) {
      body['name'] = name;
    }
    final response = await _postRemarkWithRetry(md5sum, body, token);
    _ensureOk(response);
  }

  @override
  Future<void> deleteRemark({required final String id}) async {
    final token = await _credential();
    if (token == null || token.isEmpty) {
      throw const CliCredentialsMissingException();
    }
    final response = await _client.delete(
      Uri.parse('$baseUrl/v1/remarks/$id'),
      headers: <String, String>{
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
    );
    _ensureOk(response);
  }

  Future<String?> _credential() async =>
      credentialProvider == null ? null : await credentialProvider!();

  Future<http.Response> _postRemarkWithRetry(
    final String md5sum,
    final Map<String, dynamic> body,
    final String token,
  ) async {
    final response = await _post('/v1/artifacts/$md5sum/remarks', body, token);
    if (response.statusCode == 429) {
      final delay = _retryAfterDelay(response);
      if (delay != null) {
        await sleep(delay);
      }
      return await _post('/v1/artifacts/$md5sum/remarks', body, token);
    }
    return response;
  }

  Future<http.Response> _post(
    final String path,
    final Map<String, dynamic> body,
    final String token,
  ) async {
    return _client.post(
      Uri.parse('$baseUrl$path'),
      headers: <String, String>{
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode(body),
    );
  }

  /// Seconds from the `Retry-After` header, capped at 60; null when absent or
  /// unparsable (=> no sleep, the single retry still happens).
  static Duration? _retryAfterDelay(final http.Response response) {
    final value = response.headers['retry-after'];
    if (value == null) return null;
    final seconds = int.tryParse(value.trim());
    if (seconds == null) return null;
    return Duration(seconds: seconds.clamp(0, 60).toInt());
  }

  /// Releases the underlying HTTP client. The standalone CLI is short-lived,
  /// but entry points that reuse the repo should call this.
  void close() => _client.close();

  Future<http.Response> _get(final String path) =>
      _client.get(Uri.parse('$baseUrl$path'));

  /// Server remark JSON → [Remark]. `userId` becomes the author; `timestamp`
  /// is the server-assigned UTC creation time; `id` is the deletion key (the
  /// CLI itself exposes no delete command). Contract fields are read
  /// defensively: a malformed field degrades to absent rather than throwing
  /// a TypeError past the [ServerRestLoreException] contract.
  static Remark _remarkFromJson(final Map<String, dynamic> json) {
    final timestamp = _stringOrNull(json['timestamp']);
    DateTime? parsed;
    if (timestamp != null) {
      try {
        parsed = DateTime.parse(timestamp).toLocal();
      } on FormatException {
        parsed = null;
      }
    }
    return Remark.simple(
      text: _stringOrNull(json['text']) ?? '',
      author: _stringOrNull(json['userId']),
      timestamp: parsed,
      id: _stringOrNull(json['id']),
    );
  }

  /// `value is String ? value : null` for contract JSON fields.
  static String? _stringOrNull(final Object? value) =>
      value is String ? value : null;

  /// Decodes a response body that must be a JSON object; anything else is a
  /// contract violation surfaced as [ServerRestLoreException].
  static Map<String, dynamic> _decodeObject(final http.Response response) {
    try {
      final dynamic decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) return decoded;
    } on FormatException {
      // fall through to the contract error below
    }
    throw ServerRestLoreException(
        response.statusCode, 'unexpected JSON payload');
  }

  /// Every non-2xx from this service carries an
  /// `{error: {code, message, requestId?}}` envelope; surface its message.
  /// The envelope is decoded defensively so a non-object body or a
  /// non-string message still yields [ServerRestLoreException].
  static void _ensureOk(final http.Response response) {
    if (response.statusCode < 400) return;
    var message = response.body;
    try {
      final dynamic decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        final error = decoded['error'];
        if (error is Map<String, dynamic>) {
          final m = error['message'];
          if (m is String) message = m;
        }
      }
    } on FormatException {
      // Non-JSON error body: keep the raw text.
    }
    throw ServerRestLoreException(response.statusCode, message);
  }
}
