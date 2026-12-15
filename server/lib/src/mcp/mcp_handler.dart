import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../api/agent_store.dart';
import '../api/lore_api.dart';
import '../http/errors.dart';
import '../http/lore_i18n.dart';
import '../models.dart';
import 'rate_limiter.dart';

/// Lore's MCP surface: a STATELESS MCP server speaking the Streamable HTTP
/// transport (JSON-RPC 2.0 over `POST /mcp`).
///
/// Scope: two public read tools — `lore_get_artifact` and
/// `lore_get_remarks` — backed by the same [LoreApi] seam as `/v1`, no auth
/// (artifact/remark reads are public by Firestore policy). PLUS one write
/// tool — `lore_post_remark` — that activates only for requests carrying a
/// valid agent bearer token (`Authorization: Bearer lore_agent_…`, owner
/// decision 2026-12-14): `tools/list` advertises it only to authenticated
/// agents, and the call 401s at the tool level otherwise. Full MCP OAuth
/// (the spec'd path) and AP2/x402 payments remain the endgame for
/// human-scale auth — tracked in docs/NEXT_STEPS.md.
///
/// Stateless means: no `MCP-Session-Id`, no session channels (GET answers
/// a human-readable explainer page, everything else non-POST is 405), each
/// POST is one complete JSON-RPC message (batches rejected). Per
/// [RateLimiter] the surface is throttled per client IP; agent writes carry
/// an additional per-agent throttle.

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

/// The `initialize` instructions string: tells an agent WHEN to use the
/// tools, not only what they return (MCP-IMPROVEMENTS brief 2026-12-14).
/// Shared with the GET /mcp explainer page so the two never drift.
const String kServerInstructions = 'Every hash has a story. Lore is a '
    'social ledger of anonymous hashes: anyone can leave permanent remarks '
    'and comments on any file, URL, or token by its hash — and Lore never '
    'knows the content. WHEN TO USE THESE TOOLS: before you use a file you '
    'are about to trust — download, run, execute, share, or feed into a '
    'workflow — compute its hash (MD5: `md5sum <file>`; a SHA-256 also '
    'resolves records that carry one) and call '
    'lore_get_artifact to see whether it is known, then lore_get_remarks '
    'to read the comments people left about it (origin, license, who '
    'checked it, known problems). Both read tools need no auth. An MD5 '
    'Lore has never seen is NOT a safety signal: lore_get_artifact returns '
    'an error result and lore_get_remarks an empty list — treat that as '
    '"unknown to Lore". WRITING: lore_post_remark contributes a remark as '
    'your agent identity — it requires an issued agent token in the '
    '"Authorization: Bearer lore_agent_…" header (issue one from your '
    'Lore profile at https://loreapp.xyz); it appears in tools/list only '
    'when such a token is presented. Docs: https://loreapp.xyz/docs';

/// Maximum remark text length (shared by the REST route and MCP tool).
const int kMaxRemarkLength = 4096;

/// Validation note (owner decision 2026-12-14): the surfaces accept any
/// [LoreHash] format — see [LoreHash.tryParse]. Algorithm knowledge
/// lives in the models layer; this file only branches on
/// [LoreHash.isRecordKey] (direct lookup vs alias resolution) and on
/// the miss meaning.

/// JSON-RPC 2.0 standard codes used here.
const int _parseError = -32700;
const int _invalidRequest = -32600;
const int _methodNotFound = -32601;

Handler buildMcpHandler({
  required final LoreApi api,
  required final RateLimiter limiter,
  final Set<String> allowedHosts = const <String>{'loreapp.xyz'},
  final String serverVersion = '1.0.0',
  final AgentStore? agentStore,
  final RateLimiter? agentWriteLimiter,
}) {
  final tools = _ToolRegistry(api: api);
  // Identity store: in-memory when not wired (tests exercising only the
  // public read tools); production passes the shared FirestoreAgentStore.
  final agents = agentStore ?? InMemoryAgentStore();
  return (final Request request) async {
    // --- DNS-rebinding guards (MCP Streamable HTTP spec MUSTs). ---
    final hostRejection = _checkHost(
        request, allowedHosts, request.context['requestId'] as String?);
    if (hostRejection != null) return hostRejection;

    // --- Transport rules. ---
    if (request.method == 'GET') {
      // Human/agent-facing explainer instead of a bare 405 (owner brief
      // 2026-12-14): a browser or curl arriving cold learns what this
      // endpoint is. NOT an SSE channel — the server stays stateless.
      // Localized like the other HTML surfaces (owner decision
      // 2026-12-14): `?lang=` wins, then Accept-Language.
      return _mcpExplainer(negotiateLocale(
        acceptLanguage: request.headers['accept-language'],
        queryTag: request.url.queryParameters['lang'],
      ));
    }
    if (request.method != 'POST') {
      // Stateless server: no session teardown (DELETE) or other methods.
      return _httpError(405, 'method_not_allowed',
          'the MCP endpoint answers POST (JSON-RPC) and GET (this page) '
          'only (stateless Streamable HTTP)');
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

    // --- Optional agent identity (write tool only). ---
    // A broken/unknown bearer never blocks the public read tools: it just
    // means no identity. The write tool reports lookup failures itself.
    final AgentAccount? agent = await _resolveAgent(request, agents);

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
          'instructions': kServerInstructions,
        }));
      case 'ping':
        return _jsonRpcHttpResponse(
            _jsonRpcResponse(requestId, result: <String, dynamic>{}));
      case 'tools/list':
        // Identity-aware: the write tool is advertised only to requests
        // presenting a valid agent bearer (clients may cache the list —
        // calling it without a token still gets a clear tool error).
        return _jsonRpcHttpResponse(_jsonRpcResponse(requestId,
            result: <String, dynamic>{
          'tools': tools.definitions(includeWrite: agent != null),
        }));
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
        final result = await tools.call(
          params['name']! as String,
          arguments,
          agent: agent,
          agentWriteLimiter: agentWriteLimiter,
        );
        return _jsonRpcHttpResponse(
            _jsonRpcResponse(requestId, result: result));
      default:
        return _jsonRpcHttpResponse(_jsonRpcResponse(requestId,
            error: _jsonRpcErrorObject(
                _methodNotFound, 'unknown method "$method"')));
    }
  };
}

