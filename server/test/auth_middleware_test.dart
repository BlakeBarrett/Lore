import 'package:lore_server/lore_server.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

import 'test_auth.dart';

void main() {
  final verifier = FakeTokenVerifier.forUsers(<String>['alice']);
  final handler = const Pipeline()
      .addMiddleware(requestId())
      .addMiddleware(requireAuth(verifier))
      .addHandler((final Request request) {
    final token = verifiedTokenOf(request);
    return Response.ok('hello ${token.userId}');
  });

  Future<Response> call({final String? authorization}) async => handler(Request(
        'GET',
        Uri.parse('http://localhost/secret'),
        headers: <String, String>{
          if (authorization != null) 'authorization': authorization,
        },
      ));

  test('accepts a valid bearer token (scheme is case-insensitive)', () async {
    expect((await call(authorization: 'Bearer good-alice')).statusCode, 200);
    expect((await call(authorization: 'bearer good-alice')).statusCode, 200);
  });

  test('missing header → 401 missing_token envelope', () async {
    final response = await call();
    expect(response.statusCode, 401);
    final body = await response.readAsString();
    expect(body, contains('missing_token'));
  });

  test('wrong scheme → 401', () async {
    final response = await call(authorization: 'Basic good-alice');
    expect(response.statusCode, 401);
  });

  test('invalid token → 401 invalid_token, message from the verifier',
      () async {
    final response = await call(authorization: 'Bearer nope');
    expect(response.statusCode, 401);
    expect(await response.readAsString(), contains('invalid_token'));
  });

  test('verifier AuthException status is honoured (503 unconfigured)',
      () async {
    final h = const Pipeline()
        .addMiddleware(requestId())
        .addMiddleware(requireAuth(const UnconfiguredTokenVerifier()))
        .addHandler((final Request request) => Response.ok('unreachable'));
    final response = await h(Request(
        'GET', Uri.parse('http://localhost/secret'),
        headers: <String, String>{'authorization': 'Bearer x'}));
    expect(response.statusCode, 503);
    expect(await response.readAsString(), contains('auth_unconfigured'));
  });
}
