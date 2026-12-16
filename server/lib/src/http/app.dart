import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';
import 'package:shelf_static/shelf_static.dart';

import '../api/agent_store.dart';
import '../api/lore_api.dart';
import '../auth/auth_middleware.dart';
import '../auth/token_verifier.dart';
import '../mcp/mcp_handler.dart';
import '../models.dart';
import '../mcp/rate_limiter.dart';
import 'errors.dart';
import 'lore_i18n.dart';
import 'middleware.dart';
import 'public_surface.dart';

/// Full assembled handler: request-id → logging → (/v1 + /health + /ready
/// router | static SPA). Extracted from `bin/server.dart` so tests drive
/// the whole stack in-process (no sockets, no credentials).
Handler buildLoreServer({
  required final LoreApi api,
  required final TokenVerifier tokenVerifier,
  final String? staticDir,
  final Logger? logger,
  final Set<String> mcpAllowedHosts = const <String>{'loreapp.xyz'},
  final Set<String>? allowedUids,
  final AgentStore? agentStore,
}) {
  final log = logger ?? Logger('lore_server');
  // Agent identity store: in-memory when not wired (dev/tests without a
  // Firestore backend). Production (bin/server.dart) passes a
  // FirestoreAgentStore whenever the data API is Firestore-backed.
  final agents = agentStore ?? InMemoryAgentStore();
  // Per-agent write throttle (owner decision 2026-12-14): 1 write/second
  // sustained, burst 5 — per instance, like the MCP IP limiter.
  final agentWriteLimiter = RateLimiter(ratePerSecond: 1, burstCapacity: 5);
  final router = _buildRouter(
      api: api,
      tokenVerifier: tokenVerifier,
      mcpAllowedHosts: mcpAllowedHosts,
      allowedUids: allowedUids,
      agentStore: agents,
      agentWriteLimiter: agentWriteLimiter);
  // Dev-only uid gate on the DATA surface (/v1, /mcp); /health and /ready
  // stay open (liveness probes must never need a token), and null
  // (prod) leaves dispatch exactly as it was.
  final Middleware? dataGate = allowedUids == null
      ? null
      : requireAllowedUid(tokenVerifier, allowedUids);

  final staticHandler = _staticHandler(staticDir, log);

  // Explicit path dispatch — NOT a Cascade: Cascade falls through on ANY 404,
  // which would silently turn deliberate API 404/JSON errors into the SPA
  // index page. API paths (/v1, /health, /ready, /mcp) answer finally; only
  // everything else may serve the web bundle.
  Future<Response> dispatch(final Request request) async {
    final path = '/${request.url.path}';
    // "Answers finally": API paths AND the self-explaining public surface
    // (/docs, /llms.txt, /.well-known/mcp.json) never fall through to the
    // SPA — a cold visitor or agent must get the real page, not the app
    // shell (MCP-IMPROVEMENTS brief 2026-12-14).
    final isApi = path == '/health' ||
        path == '/ready' ||
        path == '/mcp' ||
        path == '/docs' ||
        path == '/docs/' ||
        path == '/llms.txt' ||
        path == '/privacy' ||
        path == '/privacy/' ||
        path == '/.well-known/mcp.json' ||
        path == '/.well-known/security.txt' ||
        path.startsWith('/v1/');
    // Legacy deep-link shape: /artifact/<md5> -> /<md5> (owner decision
    // 2026-12-13: the segment is suppressed). 301 keeps links shared while
    // the old shape was live permanent, even without JS.
    final String? legacy = _legacyArtifactRedirect(path);
    if (legacy != null) return Response.movedPermanently(legacy);
    // Owner brief 2026-12-16: ROOT IS THE LANDING. The app shell (with
    // its prerendered landing) used to answer `/`, but Flutter booted
    // and retired the landing within a second — owners saw "nothing
    // different" in Safari. `/` now answers the server-rendered
    // landing page (with the client-side file-drop flow); the app
    // lives behind /app and the /<md5> deep links. /index.html 301s to
    // `/` so the shell URL never masquerades as the canonical home.
    if (path == '/') return landingPage(request);
    if (path == '/index.html') return Response.movedPermanently('/');
    if (!isApi && staticHandler != null) return staticHandler(request);
    if (!isApi && staticDir != null) {
      // Dev fallback: build dir configured but absent. `/` already answered
      // the landing above (it needs no build), so anything left here is an
      // app-shell URL (deep link, /app) — point the developer at the build.
      return Response(
        503,
        body: 'No web build in "$staticDir".\n'
            'Run `flutter build web` in the repo root, then restart with '
            'STATIC_DIR pointing at build/web (the default in Docker).',
        headers: <String, String>{
          'content-type': 'text/plain; charset=utf-8'
        },
      );
    }
    // /v1/gate is deliberately OUTSIDE the data gate: the web client's lock
    // screen must be able to ask "are we locked, and who is allowed?" before
    // anyone holds a token. It discloses nothing secret (uids already appear
    // in the public userId field of every remark).
    // ALL of /mcp is exempt from the dev gate (owner decision 2026-12-14,
    // agent-endpoint testing): the MCP surface carries its own auth —
    // reads are public by Firestore policy (GET answers the static
    // explainer; JSON-RPC reads hit the same public data), and writes go
    // through issued AGENT TOKENS the gate knows nothing about. Gating
    // /mcp on a Blake-uid Firebase token would 401 every external agent
    // (Copilot, Hermes, …) — exactly the clients the surface exists for.
    // /v1 stays gated: it is the app's human API.
    final isDataApi = path.startsWith('/v1/') && path != '/v1/gate';
    if (dataGate != null && isDataApi) return dataGate(router.call)(request);
    return router.call(request);
  }

  return const Pipeline()
      .addMiddleware(requestId())
      .addMiddleware(requestLogger(log))
      .addHandler(dispatch);
}

