import 'dart:convert';

import 'package:lore_server/lore_server.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

import 'test_auth.dart';

const _md5 = '0123456789abcdef0123456789abcdef';
const _otherMd5 = 'ffffffffffffffffffffffffffffffff';

void main() {
  late InMemoryLoreApi api;
  late FakeTokenVerifier verifier;
  late Handler handler;

  setUp(() {
    api = InMemoryLoreApi()
      ..seedArtifact(Artifact(md5sum: _md5, path: '/home/me/paper.pdf'));
    verifier = FakeTokenVerifier.forUsers(<String>['alice', 'bob']);
    handler = buildLoreServer(api: api, tokenVerifier: verifier);
  });

  Future<Response> get(final String path,
          {final Map<String, String> headers =
              const <String, String>{}}) async =>
      handler(
          Request('GET', Uri.parse('http://localhost$path'), headers: headers));

  Future<Response> send(final String method, final String path,
          {final Object? body,
          final Map<String, String> headers =
              const <String, String>{}}) async =>
      handler(Request(
        method,
        Uri.parse('http://localhost$path'),
        headers: <String, String>{
          'content-type': 'application/json',
          ...headers,
        },
        body: body == null ? null : jsonEncode(body),
      ));

  Future<Map<String, dynamic>> jsonOf(final Response response) async =>
      jsonDecode(await response.readAsString()) as Map<String, dynamic>;

  Future<Map<String, dynamic>> errorOf(final Response response) async =>
      (await jsonOf(response))['error'] as Map<String, dynamic>;

  group('DELETE /v1/remarks/<id> (author only)', () {
    Future<Response> deleteAs(final String id, {final String? bearer}) =>
        send('DELETE', '/v1/remarks/$id',
            headers: {if (bearer != null) 'authorization': 'Bearer $bearer'});

    test('author deletes own remark → 204, remark gone', () async {
      api.seedRemark(_md5, Remark(id: 'r-own', userId: 'alice', text: 'x'));
      final response = await deleteAs('r-own', bearer: verifier.tokenFor('alice'));
      expect(response.statusCode, 204);
      expect(await api.loadRemark('r-own'), isNull);
    });

    test('non-author → 403 forbidden, remark survives', () async {
      api.seedRemark(_md5, Remark(id: 'r-alice', userId: 'alice', text: 'x'));
      final response = await deleteAs('r-alice', bearer: verifier.tokenFor('bob'));
      expect(response.statusCode, 403);
      expect(await api.loadRemark('r-alice'), isNotNull);
    });

    test('no Authorization header → 401 missing_token', () async {
      api.seedRemark(_md5, Remark(id: 'r-noauth', userId: 'alice', text: 'x'));
      final response = await deleteAs('r-noauth');
      expect(response.statusCode, 401);
      expect((await errorOf(response))['code'], 'missing_token');
    });

    test('invalid id with valid auth → 400 invalid_argument', () async {
      final response = await deleteAs('bad.id', bearer: verifier.tokenFor('alice'));
      expect(response.statusCode, 400);
      expect((await errorOf(response))['code'], 'invalid_argument');
    });

    group('agent tokens', () {
      late InMemoryAgentStore agents;
      late Handler agentHandler;

      setUp(() async {
        agents = InMemoryAgentStore();
        agentHandler = buildLoreServer(
          api: api,
          tokenVerifier: verifier,
          agentStore: agents,
        );
      });

      Future<Response> deleteViaAgent(
              final String id, final String bearer) async =>
          agentHandler(Request(
            'DELETE',
            Uri.parse('http://localhost/v1/remarks/$id'),
            headers: {'authorization': 'Bearer $bearer'},
          ));

      test('agent deletes own agent-authored remark → 204', () async {
        final issued = await agents.createAgent(
            slug: 'hermes', displayName: 'Hermes', ownerUid: 'alice');
        api.seedRemark(_md5,
            Remark(id: 'r-agent', userId: issued.agent.remarkUserId, text: 'x'));
        final response = await deleteViaAgent('r-agent', issued.token);
        expect(response.statusCode, 204);
        expect(await api.loadRemark('r-agent'), isNull);
      });

      test('agent deletes a human remark → 403, survives', () async {
        final issued = await agents.createAgent(
            slug: 'hermes', displayName: 'Hermes', ownerUid: 'alice');
        api.seedRemark(_md5, Remark(id: 'r-human', userId: 'alice', text: 'x'));
        final response = await deleteViaAgent('r-human', issued.token);
        expect(response.statusCode, 403);
        expect(await api.loadRemark('r-human'), isNotNull);
      });

      test('a human cannot delete an agent-authored remark → 403', () async {
        final issued = await agents.createAgent(
            slug: 'hermes', displayName: 'Hermes', ownerUid: 'alice');
        api.seedRemark(_md5,
            Remark(id: 'r-agent2', userId: issued.agent.remarkUserId, text: 'x'));
        // Symmetric proof: author-only holds across identity types — alice
        // (human) is not agent:hermes.
        final response =
            await deleteAs('r-agent2', bearer: verifier.tokenFor('alice'));
        expect(response.statusCode, 403);
        expect(await api.loadRemark('r-agent2'), isNotNull);
      });

      test('agent deletes unknown remark → 404', () async {
        final issued = await agents.createAgent(
            slug: 'hermes', displayName: 'Hermes', ownerUid: 'alice');
        final response = await deleteViaAgent('r-unknown', issued.token);
        expect(response.statusCode, 404);
      });
    });
  });

  group('health and ready', () {
    test('GET /health returns ok', () async {
      final response = await get('/health');
      expect(response.statusCode, 200);
      expect((await jsonOf(response))['status'], 'ok');
    });

    test('GET /ready returns ready for the in-memory backend', () async {
      final response = await get('/ready');
      expect(response.statusCode, 200);
      expect((await jsonOf(response))['status'], 'ready');
    });
  });

  group('request correlation', () {
    test('echoes a client-supplied X-Request-Id', () async {
      final response = await get('/health',
          headers: <String, String>{'X-Request-Id': 'my-trace-123'});
      expect(response.headers['x-request-id'], 'my-trace-123');
    });

    test('generates X-Request-Id when absent, on errors too', () async {
      final ok = await get('/health');
      expect(ok.headers['x-request-id'], isNotNull);
      final err = await get('/v1/artifacts/not-an-md5');
      expect(err.headers['x-request-id'], isNotNull);
      expect((await errorOf(err))['requestId'], err.headers['x-request-id']);
    });
  });

  group('error envelope', () {
    test('404 for unknown routes carries the envelope', () async {
      final response = await get('/nope');
      expect(response.statusCode, 404);
      final error = await errorOf(response);
      expect(error['code'], 'not_found');
      expect(error['message'], isNotEmpty);
    });

    test('400 for malformed md5', () async {
      final response = await get('/v1/artifacts/zzz');
      expect(response.statusCode, 400);
      expect((await errorOf(response))['code'], 'invalid_argument');
    });

    test('/mcp is the MCP endpoint: GET explainer 200, POST ping 200',
        () async {
      final response = await get('/mcp');
      expect(response.statusCode, 200);
      expect(response.headers['content-type'], startsWith('text/html'));
      final ping = await send('POST', '/mcp', body: <String, dynamic>{
        'jsonrpc': '2.0',
        'method': 'ping',
        'id': 1,
      });
      expect(ping.statusCode, 200);
      expect((await jsonOf(ping))['result'], <String, dynamic>{});
    });
  });

  group('GET /v1/artifacts/<md5>', () {
    test('200 with the artifact', () async {
      final response = await get('/v1/artifacts/$_md5');
      expect(response.statusCode, 200);
      final json = await jsonOf(response);
      expect(json['md5'], _md5);
      expect(json['name'], 'paper.pdf');
    });

    test('404 for unknown artifact', () async {
      final response = await get('/v1/artifacts/$_otherMd5');
      expect(response.statusCode, 404);
      expect((await errorOf(response))['code'], 'not_found');
    });
  });

  group('SHA-256 alias lookups (owner decision 2026-12-14)', () {
    // The record key stays MD5; a 64-hex digest resolves through the
    // artifact's recorded sha256 field. A miss must never read as
    // "unknown to Lore" (permanence invariant).
    final sha = 'ab'.padRight(64, '0');
    final otherSha = 'cd'.padRight(64, '0');

    setUp(() {
      api.seedArtifact(
          Artifact(md5sum: _md5, path: '/home/me/paper.pdf', sha256: sha));
    });

    test('GET /v1/artifacts/<sha256> resolves the record', () async {
      final response = await get('/v1/artifacts/$sha');
      expect(response.statusCode, 200);
      final json = await jsonOf(response);
      expect(json['md5'], _md5);
      // The stored digest is internal: responses never echo it
      // (owner decision 2026-12-14 — alias wired in, not advertised).
      expect(json.containsKey('sha256'), isFalse);
    });

    test('GET remarks by sha256 resolves to the MD5 key', () async {
      api.seedRemark(_md5, Remark(text: 'on it', userId: 'alice'));
      final response = await get('/v1/artifacts/$sha/remarks');
      expect(response.statusCode, 200);
      final remarks = (await jsonOf(response))['remarks'] as List<dynamic>;
      expect(remarks, hasLength(1));
    });

    test('POST remark by sha256 lands on the MD5 key', () async {
      final response = await send('POST', '/v1/artifacts/$sha/remarks',
          body: <String, dynamic>{'text': 'via sha256'},
          headers: <String, String>{'authorization': 'Bearer good-alice'});
      expect(response.statusCode, 201);
      final byMd5 =
          (await jsonOf(await get('/v1/artifacts/$_md5/remarks')))['remarks']
              as List<dynamic>;
      expect(byMd5.cast<Map<String, dynamic>>().map((final r) => r['text']),
          contains('via sha256'));
    });

    test('an unresolvable sha256 is a 404 that explains the alias', () async {
      final response = await get('/v1/artifacts/$otherSha');
      expect(response.statusCode, 404);
      final message = (await errorOf(response))['message'] as String;
      expect(message, contains('MD5'));
      expect(message, isNot(contains('unknown to Lore')));
      // Same semantics on the remarks route.
      final remarks = await get('/v1/artifacts/$otherSha/remarks');
      expect(remarks.statusCode, 404);
      await remarks.readAsString();
    });

    test('a wrong-length hex is a 400', () async {
      final response = await get('/v1/artifacts/${'a' * 40}');
      expect(response.statusCode, 400);
      await response.readAsString();
    });

    test('case-insensitive: upper-case sha256 resolves', () async {
      final response = await get('/v1/artifacts/${sha.toUpperCase()}');
      expect(response.statusCode, 200);
      await response.readAsString();
    });
  });

  group('remarks', () {
    late String remarkId;

    setUp(() {
      remarkId = api
          .seedRemark(
              _md5,
              Remark(
                  text: 'First!',
                  userId: 'alice',
                  timestamp: DateTime.utc(2020)))
          .id!;
    });

    test('GET is public and returns remarks newest-first', () async {
      api.seedRemark(_md5,
          Remark(text: 'Newer', userId: 'bob', timestamp: DateTime.utc(2026)));
      final response = await get('/v1/artifacts/$_md5/remarks');
      expect(response.statusCode, 200);
      final remarks = (await jsonOf(response))['remarks'] as List<dynamic>;
      expect(remarks, hasLength(2));
      final first = remarks.first as Map<String, dynamic>;
      expect(first['text'], 'Newer');
      expect(first['userId'], 'bob');
    });

    test('POST without a token is 401 missing_token', () async {
      final response = await send('POST', '/v1/artifacts/$_md5/remarks',
          body: <String, dynamic>{'text': 'hi'});
      expect(response.statusCode, 401);
      expect((await errorOf(response))['code'], 'missing_token');
    });

    test('POST with a bad token is 401 invalid_token', () async {
      final response = await send('POST', '/v1/artifacts/$_md5/remarks',
          body: <String, dynamic>{'text': 'hi'},
          headers: <String, String>{'authorization': 'Bearer garbage'});
      expect(response.statusCode, 401);
      expect((await errorOf(response))['code'], 'invalid_token');
    });

    test('POST stores token.sub as userId, ignoring a body userId', () async {
      final response = await send('POST', '/v1/artifacts/$_md5/remarks',
          body: <String, dynamic>{'text': 'hello', 'userId': 'mallory'},
          headers: <String, String>{'authorization': 'Bearer good-alice'});
      expect(response.statusCode, 201);
      final created = await jsonOf(response);
      expect(created['userId'], 'alice'); // NOT 'mallory'
      expect(created['id'], isNotNull);
      // Verify it landed on the artifact.
      final list =
          (await jsonOf(await get('/v1/artifacts/$_md5/remarks')))['remarks']
              as List<dynamic>;
      expect(list.cast<Map<String, dynamic>>().map((final r) => r['text']),
          contains('hello'));
    });

    test('POST mints the artifact record; the first name wins', () async {
      const fresh = 'abcdef0123456789abcdef0123456789';
      final first = await send('POST', '/v1/artifacts/$fresh/remarks',
          body: <String, dynamic>{
            'text': 'Queen — A Night at the Opera (1975) — Bohemian Rhapsody',
            'name': 'Queen — A Night at the Opera (1975) — Bohemian Rhapsody',
          },
          headers: <String, String>{
            'authorization': 'Bearer good-alice'
          });
      expect(first.statusCode, 201);
      // The mint makes the artifact resolvable immediately.
      final art = await jsonOf(await get('/v1/artifacts/$fresh'));
      expect(art['md5'], fresh);
      expect(art['path'],
          'Queen — A Night at the Opera (1975) — Bohemian Rhapsody');
      // A later writer with a different name cannot rename it.
      final second = await send('POST', '/v1/artifacts/$fresh/remarks',
          body: <String, dynamic>{'text': 'again', 'name': 'Renamer'},
          headers: <String, String>{'authorization': 'Bearer good-alice'});
      expect(second.statusCode, 201);
      expect((await jsonOf(await get('/v1/artifacts/$fresh')))['path'],
          'Queen — A Night at the Opera (1975) — Bohemian Rhapsody');
    });

    test('POST with an empty name is 400', () async {
      final response = await send('POST', '/v1/artifacts/$_md5/remarks',
          body: <String, dynamic>{'text': 'hi', 'name': '   '},
          headers: <String, String>{'authorization': 'Bearer good-alice'});
      expect(response.statusCode, 400);
      expect((await errorOf(response))['code'], 'invalid_argument');
    });

    test('POST rejects empty or missing text', () async {
      for (final body in <dynamic>[
        <String, dynamic>{'text': '   '},
        <String, dynamic>{},
        <String, dynamic>{'text': 42},
      ]) {
        final response = await send('POST', '/v1/artifacts/$_md5/remarks',
            body: body,
            headers: <String, String>{'authorization': 'Bearer good-alice'});
        expect(response.statusCode, 400, reason: 'body: $body');
      }
    });

    test('POST rejects a non-JSON body', () async {
      final response = await handler(Request(
        'POST',
        Uri.parse('http://localhost/v1/artifacts/$_md5/remarks'),
        headers: <String, String>{
          'content-type': 'text/plain',
          'authorization': 'Bearer good-alice',
        },
        body: 'hello',
      ));
      expect(response.statusCode, 400);
    });

    test('DELETE by the author returns 204 and removes the remark', () async {
      final response = await send('DELETE', '/v1/remarks/$remarkId',
          headers: <String, String>{'authorization': 'Bearer good-alice'});
      expect(response.statusCode, 204);
      expect(await api.loadRemark(remarkId), isNull);
    });

    test('DELETE by a different user is 403 (userId == sub enforced)',
        () async {
      final response = await send('DELETE', '/v1/remarks/$remarkId',
          headers: <String, String>{'authorization': 'Bearer good-bob'});
      expect(response.statusCode, 403);
      expect((await errorOf(response))['code'], 'forbidden');
      expect(await api.loadRemark(remarkId), isNotNull); // still there
    });

    test('DELETE of an unknown remark is 404', () async {
      final response = await send('DELETE', '/v1/remarks/doesnotexist',
          headers: <String, String>{'authorization': 'Bearer good-alice'});
      expect(response.statusCode, 404);
    });

    test('DELETE without a token is 401', () async {
      final response = await send('DELETE', '/v1/remarks/$remarkId');
      expect(response.statusCode, 401);
    });
  });

  // Agent identities on the write path + agent-account management
  // (owner decision 2026-12-14).
  group('agent identity', () {
    late InMemoryAgentStore agents;
    late Handler agentHandler;
    late String agentToken;

    /// Drive [agentHandler] like the outer helpers do.
    Future<Response> sendAgent(final String method, final String path,
            {final Object? body,
            final Map<String, String> headers =
                const <String, String>{}}) async =>
        agentHandler(Request(
          method,
          Uri.parse('http://localhost$path'),
          headers: <String, String>{
            'content-type': 'application/json',
            ...headers,
          },
          body: body == null ? null : jsonEncode(body),
        ));

    setUp(() async {
      agents = InMemoryAgentStore();
      agentHandler = buildLoreServer(
          api: api, tokenVerifier: verifier, agentStore: agents);
      agentToken = (await agents.createAgent(
              slug: 'hermes', displayName: 'Hermes', ownerUid: 'alice'))
          .token;
    });

    test(
        'POST remark with an agent bearer stamps agent:<slug>, '
        'ignoring a body userId', () async {
      final response = await sendAgent(
        'POST',
        '/v1/artifacts/$_md5/remarks',
        body: <String, dynamic>{'text': 'from the agent', 'userId': 'alice'},
        headers: <String, String>{'authorization': 'Bearer $agentToken'},
      );
      expect(response.statusCode, 201);
      final created = await jsonOf(response);
      expect(created['userId'], 'agent:hermes'); // NOT 'alice'
      final list = (await jsonOf(
              await sendAgent('GET', '/v1/artifacts/$_md5/remarks')))['remarks']
          as List<dynamic>;
      expect(list.cast<Map<String, dynamic>>().map((final r) => r['text']),
          contains('from the agent'));
    });

    test('POST with an unknown agent token is 401 invalid_agent_token',
        () async {
      final response = await sendAgent('POST', '/v1/artifacts/$_md5/remarks',
          body: <String, dynamic>{
            'text': 'hi'
          },
          headers: <String, String>{
            'authorization': 'Bearer ${kAgentTokenPrefix}nope'
          });
      expect(response.statusCode, 401);
      expect((await errorOf(response))['code'], 'invalid_agent_token');
    });

    test('POST with a revoked agent token is 401', () async {
      await agents.revokeAgent(slug: 'hermes', ownerUid: 'alice');
      final response = await sendAgent('POST', '/v1/artifacts/$_md5/remarks',
          body: <String, dynamic>{'text': 'hi'},
          headers: <String, String>{'authorization': 'Bearer $agentToken'});
      expect(response.statusCode, 401);
      expect((await errorOf(response))['code'], 'invalid_agent_token');
    });

    test('agent writes are throttled per agent', () async {
      // Burst capacity 5 (app.dart): the 6th write within the burst window
      // is a 429; a different agent is unaffected.
      for (var i = 0; i < 5; i++) {
        final response = await sendAgent('POST', '/v1/artifacts/$_md5/remarks',
            body: <String, dynamic>{'text': 'burst $i'},
            headers: <String, String>{'authorization': 'Bearer $agentToken'});
        expect(response.statusCode, 201, reason: 'write $i');
      }
      final over = await sendAgent('POST', '/v1/artifacts/$_md5/remarks',
          body: <String, dynamic>{'text': 'one too many'},
          headers: <String, String>{'authorization': 'Bearer $agentToken'});
      expect(over.statusCode, 429);
      expect((await errorOf(over))['code'], 'rate_limited');
      // Reads still work over the limit.
      final read = await sendAgent('GET', '/v1/artifacts/$_md5/remarks');
      expect(read.statusCode, 200);
    });

    test('a human Firebase token still works unchanged', () async {
      final response = await sendAgent('POST', '/v1/artifacts/$_md5/remarks',
          body: <String, dynamic>{'text': 'human'},
          headers: <String, String>{'authorization': 'Bearer good-bob'});
      expect(response.statusCode, 201);
      expect((await jsonOf(response))['userId'], 'bob');
    });
  });

  group('/v1/agents management', () {
    late InMemoryAgentStore agents;
    late Handler agentHandler;

    Future<Response> sendM(final String method, final String path,
            {final Object? body,
            final Map<String, String> headers =
                const <String, String>{}}) async =>
        agentHandler(Request(
          method,
          Uri.parse('http://localhost$path'),
          headers: <String, String>{
            'content-type': 'application/json',
            ...headers,
          },
          body: body == null ? null : jsonEncode(body),
        ));

    setUp(() {
      agents = InMemoryAgentStore();
      agentHandler = buildLoreServer(
          api: api, tokenVerifier: verifier, agentStore: agents);
    });

    Future<Map<String, dynamic>> jsonM(final Response response) async =>
        jsonDecode(await response.readAsString()) as Map<String, dynamic>;

    test('POST creates an agent and shows the token exactly once', () async {
      final response =
          await sendM('POST', '/v1/agents', body: <String, dynamic>{
        'displayName': 'Hermes',
        'slug': 'Hermes' // lowercased server-side
      }, headers: <String, String>{
        'authorization': 'Bearer good-alice'
      });
      expect(response.statusCode, 201);
      final json = await jsonM(response);
      expect(json['token'], startsWith(kAgentTokenPrefix));
      final agent = json['agent'] as Map<String, dynamic>;
      expect(agent['slug'], 'hermes');
      expect(agent['ownerUid'], 'alice');
      // The hash NEVER leaves the server.
      expect(agent.containsKey('tokenHash'), isFalse);
      // The token actually works.
      final post = await sendM('POST', '/v1/artifacts/$_md5/remarks',
          body: <String, dynamic>{
            'text': 'hi'
          },
          headers: <String, String>{
            'authorization': 'Bearer ${json['token']}'
          });
      expect(post.statusCode, 201);
    });

    test('anonymous sessions cannot issue agent tokens', () async {
      final anonVerifier = FakeTokenVerifier(
        <String, String>{'good-guest': 'guest-uid'},
        claimsByToken: <String, Map<String, dynamic>>{
          'good-guest': <String, dynamic>{
            'firebase': <String, dynamic>{'sign_in_provider': 'anonymous'},
          },
        },
      );
      final anonHandler = buildLoreServer(
          api: api, tokenVerifier: anonVerifier, agentStore: agents);
      final response = await anonHandler(Request(
        'POST',
        Uri.parse('http://localhost/v1/agents'),
        headers: <String, String>{
          'content-type': 'application/json',
          'authorization': 'Bearer good-guest',
        },
        body: jsonEncode(
            <String, dynamic>{'displayName': 'Sneaky', 'slug': 'sneaky'}),
      ));
      expect(response.statusCode, 403);
      final error = (jsonDecode(await response.readAsString())
          as Map<String, dynamic>)['error'] as Map<String, dynamic>;
      expect(error['code'], 'forbidden');
    });

    test('slug collisions are 409 conflict', () async {
      await sendM('POST', '/v1/agents',
          body: <String, dynamic>{'displayName': 'A', 'slug': 'taken'},
          headers: <String, String>{'authorization': 'Bearer good-alice'});
      final response = await sendM('POST', '/v1/agents',
          body: <String, dynamic>{'displayName': 'B', 'slug': 'taken'},
          headers: <String, String>{'authorization': 'Bearer good-bob'});
      expect(response.statusCode, 409);
      final error = (jsonDecode(await response.readAsString())
          as Map<String, dynamic>)['error'] as Map<String, dynamic>;
      expect(error['code'], 'conflict');
    });

    test('invalid slug is 400', () async {
      final response = await sendM('POST', '/v1/agents',
          body: <String, dynamic>{'displayName': 'A', 'slug': 'Bad Slug!'},
          headers: <String, String>{'authorization': 'Bearer good-alice'});
      expect(response.statusCode, 400);
      await response.readAsString();
    });

    test('GET lists only the caller\'s agents', () async {
      await sendM('POST', '/v1/agents',
          body: <String, dynamic>{'displayName': 'A', 'slug': 'mine'},
          headers: <String, String>{'authorization': 'Bearer good-alice'});
      await sendM('POST', '/v1/agents',
          body: <String, dynamic>{'displayName': 'B', 'slug': 'theirs'},
          headers: <String, String>{'authorization': 'Bearer good-bob'});
      final response = await sendM('GET', '/v1/agents',
          headers: <String, String>{'authorization': 'Bearer good-alice'});
      expect(response.statusCode, 200);
      final list = (await jsonM(response))['agents'] as List<dynamic>;
      expect(list.cast<Map<String, dynamic>>().map((final a) => a['slug']),
          <String>['mine']);
    });

    test('revoke is owner-scoped: foreign slug is 404', () async {
      await sendM('POST', '/v1/agents',
          body: <String, dynamic>{'displayName': 'A', 'slug': 'mine'},
          headers: <String, String>{'authorization': 'Bearer good-alice'});
      final foreign = await sendM('POST', '/v1/agents/mine/revoke',
          headers: <String, String>{'authorization': 'Bearer good-bob'});
      expect(foreign.statusCode, 404);
      await foreign.readAsString();
      final owner = await sendM('POST', '/v1/agents/mine/revoke',
          headers: <String, String>{'authorization': 'Bearer good-alice'});
      expect(owner.statusCode, 200);
      final revoked = await jsonM(owner);
      expect(revoked['revokedAt'], isNotNull);
      // Idempotent: revoking again still succeeds.
      final again = await sendM('POST', '/v1/agents/mine/revoke',
          headers: <String, String>{'authorization': 'Bearer good-alice'});
      expect(again.statusCode, 200);
      await again.readAsString();
    });

    test('management routes require a Firebase token', () async {
      for (final call in <List<String>>[
        <String>['POST', '/v1/agents'],
        <String>['GET', '/v1/agents'],
        <String>['POST', '/v1/agents/x/revoke'],
      ]) {
        final response = await sendM(call[0], call[1],
            body: call[0] == 'POST' && call[1] != '/v1/agents/x/revoke'
                ? <String, dynamic>{'displayName': 'A', 'slug': 'a'}
                : null);
        expect(response.statusCode, 401, reason: '${call[0]} ${call[1]}');
        await response.readAsString();
      }
    });
  });

  group('backend failure mapping', () {
    test('LoreApiException maps to the envelope (502)', () async {
      final h = buildLoreServer(
          api: _ThrowingApi(),
          tokenVerifier: FakeTokenVerifier.forUsers(const <String>[]));
      final response = await h(
          Request('GET', Uri.parse('http://localhost/v1/artifacts/$_md5')));
      expect(response.statusCode, 502);
      expect(
          ((jsonDecode(await response.readAsString())
                  as Map<String, dynamic>)['error']
              as Map<String, dynamic>)['code'],
          'backend_error');
    });
  });
}

class _ThrowingApi implements LoreApi {
  @override
  Future<Artifact?> loadArtifact(final LoreHash hash) async =>
      throw LoreApiException(500, 'boom');

  @override
  Future<List<Remark>> loadRemarks(final String artifactKey) async =>
      throw LoreApiException(500, 'boom');

  @override
  Future<Remark?> loadRemark(final String id) async =>
      throw LoreApiException(500, 'boom');

  @override
  Future<Remark> createRemark({
    required final String artifactKey,
    required final String userId,
    required final String text,
  }) async =>
      throw LoreApiException(500, 'boom');

  @override
  Future<void> mintArtifact({
    required final String md5sum,
    final String? name,
  }) async =>
      throw LoreApiException(500, 'boom');

  @override
  Future<void> deleteRemark(final String id) async =>
      throw LoreApiException(500, 'boom');

  @override
  Future<String?> readinessProblem() async => null;
}
