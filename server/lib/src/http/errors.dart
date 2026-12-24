import 'dart:convert';

import 'package:shelf/shelf.dart';

/// Context keys shared across the middleware chain.
const String requestIdContextKey = 'requestId';
const String verifiedTokenContextKey = 'auth';

/// The single JSON error envelope for every non-2xx server response
/// (docs/openapi.yaml `#/components/schemas/Error`):
///
/// ```json
/// {"error": {"code": "not_found", "message": "…", "requestId": "…"}}
/// ```
Response errorResponse(
  final int status,
  final String code,
  final String message,
  final String? requestId,
) {
  final body = <String, dynamic>{
    'error': <String, dynamic>{
      'code': code,
      'message': message,
      if (requestId != null) 'requestId': requestId,
    },
  };
  return Response(
    status,
    body: jsonEncode(body),
    headers: <String, String>{
      'content-type': 'application/json; charset=utf-8',
      if (requestId != null) 'x-request-id': requestId,
    },
  );
}

Response jsonResponse(final Object? body, {final int status = 200}) => Response(
      status,
      body: jsonEncode(body),
      headers: <String, String>{
        'content-type': 'application/json; charset=utf-8',
      },
    );

String? requestIdOf(final Request request) =>
    request.context[requestIdContextKey] as String?;
