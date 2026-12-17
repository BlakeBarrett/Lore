/// Agent accounts: the identity seam for agent-authored remarks.
///
/// An **agent** is a named, server-issued identity owned by a signed-in
/// Lore user (owner decision 2026-12-14). Each agent has a long-lived
/// bearer token (`lore_agent_<random>`); only its SHA-256 hash is stored.
/// Presenting the token on a write path (REST `POST /v1/.../remarks` or the
/// MCP `lore_post_remark` tool) authors the remark as `agent:<slug>`.
///
/// Storage: Firestore collection `agents`, doc id = slug. The collection
/// is SERVER-MANAGED ONLY — `firestore.rules` has no `match` block for it,
/// so clients are default-denied; every read/write goes through this
/// store on the service account. Token hashes never leave the server:
/// management routes and `toPublicJson` strip them.
///
/// Implementations: [InMemoryAgentStore] (dev/tests) and
/// [FirestoreAgentStore] (production, Firestore REST over the same
/// service-account client as `FirestoreLoreApi`). Like [LoreApi],
/// implementations throw [AgentStoreException] on backend failure.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:pointycastle/digests/sha256.dart';

import 'firestore_value_codec.dart';
import 'lore_api.dart' show LoreApiException;

/// The bearer prefix that marks an agent token (also the discriminator the
/// auth middleware uses to choose agent vs Firebase verification).
const String kAgentTokenPrefix = 'lore_agent_';

/// Agent slugs: 2-32 chars, lowercase alphanumeric + dash, must start
/// alphanumeric. Also the Firestore document id and the remark's
/// `agent:<slug>` userId suffix.
final RegExp kAgentSlugPattern = RegExp(r'^[a-z0-9][a-z0-9-]{1,31}$');

/// Generates a fresh agent token: prefix + 32 secure random bytes,
/// base64url without padding (~53 chars total).
String generateAgentToken({final Random? random}) {
  final rng = random ?? Random.secure();
  final bytes =
      Uint8List.fromList(List<int>.generate(32, (final _) => rng.nextInt(256)));
  final body = base64Url.encode(bytes).replaceAll('=', '');
  return '$kAgentTokenPrefix$body';
}

/// True when [token] LOOKS like an agent token (prefix only — callers must
/// still resolve it; this is the cheap discriminator, never the check).
bool looksLikeAgentToken(final String token) =>
    token.startsWith(kAgentTokenPrefix);

/// SHA-256 hex of [token] — the only form ever persisted.
String hashAgentToken(final String token) {
  final digest =
      SHA256Digest().process(Uint8List.fromList(utf8.encode(token))).toList();
  final hex = StringBuffer();
  for (final b in digest) {
    hex.write(b.toRadixString(16).padLeft(2, '0'));
  }
  return hex.toString();
}

/// A stored agent account. [tokenHash] is server-side only — use
/// [toPublicJson] for anything leaving the process.
class AgentAccount {
  AgentAccount({
    required this.slug,
    required this.displayName,
    required this.ownerUid,
    required this.tokenHash,
    this.createdAt,
    this.revokedAt,
  });

  /// Build from a decoded Firestore `fields` map.
  factory AgentAccount.fromFields(final Map<String, dynamic> fields) =>
      AgentAccount(
        slug: fields['slug'] as String? ?? '',
        displayName: fields['displayName'] as String? ?? '',
        ownerUid: fields['ownerUid'] as String? ?? '',
        tokenHash: fields['tokenHash'] as String? ?? '',
        createdAt: fields['createdAt'] as DateTime?,
        revokedAt: fields['revokedAt'] as DateTime?,
      );

  final String slug;
  final String displayName;

  /// Firebase Auth uid of the owning user; management routes scope to it.
  final String ownerUid;

  /// SHA-256 hex of the agent token. NEVER serialize to clients.
  final String tokenHash;

  final DateTime? createdAt;
  final DateTime? revokedAt;

  bool get isRevoked => revokedAt != null;

  /// The remark `userId` an agent's writes are stamped with.
  String get remarkUserId => 'agent:$slug';

