import 'package:shelf/shelf.dart';

import '../http/errors.dart';
import 'token_verifier.dart';

/// Requires a valid `Authorization: Bearer <Firebase ID token>` and binds the
/// verified token into the request context ([verifiedTokenContextKey]).
///
/// Mounted on MUTATING routes only for v1 — reads are public. Handlers
/// downstream MUST take the acting userId from the context, never the body.
Middleware requireAuth(final TokenVerifier verifier) =>
    (final Handler inner) => (final Request request) async {
          final requestId = requestIdOf(request);
          final header = request.headers['authorization'];
          if (header == null || !header.toLowerCase().startsWith('bearer ')) {
            return errorResponse(
              401,
              'missing_token',
              'Authorization: Bearer <Firebase ID token> is required.',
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
