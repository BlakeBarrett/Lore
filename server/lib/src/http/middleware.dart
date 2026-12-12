import 'dart:math';

import 'package:logging/logging.dart';
import 'package:shelf/shelf.dart';

import 'errors.dart';

/// The correlation header this server generates or echoes.
const String requestIdHeader = 'X-Request-Id';

final Random _random = Random.secure();

/// Generates (or echoes) an `X-Request-Id`, binds it into the request
/// context ([requestIdContextKey]) and copies it onto the response so the
/// envelope, logs, and client all agree on one id.
Middleware requestId() =>
    (final Handler inner) => (final Request request) async {
          final incoming = request.headers[requestIdHeader.toLowerCase()];
          final id = (incoming != null &&
                  incoming.isNotEmpty &&
                  incoming.length <= 128)
              ? incoming
              : _generateRequestId();
          final response = await inner(request.change(context: <String, Object>{
            ...request.context,
            requestIdContextKey: id,
          }));
          return response.headers.containsKey('x-request-id')
              ? response
              : response.change(headers: <String, String>{requestIdHeader: id});
        };

/// One structured-ish line per request:
/// `GET /v1/artifacts/… 200 12ms req=…` at INFO (4xx WARN, 5xx SEVERE).
Middleware requestLogger(final Logger logger) =>
    (final Handler inner) => (final Request request) async {
          final started = DateTime.now();
          Response response;
          try {
            response = await inner(request);
          } on Object {
            logger.severe(
              '${request.method} /${request.url.path} threw '
              '(${DateTime.now().difference(started).inMilliseconds}ms) '
              'req=${requestIdOf(request) ?? '-'}',
            );
            rethrow;
          }
          final ms = DateTime.now().difference(started).inMilliseconds;
          final line = '${request.method} /${request.url.path} '
              '${response.statusCode} ${ms}ms '
              'req=${requestIdOf(request) ?? '-'}';
          if (response.statusCode >= 500) {
            logger.severe(line);
          } else if (response.statusCode >= 400) {
            logger.warning(line);
          } else {
            logger.info(line);
          }
          return response;
        };

String _generateRequestId() {
  const alphabet = 'abcdefghijklmnopqrstuvwxyz0123456789';
  final suffix = String.fromCharCodes(Iterable.generate(
      16, (final _) => alphabet.codeUnitAt(_random.nextInt(alphabet.length))));
  return '${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}-$suffix';
}
