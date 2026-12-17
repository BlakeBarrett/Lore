import 'package:shelf/shelf.dart';

import '../api/agent_store.dart';
import '../api/lore_api.dart' show LoreApiException;
import '../http/errors.dart';
import '../mcp/rate_limiter.dart';
import 'token_verifier.dart';

/// Who is performing a mutation: a signed-in human (Firebase ID token) or
/// an issued agent (bearer agent token, owner decision 2026-12-14).
enum WriterKind { human, agent }

/// The acting identity bound into the request context by [requireWriter].
/// [userId] is what writes stamp on a remark: the Firebase uid for humans,
/// `agent:<slug>` for agents.
class WriterIdentity {
  WriterIdentity({
    required this.kind,
    required this.userId,
    this.agentSlug,
    this.agentDisplayName,
  });

  factory WriterIdentity.human(final VerifiedToken token) =>
      WriterIdentity(kind: WriterKind.human, userId: token.userId);

  factory WriterIdentity.agent(final AgentAccount account) => WriterIdentity(
        kind: WriterKind.agent,
        userId: account.remarkUserId,
        agentSlug: account.slug,
        agentDisplayName: account.displayName,
      );

  final WriterKind kind;
  final String userId;
  final String? agentSlug;
  final String? agentDisplayName;

  bool get isAgent => kind == WriterKind.agent;
}

/// Requires a valid `Authorization: Bearer <Firebase ID token>` and binds the
/// verified token into the request context ([verifiedTokenContextKey]).
///
/// Mounted on MUTATING routes only for v1 — reads are public. Handlers
/// downstream MUST take the acting userId from the context, never the body.
Middleware requireAuth(final TokenVerifier verifier) =>
    (final Handler inner) => (final Request request) async {
          final requestId = requestIdOf(request);
          final header = request.headers['authorization'];
          // A present-but-wrong-scheme header must NEVER read as
          // "missing" (LORE-MCP-BUG 2026-12-16: an agent client sent its
          // credential without the Bearer scheme and got missing_token,
          // indistinguishable from sending nothing — undiagnosable).
          if (header == null) {
            return errorResponse(
              401,
              'missing_token',
              'Authorization: Bearer <Firebase ID token> is required.',
              requestId,
            );
          }
          if (!header.toLowerCase().startsWith('bearer ')) {
            return errorResponse(
              401,
              'invalid_token',
              'The Authorization header was received but does not use the '
                  'Bearer scheme. Send: Authorization: Bearer <Firebase ID token>',
              requestId,
            );
          }
          try {
            final verified = await verifier.verify(header.substring(7).trim());
            return await inner(request.change(context: <String, Object>{
              ...request.context,
              verifiedTokenContextKey: verified,
            }));
          } on AuthException catch (e) {
            return errorResponse(e.status, e.code, e.message, requestId);
          }
        };

/// Deployment-level access gate (dev environments): requires a verified
/// Firebase ID token AND that its uid is in [allowedUids]. The edge IAM
/// gate on Cloud Run cannot do interactive browser sign-in (anonymous
/// browsers get an immediate 403 with no redirect — owner observation
/// 2026-12-13), so dev whitelists humans here, in our code, where the
/// shell can stay public. Unset/empty allowlist ⇒ gate absent ⇒ every
/// deployment behaves exactly as before (prod never sets DEV_ALLOWED_UIDS).
Middleware requireAllowedUid(
        final TokenVerifier verifier, final Set<String> allowedUids) =>
    (final Handler inner) =>
        requireAuth(verifier)((final Request request) async {
          final userId = verifiedTokenOf(request).userId;
          if (!allowedUids.contains(userId)) {
            return errorResponse(
              403,
              'forbidden',
              'uid "$userId" is not on this deployment\'s allowlist '
                  '(DEV_ALLOWED_UIDS)',
              requestIdOf(request),
            );
          }
          return inner(request);
        });