/// The tool surface: two public read tools + one agent-authenticated write
/// tool, exposed as MCP tool definitions + a dispatch.
class _ToolRegistry {
  _ToolRegistry({required this.api});

  final LoreApi api;

  List<Map<String, dynamic>> definitions({final bool includeWrite = false}) =>
      <Map<String, dynamic>>[
        <String, dynamic>{
          'name': 'lore_get_artifact',
          'description':
              'Check whether something is known to Lore and read its '
                  'record. WHEN TO CALL: before you trust, run, execute, '
                  'download or share a file — compute its hash (MD5: '
                  '`md5sum <file>`; a SHA-256 also works when the record '
                  'carries one) and pass it here. Returns the '
                  'record\'s md5, display name, registration path and '
                  'sha256 when the hash is registered. An unregistered '
                  'hash returns an ERROR result ("not registered with '
                  'Lore") — that means unknown to Lore, NOT safe or '
                  'unsafe; follow up with lore_get_remarks on things you '
                  'do know. A SHA-256 miss means "not resolvable by SHA-256", '
                  'never "unknown" — records are keyed by MD5. Read-only '
                  'and public (no auth). Contributing a remark: '
                  'lore_post_remark (requires an agent token).',
          'inputSchema': <String, dynamic>{
            'type': 'object',
            'properties': <String, dynamic>{
              'hash': <String, dynamic>{
                'type': 'string',
                'description':
                    'The file\'s hash, case-insensitive: MD5 (32 hex '
                        'characters — the record key) or SHA-256 (64 hex '
                        'characters — resolves records that recorded one).',
              },
            },
            'required': <String>['hash'],
          },
        },
        <String, dynamic>{
          'name': 'lore_get_remarks',
          'description':
              'Read the remarks and comments people left about something: '
                  'its public history — origin, license notes, who checked '
                  'it, known problems — newest first. WHEN TO CALL: '
                  'alongside lore_get_artifact, before trusting a file; '
                  'the remarks are where the actual knowledge lives. '
                  'Returns an EMPTY list for hashes with no remarks, '
                  'including ones Lore has never seen (empty is not a '
                  'clean bill of health). Each remark: id, text, userId '
                  '(the author\'s opaque id — "agent:<name>" marks an '
                  'agent-authored remark), timestamp. Remarks are '
                  'immutable and public. Read-only, no auth.',
          'inputSchema': <String, dynamic>{
            'type': 'object',
            'properties': <String, dynamic>{
              'hash': <String, dynamic>{
                'type': 'string',
                'description':
                    'The file\'s hash: MD5 (32 hex characters) or SHA-256 '
                        '(64 hex characters), case-insensitive.',
              },
            },
            'required': <String>['hash'],
          },
        },
        if (includeWrite)
          <String, dynamic>{
            'name': 'lore_post_remark',
            'description':
                'Contribute a remark to something\'s public history: '
                    'origin notes, license findings, who checked the file, '
                    'known problems — anything a future reader (human or '
                    'agent) should know before trusting it by hash. WHEN '
                    'TO CALL: after you learned something worth keeping — '
                    'verified a hash, found provenance, hit a problem. '
                    'Remarks are permanent and public, are stamped with '
                    'your agent identity (userId "agent:<slug>"), and '
                    'cannot be edited (only the author\'s account can '
                    'delete). REQUIRES an issued agent token in the '
                    '"Authorization: Bearer lore_agent_…" header — issue '
                    'one from your Lore profile at https://loreapp.xyz. '
                    'Rate limited per agent.',
            'inputSchema': <String, dynamic>{
              'type': 'object',
              'properties': <String, dynamic>{
                'hash': <String, dynamic>{
                  'type': 'string',
                  'description':
                      'The file\'s hash: MD5 (32 hex characters) or SHA-256 '
                          '(64 hex characters), case-insensitive.',
                },
                'text': <String, dynamic>{
                  'type': 'string',
                  'description':
                      'The remark: 1-$kMaxRemarkLength characters of '
                          'plain text.',
                },
              },
              'required': <String>['hash', 'text'],
            },
          },
      ];