/// Convenience: bind [handler] on `0.0.0.0:$port` (Cloud Run sends PORT).
Future<HttpServer> serveLoreServer({
  required final Handler handler,
  required final int port,
}) =>
    shelf_io.serve(handler, '0.0.0.0', port);

Router _buildRouter({
  required final LoreApi api,
  required final TokenVerifier tokenVerifier,
  required final Set<String> mcpAllowedHosts,
  required final Set<String>? allowedUids,
  required final AgentStore agentStore,
  required final RateLimiter agentWriteLimiter,
}) {
  final router = Router(
    notFoundHandler: (final Request request) => errorResponse(404, 'not_found',
        'no route for ${request.requestedUri.path}', requestIdOf(request)),
  );

  // ---------------------------------------------------------- health/ready
  router.get(
      '/health',
      (final Request request) => jsonResponse(<String, dynamic>{
            'status': 'ok',
            'service': 'lore_server',
          }));

  router.get('/ready', (final Request request) async {
    final problem = await api.readinessProblem();
    if (problem != null) {
      return errorResponse(503, 'not_ready', problem, requestIdOf(request));
    }
    return jsonResponse(<String, dynamic>{'status': 'ready'});
  });

  // ------------------------------------------------- public self-description
  // Server-rendered so they work without JavaScript and stay in the same
  // codebase as the behaviour they describe (see public_surface.dart).
  router.get('/docs', docsPage);
  router.get('/docs/', docsPage);
  router.get('/llms.txt', llmsTxt);
  router.get('/privacy', privacyPage);
  router.get('/privacy/', privacyPage);
  router.get('/.well-known/mcp.json', mcpWellKnown);
  router.get('/.well-known/security.txt', securityTxt);

  // ------------------------------------------------------------- v1/gate
  // Deployment gate info for the web client's lock screen (owner decision
  // 2026-12-13: dev deployments show only a Google sign-in screen until an
  // allowlisted uid signs in). Ungated by design; `locked` mirrors whether
  // the server-side uid gate is active, and the allowlist rides along so the
  // client can tell "sign in" from "wrong account" before any token exists.
  router.get('/v1/gate', (final Request request) {
    final uids = (allowedUids?.toList() ?? <String>[])..sort();
    return jsonResponse(<String, dynamic>{
      'locked': allowedUids != null && allowedUids.isNotEmpty,
      'allowlistUids': uids,
    });
  });

  // ------------------------------------------------------------------ v1
  // <hash> accepts every [LoreHash] format (owner decision 2026-12-14):
  // record-key digests look the record up directly; alias formats
  // resolve through the record's stored digest. An alias miss answers
  // 404 with the alias explanation, never a bare "unknown"
  // (permanence invariant). The URL shape is unchanged — the segment is
  // just "the hash".
  router.get('/v1/artifacts/<hash>', (final Request request) async {
    final parsed = _parseHashParam(request, 'hash');
    if (parsed == null) {
      return errorResponse(400, 'invalid_argument', _invalidHashMessage,
          requestIdOf(request));
    }
    return _guard(requestIdOf(request), () async {
      final artifact = await api.loadArtifact(parsed);
      if (artifact == null) {
        return errorResponse(
            404,
            'not_found',
            parsed.isRecordKey
                ? 'artifact ${parsed.value} not found'
                : kHashAliasMiss,
            requestIdOf(request));
      }
      return jsonResponse(artifact.toJson());
    });
  });

  router.get('/v1/artifacts/<hash>/remarks',
      (final Request request) async {
    final parsed = _parseHashParam(request, 'hash');
    if (parsed == null) {
      return errorResponse(400, 'invalid_argument', _invalidHashMessage,
          requestIdOf(request));
    }
    return _guard(requestIdOf(request), () async {
      // Alias formats resolve to the record key first. A record-key hash
      // with no record answers an EMPTY list by design (empty is not a
      // clean bill of health — the tool/docs copy says so).
      var artifactKey = parsed.value;
      if (!parsed.isRecordKey) {
        final resolved = await api.loadArtifact(parsed);
        if (resolved == null) {
          return errorResponse(
              404, 'not_found', kHashAliasMiss, requestIdOf(request));
        }
        artifactKey = resolved.md5sum;
      }
      final remarks = await api.loadRemarks(artifactKey);
      return jsonResponse(<String, dynamic>{
        'remarks': remarks.map((final r) => r.toJson()).toList(),
      });
    });
  });

  // Mutations require a verified credential; userId comes from the
  // verified identity (Firebase token sub, or agent:<slug> for an issued
  // agent token) — a userId field in the body is ignored, never trusted.
  final auth = requireAuth(tokenVerifier);
  final writer = requireWriter(agentStore, tokenVerifier,
      agentWriteLimiter: agentWriteLimiter);

  router.post(
    '/v1/artifacts/<hash>/remarks',
    writer.addHandler((final Request request) async {
      final parsed = _parseHashParam(request, 'hash');
      if (parsed == null) {
        return errorResponse(400, 'invalid_argument', _invalidHashMessage,
            requestIdOf(request));
      }
      final body = await _readJsonBody(request);
      if (body is! Map<String, dynamic>) {
        return errorResponse(400, 'invalid_argument',
            'body must be a JSON object', requestIdOf(request));
      }
      final text = body['text'];
      if (text is! String || text.trim().isEmpty) {
        return errorResponse(400, 'invalid_argument',
            'text must be a non-empty string', requestIdOf(request));
      }
      if (text.length > kMaxRemarkLength) {
        return errorResponse(400, 'invalid_argument',
            'text exceeds $kMaxRemarkLength characters', requestIdOf(request));
      }
      // The acting identity was bound by requireWriter — never a body field.
      final userId = writerIdentityOf(request).userId;
      return _guard(requestIdOf(request), () async {
        // Alias formats resolve to the record key: remarks always land
        // on the artifact's own key.
        var artifactKey = parsed.value;
        if (!parsed.isRecordKey) {
          final resolved = await api.loadArtifact(parsed);
          if (resolved == null) {
            return errorResponse(
                404, 'not_found', kHashAliasMiss, requestIdOf(request));
          }
          artifactKey = resolved.md5sum;
        }
        final created = await api.createRemark(
            artifactKey: artifactKey, userId: userId, text: text);
        return jsonResponse(created.toJson(), status: 201);
      });
    }),
  );

  router.delete(
    '/v1/remarks/<id>',
    auth.addHandler((final Request request) async {
      final id = pathParam(request, 'id');
      if (!_isRemarkId(id)) {
        return errorResponse(400, 'invalid_argument',
            'remark id must be 1-64 URL-safe characters', requestIdOf(request));
      }
      final userId = verifiedTokenOf(request).userId;
      return _guard(requestIdOf(request), () async {
        final remark = await api.loadRemark(id);
        if (remark == null) {
          return errorResponse(
              404, 'not_found', 'remark $id not found', requestIdOf(request));
        }
        // Server-side ownership: the token's sub must own the remark.
        if (remark.userId != userId) {
          return errorResponse(
              403,
              'forbidden',
              'remarks may only be deleted by their author',
              requestIdOf(request));
        }
        await api.deleteRemark(id);
        return Response(204);
      });
    }),
  );

  // ------------------------------------------------------- v1/agents
  // Agent-account management (owner decision 2026-12-14). Firebase-ID-token
  // only (agents manage agents is not a thing), scoped to the caller's own
  // uid. Token hashes NEVER appear in a response; a plaintext token is
  // returned exactly once, at creation.
  router.post('/v1/agents', auth.addHandler((final Request request) async {
    final token = verifiedTokenOf(request);
    if (token.isAnonymous) {
      return errorResponse(
          403,
          'forbidden',
          'anonymous sessions cannot issue agent tokens — sign in with a '
          'real account.',
          requestIdOf(request));
    }
    final body = await _readJsonBody(request);
    if (body is! Map<String, dynamic>) {
      return errorResponse(400, 'invalid_argument',
          'body must be a JSON object', requestIdOf(request));
    }
    final displayName = body['displayName'];
    final slug = body['slug'];
    if (displayName is! String || slug is! String) {
      return errorResponse(
          400,
          'invalid_argument',
          'body must carry "displayName" and "slug" strings',
          requestIdOf(request));
    }
    try {
      final issued = await agentStore.createAgent(
          slug: slug.toLowerCase(),
          displayName: displayName,
          ownerUid: token.userId);
      return jsonResponse(<String, dynamic>{
        'agent': issued.agent.toPublicJson(),
        // Shown ONCE — the store keeps only the hash.
        'token': issued.token,
      }, status: 201);
    } on AgentStoreException catch (e) {
      return errorResponse(
          e.statusCode,
          e.statusCode == 409 ? 'conflict' : 'invalid_argument',
          e.message,
          requestIdOf(request));
    }
  }));

  router.get('/v1/agents', auth.addHandler((final Request request) async {
    final userId = verifiedTokenOf(request).userId;
    try {
      final owned = await agentStore.listForOwner(userId);
      return jsonResponse(<String, dynamic>{
        'agents': owned.map((final a) => a.toPublicJson()).toList(),
      });
    } on AgentStoreException catch (e) {
      return errorResponse(e.statusCode, 'agent_store_error', e.message,
          requestIdOf(request));
    }
  }));

  router.post('/v1/agents/<slug>/revoke',
      auth.addHandler((final Request request) async {
    final slug = pathParam(request, 'slug');
    final userId = verifiedTokenOf(request).userId;
    try {
      final revoked = await agentStore.revokeAgent(
          slug: slug, ownerUid: userId);
      return jsonResponse(revoked.toPublicJson());
    } on AgentStoreException catch (e) {
      // 404 doubles as "not yours" — never disclose ownership.
      final code = e.statusCode == 404 ? 'not_found' : 'agent_store_error';
      return errorResponse(e.statusCode, code, e.message, requestIdOf(request));
    }
  }));

  // MCP server (stateless Streamable HTTP): public read tools, plus
  // lore_post_remark for requests carrying a valid agent bearer. Rate
  // limited per client IP; DNS-rebinding host guard inside the handler.
  router.all(
      '/mcp',
      buildMcpHandler(
          api: api,
          limiter: RateLimiter(),
          allowedHosts: mcpAllowedHosts,
          agentStore: agentStore,
          agentWriteLimiter: agentWriteLimiter));

  return router;
}