/// The verified token bound by [requireAuth]; throws a StateError if a
/// protected route was wired without the middleware (programming error —
/// surfaces as a 500, never as an unauthenticated write).
VerifiedToken verifiedTokenOf(final Request request) {
  final token = request.context[verifiedTokenContextKey];
  if (token is! VerifiedToken) {
    throw StateError('route handled without requireAuth middleware');
  }
  return token;
}

/// Context key holding the [WriterIdentity] bound by [requireWriter].
const String writerIdentityContextKey = 'writer';

/// The acting [WriterIdentity] bound by [requireWriter]; throws a
/// StateError if the route was wired without the middleware.
WriterIdentity writerIdentityOf(final Request request) {
  final identity = request.context[writerIdentityContextKey];
  if (identity is! WriterIdentity) {
    throw StateError('route handled without requireWriter middleware');
  }
  return identity;
}

/// Mutation auth accepting BOTH credential kinds (owner decision
/// 2026-12-14):
///
/// * `Authorization: Bearer lore_agent_…` — an issued agent token,
///   resolved (and cached) through [agentStore]; unknown/revoked tokens
///   are 401. When [agentWriteLimiter] is given, agent writes are also
///   throttled per agent slug.
/// * anything else — a Firebase ID token, verified exactly like
///   [requireAuth].
///
/// The resolved [WriterIdentity] is bound into the request context;
/// handlers take the acting userId from it, never the body.
Middleware requireWriter(
  final AgentStore agentStore,
  final TokenVerifier verifier, {
  final RateLimiter? agentWriteLimiter,
}) =>
    (final Handler inner) => (final Request request) async {
          final requestId = requestIdOf(request);
          final header = request.headers['authorization'];
          // Never conflate "no header" with "wrong scheme" (see
          // requireAuth): the misleading missing_token for a malformed
          // header is exactly what sent the Hermes agent chasing ghosts
          // (LORE-MCP-BUG 2026-12-16).
          if (header == null) {
            return errorResponse(
              401,
              'missing_token',
              'Authorization: Bearer <Firebase ID token | agent token> is '
                  'required.',
              requestId,
            );
          }
          if (!header.toLowerCase().startsWith('bearer ')) {
            return errorResponse(
              401,
              'invalid_token',
              'The Authorization header was received but does not use the '
                  'Bearer scheme. Send: Authorization: Bearer <Firebase ID '
                  'token | lore_agent_… agent token>',
              requestId,
            );
          }
          final bearer = header.substring(7).trim();
          if (looksLikeAgentToken(bearer)) {
            final AgentAccount? account;
            try {
              account = await agentStore.resolveActiveByToken(bearer);
            } on LoreApiException catch (e) {
              return errorResponse(502, 'backend_error',
                  'agent store request failed (${e.statusCode})', requestId);
            } on AgentStoreException catch (e) {
              return errorResponse(
                  e.statusCode, 'agent_store_error', e.message, requestId);
            }
            if (account == null) {
              return errorResponse(
                401,
                'invalid_agent_token',
                'Unknown or revoked agent token.',
                requestId,
              );
            }
            if (agentWriteLimiter != null &&
                !agentWriteLimiter.allow(account.slug)) {
              return errorResponse(
                429,
                'rate_limited',
                'agent "${account.slug}" is writing faster than its allowed '
                    'rate; slow down.',
                requestId,
              );
            }
            return await inner(request.change(context: <String, Object>{
              ...request.context,
              writerIdentityContextKey: WriterIdentity.agent(account),
            }));
          }
          try {
            final verified = await verifier.verify(bearer);
            return await inner(request.change(context: <String, Object>{
              ...request.context,
              verifiedTokenContextKey: verified,
              writerIdentityContextKey: WriterIdentity.human(verified),
            }));
          } on AuthException catch (e) {
            return errorResponse(e.status, e.code, e.message, requestId);
          }
        };
