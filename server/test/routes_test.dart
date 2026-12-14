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
  Future<Artifact?> loadArtifact(final String md5sum) async =>
      throw LoreApiException(500, 'boom');

  @override
  Future<List<Remark>> loadRemarks(final String md5sum) async =>
      throw LoreApiException(500, 'boom');

  @override
  Future<Remark?> loadRemark(final String id) async =>
      throw LoreApiException(500, 'boom');

  @override
  Future<Remark> createRemark({
    required final String md5sum,
    required final String userId,
    required final String text,
  }) async =>
      throw LoreApiException(500, 'boom');

  @override
  Future<void> deleteRemark(final String id) async =>
      throw LoreApiException(500, 'boom');

  @override
  Future<String?> readinessProblem() async => null;
}
