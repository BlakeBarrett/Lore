import 'dart:io';

import 'package:lore_server/lore_server.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// `GET /openapi.yaml` serves the machine-readable spec for the live /v1
/// API. The served text is an embed of the repo file `docs/openapi.yaml`
/// (the Docker image carries only `server/`), so the embed is pinned
/// byte-for-byte against the source file — they can never drift, and the
/// public spec always describes the API that actually ships.
void main() {
  group('embed vs source', () {
    test('kOpenApiYaml is byte-identical to docs/openapi.yaml', () {
      // Tests run from server/ (dart test), so the repo file is one level
      // up; a missing file is a hard error, never a silent pass.
      final source = File('../docs/openapi.yaml');
      expect(source.existsSync(), isTrue,
          reason: 'docs/openapi.yaml must exist next to server/');
      expect(kOpenApiYaml, source.readAsStringSync());
    });

    test('the spec describes the CURRENT /v1 API, not an old generation', () {
      // Regression pin for the audit claim (2026-12-19) that the repo's
      // spec described a stale /api/v1 generation: the served spec must
      // name the routes the router actually answers.
      expect(kOpenApiYaml, contains('/v1/artifacts/{hash}'));
      expect(kOpenApiYaml, contains('/v1/artifacts/{hash}/remarks'));
      expect(kOpenApiYaml, contains('/v1/agents'));
      expect(kOpenApiYaml, isNot(contains('/api/v1')));
    });
  });

  group('GET /openapi.yaml', () {
    test('200 YAML, verbatim spec, never swallowed by the SPA fallback',
        () async {
      final api = InMemoryLoreApi();
      final handler = buildLoreServer(
          api: api,
          tokenVerifier: UnconfiguredTokenVerifier(),
          staticDir:
              '/definitely-not-here-${DateTime.now().microsecondsSinceEpoch}');
      final response = await handler(
          Request('GET', Uri.parse('http://localhost/openapi.yaml')));
      expect(response.statusCode, 200);
      expect(response.headers['content-type'], startsWith('application/yaml'));
      expect(await response.readAsString(), kOpenApiYaml);
    });
  });
}