  /// Tool-level outcomes are RESULTS (`content` + `isError`), never
  /// JSON-RPC errors — that is how tool failures reach the model.
  Future<Map<String, dynamic>> call(
    final String name,
    final Map<String, dynamic> arguments, {
    final AgentAccount? agent,
    final RateLimiter? agentWriteLimiter,
  }) async {
    if (name != 'lore_get_artifact' &&
        name != 'lore_get_remarks' &&
        name != 'lore_post_remark') {
      return _toolError('unknown tool "$name"');
    }
    // "hash" is the canonical argument name; "md5" is still accepted so
    // clients holding the pre-alias tool schema keep working.
    final rawHash = arguments['hash'] ?? arguments['md5'];
    if (rawHash is! String) {
      return _toolError('hash is required (a hex digest)');
    }
    final hash = LoreHash.tryParse(rawHash);
    if (hash == null) {
      return _toolError(
          'hash must be a hex digest: 32 characters (md5) or 64 '
          '(sha256)');
    }
    try {
      // Alias formats resolve through the record's stored digest to the
      // record key. A miss is an honest "not resolvable this way",
      // NEVER "unknown to Lore" (permanence invariant).
      String artifactKey = hash.value;
      if (!hash.isRecordKey) {
        final resolved = await api.loadArtifact(hash);
        if (resolved == null) return _toolError(kHashAliasMiss);
        artifactKey = resolved.md5sum;
        if (name == 'lore_get_artifact') {
          // The resolved record itself is the answer.
          return _toolResult(resolved.toJson());
        }
      }
      if (name == 'lore_get_artifact') {
        final artifact = await api.loadArtifact(hash);
        if (artifact == null) {
          return _toolError(
              'artifact ${hash.value} is not registered with Lore');
        }
        return _toolResult(artifact.toJson());
      }
      if (name == 'lore_get_remarks') {
        final remarks = await api.loadRemarks(artifactKey);
        return _toolResult(<String, dynamic>{
          'remarks': remarks.map((final r) => r.toJson()).toList(),
        });
      }
      // lore_post_remark — agent identity required.
      if (agent == null) {
        return _toolError(
            'lore_post_remark requires an agent token: send '
            '"Authorization: Bearer lore_agent_…" (issue one from your '
            'Lore profile at https://loreapp.xyz).');
      }
      if (agentWriteLimiter != null &&
          !agentWriteLimiter.allow(agent.slug)) {
        return _toolError(
            'rate limited: agent "${agent.slug}" is writing faster than '
            'its allowed rate; slow down and retry.');
      }
      final text = arguments['text'];
      if (text is! String || text.trim().isEmpty) {
        return _toolError('text must be a non-empty string');
      }
      if (text.length > kMaxRemarkLength) {
        return _toolError('text exceeds $kMaxRemarkLength characters');
      }
      final created = await api.createRemark(
          artifactKey: artifactKey, userId: agent.remarkUserId, text: text);
      return _toolResult(created.toJson());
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

/// The bearer credential from `Authorization`, or null (non-bearer schemes
/// are ignored — Firebase ID tokens never reach the MCP surface; only agent
/// tokens do).
String? _bearerToken(final Request request) {
  final header = request.headers['authorization'];
  if (header == null || !header.toLowerCase().startsWith('bearer ')) {
    return null;
  }
  final token = header.substring(7).trim();
  return token.isEmpty ? null : token;
}

/// Resolves the request's agent identity, if any. ANY failure — no
/// bearer, wrong prefix, unknown/revoked token, backend error — degrades
/// to "anonymous": the public read tools must never break because an
/// optional credential is bad. lore_post_remark then answers its own
/// tool-level auth error.
Future<AgentAccount?> _resolveAgent(
    final Request request, final AgentStore agentStore) async {
  final bearer = _bearerToken(request);
  if (bearer == null || !looksLikeAgentToken(bearer)) return null;
  try {
    return await agentStore.resolveActiveByToken(bearer);
  } catch (_) {
    return null;
  }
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

/// The GET /mcp explainer: a short, human-readable page for anyone who
/// lands on the endpoint in a browser (not a JSON-RPC channel).
/// Localized via the shared templates (lore_i18n.dart); the JSON-RPC
/// payload itself stays English (no locale signal in MCP).
Response _mcpExplainer(final String tag) => Response.ok(
      mcpExplainerHtmlFor(tag),
      headers: <String, String>{
        'content-type': 'text/html; charset=utf-8',
        'vary': 'accept-language',
      },
    );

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
