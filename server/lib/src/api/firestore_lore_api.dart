import 'dart:convert';

import 'package:http/http.dart' as http;

import 'firestore_value_codec.dart';
import 'lore_api.dart';
import '../models.dart';

/// [LoreApi] over the Cloud Firestore REST API
/// (`firestore.googleapis.com/v1`), authenticated with Google service-account
/// credentials (ADC: `GOOGLE_APPLICATION_CREDENTIALS`); project id from
/// `FIREBASE_PROJECT_ID`.
///
/// Document shapes match the app exactly (see `firestore_value_codec.dart`):
/// `artifacts/<md5>` and `remarks/<id>`, same fields the Flutter app and
/// `lib/repo/firestore_rest_repo.dart` read/write.
///
/// The [http.Client] is injected — production passes one from
/// `googleapis_auth`'s `clientViaServiceAccount` (auto-refreshing OAuth
/// token); tests pass a `MockClient`. NO live network access happens in
/// this package's tests or in local dev.
class FirestoreLoreApi implements LoreApi {
  FirestoreLoreApi({
    required this.projectId,
    required final http.Client client,
  }) : _client = client;

  /// Firestore REST scope for the service-account client.
  static const String datastoreScope =
      'https://www.googleapis.com/auth/datastore';

  final String projectId;
  final http.Client _client;

  static const String _host = 'firestore.googleapis.com';

  /// URL path root (REST endpoints are `/v1/...`).
  String get _documentsRoot =>
      '/v1/projects/$projectId/databases/(default)/documents';

  /// Resource-NAME root for commit/write bodies: Firestore document names
  /// are `projects/.../documents/...` — NO `/v1` prefix (a prefixed name
  /// makes Firestore answer 400 "lacks projects at index 0"; same bug as
  /// FirestoreAgentStore, caught live on prod 2026-12-16).
  String get _resourceRoot =>
      'projects/$projectId/databases/(default)/documents';

  @override
  Future<Artifact?> loadArtifact(final LoreHash hash) async {
    if (hash.isRecordKey) {
      final json =
          await _request('GET', '$_documentsRoot/artifacts/${hash.value}');
      if (json == null) return null;
      final fields =
          decodeFields(json['fields'] as Map<String, dynamic>?) ?? const {};
      return Artifact(
        md5sum: documentId(json), // doc id IS the join key, never the field
        path: fields['name'] as String? ?? fields['path'] as String? ?? '',
        sha256: fields['sha256'] as String?,
      );
    }
    // Alias formats: query the record's stored digest field. Single-field
    // equality — Firestore auto-indexes it, no composite provisioning.
    // Records that never stored this digest are invisible here even
    // though they exist (permanence invariant lives with the caller:
    // an alias miss is "not resolvable", never "unknown").
    final docs = await _runQuery(
      collection: 'artifacts',
      where: fieldEquals(_aliasField(hash.format), hash.value),
    );
    if (docs.isEmpty) return null;
    final fields =
        decodeFields(docs.first['fields'] as Map<String, dynamic>?) ?? const {};
    return Artifact(
      md5sum: documentId(docs.first),
      path: fields['name'] as String? ?? fields['path'] as String? ?? '',
      sha256: fields['sha256'] as String?,
    );
  }

  /// The record field an alias [format] is stored in. Adding a hash
  /// format = one case here (plus the field the app writes).
  static String _aliasField(final HashFormat format) {
    switch (format) {
      case HashFormat.sha256:
        return 'sha256';
      case HashFormat.md5:
        throw ArgumentError.value(format, 'format', 'record key, not alias');
    }
  }

  @override
  Future<List<Remark>> loadRemarks(final String artifactKey) async {
    final docs = await _runQuery(
      collection: 'remarks',
      where: fieldEquals('artifactMd5', artifactKey),
      orderBy: <Map<String, dynamic>>[
        <String, dynamic>{
          'field': <String, dynamic>{'fieldPath': 'createdAt'},
          'direction': 'DESCENDING',
        },
      ],
    );
    return docs.map(remarkFromDocument).toList();
  }

  @override
  Future<Remark?> loadRemark(final String id) async {
    final json = await _request('GET', '$_documentsRoot/remarks/$id');
    return json == null ? null : remarkFromDocument(json);
  }

