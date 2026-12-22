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

  test('postRemark is F2-gated in this build', () async {
    final repo = repoFor((final request) async => http.Response('', 200));
    await expectLater(
      repo.postRemark(md5sum: md5, text: 'x', name: 'opt-in'),
      throwsA(isA<UnsupportedError>()),
    );
  });
}
