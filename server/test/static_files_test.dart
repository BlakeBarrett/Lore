import 'dart:io';

import 'package:lore_server/lore_server.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

import 'test_auth.dart';

void main() {
  late Directory buildDir;

  setUp(() {
    buildDir = Directory.systemTemp.createTempSync('lore_web_build');
    File('${buildDir.path}/index.html')
        .writeAsStringSync('<!doctype html><title>Lore</title>');
    File('${buildDir.path}/main.dart.js').writeAsStringSync('// bundle');
    File('${buildDir.path}/flutter_service_worker.js')
        .writeAsStringSync("'use strict';");
    Directory('${buildDir.path}/assets').createSync();
    File('${buildDir.path}/assets/app.css').writeAsStringSync('body{}');
  });

  tearDown(() => buildDir.deleteSync(recursive: true));

  Handler handlerFor(final String staticDir) => buildLoreServer(
        api: InMemoryLoreApi(),
        tokenVerifier: FakeTokenVerifier.forUsers(const <String>[]),
        staticDir: staticDir,
      );

  Future<Response> get(final Handler handler, final String path) async =>
      handler(Request('GET', Uri.parse('http://localhost$path')));

  test('root serves the landing page, not the app shell', () async {
    // Owner brief 2026-12-16: `/` answers the server-rendered landing
    // (with the client-side file-drop flow); the app shell only answers
    // deep links and /app now.
    final response = await get(handlerFor(buildDir.path), '/');
    expect(response.statusCode, 200);
    final body = await response.readAsString();
    expect(body, contains('Every hash has a story.'));
    expect(body, contains('lore-drop-status'));
    expect(body, contains('md5(')); // embedded client-side hash lib.
    // The drop flow must hash FILE BYTES, not text: the embedded lib is
    // the patched blueimp variant (no UTF-8 pre-encoding in o()) fed a
    // latin-1 bridge string. Both pins guard the byte-exactness fix.
    expect(body, contains('String.fromCharCode'));
    expect(body, isNot(contains('a(n=r(n))')));
    // The drop navigates with the filename hint so the first-remark mint
    // records a real name (owner brief 2026-12-16, P1 follow-up).
    expect(body, contains('?name='));
    expect(body, contains('encodeURIComponent(file.name)'));
  });

  test('/index.html 301s to the canonical home', () async {
    final response = await get(handlerFor(buildDir.path), '/index.html');
    expect(response.statusCode, 301);
    expect(response.headers['location'], '/');
  });

  test('serves build assets', () async {
    final response = await get(handlerFor(buildDir.path), '/assets/app.css');
    expect(response.statusCode, 200);
    expect(response.headers['content-type'], contains('text/css'));
  });

  group('cache control (owner report 2026-12-15: stale build after deploy)',
      () {
    // The app shell + JS bundle + service worker have fixed filenames but
    // change content every deploy, and the bundle's service worker does not
    // cache — so they must revalidate (`no-cache`) or browsers keep serving
    // the pre-deploy build. Versioned assets keep shelf_static defaults.
    test('the landing and app bundle revalidate: / , main.dart.js, SW',
        () async {
      final handler = handlerFor(buildDir.path);
      for (final path in <String>[
        '/',
        '/main.dart.js',
        '/flutter_service_worker.js',
      ]) {
        final response = await get(handler, path);
        expect(response.statusCode, 200, reason: path);
        expect(response.headers['cache-control'], 'no-cache', reason: path);
      }
    });

    test('SPA deep links (index.html content) revalidate too', () async {
      final response = await get(
          handlerFor(buildDir.path), '/3e25960a79dbc69b674cd4ec67a72c62');
      expect(response.statusCode, 200);
      expect(response.headers['cache-control'], 'no-cache');
    });

    test('regular assets are NOT forced to revalidate', () async {
      final response = await get(handlerFor(buildDir.path), '/assets/app.css');
      expect(response.statusCode, 200);
      expect(response.headers['cache-control'], isNull);
    });
  });

  test('SPA deep links fall back to index.html, fenced for robots', () async {
    final response = await get(
        handlerFor(buildDir.path), '/0123456789abcdef0123456789abcdef');
    expect(response.statusCode, 200);
    expect((await response.readAsString()), contains('Lore'));
    // Content fence (owner policy): robots may index the homepage only.
    expect(response.headers['x-robots-tag'], 'noindex, nofollow');
  });

  test('legacy /artifact/<md5> 301s to the suppressed shape', () async {
    const String md5 = '0123456789abcdef0123456789abcdef';
    final response = await get(handlerFor(buildDir.path), '/artifact/$md5');
    expect(response.statusCode, 301);
    expect(response.headers['location'], '/$md5');
    // Trailing slash and uppercase hex land on the same target.
    final slashed = await get(handlerFor(buildDir.path), '/artifact/$md5/');
    expect(slashed.headers['location'], '/$md5');
    final upper =
        await get(handlerFor(buildDir.path), '/artifact/${md5.toUpperCase()}');
    expect(upper.headers['location'], '/$md5');
  });

  test('a non-md5 /artifact/ path is not redirected', () async {
    // Short segments were never valid deep links; let the SPA fallback
    // answer rather than invent a redirect target.
    final response = await get(handlerFor(buildDir.path), '/artifact/tooshort');
    expect(response.statusCode, 200);
    expect(response.headers['location'], isNull);
  });

  test('the homepage shell stays indexable (no X-Robots-Tag)', () async {
    final response = await get(handlerFor(buildDir.path), '/');
    expect(response.headers['x-robots-tag'], isNull);
  });

  test('robots.txt is served from the build', () async {
    File('${buildDir.path}/robots.txt')
        .writeAsStringSync('User-agent: *\nDisallow: /\n');
    final response = await get(handlerFor(buildDir.path), '/robots.txt');
    expect(response.statusCode, 200);
    expect((await response.readAsString()), contains('Disallow'));
  });

  test('missing assets 404 (no HTML masquerade)', () async {
    final response = await get(handlerFor(buildDir.path), '/assets/nope.css');
    expect(response.statusCode, 404);
  });

  test('API routes still win over the SPA', () async {
    final response = await get(handlerFor(buildDir.path), '/health');
    expect(response.statusCode, 200);
    expect((await response.readAsString()), contains('lore_server'));
  });

  test('API 404s stay JSON — never swallowed by the SPA fallback', () async {
    final response = await get(handlerFor(buildDir.path),
        '/v1/artifacts/0000000000000000000000000000000a');
    expect(response.statusCode, 404);
    expect(response.headers['content-type'], contains('application/json'));
    expect((await response.readAsString()), contains('not_found'));
    // Unknown /v1 route likewise, and /mcp answers its own responses
    // (POST-only JSON-RPC; GET is the explainer page), never the SPA.
    expect((await get(handlerFor(buildDir.path), '/v1/nope')).statusCode, 404);
    final mcp = await get(handlerFor(buildDir.path), '/mcp');
    expect(mcp.statusCode, 200);
    expect(mcp.headers['content-type'], contains('text/html'));
  });

  test('dev fallback: missing build dir answers the shell URL with a hint',
      () async {
    final missing = '${buildDir.path}_absent';
    final handler = handlerFor(missing);
    // The landing needs no build — `/` still answers.
    final home = await get(handler, '/');
    expect(home.statusCode, 200);
    expect(await home.readAsString(), contains('Every hash has a story.'));
    // Shell URLs get the build hint instead of a bare 404.
    final response = await get(handler, '/app');
    expect(response.statusCode, 503);
    expect((await response.readAsString()), contains('flutter build web'));
    // API still works without the build.
    expect((await get(handler, '/health')).statusCode, 200);
  });
}
