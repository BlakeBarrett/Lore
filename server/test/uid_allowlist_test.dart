import 'dart:convert';
import 'dart:io';

import 'package:lore_server/lore_server.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

import 'test_auth.dart';

/// Dev-deployment uid gate (DEV_ALLOWED_UIDS): /v1 paths demand a
/// verified Firebase ID token whose uid is allowlisted; /mcp, shell and
/// health stay open (the MCP surface carries its own auth — public reads,
/// agent-token writes, owner decision 2026-12-14); unset allowlist means
/// no gate at all.
void main() {
  const md5 = '0123456789abcdef0123456789abcdef';
  late Directory buildDir;

  setUp(() {
    buildDir = Directory.systemTemp.createTempSync('lore_web_build');
    File('${buildDir.path}/index.html')
        .writeAsStringSync('<title>Lore</title>');
  });
  tearDown(() => buildDir.deleteSync(recursive: true));

  Handler gated() => buildLoreServer(
        api: InMemoryLoreApi()
          ..seedArtifact(Artifact(md5sum: md5, path: 'hello.txt')),
        tokenVerifier:
            FakeTokenVerifier.forUsers(const <String>['alice', 'bob']),
        staticDir: buildDir.path,
        allowedUids: const <String>{'alice'},
      );

  Future<Response> send(
          final Handler handler, final String method, final String path,
          {final String? token, final Object? body}) async =>
      handler(Request(
        method,
        Uri.parse('http://localhost$path'),
        headers: <String, String>{
          if (token != null) 'authorization': 'Bearer $token',
          if (body != null) 'content-type': 'application/json',
        },
        body: body == null ? null : jsonEncode(body),
      ));

  group('gate enabled (DEV_ALLOWED_UIDS set)', () {
    test('anonymous /v1 read is refused before touching the API', () async {
      final response = await send(gated(), 'GET', '/v1/artifacts/$md5');
      expect(response.statusCode, 401);
    });

    test('a valid token outside the allowlist gets 403 with the uid named',
        () async {
      final response =
          await send(gated(), 'GET', '/v1/artifacts/$md5', token: 'good-bob');
      expect(response.statusCode, 403);
      expect((await response.readAsString()), contains('bob'));
    });

    test('an allowlisted uid passes through to the API', () async {
      final response =
          await send(gated(), 'GET', '/v1/artifacts/$md5', token: 'good-alice');
      expect(response.statusCode, 200);
    });

    test('/mcp is OUTSIDE the gate (owner decision 2026-12-14): anonymous '
        'JSON-RPC reaches the public read tools', () async {
      // The MCP surface carries its own auth: public reads, agent-token
      // writes. Gating it on a Blake-uid Firebase token would 401 every
      // external agent (Copilot, Hermes, …) — the clients it exists for.
      final response = await send(gated(), 'POST', '/mcp',
          body: <String, dynamic>{
            'jsonrpc': '2.0',
            'id': 1,
            'method': 'tools/list',
          });
      expect(response.statusCode, 200);
      final envelope =
          jsonDecode(await response.readAsString()) as Map<String, dynamic>;
      final tools =
          (envelope['result']! as Map<String, dynamic>)['tools'] as List;
      expect(
          tools.map((final t) => (t as Map<String, dynamic>)['name']),
          contains('lore_get_artifact'));
    });

    test('GET /mcp stays open under the gate (static explainer, no data)',
        () async {
      final response = await send(gated(), 'GET', '/mcp');
      expect(response.statusCode, 200);
      expect(response.headers['content-type'], startsWith('text/html'));
    });

    test('health, ready and the SPA shell stay open', () async {
      final handler = gated();
      expect((await send(handler, 'GET', '/health')).statusCode, 200);
      expect((await send(handler, 'GET', '/ready')).statusCode, 200);
      final shell = await send(handler, 'GET', '/');
      expect(shell.statusCode, 200);
      expect(await shell.readAsString(), contains('Lore'));
    });

    test('/v1/gate answers anon with locked=true and the allowlist', () async {
      final response = await send(gated(), 'GET', '/v1/gate');
      expect(response.statusCode, 200);
      final body =
          jsonDecode(await response.readAsString()) as Map<String, dynamic>;
      expect(body['locked'], isTrue);
      expect(body['allowlistUids'], <String>['alice']);
    });

    test('/v1/gate is ungated: a non-allowlisted token changes nothing',
        () async {
      final response =
          await send(gated(), 'GET', '/v1/gate', token: 'good-bob');
      expect(response.statusCode, 200);
      final body =
          jsonDecode(await response.readAsString()) as Map<String, dynamic>;
      expect(body['locked'], isTrue);
    });
  });

  group('gate disabled (no allowlist)', () {
    test('anonymous /v1 reads work exactly as before', () async {
      final handler = buildLoreServer(
        api: InMemoryLoreApi()
          ..seedArtifact(Artifact(md5sum: md5, path: 'hello.txt')),
        tokenVerifier: FakeTokenVerifier.forUsers(const <String>[]),
        staticDir: buildDir.path,
      );
      expect(
          (await send(handler, 'GET', '/v1/artifacts/$md5')).statusCode, 200);
    });

    test('/v1/gate reports unlocked with an empty allowlist', () async {
      final handler = buildLoreServer(
        api: InMemoryLoreApi(),
        tokenVerifier: FakeTokenVerifier.forUsers(const <String>[]),
        staticDir: buildDir.path,
      );
      final response = await send(handler, 'GET', '/v1/gate');
      expect(response.statusCode, 200);
      final body =
          jsonDecode(await response.readAsString()) as Map<String, dynamic>;
      expect(body['locked'], isFalse);
      expect(body['allowlistUids'], isEmpty);
    });
  });
}