  @override
  Future<Remark> createRemark({
    required final String artifactKey,
    required final String userId,
    required final String text,
  }) async {
    final name = '$_resourceRoot/remarks/${generateFirestoreId()}';
    final json = await _request('POST', '$_documentsRoot:commit', body: {
      'writes': <dynamic>[
        {
          'update': <String, dynamic>{
            'name': name,
            'fields': encodeFields(<String, Object?>{
              // Wire field name is the app's contract (artifactMd5) —
              // the VALUE is whatever the record key format is today.
              'artifactMd5': artifactKey,
              'userId': userId,
              'text': text,
            }),
          },
          // Create-only precondition (mirrors the app's writes).
          'currentDocument': <String, dynamic>{'exists': false},
        },
        {
          'transform': <String, dynamic>{
            'document': name,
            'fieldTransforms': <dynamic>[
              <String, dynamic>{
                'fieldPath': 'createdAt',
                'setToServerValue': 'REQUEST_TIME',
              },
            ],
          },
        },
      ],
    });
    // commit returns writeResults[0].document — the stored doc with the
    // server-assigned createdAt. Fall back to a name-only reconstruction.
    final results = json?['writeResults'] as List<dynamic>?;
    final document = (results?.isNotEmpty ?? false)
        ? (results!.first as Map<String, dynamic>)['document']
            as Map<String, dynamic>?
        : null;
    final stored =
        remarkFromDocument(document ?? <String, dynamic>{'name': name});
    // A commit carrying a server transform can echo a document without
    // its fields (live prod 2026-12-18: the 201 answered text:"" while
    // the stored remark was complete). Backfill from the write inputs so
    // the caller always sees what was stored — an agent reading an empty
    // echo would reasonably conclude its remark was lost.
    return Remark(
      id: stored.id,
      text: stored.text.isEmpty ? text : stored.text,
      userId: (stored.userId ?? '').isEmpty ? userId : stored.userId,
      timestamp: stored.timestamp,
    );
  }

  @override
  Future<void> mintArtifact({
    required final String md5sum,
    final String? name,
  }) async {
    // Create-if-absent, first creator wins (the app's rule — see
    // FirestoreLoreRepo.saveArtifact). A concurrent creator winning the
    // race is a no-op, not an error.
    final existing = await _request('GET', '$_documentsRoot/artifacts/$md5sum');
    if (existing != null) return;
    await _request('POST', '$_documentsRoot:commit',
        body: {
          'writes': <dynamic>[
            {
              'update': <String, dynamic>{
                'name': '$_resourceRoot/artifacts/$md5sum',
                // Same field shape the app writes: name, denormalized md5,
                // path. sha256 is an internal alias field the app may add
                // later; server mints never carry one.
                'fields': encodeFields(<String, Object?>{
                  'name': name ?? '',
                  'md5': md5sum,
                  'path': name ?? '',
                }),
              },
              'currentDocument': <String, dynamic>{'exists': false},
            },
          ],
        },
        tolerateConflict: true);
  }

  @override
  Future<void> deleteRemark(final String id) async {
    final json = await _request('DELETE', '$_documentsRoot/remarks/$id',
        notFound404: true);
    if (json == null) {
      throw LoreApiException(404, 'remark $id not found');
    }
  }

  @override
  Future<String?> readinessProblem() async {
    // No network probe on the request path for the v1 scaffold: Firestore
    // reachability is exercised by GET /v1/artifacts/<md5> itself. A real
    // readiness ping belongs with the live-infra bring-up (WP-SERVER
    // console steps).
    return null;
  }

  // ------------------------------------------------------------------ REST

