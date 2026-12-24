import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lore_server/lore_server.dart';
import 'package:test/test.dart';

/// FirestoreLoreApi against a MockClient: no network, but asserts the exact
/// REST shapes (collections, fields, preconditions) the app expects.
void main() {
  const project = 'lore-test-project';
  const docs = '/v1/projects/$project/databases/(default)/documents';

  /// Resource-NAME root: commit/write bodies use names WITHOUT the URL
  /// '/v1' prefix (Firestore 400s on a prefixed name — live prod failure
  /// 2026-12-16).
  const resourceDocs = 'projects/$project/databases/(default)/documents';
  const md5 = '0123456789abcdef0123456789abcdef';

  Map<String, dynamic> str(final String value) =>
      <String, dynamic>{'stringValue': value};

  http.Response jsonResponse(final Object? body, [final int status = 200]) =>
      http.Response(jsonEncode(body), status,
          headers: <String, String>{'content-type': 'application/json'});

  FirestoreLoreApi apiWith(
    final Future<http.Response> Function(http.Request) handle, [
    final List<http.Request>? recorded,
  ]) =>
      FirestoreLoreApi(
        projectId: project,
        client: MockClient((final request) async {
          recorded?.add(request);
          return handle(request);
        }),
      );

  group('loadArtifact', () {
    test('GETs the artifact doc and maps the doc id as the join key', () async {
      final recorded = <http.Request>[];
      final api = apiWith((final r) async {
        expect(r.method, 'GET');
        expect(r.url.path, '$docs/artifacts/$md5');
        return jsonResponse(<String, dynamic>{
          'name': '$docs/artifacts/$md5',
          'fields': <String, dynamic>{
            'name': str('/home/me/paper.pdf'),
            'md5': str(md5),
            'sha256': str('abc123'),
          },
        });
      }, recorded);
      final artifact = await api.loadArtifact(LoreHash.tryParse(md5)!);
      expect(artifact, isNotNull);
      expect(artifact!.md5sum, md5);
      expect(artifact.path, '/home/me/paper.pdf');
      expect(artifact.sha256, 'abc123');
      expect(recorded, hasLength(1));
    });

    test('404 maps to null', () async {
      final api = apiWith((final r) async => http.Response('{}', 404));
      expect(await api.loadArtifact(LoreHash.tryParse(md5)!), isNull);
    });

    test('5xx maps to LoreApiException', () async {
      final api = apiWith((final r) async => jsonResponse(
            <String, dynamic>{
              'error': <String, dynamic>{'message': 'internal'},
            },
            500,
          ));
      await expectLater(
        api.loadArtifact(LoreHash.tryParse(md5)!),
        throwsA(isA<LoreApiException>()
            .having((final e) => e.statusCode, 'statusCode', 500)),
      );
    });
  });

  group('createRemark', () {
    test('commits a create with artifactMd5/userId/text + server timestamp',
        () async {
      late Map<String, dynamic> commitBody;
      final api = apiWith((final r) async {
        expect(r.method, 'POST');
        expect(r.url.path, '$docs:commit');
        commitBody = jsonDecode(r.body) as Map<String, dynamic>;
        final update = (commitBody['writes'] as List<dynamic>)
            .cast<Map<String, dynamic>>()
            .first['update'] as Map<String, dynamic>;
        final name = update['name']! as String;
        return jsonResponse(<String, dynamic>{
          'writeResults': <dynamic>[
            <String, dynamic>{
              'document': <String, dynamic>{
                'name': name,
                'fields': <String, dynamic>{
                  'artifactMd5': str(md5),
                  'userId': str('alice'),
                  'text': str('hello'),
                  'createdAt': <String, dynamic>{
                    'timestampValue': '2026-12-12T12:00:00Z',
                  },
                },
              },
            },
          ],
        });
      });

      final remark = await api.createRemark(
          artifactKey: md5, userId: 'alice', text: 'hello');

      final writes = commitBody['writes'] as List<dynamic>;
      expect(writes, hasLength(2));
      final update =
          (writes[0] as Map<String, dynamic>)['update'] as Map<String, dynamic>;
      // Resource names must NOT carry the URL '/v1' prefix.
      expect(update['name'], startsWith('$resourceDocs/remarks/'));
      expect(update['name'], isNot(contains('/v1/')));
      final fields = update['fields'] as Map<String, dynamic>;
      expect(fields['artifactMd5'], <String, dynamic>{'stringValue': md5});
      expect(fields['userId'], <String, dynamic>{'stringValue': 'alice'});
      expect(fields['text'], <String, dynamic>{'stringValue': 'hello'});
      expect((writes[0] as Map<String, dynamic>)['currentDocument'],
          <String, dynamic>{'exists': false});
      final transform = (writes[1] as Map<String, dynamic>)['transform']
          as Map<String, dynamic>;
      expect(transform['document'], startsWith('$resourceDocs/remarks/'));
      expect(transform['document'], isNot(contains('/v1/')));
      expect(
          (transform['fieldTransforms'] as List<dynamic>)
              .cast<Map<String, dynamic>>()
              .single['setToServerValue'],
          'REQUEST_TIME');

      expect(remark.text, 'hello');
      expect(remark.userId, 'alice');
      expect(remark.id, isNotNull);
      expect(remark.timestamp, DateTime.parse('2026-12-12T12:00:00Z'));
    });

    test('a field-less commit echo is backfilled from the write inputs',
        () async {
      // Live prod 2026-12-18: a commit carrying the createdAt transform
      // echoed a document WITHOUT its fields, so the 201 answered
      // text:"" — an agent could read that as a lost remark. The echo
      // must show what was written.
      final api = apiWith((final r) async => jsonResponse(<String, dynamic>{
            'writeResults': <dynamic>[
              <String, dynamic>{
                'document': <String, dynamic>{
                  'name': '$resourceDocs/remarks/r9',
                },
              },
            ],
          }));
      final created = await api.createRemark(
          artifactKey: md5, userId: 'agent:hermes', text: 'the remark');
      expect(created.text, 'the remark');
      expect(created.userId, 'agent:hermes');
      expect(created.id, isNotNull);
    });
  });

  group('loadRemarks', () {
    test('runQuery on remarks by artifactMd5, createdAt DESC', () async {
      late Map<String, dynamic> query;
      final api = apiWith((final r) async {
        expect(r.method, 'POST');
        expect(r.url.path, '$docs:runQuery');
        query = jsonDecode(r.body) as Map<String, dynamic>;
        return jsonResponse(<dynamic>[
          <String, dynamic>{
            'document': <String, dynamic>{
              'name': '$docs/remarks/r1',
              'fields': <String, dynamic>{
                'text': str('First!'),
                'userId': str('alice'),
                'createdAt': <String, dynamic>{
                  'timestampValue': '2026-12-12T11:00:00Z',
                },
              },
            },
          },
        ]);
      });

      final remarks = await api.loadRemarks(md5);
      final structured = query['structuredQuery'] as Map<String, dynamic>;
      expect(
          (structured['from'] as List<dynamic>)
              .cast<Map<String, dynamic>>()
              .single['collectionId'],
          'remarks');
      final filter = (structured['where']
          as Map<String, dynamic>)['fieldFilter'] as Map<String, dynamic>;
      expect((filter['field'] as Map<String, dynamic>)['fieldPath'],
          'artifactMd5');
      expect(filter['value'], <String, dynamic>{'stringValue': md5});
      expect(
          (structured['orderBy'] as List<dynamic>)
              .cast<Map<String, dynamic>>()
              .single['direction'],
          'DESCENDING');

      expect(remarks, hasLength(1));
      expect(remarks.single.id, 'r1');
      expect(remarks.single.text, 'First!');
      expect(remarks.single.userId, 'alice');
    });

    test('handles concatenated-object stream bodies', () async {
      final api =
          apiWith((final r) async => http.Response('{"a":1}{"b":2}', 200));
      expect(await api.loadRemarks(md5), isEmpty);
    });
  });

  group('deleteRemark', () {
    test('DELETEs the doc', () async {
      final recorded = <http.Request>[];
      final api =
          apiWith((final r) async => http.Response('{}', 200), recorded);
      await api.deleteRemark('r1');
      expect(recorded.single.method, 'DELETE');
      expect(recorded.single.url.path, '$docs/remarks/r1');
    });

    test('404 surfaces as LoreApiException(404)', () async {
      final api = apiWith((final r) async => http.Response('{}', 404));
      await expectLater(
        api.deleteRemark('gone'),
        throwsA(isA<LoreApiException>()
            .having((final e) => e.statusCode, 'statusCode', 404)),
      );
    });
  });

  group('mintArtifact', () {
    test('absent doc: commits with the app field shape, no /v1 in the name',
        () async {
      final recorded = <http.Request>[];
      final api = apiWith((final r) async {
        if (r.method == 'GET') return http.Response('{}', 404);
        return jsonResponse(<String, dynamic>{});
      }, recorded);
      await api.mintArtifact(md5sum: md5, name: 'Song — Album (1975)');
      expect(recorded, hasLength(2));
      expect(recorded.first.method, 'GET');
      final commit = recorded.last;
      expect(commit.method, 'POST');
      expect(commit.url.path, '$docs:commit');
      final body = jsonDecode(commit.body) as Map<String, dynamic>;
      final write =
          (body['writes'] as List<dynamic>).first as Map<String, dynamic>;
      expect((write['update'] as Map<String, dynamic>)['name'],
          '$resourceDocs/artifacts/$md5');
      final fields = (write['update'] as Map<String, dynamic>)['fields']
          as Map<String, dynamic>;
      expect(fields['name'], str('Song — Album (1975)'));
      expect(fields['md5'], str(md5));
      expect(fields['path'], str('Song — Album (1975)'));
      expect(write['currentDocument'], <String, dynamic>{'exists': false});
    });

    test('existing doc: no write at all (first creator wins)', () async {
      final recorded = <http.Request>[];
      final api = apiWith((final r) async {
        expect(r.method, 'GET');
        return jsonResponse(<String, dynamic>{
          'name': '$docs/artifacts/$md5',
          'fields': <String, dynamic>{'md5': str(md5)},
        });
      }, recorded);
      await api.mintArtifact(md5sum: md5, name: 'renamer');
      expect(recorded.single.method, 'GET');
    });

    test('a lost create race (already exists) is a no-op, not an error',
        () async {
      final api = apiWith((final r) async {
        if (r.method == 'GET') return http.Response('{}', 404);
        return jsonResponse(<String, dynamic>{
          'error': <String, dynamic>{
            'message': 'Document already exists.',
            'status': 'ABORTED',
          }
        }, 400);
      });
      await api.mintArtifact(md5sum: md5);
    });
  });

  test('loadRemark maps userId for ownership checks', () async {
    final api = apiWith((final r) async => jsonResponse(<String, dynamic>{
          'name': '$docs/remarks/r1',
          'fields': <String, dynamic>{
            'text': str('mine'),
            'userId': str('alice'),
          },
        }));
    final remark = await api.loadRemark('r1');
    expect(remark?.userId, 'alice');
  });
}
