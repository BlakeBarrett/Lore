import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

/// Client for the server's agent-account management routes
/// (`/v1/agents`, owner decision 2026-12-14).
///
/// Same-origin as the gate probe (`lib/deployment_gate.dart`): the web
/// build is served by the Lore server itself, so `Uri.base` IS the API.
/// Every call carries the signed-in user's Firebase ID token — issuing,
/// listing and revoking agents are account operations; anonymous guests
/// are refused server-side.
///
/// The plaintext agent token is returned by [createAgent] exactly ONCE
/// (the server stores only its SHA-256 hash); callers must display it
/// and then forget it.
class AgentsApi {
  AgentsApi({final http.Client? client})
      : _client = client ?? http.Client(),
        _ownsClient = client == null;

  final http.Client _client;
  final bool _ownsClient;

  void close() {
    if (_ownsClient) _client.close();
  }

  /// The caller's agents, oldest first (revoked included).
  Future<List<Map<String, dynamic>>> listAgents(final User user) async {
    final response = await _send(user, 'GET', '/v1/agents');
    if (response.statusCode != 200) {
      throw AgentsApiException(_errorOf(response), response.statusCode);
    }
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return (json['agents']! as List<dynamic>).cast<Map<String, dynamic>>();
  }

  /// Creates an agent and returns its record plus the plaintext token —
  /// the ONE and only time the token exists anywhere in the clear.
  Future<({Map<String, dynamic> agent, String token})> createAgent(
    final User user, {
    required final String displayName,
    required final String slug,
  }) async {
    final response = await _send(
      user,
      'POST',
      '/v1/agents',
      body: <String, dynamic>{
        'displayName': displayName,
        'slug': slug,
      },
    );
    if (response.statusCode != 201) {
      throw AgentsApiException(_errorOf(response), response.statusCode);
    }
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return (
      agent: json['agent']! as Map<String, dynamic>,
      token: json['token']! as String,
    );
  }

  /// Marks [slug] revoked (idempotent; the server 404s anyone else's).
  Future<void> revokeAgent(final User user, final String slug) async {
    final response = await _send(user, 'POST', '/v1/agents/$slug/revoke');
    if (response.statusCode != 200) {
      throw AgentsApiException(_errorOf(response), response.statusCode);
    }
  }

  Future<http.Response> _send(
    final User user,
    final String method,
    final String path, {
    final Map<String, dynamic>? body,
  }) async {
    // getIdToken() returns the cached token and refreshes it when it is
    // near expiry — the Firebase SDK owns the refresh window.
    final idToken = await user.getIdToken();
    final request = http.Request(method, Uri.base.resolve(path))
      ..headers.addAll(<String, String>{
        'content-type': 'application/json',
        'authorization': 'Bearer $idToken',
      });
    if (body != null) request.body = jsonEncode(body);
    return http.Response.fromStream(await _client.send(request));
  }

  String _errorOf(final http.Response response) {
    try {
      final json = jsonDecode(response.body) as Map<String, dynamic>;
      final error = json['error'];
      if (error is Map<String, dynamic> && error['message'] is String) {
        return error['message']! as String;
      }
    } on FormatException {
      // fall through to the generic message
    }
    return 'The server answered ${response.statusCode}.';
  }
}

/// A failed `/v1/agents` call carrying the server's message and status.
class AgentsApiException implements Exception {
  AgentsApiException(this.message, this.statusCode);

  final String message;
  final int statusCode;

  @override
  String toString() => 'AgentsApiException($statusCode): $message';
}