  /// Public shape (management API / app panel): no tokenHash.
  Map<String, dynamic> toPublicJson() => <String, dynamic>{
        'slug': slug,
        'displayName': displayName,
        'ownerUid': ownerUid,
        if (createdAt != null)
          'createdAt': createdAt!.toUtc().toIso8601String(),
        if (revokedAt != null)
          'revokedAt': revokedAt!.toUtc().toIso8601String(),
      };
}

/// A freshly created agent plus its plaintext token — shown ONCE at
/// issuance; the store keeps only the hash.
class IssuedAgentToken {
  IssuedAgentToken({required this.agent, required this.token});

  final AgentAccount agent;
  final String token;
}

/// Agent-store failure carrying an HTTP-ish status (409 slug collision,
/// 404 unknown/not-your-agent, 0 transport failure).
class AgentStoreException implements Exception {
  AgentStoreException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  @override
  String toString() => 'AgentStoreException($statusCode): $message';
}

abstract class AgentStore {
  /// The account for [token], or null when unknown OR revoked. Cached
  /// implementations may serve this without a backend round-trip.
  Future<AgentAccount?> resolveActiveByToken(final String token);

  /// Creates an agent owned by [ownerUid] and returns its token ONCE.
  /// Throws [AgentStoreException] 400 (bad slug/display name) or 409
  /// (slug taken).
  Future<IssuedAgentToken> createAgent({
    required final String slug,
    required final String displayName,
    required final String ownerUid,
  });

  /// The caller's agents (revoked included, newest last), for the
  /// management UI. Never includes token material.
  Future<List<AgentAccount>> listForOwner(final String ownerUid);

  /// Marks [slug] revoked, only when [ownerUid] owns it. Idempotent:
  /// revoking an already-revoked agent succeeds. Throws 404 when the
  /// slug does not exist or belongs to someone else (never disclose
  /// which).
  Future<AgentAccount> revokeAgent({
    required final String slug,
    required final String ownerUid,
  });
}

/// [AgentStore] over process memory: local dev and every route test.
class InMemoryAgentStore implements AgentStore {
  final Map<String, AgentAccount> _bySlug = <String, AgentAccount>{};

  @override
  Future<AgentAccount?> resolveActiveByToken(final String token) async {
    final hash = hashAgentToken(token);
    for (final account in _bySlug.values) {
      if (account.tokenHash == hash) {
        return account.isRevoked ? null : account;
      }
    }
    return null;
  }

  @override
  Future<IssuedAgentToken> createAgent({
    required final String slug,
    required final String displayName,
    required final String ownerUid,
  }) async {
    validateAgentInput(slug: slug, displayName: displayName);
    if (_bySlug.containsKey(slug)) {
      throw AgentStoreException(409, 'agent slug "$slug" is already taken');
    }
    final token = generateAgentToken();
    final account = AgentAccount(
      slug: slug,
      displayName: displayName,
      ownerUid: ownerUid,
      tokenHash: hashAgentToken(token),
      createdAt: DateTime.now().toUtc(),
    );
    _bySlug[slug] = account;
    return IssuedAgentToken(agent: account, token: token);
  }

  @override
  Future<List<AgentAccount>> listForOwner(final String ownerUid) async {
    final owned =
        _bySlug.values.where((final a) => a.ownerUid == ownerUid).toList()
          ..sort((final a, final b) {
            final at = a.createdAt, bt = b.createdAt;
            if (at == null || bt == null) return 0;
            return at.compareTo(bt);
          });
    return owned;
  }

  @override
  Future<AgentAccount> revokeAgent({
    required final String slug,
    required final String ownerUid,
  }) async {
    final account = _bySlug[slug];
    if (account == null || account.ownerUid != ownerUid) {
      throw AgentStoreException(404, 'agent $slug not found');
    }
    final revoked = AgentAccount(
      slug: account.slug,
      displayName: account.displayName,
      ownerUid: account.ownerUid,
      tokenHash: account.tokenHash,
      createdAt: account.createdAt,
      revokedAt: account.revokedAt ?? DateTime.now().toUtc(),
    );
    _bySlug[slug] = revoked;
    return revoked;
  }
}

/// Shared input validation for both implementations (and the CLI).
void validateAgentInput({
  required final String slug,
  required final String displayName,
}) {
  if (!kAgentSlugPattern.hasMatch(slug)) {
    throw AgentStoreException(
        400,
        'slug must match $kAgentSlugPattern (2-32 lowercase '
        'alphanumeric/dash characters, starting alphanumeric)');
  }
  final name = displayName.trim();
  if (name.isEmpty || name.length > 64) {
    throw AgentStoreException(
        400, 'displayName must be 1-64 characters after trimming');
  }
}

