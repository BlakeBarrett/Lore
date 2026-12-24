import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lore/repo/server_rest_repo.dart';

void main() {
  const md5 = '4fa74482cf4a3c95ed11e18696a628ac';
  const base = 'https://loreapp.xyz';

  ServerRestLoreRepo repoFor(
          final Future<http.Response> Function(http.Request) handler) =>
      ServerRestLoreRepo(baseUrl: base, client: MockClient(handler));

  test('loadArtifact decodes the artifact JSON with an anonymous request',
      () async {
    final repo = repoFor((final request) async {
      expect(request.method, 'GET');
      expect(request.url.toString(), '$base/v1/artifacts/$md5');
      expect(request.headers['authorization'], isNull);
      return http.Response(
        jsonEncode({
          'md5': md5,
          'name': 'Viva La Vida',
          'path': 'Music/Viva La Vida.mp3',
        }),
        200,
      );
    });
    final artifact = await repo.loadArtifact(md5);
    expect(artifact?.md5sum, md5);
    expect(artifact?.path, 'Music/Viva La Vida.mp3');
  });

  test('loadArtifact falls back to name when path is absent', () async {
    final repo = repoFor((final request) async =>
        http.Response(jsonEncode({'md5': md5, 'name': 'Viva La Vida'}), 200));
    final artifact = await repo.loadArtifact(md5);
    expect(artifact?.path, 'Viva La Vida');
  });

  test('loadArtifact maps 404 to null', () async {
    final repo = repoFor((final request) async => http.Response(
        jsonEncode({
          'error': {'code': 'not_found', 'message': 'no artifact'}
        }),
        404));
    expect(await repo.loadArtifact(md5), isNull);
  });

  test('loadRemarks decodes the remarks payload', () async {
    final repo = repoFor((final request) async {
      expect(request.url.path, '/v1/artifacts/$md5/remarks');
      expect(request.headers['authorization'], isNull);
      return http.Response(
        jsonEncode({
          'remarks': [
            {
              'id': 'r1',
              'text': 'hello',
              'userId': 'agent:hermes',
              'timestamp': '2026-12-16T10:00:00Z',
            },
            {'id': null, 'text': 'second'},
          ],
        }),
        200,
      );
    });
    final remarks = await repo.loadRemarks(md5sum: md5);
    expect(remarks, hasLength(2));
    expect(remarks[0].text, 'hello');
    expect(remarks[0].author, 'agent:hermes');
    expect(remarks[0].id, 'r1');
    expect(remarks[0].timestamp, isNotNull);
    expect(remarks[1].text, 'second');
    expect(remarks[1].author, isNull);
    expect(remarks[1].timestamp, isNull);
  });

  test('loadRemarks tolerates an empty remarks list', () async {
    final repo =
        repoFor((final request) async => http.Response('{"remarks": []}', 200));
    expect(await repo.loadRemarks(md5sum: md5), isEmpty);
  });

  test('error envelope becomes ServerRestLoreException with server message',
      () async {
    final repo = repoFor((final request) async => http.Response(
        jsonEncode({
          'error': {
            'code': 'backend_error',
            'message': 'firestore down',
            'requestId': 'req-1',
          }
        }),
        502));
    await expectLater(
      repo.loadArtifact(md5),
      throwsA(
        isA<ServerRestLoreException>()
            .having((final e) => e.statusCode, 'statusCode', 502)
            .having((final e) => e.message, 'message', 'firestore down'),
      ),
    );
  });

  test('non-JSON error body is surfaced verbatim', () async {
    final repo =
        repoFor((final request) async => http.Response('Bad Gateway', 502));
    await expectLater(
      repo.loadRemarks(md5sum: md5),
      throwsA(isA<ServerRestLoreException>()
          .having((final e) => e.message, 'message', 'Bad Gateway')),
    );
  });

  test('non-object error body still raises ServerRestLoreException', () async {
    final repo =
        repoFor((final request) async => http.Response('[1, 2, 3]', 502));
    await expectLater(
      repo.loadArtifact(md5),
      throwsA(isA<ServerRestLoreException>()
          .having((final e) => e.statusCode, 'statusCode', 502)),
    );
  });

  test('malformed field types degrade instead of throwing TypeError', () async {
    final repo = repoFor((final request) async => http.Response(
        jsonEncode({'md5': 123, 'path': null, 'name': 'Fallback'}), 200));
    final artifact = await repo.loadArtifact(md5);
    expect(artifact?.md5sum, md5);
    expect(artifact?.path, 'Fallback');
  });

  test('non-object remark rows are skipped', () async {
    final repo = repoFor((final request) async => http.Response(
        jsonEncode({
          'remarks': [
            'oops',
            {'text': 'ok'}
          ]
        }),
        200));
    final remarks = await repo.loadRemarks(md5sum: md5);
    expect(remarks, hasLength(1));
    expect(remarks.single.text, 'ok');
  });

  test('reads never attach an Authorization header', () async {
    final headers = <String, String>{};
    final repo = repoFor((final request) async {
      headers.addAll(request.headers);
      return http.Response('{}', 200);
    });
    await repo.loadArtifact(md5);
    await repo.loadRemarks(md5sum: md5);
    expect(headers.containsKey('authorization'), isFalse);
    expect(headers.containsKey('Authorization'), isFalse);
  });

  group('postRemark (F2): transport, auth, 429 retry', () {
    test('POSTs {text} with Bearer token to the remarks path', () async {
      final requests = <http.Request>[];
      final repo = writeRepoFor((final request) async {
        requests.add(request);
        return http.Response('{}', 201);
      }, credential: () async => 'agent-token-1');
      await repo.postRemark(
          md5sum: md5, text: 'hello');
      expect(requests, hasLength(1));
      expect(requests.first.method, 'POST');
      expect(requests.first.url.path, '/v1/artifacts/$md5/remarks');
      expect(requests.first.headers['Authorization'], 'Bearer agent-token-1');
      expect(jsonDecode(requests.first.body), {'text': 'hello'});
    });

    test('sends name when supplied; omits it when null', () async {
      final requests = <http.Request>[];
      final repo = writeRepoFor((final request) async {
        requests.add(request);
        return http.Response('{}', 201);
      }, credential: () async => 'tok');
      await repo.postRemark(md5sum: md5, text: 'hi', name: 'Display');
      expect(jsonDecode(requests.first.body), {'text': 'hi', 'name': 'Display'});
      await repo.postRemark(md5sum: md5, text: 'hi', name: null);
      expect(jsonDecode(requests.last.body), {'text': 'hi'});
    });

    test('missing credential throws and makes no request', () async {
      var calls = 0;
      final repo = writeRepoFor((final request) async {
        calls++;
        return http.Response('{}', 200);
      });
      await expectLater(
        repo.postRemark(md5sum: md5, text: 'x'),
        throwsA(isA<CliCredentialsMissingException>()),
      );
      expect(calls, 0);
    });

    test('empty credential token is treated as missing', () async {
      var calls = 0;
      final repo = writeRepoFor((final request) async {
        calls++;
        return http.Response('{}', 200);
      }, credential: () async => '');
      await expectLater(
        repo.postRemark(md5sum: md5, text: 'x'),
        throwsA(isA<CliCredentialsMissingException>()),
      );
      expect(calls, 0);
    });

    test('429 then 200 retries once and sleeps Retry-After seconds', () async {
      final sleeps = <Duration>[];
      var calls = 0;
      final repo = writeRepoFor((final request) async {
        calls++;
        if (calls == 1) {
          return http.Response('{"error":{"code":429,"message":"slow down"}}',
              429,
          headers: {'retry-after': '5'});
        }
        return http.Response('{}', 200);
      }, credential: () async => 'tok', sleep: (final d) async => sleeps.add(d));
      await repo.postRemark(md5sum: md5, text: 'hi');
      expect(sleeps, [const Duration(seconds: 5)]);
      expect(calls, 2);
    });

    test('Retry-After above 60 is capped at 60 seconds', () async {
      final sleeps = <Duration>[];
      var calls = 0;
      final repo = writeRepoFor((final request) async {
        calls++;
        if (calls == 1) {
          return http.Response('{"error":{"code":429}}', 429,
          headers: {'retry-after': '999'});
        }
        return http.Response('{}', 200);
      }, credential: () async => 'tok', sleep: (final d) async => sleeps.add(d));
      await repo.postRemark(md5sum: md5, text: 'hi');
      expect(sleeps, [const Duration(seconds: 60)]);
      expect(calls, 2);
    });

    test('429 without Retry-After still retries once without sleeping',
        () async {
      final sleeps = <Duration>[];
      var calls = 0;
      final repo = writeRepoFor((final request) async {
        calls++;
        if (calls == 1) {
          return http.Response('{"error":{"code":429}}', 429);
        }
        return http.Response('{}', 200);
      }, credential: () async => 'tok', sleep: (final d) async => sleeps.add(d));
      await repo.postRemark(md5sum: md5, text: 'hi');
      expect(sleeps, isEmpty);
      expect(calls, 2);
    });

    test('429 with an unparsable Retry-After retries once without sleeping',
        () async {
      final sleeps = <Duration>[];
      var calls = 0;
      final repo = writeRepoFor((final request) async {
        calls++;
        if (calls == 1) {
          return http.Response('{"error":{"code":429}}', 429,
              headers: {'retry-after': 'soon'});
        }
        return http.Response('{}', 200);
      }, credential: () async => 'tok', sleep: (final d) async => sleeps.add(d));
      await repo.postRemark(md5sum: md5, text: 'hi');
      expect(sleeps, isEmpty);
      expect(calls, 2);
    });

    test('429 twice throws ServerRestLoreException(429)', () async {
      final repo = writeRepoFor((final request) async =>
          http.Response('{"error":{"code":429,"message":"limited"}}', 429,
          headers: {'retry-after': '1'}),
      credential: () async => 'tok',
      sleep: (final d) async {});
      await expectLater(
        repo.postRemark(md5sum: md5, text: 'hi'),
        throwsA(isA<ServerRestLoreException>()
            .having((final e) => e.statusCode, 'statusCode', 429)),
      );
    });

    test('401 throws ServerRestLoreException(401)', () async {
      final repo = writeRepoFor((final request) async =>
          http.Response('{"error":{"code":401,"message":"invalid token"}}',
              401),
      credential: () async => 'tok');
      await expectLater(
        repo.postRemark(md5sum: md5, text: 'hi'),
        throwsA(isA<ServerRestLoreException>()
            .having((final e) => e.statusCode, 'statusCode', 401)),
      );
    });

    test('400 throws ServerRestLoreException(400)', () async {
      final repo = writeRepoFor((final request) async =>
          http.Response('{"error":{"code":400,"message":"bad hash"}}', 400),
      credential: () async => 'tok');
      await expectLater(
        repo.postRemark(md5sum: md5, text: 'hi'),
        throwsA(isA<ServerRestLoreException>()
            .having((final e) => e.statusCode, 'statusCode', 400)),
      );
    });
  });

  group('deleteRemark (transport)', () {
    test('DELETE /v1/remarks/<id> with Bearer header', () async {
      final requests = <http.Request>[];
      final repo = writeRepoFor((final request) async {
        requests.add(request);
        return http.Response('', 204);
      }, credential: () async => 'tok');
      await repo.deleteRemark(id: 'r1');
      expect(requests.first.method, 'DELETE');
      expect(requests.first.url.path, '/v1/remarks/r1');
      expect(requests.first.headers['Authorization'], 'Bearer tok');
    });

    test('missing credential throws with no request', () async {
      var calls = 0;
      final repo = writeRepoFor((final request) async {
        calls++;
        return http.Response('', 204);
      });
      await expectLater(repo.deleteRemark(id: 'r1'),
          throwsA(isA<CliCredentialsMissingException>()));
      expect(calls, 0);
    });

    test('404 throws ServerRestLoreException(404)', () async {
      final repo = writeRepoFor(
          (final request) async => http.Response('{}', 404),
          credential: () async => 'tok');
      await expectLater(
          repo.deleteRemark(id: 'r1'),
          throwsA(isA<ServerRestLoreException>()
              .having((final e) => e.statusCode, 'statusCode', 404)));
    });

    test('403 throws ServerRestLoreException(403)', () async {
      final repo = writeRepoFor(
          (final request) async => http.Response('{}', 403),
          credential: () async => 'tok');
      await expectLater(
          repo.deleteRemark(id: 'r1'),
          throwsA(isA<ServerRestLoreException>()
              .having((final e) => e.statusCode, 'statusCode', 403)));
    });
  });
}

/// F2 write-transport fixture: same MockClient seam as [repoFor], plus the
/// credential and sleep seams the write path needs.
ServerRestLoreRepo writeRepoFor(
  final Future<http.Response> Function(http.Request) handler, {
  final Future<String?> Function()? credential,
  final Future<void> Function(Duration)? sleep,
}) =>
    ServerRestLoreRepo(
      baseUrl: 'https://loreapp.xyz',
      client: MockClient(handler),
      credentialProvider: credential,
      sleep: sleep,
    );