/// shelf_router path parameter [name] ('' when absent).
String pathParam(final Request request, final String name) {
  final params = request.context['shelf_router/params'];
  if (params is Map && params[name] is String) return params[name]! as String;
  return '';
}

/// Maps backend failures onto the error envelope.
Future<Response> _guard(
    final String? requestId, final Future<Response> Function() body) async {
  try {
    return await body();
  } on LoreApiException catch (e) {
    if (e.statusCode == 404) {
      return errorResponse(404, 'not_found', e.message, requestId);
    }
    if (e.statusCode == 400) {
      return errorResponse(400, 'invalid_argument', e.message, requestId);
    }
    if (e.statusCode == 403) {
      return errorResponse(403, 'forbidden', e.message, requestId);
    }
    return errorResponse(502, 'backend_error',
        'Firestore request failed (${e.statusCode})', requestId);
  }
}

Future<Object?> _readJsonBody(final Request request) async {
  final raw = await request.readAsString();
  if (raw.trim().isEmpty) return null;
  if (raw.length > 64 * 1024) return 'too_large';
  try {
    return jsonDecode(raw);
  } on FormatException {
    return 'bad_json';
  }
}


/// The 400 sent when the path's hash segment is not a [LoreHash].
const String _invalidHashMessage = 'hash must be 32 hexadecimal characters';