/// [AgentStore] over the Cloud Firestore REST API with the same
/// service-account [http.Client] as `FirestoreLoreApi` (injected —
/// production passes `googleapis_auth`'s auto-refreshing client; tests
/// pass a MockClient; no live network in tests).
///
/// Active-token lookups are cached in memory for [cacheTtl] so the write
/// hot path does not hit Firestore per request; revocation propagates
/// within the TTL (and immediately within this instance via
/// [_cache.remove]).
class FirestoreAgentStore implements AgentStore {
  FirestoreAgentStore({
    required this.projectId,
    required final http.Client client,
    this.cacheTtl = const Duration(seconds: 60),
    final int Function()? clock,
  })  : _client = client,
        _now = clock ?? (() => DateTime.now().millisecondsSinceEpoch);

  final String projectId;
  final http.Client _client;
  final Duration cacheTtl;
  final int Function() _now;

  static const String _host = 'firestore.googleapis.com';
  static const String _collection = 'agents';

  /// URL path root (REST endpoints are `/v1/...`).
  String get _documentsRoot =>
      '/v1/projects/$projectId/databases/(default)/documents';

  /// Resource-NAME root for commit/write bodies: Firestore document names
  /// are `projects/.../documents/...` — NO `/v1` prefix (it means the
  /// server answers 400 "lacks projects at index 0"; caught live on prod
  /// 2026-12-16 when agent creation failed).
  String get _resourceRoot =>
      'projects/$projectId/databases/(default)/documents';

  final Map<String, _CachedAccount> _cache = <String, _CachedAccount>{};

  @override
  Future<AgentAccount?> resolveActiveByToken(final String token) async {
    if (!looksLikeAgentToken(token)) return null;
    final hash = hashAgentToken(token);
    final nowMs = _now();
    final cached = _cache[hash];
    if (cached != null) {
      if (cached.expiresMs > nowMs) return cached.account;
      _cache.remove(hash);
    }
    // Doc id is the slug; tokenHash is a FIELD — lookup is a query.
    // (No composite index needed: single fieldEquals filter.)
    final docs = await _runQuery(<String, dynamic>{
      'from': <dynamic>[
        <String, dynamic>{
          'collectionId': _collection,
          'allDescendants': false,
        },
      ],
      'where': fieldEquals('tokenHash', hash),
    });
    if (docs.isEmpty) return null;
    final account = _accountFromDocument(docs.first);
    if (account.isRevoked) return null;
    _cache[hash] = _CachedAccount(
      account: account,
      expiresMs: nowMs + cacheTtl.inMilliseconds,
    );
    return account;
  }

  @override
  Future<IssuedAgentToken> createAgent({
    required final String slug,
    required final String displayName,
    required final String ownerUid,
  }) async {
    validateAgentInput(slug: slug, displayName: displayName);
    final token = generateAgentToken();
    final name = '$_resourceRoot/$_collection/$slug';
    final now = DateTime.now().toUtc();
    try {
      await _request('POST', '$_documentsRoot:commit', body: <String, dynamic>{
        'writes': <dynamic>[
          {
            'update': <String, dynamic>{
              'name': name,
              'fields': encodeFields(<String, Object?>{
                'slug': slug,
                'displayName': displayName.trim(),
                'ownerUid': ownerUid,
                'tokenHash': hashAgentToken(token),
                'createdAt': now,
              }),
            },
            // Uniqueness: the create-only precondition IS the collision
            // check (Firestore answers 409 ALREADY_EXISTS).
            'currentDocument': <String, dynamic>{'exists': false},
          },
        ],
      });
    } on LoreApiException catch (e) {
      if (e.statusCode == 409) {
        throw AgentStoreException(409, 'agent slug "$slug" is already taken');
      }
      rethrow;
    }
    final account = AgentAccount(
      slug: slug,
      displayName: displayName.trim(),
      ownerUid: ownerUid,
      tokenHash: hashAgentToken(token),
      createdAt: now,
    );
    return IssuedAgentToken(agent: account, token: token);
  }

