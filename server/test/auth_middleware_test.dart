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

  test(
      'wrong scheme → 401 invalid_token naming the Bearer requirement, '
      'never missing_token', () async {
    // LORE-MCP-BUG 2026-12-16: a client that sent its credential without
    // the Bearer scheme used to get missing_token — identical to sending
    // no header at all — which read as "the server ignored me".
    final response = await call(authorization: 'Basic good-alice');
    expect(response.statusCode, 401);
    final body = await response.readAsString();
    expect(body, contains('invalid_token'));
    expect(body, contains('Bearer scheme'));
    expect(body, isNot(contains('missing_token')));
  });

  test('a bare agent token without the Bearer scheme is invalid_token',
      () async {
    final response = await call(authorization: '${kAgentTokenPrefix}whatever');
    expect(response.statusCode, 401);
    final body = await response.readAsString();
    expect(body, contains('invalid_token'));
    expect(body, contains('Bearer scheme'));
  });

  test('"Bearer" alone (no credential) → 401 missing_token with the honest '
      'empty-credential message, not the wrong-scheme message', () async {
    final response = await call(authorization: 'Bearer');
    expect(response.statusCode, 401);
    final body = await response.readAsString();
    expect(body, contains('missing_token'));
    expect(body, contains('no token followed it'));
    expect(body, isNot(contains('does not use the Bearer scheme')),
        reason: 'the scheme was Bearer; report the missing token, not a wrong scheme');
  });

  test('"bearer  " (trailing blanks, no credential) → same honest message',
      () async {
    final response = await call(authorization: 'bearer  ');
    expect(response.statusCode, 401);
    final body = await response.readAsString();
    expect(body, contains('missing_token'));
    expect(body, contains('no token followed it'));
  });

  test('"Bearer abc" is classified as a bearer credential (token shape) and '
      'reaches the verifier rather than the missing/wrong-scheme paths',
      () async {
    final response = await call(authorization: 'Bearer abc');
    expect(response.statusCode, 401);
    final body = await response.readAsString();
    expect(body, isNot(contains('missing_token')));
    expect(body, isNot(contains('no token followed it')));
    expect(body, contains('invalid_token'));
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

  group('requireWriter', () {
    late InMemoryAgentStore agents;
    late Handler writerHandler;
    late String agentToken;

    setUp(() async {
      agents = InMemoryAgentStore();
      writerHandler = Pipeline()
          .addMiddleware(requestId())
          .addMiddleware(requireWriter(agents, verifier))
          .addHandler((final Request request) {
        final identity = writerIdentityOf(request);
        return Response.ok('${identity.kind.name}|${identity.userId}');
      });
      agentToken = (await agents.createAgent(
              slug: 'hermes', displayName: 'Hermes', ownerUid: 'alice'))
          .token;
    });

    Future<Response> call({final String? authorization}) async =>
        writerHandler(Request(
          'POST',
          Uri.parse('http://localhost/v1/anything'),
          headers: <String, String>{
            if (authorization != null) 'authorization': authorization,
          },
        ));

    test('issued agent token authenticates as agent:<slug>', () async {
      final response = await call(authorization: 'Bearer $agentToken');
      expect(response.statusCode, 200);
      expect(await response.readAsString(), 'agent|agent:hermes');
    });

    test('Firebase token authenticates as the human', () async {
      final response = await call(authorization: 'Bearer good-alice');
      expect(response.statusCode, 200);
      expect(await response.readAsString(), 'human|alice');
    });

    test('no header → 401 missing_token', () async {
      final response = await call();
      expect(response.statusCode, 401);
      expect(await response.readAsString(), contains('missing_token'));
    });

    test('wrong scheme → 401 invalid_token naming the Bearer requirement',
        () async {
      // The exact Hermes shape from LORE-MCP-BUG 2026-12-16: credential
      // sent WITHOUT the Bearer scheme must not read as missing_token.
      for (final header in <String>[
        agentToken, // bare agent token, no scheme
        'Basic $agentToken',
      ]) {
        final response = await call(authorization: header);
        expect(response.statusCode, 401, reason: header);
        final body = await response.readAsString();
        expect(body, contains('invalid_token'), reason: header);
        expect(body, contains('Bearer scheme'), reason: header);
        expect(body, isNot(contains('missing_token')), reason: header);
      }
    });

    test('unknown agent token → 401 invalid_agent_token', () async {
      final response =
          await call(authorization: 'Bearer ${kAgentTokenPrefix}nope');
      expect(response.statusCode, 401);
      expect(await response.readAsString(), contains('invalid_agent_token'));
    });
  });
}