/// Parses the hash path segment into a [LoreHash], or null (the caller
/// answers with [_invalidHashMessage]).
LoreHash? _parseHashParam(final Request request, final String name) =>
    LoreHash.tryParse(pathParam(request, name));

bool _isRemarkId(final String value) =>
    RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(value);

/// Serves the Flutter web build from [staticDir] with SPA index fallback;
/// null when the directory does not exist (dev without a build — the
/// Cascade then answers the app shell URL with a dev hint).
///
/// The English landing is prerendered inside `web/index.html` between
/// `<!--LORE-LANDING-START-->` / `<!--LORE-LANDING-END-->` markers so the
/// Firebase-Hosting copy of the bundle keeps a no-JS face. For other
/// locales the server swaps that region for [landingHtmlFor] (owner
/// decision 2026-12-14); marker-less index.html (tests, older builds)
/// passes through untouched.
/// Web-bundle files whose CONTENT changes on every deploy but whose
/// FILENAMES are fixed. This bundle's service worker self-unregisters (it
/// does not cache assets), so nothing revalidates them; without an explicit
/// directive browsers cache them heuristically and keep running the
/// pre-deploy build after a rollout (owner report 2026-12-15: the drawer
/// still showed the old build after a deploy). `no-cache` allows storing
/// but forces revalidation on every load — shelf_static's ETag turns an
/// unchanged file into a cheap 304. Everything else keeps shelf_static's
/// default headers.
const Set<String> _noCacheShellPaths = <String>{
  '', // root serves index.html
  'index.html',
  'main.dart.js',
  'flutter_service_worker.js',
};

