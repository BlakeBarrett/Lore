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

  test('serves / with index.html', () async {
    final response = await get(handlerFor(buildDir.path), '/');
    expect(response.statusCode, 200);
    expect((await response.readAsString()), contains('Lore'));
  });

  test('serves build assets', () async {
    final response = await get(handlerFor(buildDir.path), '/assets/app.css');
    expect(response.statusCode, 200);
    expect(response.headers['content-type'], contains('text/css'));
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
    final response = await get(handler, '/');
    expect(response.statusCode, 503);
    expect((await response.readAsString()), contains('flutter build web'));
    // API still works without the build.
    expect((await get(handler, '/health')).statusCode, 200);
  });
}
