import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../api/lore_api.dart';
import '../http/errors.dart';
import 'rate_limiter.dart';

/// Lore's MCP surface: a read-only, STATELESS MCP server speaking the
/// Streamable HTTP transport (JSON-RPC 2.0 over `POST /mcp`).
///
/// Scope (owner decision 2026-12-13): two public read tools —
/// `lore_get_artifact` and `lore_get_remarks` — backed by the same [LoreApi]
/// seam as `/v1`. No auth (artifact/remark reads are public by Firestore
/// policy). Write tools are deliberately absent until real MCP auth lands
/// (Firebase ID tokens expire hourly; the endgame is an MCP OAuth authority
/// or Google AP2 / x402 micro-payments — tracked in docs/NEXT_STEPS.md).
///
/// Stateless means: no `MCP-Session-Id`, no GET/DELETE session channels
/// (405), each POST is one complete JSON-RPC message (batches rejected).
/// Per [RateLimiter] the surface is throttled per client IP.

/// Protocol revisions this server will negotiate.
const List<String> kSupportedProtocolVersions = <String>[
  '2025-03-26',
  '2025-06-18',
  '2025-11-25',
];

/// Newest supported revision — used when the client's is unknown or the
/// `MCP-Protocol-Version` header is absent.
const String kLatestProtocolVersion = '2025-11-25';

const String _serverName = 'lore-mcp';

/// md5 join-key validation shared by /v1 routes and MCP tools: exactly 32
/// hex characters (case-insensitive; tools lowercase before lookup).
bool isValidMd5(final String value) =>
    RegExp(r'^[0-9a-fA-F]{32}$').hasMatch(value);

/// JSON-RPC 2.0 standard codes used here.
const int _parseError = -32700;
const int _invalidRequest = -32600;
const int _methodNotFound = -32601;