  /// One Firestore REST call; null on 404. Throws [LoreApiException] with
  /// the backend status/message otherwise — except a create-only commit
  /// whose precondition failed (the document already exists), which is a
  /// benign race for [tolerateConflict] callers and returns null.
  Future<Map<String, dynamic>?> _request(
    final String method,
    final String path, {
    final Map<String, dynamic>? body,
    final bool notFound404 = false,
    final bool tolerateConflict = false,
  }) async {
    final request = http.Request(method, Uri.https(_host, path))
      ..headers.addAll(<String, String>{
        'content-type': 'application/json; charset=utf-8',
      });
    if (body != null) request.body = jsonEncode(body);
    final http.Response response;
    try {
      response = await http.Response.fromStream(await _client.send(request));
    } on Exception catch (e) {
      throw LoreApiException(0, 'transport failure: $e');
    }
    if (response.statusCode == 404 && !notFound404) return null;
    Map<String, dynamic>? json;
    if (response.body.trim().isNotEmpty) {
      try {
        json = jsonDecode(response.body) as Map<String, dynamic>;
      } on FormatException {
        json = null;
      }
    }
    if (response.statusCode >= 400) {
      final error = json?['error'] as Map<String, dynamic>?;
      final message = error?['message'] as String? ?? '';
      if (tolerateConflict &&
          (response.statusCode == 400 || response.statusCode == 409) &&
          message.toLowerCase().contains('exists')) {
        return null; // create-only precondition lost a benign race.
      }
      throw LoreApiException(
        response.statusCode,
        error?['message'] as String? ??
            error?['status'] as String? ??
            response.body,
      );
    }
    return json;
  }

  /// `documents:runQuery` → matching documents (full REST document JSON).
  ///
  /// runQuery streams one JSON object per result batch; the whole body is
  /// either a JSON array or concatenated objects (same tolerance as the
  /// app's `RestLoreRepo._decodeRunQuery`).
  Future<List<Map<String, dynamic>>> _runQuery({
    required final String collection,
    required final Map<String, dynamic> where,
    final List<Map<String, dynamic>>? orderBy,
  }) async {
    final structured = <String, dynamic>{
      'from': <dynamic>[
        <String, dynamic>{'collectionId': collection, 'allDescendants': false},
      ],
      'where': where,
      if (orderBy != null) 'orderBy': orderBy,
    };
    final request =
        http.Request('POST', Uri.https(_host, '$_documentsRoot:runQuery'))
          ..headers.addAll(<String, String>{
            'content-type': 'application/json; charset=utf-8',
          })
          ..body = jsonEncode(<String, dynamic>{'structuredQuery': structured});
    final http.Response response;
    try {
      response = await http.Response.fromStream(await _client.send(request));
    } on Exception catch (e) {
      throw LoreApiException(0, 'transport failure: $e');
    }
    final chunks = _decodeRunQueryChunks(response.body);
    if (response.statusCode >= 400) {
      final error = chunks.isEmpty
          ? null
          : chunks.first['error'] as Map<String, dynamic>?;
      throw LoreApiException(
        response.statusCode,
        error?['message'] as String? ?? response.body,
      );
    }
    return <Map<String, dynamic>>[
      for (final chunk in chunks)
        if (chunk['document'] != null)
          chunk['document']! as Map<String, dynamic>,
    ];
  }

  static List<Map<String, dynamic>> _decodeRunQueryChunks(final String body) {
    final trimmed = body.trim();
    if (trimmed.isEmpty) return const <Map<String, dynamic>>[];
    if (trimmed.startsWith('[')) {
      return (jsonDecode(trimmed) as List<dynamic>)
          .cast<Map<String, dynamic>>();
    }
    // Concatenated objects: split top-level {...} blocks by brace depth.
    final objects = <Map<String, dynamic>>[];
    var depth = 0;
    var start = 0;
    var inString = false;
    var escape = false;
    for (var i = 0; i < trimmed.length; i++) {
      final c = trimmed[i];
      if (escape) {
        escape = false;
      } else if (c == r'\') {
        escape = true;
      } else if (c == '"') {
        inString = !inString;
      } else if (!inString && c == '{') {
        if (depth == 0) start = i;
        depth++;
      } else if (!inString && c == '}') {
        depth--;
        if (depth == 0) {
          objects.add(jsonDecode(trimmed.substring(start, i + 1))
              as Map<String, dynamic>);
        }
      }
    }
    return objects;
  }

  static Remark remarkFromDocument(final Map<String, dynamic> doc) {
    final fields =
        decodeFields(doc['fields'] as Map<String, dynamic>?) ?? const {};
    return Remark(
      id: documentId(doc),
      text: fields['text'] as String? ?? '',
      userId: fields['userId'] as String?,
      timestamp: (fields['createdAt'] as DateTime?)?.toUtc(),
    );
  }
}