  @override
  Future<List<AgentAccount>> listForOwner(final String ownerUid) async {
    final docs = await _runQuery(<String, dynamic>{
      'from': <dynamic>[
        <String, dynamic>{'collectionId': _collection, 'allDescendants': false},
      ],
      'where': fieldEquals('ownerUid', ownerUid),
      'orderBy': <Map<String, dynamic>>[
        <String, dynamic>{
          'field': <String, dynamic>{'fieldPath': 'createdAt'},
          'direction': 'ASCENDING',
        },
      ],
    });
    return docs.map(_accountFromDocument).toList();
  }

  @override
  Future<AgentAccount> revokeAgent({
    required final String slug,
    required final String ownerUid,
  }) async {
    final doc = await _loadDoc(slug);
    final account = doc == null ? null : _accountFromDocument(doc);
    if (account == null || account.ownerUid != ownerUid) {
      throw AgentStoreException(404, 'agent $slug not found');
    }
    if (!account.isRevoked) {
      // Transform-only write: stamp revokedAt with server time on the
      // existing doc (the exists precondition also guards a racing delete).
      await _request('POST', '$_documentsRoot:commit', body: <String, dynamic>{
        'writes': <dynamic>[
          {
            'transform': <String, dynamic>{
              'document': '$_resourceRoot/$_collection/$slug',
              'fieldTransforms': <dynamic>[
                <String, dynamic>{
                  'fieldPath': 'revokedAt',
                  'setToServerValue': 'REQUEST_TIME',
                },
              ],
            },
            'currentDocument': <String, dynamic>{'exists': true},
          },
        ],
      });
      _cache.remove(account.tokenHash);
    }
    return AgentAccount(
      slug: account.slug,
      displayName: account.displayName,
      ownerUid: account.ownerUid,
      tokenHash: account.tokenHash,
      createdAt: account.createdAt,
      revokedAt: account.revokedAt ?? DateTime.now().toUtc(),
    );
  }

  // ------------------------------------------------------------------ REST

  Future<Map<String, dynamic>?> _loadDoc(final String slug) async =>
      _request('GET', '$_documentsRoot/$_collection/$slug');

  /// One Firestore REST call; null on 404, [LoreApiException] otherwise
  /// (same contract as `FirestoreLoreApi._request`).
  Future<Map<String, dynamic>?> _request(
    final String method,
    final String path, {
    final Map<String, dynamic>? body,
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
    if (response.statusCode == 404) return null;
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
      throw LoreApiException(
        response.statusCode,
        error?['message'] as String? ??
            error?['status'] as String? ??
            response.body,
      );
    }
    return json;
  }

  Future<List<Map<String, dynamic>>> _runQuery(
      final Map<String, dynamic> structured) async {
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
    if (response.statusCode >= 400) {
      throw LoreApiException(response.statusCode, response.body);
    }
    final trimmed = response.body.trim();
    if (trimmed.isEmpty) return const <Map<String, dynamic>>[];
    final decoded = trimmed.startsWith('[')
        ? (jsonDecode(trimmed) as List<dynamic>)
        : _splitTopLevelObjects(trimmed);
    return <Map<String, dynamic>>[
      for (final chunk in decoded.cast<Map<String, dynamic>>())
        if (chunk['document'] != null)
          chunk['document']! as Map<String, dynamic>,
    ];
  }

  static List<dynamic> _splitTopLevelObjects(final String body) {
    final objects = <dynamic>[];
    var depth = 0;
    var start = 0;
    var inString = false;
    var escape = false;
    for (var i = 0; i < body.length; i++) {
      final c = body[i];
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
          objects.add(jsonDecode(body.substring(start, i + 1)));
        }
      }
    }
    return objects;
  }

  static AgentAccount _accountFromDocument(final Map<String, dynamic> doc) {
    final fields =
        decodeFields(doc['fields'] as Map<String, dynamic>?) ?? const {};
    // Doc id IS the slug (creation writes it both places); trust the id.
    return AgentAccount.fromFields(<String, dynamic>{
      ...fields,
      'slug': documentId(doc),
    });
  }
}

class _CachedAccount {
  _CachedAccount({required this.account, required this.expiresMs});

  final AgentAccount account;
  final int expiresMs;
}