Handler buildMcpHandler({
  required final LoreApi api,
  required final RateLimiter limiter,
  final Set<String> allowedHosts = const <String>{'loreapp.xyz'},
  final String serverVersion = '1.0.0',
}) {
  final tools = _ToolRegistry(api: api);
  return (final Request request) async {
    // --- DNS-rebinding guards (MCP Streamable HTTP spec MUSTs). ---
    final hostRejection = _checkHost(
        request, allowedHosts, request.context['requestId'] as String?);
    if (hostRejection != null) return hostRejection;

    // --- Transport rules. ---
    if (request.method != 'POST') {
      // Stateless server: no SSE (GET) and no session teardown (DELETE).
      return _httpError(405, 'method_not_allowed',
          'the MCP endpoint answers POST only (stateless Streamable HTTP)');
    }
    final contentType = request.headers['content-type'] ?? '';
    if (!contentType.toLowerCase().startsWith('application/json')) {
      return _httpError(415, 'unsupported_media_type',
          'content-type must be application/json');
    }
    final protocolHeader = request.headers['mcp-protocol-version'];
    if (protocolHeader != null &&
        !kSupportedProtocolVersions.contains(protocolHeader)) {
      return _httpError(
          400,
          'unsupported_protocol_version',
          'MCP-Protocol-Version "$protocolHeader" is not supported '
              '(supported: ${kSupportedProtocolVersions.join(", ")})');
    }

    // --- Rate limit (per client IP). ---
    if (!limiter.allow(_clientKey(request))) {
      return Response(429,
          body: jsonEncode(_jsonRpcError(null, _invalidRequest,
              'rate limited: ${limiter.ratePerSecond} requests/second per client')),
          headers: <String, String>{
            'content-type': 'application/json; charset=utf-8',
            'retry-after': '1',
          });
    }

    // --- JSON-RPC envelope. ---
    final raw = await request.readAsString();
    Object? parsed;
    try {
      parsed = raw.trim().isEmpty ? null : jsonDecode(raw);
    } on FormatException {
      return _jsonRpcHttpResponse(_jsonRpcResponse(null,
          error: _jsonRpcErrorObject(
              _parseError, 'request body is not valid JSON')));
    }
    if (parsed is List) {
      return _jsonRpcHttpResponse(_jsonRpcResponse(null,
          error: _jsonRpcErrorObject(
              _invalidRequest, 'batched JSON-RPC requests are not accepted')));
    }
    if (parsed is! Map<String, dynamic> ||
        parsed['jsonrpc'] != '2.0' ||
        parsed['method'] is! String) {
      return _jsonRpcHttpResponse(_jsonRpcResponse(null,
          error: _jsonRpcErrorObject(
              _invalidRequest, 'expected a JSON-RPC 2.0 request object')));
    }

    final method = parsed['method']! as String;
    final id = parsed['id']; // absent ⇒ notification.
    if (!parsed.containsKey('id')) {
      // Notifications get a 202 with no body; unknown ones are ignored.
      return Response(202);
    }
    final requestId = id is String || id is int ? id : null;
    if (id != null && requestId == null) {
      return _jsonRpcHttpResponse(_jsonRpcResponse(null,
          error: _jsonRpcErrorObject(
              _invalidRequest, 'request id must be a string or integer')));
    }

    // --- Methods. ---
    switch (method) {
      case 'initialize':
        final params = parsed['params'];
        final requested =
            params is Map<String, dynamic> ? params['protocolVersion'] : null;
        final negotiated = kSupportedProtocolVersions.contains(requested)
            ? requested! as String
            : kLatestProtocolVersion;
        return _jsonRpcHttpResponse(
            _jsonRpcResponse(requestId, result: <String, dynamic>{
          'protocolVersion': negotiated,
          'capabilities': <String, dynamic>{'tools': <String, dynamic>{}},
          'serverInfo': <String, dynamic>{
            'name': _serverName,
            'version': serverVersion,
          },
          'instructions':
              'Public read-only Lore tools: look up an artifact by md5 '
                  '(lore_get_artifact) and read its remarks '
                  '(lore_get_remarks).',
        }));
      case 'ping':
        return _jsonRpcHttpResponse(
            _jsonRpcResponse(requestId, result: <String, dynamic>{}));
      case 'tools/list':
        return _jsonRpcHttpResponse(_jsonRpcResponse(requestId,
            result: <String, dynamic>{'tools': tools.definitions}));
      case 'tools/call':
        final params = parsed['params'];
        if (params is! Map<String, dynamic> || params['name'] is! String) {
          return _jsonRpcHttpResponse(_jsonRpcResponse(requestId,
              error: _jsonRpcErrorObject(_invalidRequest,
                  'params must be an object with a string "name"')));
        }
        final arguments = params['arguments'] is Map<String, dynamic>
            ? params['arguments']! as Map<String, dynamic>
            : const <String, dynamic>{};
        final result = await tools.call(params['name']! as String, arguments);
        return _jsonRpcHttpResponse(
            _jsonRpcResponse(requestId, result: result));
      default:
        return _jsonRpcHttpResponse(_jsonRpcResponse(requestId,
            error: _jsonRpcErrorObject(
                _methodNotFound, 'unknown method "$method"')));
    }
  };
}

/// The two read tools, exposed as MCP tool definitions + a dispatch.
class _ToolRegistry {
  _ToolRegistry({required this.api});

  final LoreApi api;

  List<Map<String, dynamic>> get definitions => <Map<String, dynamic>>[
        <String, dynamic>{
          'name': 'lore_get_artifact',
          'description':
              'Look up a Lore artifact (file provenance record) by its MD5 '
                  'hash. Returns the artifact id (md5), display name, path '
                  'and sha256 when registered.',
          'inputSchema': <String, dynamic>{
            'type': 'object',
            'properties': <String, dynamic>{
              'md5': <String, dynamic>{
                'type': 'string',
                'description': '32 hexadecimal characters (case-insensitive).',
              },
            },
            'required': <String>['md5'],
          },
        },
        <String, dynamic>{
          'name': 'lore_get_remarks',
          'description':
              'Read the public remark history of a Lore artifact by MD5. '
                  'Returns remarks newest-first: id, text, userId, '
                  'timestamp.',
          'inputSchema': <String, dynamic>{
            'type': 'object',
            'properties': <String, dynamic>{
              'md5': <String, dynamic>{
                'type': 'string',
                'description': '32 hexadecimal characters (case-insensitive).',
              },
            },
            'required': <String>['md5'],
          },
        },
      ];

