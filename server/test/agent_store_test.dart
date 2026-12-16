import 'dart:convert';

import 'package:lore_server/lore_server.dart';
import 'package:test/test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('token helpers', () {
    test('generateAgentToken carries the prefix and high entropy', () {
      final a = generateAgentToken();
      final b = generateAgentToken();
      expect(a, startsWith(kAgentTokenPrefix));
      expect(a.length, greaterThan(kAgentTokenPrefix.length + 32));
      expect(a, isNot(b));
      expect(looksLikeAgentToken(a), isTrue);
      expect(looksLikeAgentToken('good-alice'), isFalse);
    });

    test('hashAgentToken is stable, 64-char hex, not the token', () {
      const token = '${kAgentTokenPrefix}abc';
      final hash = hashAgentToken(token);
      expect(hash, hashAgentToken(token));
      expect(hash, hasLength(64));
      expect(hash, matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(hash, isNot(contains(token)));
    });
  });

  group('InMemoryAgentStore', () {
    late InMemoryAgentStore store;

    setUp(() => store = InMemoryAgentStore());

    test('create returns the token once; resolve finds it; list shows it',
        () async {
      final issued = await store.createAgent(
          slug: 'hermes', displayName: 'Hermes', ownerUid: 'alice');
      expect(issued.token, startsWith(kAgentTokenPrefix));
      expect(issued.agent.tokenHash, isNot(contains(issued.token)));

      final resolved =
          await store.resolveActiveByToken(issued.token);
      expect(resolved, isNotNull);
      expect(resolved!.slug, 'hermes');
      expect(resolved.remarkUserId, 'agent:hermes');

      final listed = await store.listForOwner('alice');
      expect(listed, hasLength(1));
      // Public shape never carries the hash.
      expect(listed.single.toPublicJson().containsKey('tokenHash'), isFalse);
    });

    test('unknown and revoked tokens resolve to null', () async {
      final issued = await store.createAgent(
          slug: 'bot', displayName: 'Bot', ownerUid: 'alice');
      expect(await store.resolveActiveByToken('lore_agent_nope'), isNull);
      await store.revokeAgent(slug: 'bot', ownerUid: 'alice');
      expect(await store.resolveActiveByToken(issued.token), isNull);
    });

    test('revoke is idempotent and owner-scoped', () async {
      await store.createAgent(
          slug: 'bot', displayName: 'Bot', ownerUid: 'alice');
      final first =
          await store.revokeAgent(slug: 'bot', ownerUid: 'alice');
      final second =
          await store.revokeAgent(slug: 'bot', ownerUid: 'alice');
      expect(first.revokedAt, isNotNull);
      expect(second.revokedAt, first.revokedAt); // same stamp, not re-stamped
      // Someone else's agent is a 404 — never "it exists but isn't yours".
      await expectLater(
        store.revokeAgent(slug: 'bot', ownerUid: 'mallory'),
        throwsA(isA<AgentStoreException>()
            .having((final e) => e.statusCode, 'statusCode', 404)),
      );
    });

    test('slug collisions are 409', () async {
      await store.createAgent(
          slug: 'bot', displayName: 'Bot', ownerUid: 'alice');
      await expectLater(
        store.createAgent(
            slug: 'bot', displayName: 'Other', ownerUid: 'bob'),
        throwsA(isA<AgentStoreException>()
            .having((final e) => e.statusCode, 'statusCode', 409)),
      );
    });

    test('invalid slug / display name are 400', () async {
      await expectLater(
        store.createAgent(slug: 'Bad Slug', displayName: 'x', ownerUid: 'a'),
        throwsA(isA<AgentStoreException>()
            .having((final e) => e.statusCode, 'statusCode', 400)),
      );
      await expectLater(
        store.createAgent(slug: 'ok-slug', displayName: '  ', ownerUid: 'a'),
        throwsA(isA<AgentStoreException>()
            .having((final e) => e.statusCode, 'statusCode', 400)),
      );
    });

    test('listForOwner is scoped and oldest-first', () async {
      await store.createAgent(
          slug: 'one', displayName: 'One', ownerUid: 'alice');
      await store.createAgent(
          slug: 'two', displayName: 'Two', ownerUid: 'alice');
      await store.createAgent(
          slug: 'other', displayName: 'O', ownerUid: 'bob');
      final listed = await store.listForOwner('alice');
      expect(listed.map((final a) => a.slug), <String>['one', 'two']);
    });
  });

  group('FirestoreAgentStore', () {
    late List<http.Request> requests;
    int clockMs = 1000;

    /// Firestore REST document JSON for an agent doc.
    Map<String, dynamic> agentDoc(final String slug,
            {final String tokenHash = 'h',
            final String ownerUid = 'alice',
            final bool revoked = false}) =>
        <String, dynamic>{
          'name':
              'projects/p/databases/(default)/documents/agents/$slug',
          'fields': <String, dynamic>{
            'slug': <String, dynamic>{'stringValue': slug},
            'displayName': <String, dynamic>{'stringValue': 'Agent $slug'},
            'ownerUid': <String, dynamic>{'stringValue': ownerUid},
            'tokenHash': <String, dynamic>{'stringValue': tokenHash},
            if (revoked)
              'revokedAt': <String, dynamic>{
                'timestampValue': '2026-12-14T00:00:00.000Z'
              },
          },
        };

    setUp(() {
      requests = <http.Request>[];
    });

    test('resolveActiveByToken queries by tokenHash and caches', () async {
      final token = generateAgentToken();
      final hash = hashAgentToken(token);
      final client = MockClient((final http.Request request) async {
        requests.add(request);
        if (request.url.path.endsWith(':runQuery')) {
          final body =
              jsonDecode(request.body) as Map<String, dynamic>;
          final filter = ((body['structuredQuery'] as Map<String, dynamic>)[
              'where'] as Map<String, dynamic>)['fieldFilter']
              as Map<String, dynamic>;
          expect(
              (filter['value'] as Map<String, dynamic>)['stringValue'],
              hash);
          return http.Response(
              jsonEncode(<dynamic>[
                <String, dynamic>{
                  'document': agentDoc('hermes', tokenHash: hash)
                }
              ]),
              200);
        }
        return http.Response('[]', 200);
      });
      final cached = FirestoreAgentStore(
          projectId: 'p', client: client, clock: () => clockMs);
      final account = await cached.resolveActiveByToken(token);
      expect(account, isNotNull);
      expect(account!.slug, 'hermes');
      // Second call within the TTL: served from cache, no new request.
      final again = await cached.resolveActiveByToken(token);
      expect(again, isNotNull);
      expect(requests, hasLength(1));
      // Past the TTL: refreshed.
      clockMs += 61 * 1000;
      await cached.resolveActiveByToken(token);
      expect(requests, hasLength(2));
    });

    test('revoked accounts resolve to null', () async {
      final token = generateAgentToken();
      final client = MockClient((final http.Request request) async {
        return http.Response(
            jsonEncode(<dynamic>[
              <String, dynamic>{
                'document': agentDoc('dead',
                    tokenHash: hashAgentToken(token), revoked: true)
              }
            ]),
            200);
      });
      final s = FirestoreAgentStore(projectId: 'p', client: client);
      expect(await s.resolveActiveByToken(token), isNull);
    });

    test('createAgent commits with a create-only precondition', () async {
      final client = MockClient((final http.Request request) async {
        requests.add(request);
        expect(request.url.path, endsWith(':commit'));
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final write =
            (body['writes'] as List<dynamic>).first as Map<String, dynamic>;
        expect(
            write['currentDocument'],
            <String, dynamic>{'exists': false});
        final name =
            (write['update'] as Map<String, dynamic>)['name'] as String;
        // Resource names carry NO URL '/v1' prefix — a prefixed name made
        // Firestore answer 400 "lacks projects at index 0" (live prod
        // failure 2026-12-16: agent creation via the app drawer).
        expect(
            name,
            'projects/p/databases/(default)/documents/'
            'agents/hermes');
        final fields =
            (write['update'] as Map<String, dynamic>)['fields']
                as Map<String, dynamic>;
        expect(
            (fields['tokenHash'] as Map<String, dynamic>)['stringValue'],
            isNotNull);
        return http.Response('{}', 200);
      });
      final s = FirestoreAgentStore(projectId: 'p', client: client);
      final issued = await s.createAgent(
          slug: 'hermes', displayName: 'Hermes', ownerUid: 'alice');
      expect(issued.token, startsWith(kAgentTokenPrefix));
      expect(requests, hasLength(1));
    });

    test('revoke stamps revokedAt via a transform with a bare resource name',
        () async {
      final token = generateAgentToken();
      final client = MockClient((final http.Request request) async {
        if (request.url.path.endsWith(':commit')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final write =
              (body['writes'] as List<dynamic>).first as Map<String, dynamic>;
          final transform =
              write['transform'] as Map<String, dynamic>;
          // Same prod lesson as createAgent: NO '/v1' in resource names.
          expect(
              transform['document'],
              'projects/p/databases/(default)/documents/'
              'agents/hermes');
          return http.Response('{}', 200);
        }
        return http.Response(jsonEncode(agentDoc('hermes',
            tokenHash: hashAgentToken(token))), 200);
      });
      final s = FirestoreAgentStore(projectId: 'p', client: client);
      final revoked =
          await s.revokeAgent(slug: 'hermes', ownerUid: 'alice');
      expect(revoked.revokedAt, isNotNull);
    });

    test('createAgent maps a 409 collision', () async {
      final client = MockClient((final http.Request request) async {
        return http.Response(
            jsonEncode(<String, dynamic>{
              'error': <String, dynamic>{
                'message': 'ALREADY_EXISTS',
                'status': 'ALREADY_EXISTS'
              }
            }),
            409);
      });
      final s = FirestoreAgentStore(projectId: 'p', client: client);
      await expectLater(
        s.createAgent(
            slug: 'hermes', displayName: 'Hermes', ownerUid: 'alice'),
        throwsA(isA<AgentStoreException>()
            .having((final e) => e.statusCode, 'statusCode', 409)),
      );
    });

    test('revokeAgent stamps revokedAt via transform on an owned doc',
        () async {
      final client = MockClient((final http.Request request) async {
        requests.add(request);
        if (request.method == 'GET') {
          return http.Response(
              jsonEncode(agentDoc('hermes', ownerUid: 'alice')), 200);
        }
        expect(request.url.path, endsWith(':commit'));
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final write =
            (body['writes'] as List<dynamic>).first as Map<String, dynamic>;
        expect(write['transform'], isNotNull);
        expect(write['currentDocument'],
            <String, dynamic>{'exists': true});
        return http.Response('{}', 200);
      });
      final s = FirestoreAgentStore(projectId: 'p', client: client);
      final revoked =
          await s.revokeAgent(slug: 'hermes', ownerUid: 'alice');
      expect(revoked.revokedAt, isNotNull);
      expect(requests, hasLength(2)); // GET then commit
    });

    test('revokeAgent 404s a foreign or missing doc', () async {
      final client = MockClient((final http.Request request) async {
        if (request.method == 'GET') {
          return request.url.path.endsWith('/ghost')
              ? http.Response('{}', 404)
              : http.Response(
                  jsonEncode(agentDoc('hermes', ownerUid: 'alice')), 200);
        }
        return http.Response('{}', 200);
      });
      final s = FirestoreAgentStore(projectId: 'p', client: client);
      await expectLater(
        s.revokeAgent(slug: 'hermes', ownerUid: 'mallory'),
        throwsA(isA<AgentStoreException>()
            .having((final e) => e.statusCode, 'statusCode', 404)),
      );
      await expectLater(
        s.revokeAgent(slug: 'ghost', ownerUid: 'alice'),
        throwsA(isA<AgentStoreException>()
            .having((final e) => e.statusCode, 'statusCode', 404)),
      );
    });
  });
}