Response _noCache(final Response response) => response
    .change(headers: <String, String>{'cache-control': 'no-cache'});

Response _shellCached(final String path, final Response response) =>
    _noCacheShellPaths.contains(path) ? _noCache(response) : response;

Handler? _staticHandler(final String? staticDir, final Logger logger) {
  if (staticDir == null) return null;
  if (!Directory(staticDir).existsSync()) {
    logger.warning('static dir $staticDir does not exist — '
        'serving API only (run `flutter build web` for the app shell)');
    return null;
  }
  final files = createStaticHandler(staticDir, defaultDocument: 'index.html');
  final indexPath = '$staticDir/index.html';
  final localizedCache = <String, String?>{};

  /// index.html with its landing region replaced by the [tag] rendering,
  /// or null when English, the file is missing, or the markers are absent.
  String? localizedIndex(final String tag) {
    if (tag == 'en') return null;
    if (localizedCache.containsKey(tag)) return localizedCache[tag];
    final index = File(indexPath);
    String? result;
    if (index.existsSync()) {
      const startMarker = '<!--LORE-LANDING-START-->';
      const endMarker = '<!--LORE-LANDING-END-->';
      final src = index.readAsStringSync();
      final start = src.indexOf(startMarker);
      final end = src.indexOf(endMarker);
      if (start >= 0 && end >= start + startMarker.length) {
        result = '${src.substring(0, start + startMarker.length)}\n      '
            '${landingHtmlFor(tag)}\n    '
            '${src.substring(end)}';
      }
    }
    localizedCache[tag] = result;
    return result;
  }

  return (final Request request) async {
    if (request.method != 'GET' && request.method != 'HEAD') {
      return Response.notFound('not found');
    }
    final response = await files(request);
    if (response.statusCode != 404 || _looksLikeAsset(request.url.path)) {
      if (request.url.path.isNotEmpty) {
        return _shellCached(request.url.path, response);
      }
      // Root: localize the prerendered landing for non-English visitors.
      final localized = localizedIndex(localeOf(request));
      if (localized == null) return _noCache(response);
      return Response.ok(utf8.encode(localized), headers: <String, String>{
        'content-type': 'text/html; charset=utf-8',
        'vary': 'accept-language',
        'cache-control': 'no-cache',
      });
    }
    // SPA deep link (root `/<md5>` hash, /favorites, …): serve index.html so
    // client-side routing owns the path. The X-Robots-Tag is the content
    // fence (owner decision 2026-12-13): robots may crawl the homepage
    // shell only — deep links are noindex even if a JS-rendering bot
    // reaches them (web/robots.txt is the courtesy layer; this is the rule).
    final localized = localizedIndex(localeOf(request));
    if (localized != null) {
      return Response.ok(utf8.encode(localized), headers: <String, String>{
        'content-type': 'text/html; charset=utf-8',
        'x-robots-tag': 'noindex, nofollow',
        'vary': 'accept-language',
        'cache-control': 'no-cache',
      });
    }
    final index = File(indexPath);
    if (!index.existsSync()) return response;
    return Response.ok(index.readAsBytesSync(), headers: <String, String>{
      'content-type': 'text/html; charset=utf-8',
      'x-robots-tag': 'noindex, nofollow',
      'cache-control': 'no-cache',
    });
  };
}

/// A dotted final path segment is a build asset (main.dart.js, fonts, …);
/// 404ing those is correct — only extensionless routes get the index
/// fallback, so a bad asset URL never masquerades as HTML.
bool _looksLikeAsset(final String path) => path.split('/').last.contains('.');

/// Legacy deep-link shape `/artifact/<32-hex-md5>` (optional trailing
/// slash) → the segment-suppressed `/md5` (owner decision 2026-12-13);
/// null for anything else.
final RegExp _legacyArtifactPath = RegExp(r'^/artifact/([a-fA-F0-9]{32})/?$');

String? _legacyArtifactRedirect(final String path) {
  final RegExpMatch? match = _legacyArtifactPath.firstMatch(path);
  return match == null ? null : '/${match.group(1)!.toLowerCase()}';
}