  /// Tool-level outcomes are RESULTS (`content` + `isError`), never
  /// JSON-RPC errors — that is how tool failures reach the model.
  Future<Map<String, dynamic>> call(
    final String name,
    final Map<String, dynamic> arguments,
  ) async {
    if (name != 'lore_get_artifact' && name != 'lore_get_remarks') {
      return _toolError('unknown tool "$name"');
    }
    final md5 = arguments['md5'];
    if (md5 is! String || !isValidMd5(md5)) {
      return _toolError('md5 must be 32 hexadecimal characters');
    }
    final md5sum = md5.toLowerCase();
    try {
      if (name == 'lore_get_artifact') {
        final artifact = await api.loadArtifact(md5sum);
        if (artifact == null) {
          return _toolError('artifact $md5sum is not registered with Lore');
        }
        return _toolResult(artifact.toJson());
      }
      final remarks = await api.loadRemarks(md5sum);
      return _toolResult(<String, dynamic>{
        'remarks': remarks.map((final r) => r.toJson()).toList(),
      });
    } on LoreApiException catch (e) {
      return _toolError('Lore backend request failed (${e.statusCode})');
    }
  }

  static Map<String, dynamic> _toolResult(final Object json) =>
      <String, dynamic>{
        'content': <Map<String, dynamic>>[
          <String, dynamic>{'type': 'text', 'text': jsonEncode(json)},
        ],
        'isError': false,
      };

  static Map<String, dynamic> _toolError(final String message) =>
      <String, dynamic>{
        'content': <Map<String, dynamic>>[
          <String, dynamic>{'type': 'text', 'text': message},
        ],
        'isError': true,
      };
}

// ------------------------------------------------------------------ plumbing

/// `Host` must be one of [allowedHosts] (port-insensitive) or a loopback
/// name; `Origin`, when present, must name an allowed host too. Guards the
/// endpoint against DNS rebinding now that it returns data.
Response? _checkHost(final Request request, final Set<String> allowedHosts,
    final String? requestId) {
  bool allowed(final String hostWithPort) {
    final host = hostWithPort
        .replaceFirst(RegExp(r'^\['), '')
        .split(RegExp(r'\]?:'))
        .first
        .toLowerCase();
    return host == 'localhost' ||
        host == '127.0.0.1' ||
        host == '::1' ||
        allowedHosts.map((final h) => h.toLowerCase()).contains(host);
  }

  // shelf_io always sets the Host header; fall back to the requested URI so
  // in-process (test) Requests behave like real ones.
  final host = request.headers['host'] ?? request.requestedUri.host;
  if (host.isEmpty || !allowed(host)) {
    return errorResponse(
        403, 'forbidden', 'host not allowed: "$host"', requestId);
  }
  final origin = request.headers['origin'];
  if (origin != null) {
    final uri = Uri.tryParse(origin);
    if (uri == null || !allowed(uri.host)) {
      return errorResponse(
          403, 'forbidden', 'origin not allowed: "$origin"', requestId);
    }
  }
  return null;
}

String _clientKey(final Request request) {
  final forwarded = request.headers['x-forwarded-for'];
  if (forwarded != null && forwarded.trim().isNotEmpty) {
    return forwarded.split(',').first.trim();
  }
  // Direct dart:io serving (shelf_io) exposes the connection here; behind
  // Cloud Run the X-Forwarded-For branch above always wins.
  final info = request.context['shelf.io.connection_info'];
  if (info != null) {
    final address = (info as dynamic).remoteAddress;
    if (address != null) return (address as dynamic).address as String;
  }
  return 'unknown';
}

Map<String, dynamic> _jsonRpcErrorObject(
        final int code, final String message) =>
    <String, dynamic>{'code': code, 'message': message};

Map<String, dynamic> _jsonRpcError(
        final Object? id, final int code, final String message) =>
    <String, dynamic>{
      'jsonrpc': '2.0',
      'id': id,
      'error': _jsonRpcErrorObject(code, message),
    };

Map<String, dynamic> _jsonRpcResponse(final Object? id,
        {final Object? result, final Map<String, dynamic>? error}) =>
    <String, dynamic>{
      'jsonrpc': '2.0',
      'id': id,
      if (error != null)
        'error': error
      else
        'result': result ?? <String, dynamic>{},
    };

Response _jsonRpcHttpResponse(final Map<String, dynamic> body) => Response.ok(
      jsonEncode(body),
      headers: <String, String>{
        'content-type': 'application/json; charset=utf-8',
      },
    );

Response _httpError(
        final int status, final String code, final String message) =>
    Response(
      status,
      body: jsonEncode(<String, dynamic>{
        'error': <String, dynamic>{'code': code, 'message': message},
      }),
      headers: <String, String>{
        'content-type': 'application/json; charset=utf-8',
      },
    );
