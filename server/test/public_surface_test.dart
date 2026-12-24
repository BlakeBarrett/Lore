import 'dart:convert';

import 'package:lore_server/lore_server.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// The self-explaining public surface (/docs, /llms.txt,
/// /.well-known/mcp.json): server-rendered, JS-free, and honest about
/// what the code does today (MCP-IMPROVEMENTS brief 2026-12-14).
void main() {
  late InMemoryLoreApi api;
  late Handler handler;

  setUp(() {
    api = InMemoryLoreApi();
    // No staticDir: the public surface must work on an API-only server.
    handler =
        buildLoreServer(api: api, tokenVerifier: UnconfiguredTokenVerifier());
  });

  Future<Response> get(final String path) async =>
      handler(Request('GET', Uri.parse('http://localhost$path')));

  group('/docs', () {
    test('200 HTML page answering the three cold-visitor questions', () async {
      final response = await get('/docs');
      expect(response.statusCode, 200);
      expect(response.headers['content-type'], startsWith('text/html'));
      final body = await response.readAsString();
      // What is Lore / why use it — the shared pitch, verbatim.
      expect(body, contains(kPitch));
      expect(body, contains(kTagline));
      // How to connect.
      expect(body, contains('lore_get_artifact'));
      expect(body, contains('lore_get_remarks'));
      expect(body, contains('claude mcp add --transport http lore'));
      // Vocabulary decided in the 2026-12-14 workshop: "comment" rides
      // along with the formal noun "remark".
      expect(body, contains('comment'));
      // Truthfulness pins: the page must not imply features that
      // do not exist, and must state the real limits.
      expect(body, contains('lore_post_remark')); // MCP writes (agent token)
      expect(body, contains('no private artifacts')); // no private data
      expect(body, contains('planned')); // other hash formats
      expect(body, contains('20 requests/second')); // rate limit
      expect(body, contains(kExampleMd5)); // a real example to try
    });

    test('/docs/ (trailing slash) serves the same page', () async {
      final response = await get('/docs/');
      expect(response.statusCode, 200);
      expect(await response.readAsString(), contains('Lore docs'));
    });
  });

  group('/llms.txt', () {
    test('200 plain text with the MCP endpoint and tool list', () async {
      final response = await get('/llms.txt');
      expect(response.statusCode, 200);
      expect(response.headers['content-type'], startsWith('text/plain'));
      final body = await response.readAsString();
      expect(body, contains('# Lore'));
      expect(body, contains('https://loreapp.xyz/mcp'));
      expect(body, contains('lore_get_artifact'));
      expect(body, contains('lore_get_remarks'));
      expect(body, contains('https://loreapp.xyz/docs'));
      expect(body, contains(kPitch));
    });
  });

  group('/.well-known/mcp.json', () {
    test('200 JSON descriptor: name, endpoint, transport, auth', () async {
      final response = await get('/.well-known/mcp.json');
      expect(response.statusCode, 200);
      expect(response.headers['content-type'], startsWith('application/json'));
      final json =
          jsonDecode(await response.readAsString()) as Map<String, dynamic>;
      expect(json['name'], 'lore-mcp');
      expect(json['endpoint'], 'https://loreapp.xyz/mcp');
      expect(json['transport'], 'streamable-http');
      // Auth split (owner decision 2026-12-14): reads public, writes need
      // an issued agent bearer token.
      final auth = json['auth']! as Map<String, dynamic>;
      expect(auth['reads'], contains('none'));
      expect(auth['writes'], contains('lore_agent_'));
      final tools = (json['tools']! as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .map((final t) => t['name']);
      expect(
          tools,
          containsAll(<String>[
            'lore_get_artifact',
            'lore_get_remarks',
            'lore_post_remark',
          ]));
    });
  });

  group('/privacy', () {
    test('200 HTML policy page with the real retention semantics', () async {
      final response = await get('/privacy');
      expect(response.statusCode, 200);
      expect(response.headers['content-type'], startsWith('text/html'));
      final body = await response.readAsString();
      // The policy must state the deployed rules truthfully (owner
      // decision 2026-12-13): remarks are never editable, the author may
      // delete their own, account deletion does NOT remove remarks.
      expect(body, contains('can never be edited'));
      expect(body, contains('You may delete your own remarks at any time'));
      expect(body, contains('remarks you posted are NOT deleted'));
      // The content invariant, verbatim from the product promise.
      expect(body, contains('the file itself is never uploaded'));
      // A real contact, not the in-app placeholder.
      expect(body, contains('blake.dude@gmail.com'));
      expect(body, isNot(contains('OWNER CONTACT EMAIL')));
      // Owner brief 2026-12-16: the policy wears the same brand as the
      // rest of the public surface and links it.
      expect(body, contains(kBrandCss));
      expect(body, contains('href="/docs"'));
    });

    test('/privacy/ (trailing slash) serves the same page', () async {
      final response = await get('/privacy/');
      expect(response.statusCode, 200);
      expect(await response.readAsString(), contains('Privacy Policy'));
    });
  });

  group('agent-registration honesty (audit 2026-12-19)', () {
    // Server-side mint (df18f09): an agent posting the first remark on an
    // unknown hash REGISTERS the artifact. Every machine-facing surface
    // must say so — "what happens when I post to an unregistered hash?"
    // is the first question an agent asks.
    test('/docs states there is no separate registration step', () async {
      final body = await (await get('/docs')).readAsString();
      expect(body, contains('no separate registration step'));
    });

    test('/docs states the per-agent write throttle', () async {
      final body = await (await get('/docs')).readAsString();
      expect(body, contains('one remark per second'));
    });

    test('/llms.txt documents the shipped `lore` CLI and links the spec',
        () async {
      final body = await (await get('/llms.txt')).readAsString();
      expect(body, contains('CLI: the `lore` command'));
      expect(body, contains('https://loreapp.xyz/openapi.yaml'));
    });

    test('/docs shows the shipped CLI command block', () async {
      final body = await (await get('/docs')).readAsString();
      expect(body, contains('lore CHANGELOG.md --remark'));
      expect(body, contains('<strong>CLI:</strong>'));
      expect(body, contains('delete-remark'));
    });

    test('mcp.json points at the OpenAPI spec and says posting registers',
        () async {
      final response = await get('/.well-known/mcp.json');
      final json =
          jsonDecode(await response.readAsString()) as Map<String, dynamic>;
      expect(json['openapi'], 'https://loreapp.xyz/openapi.yaml');
      final post = (json['tools']! as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .firstWhere((final t) => t['name'] == 'lore_post_remark');
      expect(post['description'], contains('registers the artifact'));
    });

    test('/docs and /llms.txt document HOW to get an agent token', () async {
      // Audit follow-up 2026-12-19: every surface said "issue one from
      // your Lore profile" but none gave the steps. Pin the real flow
      // (app drawer → Agent tokens → shown only once) and the menu
      // label as it appears in the (English) app UI.
      final docs = await (await get('/docs')).readAsString();
      expect(docs, contains('Agent tokens'));
      expect(docs, contains('shown only once'));
      final llms = await (await get('/llms.txt')).readAsString();
      expect(llms, contains('Issuing a token'));
      expect(llms, contains('Agent tokens'));
      for (final tag in <String>['es', 'fr', 'pt-BR', 'de', 'zh', 'ar']) {
        final response = await handler(
            Request('GET', Uri.parse('http://localhost/docs?lang=$tag')));
        final body = await response.readAsString();
        expect(body, contains('Agent tokens'), reason: tag);
      }
    });

    test('every locale tells the registration truth on /docs', () async {
      const stems = <String, String>{
        'en': 'There is no separate registration step',
        'es': 'No hay un paso de registro aparte',
        'fr': "Il n'y a pas d'étape d'enregistrement séparée",
        'pt-BR': 'Não há uma etapa de registro separada',
        'de': 'Es gibt keinen separaten Registrierungsschritt',
        'zh': '没有单独的注册步骤',
        'ar': 'لا توجد خطوة تسجيل منفصلة',
      };
      for (final entry in stems.entries) {
        final response = await handler(Request(
            'GET', Uri.parse('http://localhost/docs?lang=${entry.key}')));
        final body = await response.readAsString();
        expect(body, contains(entry.value), reason: entry.key);
      }
    });
  });

  group('/.well-known/security.txt', () {
    test('200 plain text with a real contact and canonical URL', () async {
      final response = await get('/.well-known/security.txt');
      expect(response.statusCode, 200);
      expect(response.headers['content-type'], startsWith('text/plain'));
      final body = await response.readAsString();
      // RFC 9116 shape: a reachable contact, an expiry, the canonical.
      expect(body, contains('Contact: mailto:blake.dude@gmail.com'));
      expect(body, contains('Expires:'));
      expect(body,
          contains('Canonical: https://loreapp.xyz/.well-known/security.txt'));
    });
  });

  group('/docs deletion semantics', () {
    test('every locale states author-only remark deletion', () async {
      // Pins the owner policy (2026-12-13 second pass): remarks are
      // immutable to everyone EXCEPT their author, who may delete.
      const stems = <String, String>{
        'en': 'its author may delete their own remark',
        'es': 'su autor puede eliminar su propio comentario',
        'fr': 'son auteur peut supprimer son propre commentaire',
        'pt-BR': 'seu autor pode excluir o próprio comentário',
        'de': 'seine Autor:in kann den eigenen Kommentar jederzeit löschen',
        'zh': '作者本人可以随时删除自己的备注',
        'ar': 'يمكن لصاحبها حذف ملاحظته الخاصة',
      };
      for (final entry in stems.entries) {
        final response = await handler(Request(
            'GET', Uri.parse('http://localhost/docs?lang=${entry.key}')));
        final body = await response.readAsString();
        expect(body, contains(entry.value), reason: entry.key);
        // And never the old deny-everything claim.
        expect(body, isNot(contains('neither edited nor deleted')),
            reason: entry.key);
      }
    });
  });

  test('the public surface is never swallowed by the SPA fallback', () async {
    // staticDir configured but absent: `/` answers the dev hint (503) —
    // the public surface paths must still answer their real pages, never
    // the fallback.
    final withStatic = buildLoreServer(
        api: api,
        tokenVerifier: UnconfiguredTokenVerifier(),
        staticDir:
            '/definitely-not-here-${DateTime.now().microsecondsSinceEpoch}');
    for (final path in <String>[
      '/docs',
      '/llms.txt',
      '/privacy',
      '/.well-known/mcp.json',
      '/.well-known/security.txt'
    ]) {
      final response =
          await withStatic(Request('GET', Uri.parse('http://localhost$path')));
      expect(response.statusCode, 200, reason: path);
    }
  });
}
