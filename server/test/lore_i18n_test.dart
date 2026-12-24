import 'dart:io';

import 'package:lore_server/lore_server.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// Locale negotiation and the localized server-rendered surfaces
/// (owner decision 2026-12-14): `?lang=` override wins, then RFC 9110
/// Accept-Language, then English. The JSON surfaces stay English.
void main() {
  group('negotiateLocale', () {
    test('defaults to English', () {
      expect(negotiateLocale(acceptLanguage: null), 'en');
      expect(negotiateLocale(acceptLanguage: ''), 'en');
      expect(negotiateLocale(acceptLanguage: 'garbage,,;'), 'en');
    });

    test('exact match is case-insensitive', () {
      expect(negotiateLocale(acceptLanguage: 'ES'), 'es');
      expect(negotiateLocale(acceptLanguage: 'PT-BR'), 'pt-BR');
      expect(negotiateLocale(acceptLanguage: 'zh'), 'zh');
    });

    test('primary-subtag matching', () {
      // pt alone means the pt-BR bundle (only Portuguese we serve).
      expect(negotiateLocale(acceptLanguage: 'pt'), 'pt-BR');
      expect(negotiateLocale(acceptLanguage: 'pt-PT'), 'pt-BR');
      expect(negotiateLocale(acceptLanguage: 'en-GB'), 'en');
      expect(negotiateLocale(acceptLanguage: 'en-US'), 'en');
      expect(negotiateLocale(acceptLanguage: 'zh-TW'), 'zh');
    });

    test('q-values order the preference list', () {
      expect(negotiateLocale(acceptLanguage: 'fr;q=0.8, de'), 'de');
      expect(negotiateLocale(acceptLanguage: 'de;q=0.5, es;q=0.9'), 'es');
    });

    test('q=0 means "never" and is dropped', () {
      expect(negotiateLocale(acceptLanguage: 'de;q=0, fr'), 'fr');
      // The ONLY requested language is unacceptable -> English.
      expect(negotiateLocale(acceptLanguage: 'de;q=0'), 'en');
    });

    test('* falls back to English', () {
      expect(negotiateLocale(acceptLanguage: '*'), 'en');
    });

    test('skips unsupported tags, keeps scanning', () {
      expect(negotiateLocale(acceptLanguage: 'ja, ko-KR, de'), 'de');
    });

    test('?lang= override wins over the header', () {
      expect(negotiateLocale(acceptLanguage: 'fr', queryTag: 'de'), 'de');
      // An unsupported override does NOT block header negotiation.
      expect(negotiateLocale(acceptLanguage: 'fr', queryTag: 'xx'), 'fr');
    });

    test('every supported locale resolves to itself', () {
      for (final locale in kSupportedLocales) {
        expect(negotiateLocale(queryTag: locale), locale);
        expect(negotiateLocale(acceptLanguage: locale), locale);
      }
    });
  });

  group('message bundles', () {
    test('every locale carries the full English key set', () {
      final enKeys = loreMessages['en']!.keys.toSet();
      for (final entry in loreMessages.entries) {
        expect(entry.value.keys.toSet(), enKeys,
            reason: 'locale ${entry.key} drifted from en');
      }
    });

    test('the not-found contract is stated in every locale', () {
      // Regression (peer review 2026-12-20): tool1 kept claiming an
      // "error result" for unknown hashes after the MCP surface moved
      // to status "not_found". The machine token survives translation.
      for (final entry in loreMessages.entries) {
        for (final key in <String>['tool1', 'toolsArgs']) {
          expect(entry.value[key], contains('not_found'),
              reason: '${entry.key} $key');
        }
      }
    });

    test('canonical English constants come from the en bundle', () {
      expect(kTagline, loreMessages['en']!['tagline']);
      expect(kPitch, pitchFor('en'));
    });

    test('no value smuggles a double quote into an attribute context', () {
      // metaDesc/docTitle/expTitle land inside HTML attributes/elements;
      // values there must not contain raw `"` (would break the markup).
      for (final entry in loreMessages.entries) {
        final m = entry.value;
        expect(m['metaDesc']!, isNot(contains('"')),
            reason: '${entry.key} metaDesc');
        expect(m['docTitle']!, isNot(contains('"')),
            reason: '${entry.key} docTitle');
        expect(m['expTitle']!, isNot(contains('"')),
            reason: '${entry.key} expTitle');
      }
    });
  });

  group('localized pages', () {
    test('each locale renders its own tagline and lang attribute', () {
      const taglines = <String, String>{
        'en': 'Every hash has a story.',
        'es': 'Cada hash tiene una historia.',
        'fr': 'Chaque hash a une histoire.',
        'pt-BR': 'Todo hash tem uma história.',
        'de': 'Jeder Hash hat eine Geschichte.',
        'zh': '每个哈希都有一个故事。',
        'ar': 'كل تجزئة لها قصة.',
      };
      for (final entry in taglines.entries) {
        final docs = docsHtmlFor(entry.key);
        expect(docs, contains('lang="${entry.key}"'), reason: entry.key);
        expect(docs, contains(entry.value), reason: entry.key);

        final llms = llmsTxtFor(entry.key);
        expect(llms, contains(entry.value), reason: entry.key);

        final landing = landingHtmlFor(entry.key);
        expect(landing, contains(entry.value), reason: entry.key);
      }
    });

    test('Arabic renders right-to-left; others do not', () {
      expect(docsHtmlFor('ar'), contains('dir="rtl"'));
      expect(mcpExplainerHtmlFor('ar'), contains('direction:rtl'));
      expect(landingHtmlFor('ar'), contains('direction:rtl'));
      expect(docsHtmlFor('en'), isNot(contains('dir="rtl"')));
    });

    test('commands, URLs and JSON examples stay untranslated', () {
      for (final tag in kSupportedLocales) {
        final docs = docsHtmlFor(tag);
        expect(
            docs,
            contains(
                'claude mcp add --transport http lore https://loreapp.xyz/mcp'),
            reason: tag);
        expect(docs, contains('"method":"tools/call"'), reason: tag);
        expect(docs, contains(kExampleMd5), reason: tag);
        final landing = landingHtmlFor(tag);
        expect(landing, contains('npx'), reason: tag); // mcp-remote JSON block.
        expect(mcpExplainerHtmlFor(tag), contains('claude mcp add'),
            reason: tag);
      }
    });

    test('every HTML surface exposes the public-surface nav', () {
      // The landing covers and exposes the rest of the public surface
      // (owner brief 2026-12-16): every page links /docs, /mcp and
      // /privacy, and the footer/machine lines stay reachable.
      for (final tag in kSupportedLocales) {
        for (final page in <String>[
          landingHtmlFor(tag),
          docsHtmlFor(tag),
          mcpExplainerHtmlFor(tag),
        ]) {
          expect(page, contains('class="lore-top"'), reason: tag);
          expect(page, contains('href="/docs"'), reason: tag);
          expect(page, contains('href="/mcp"'), reason: tag);
          expect(page, contains('href="/privacy"'), reason: tag);
        }
      }
      expect(docsHtmlFor('en'), contains('href="/llms.txt"'));
      expect(landingHtmlFor('en'), contains('href="/llms.txt"'));
    });

    test('no landing or explainer calls the MCP surface read-only', () {
      // Regression (owner report 2026-12-16): the prerendered landing
      // kept saying "public, read-only MCP server … no auth" after
      // agent tokens made lore_post_remark live. Every locale's
      // marketing surface must state the write path.
      for (final tag in kSupportedLocales) {
        final landing = landingHtmlFor(tag);
        expect(landing, isNot(contains('read-only')), reason: tag);
        expect(landing, contains('lore_post_remark'), reason: tag);
        expect(mcpExplainerHtmlFor(tag), contains('lore_post_remark'),
            reason: tag);
      }
    });
  });

  group('brand identity', () {
    test('the app shell wears the boot state, not the landing', () {
      // Owner feedback 2026-12-16: the landing lives at `/`
      // (server-rendered, directly). web/index.html is the app shell —
      // it must NOT double as the landing while Flutter loads; it carries
      // the quiet #lore-boot state instead. (The head meta/og copy may
      // still carry the tagline — that is link-unfurl metadata, not the
      // loading screen.)
      final index = File('../web/index.html').readAsStringSync();
      expect(index, contains('id="lore-boot"'));
      expect(index, isNot(contains('LORE-LANDING')));
      expect(index, isNot(contains('id="landing"')));
    });

    test('the brand palette is the Flutter app\'s own', () {
      // LoreApp.primarySurface = deepOrange.shade900 #BF360C
      // (lib/lore_app.dart). The public surface wears the same color
      // (owner brief 2026-12-16) — pin the hex so neither side drifts.
      expect(kBrandCss, contains('#BF360C'));
      expect(kBrandCss, contains('.lore-page'));
      for (final tag in kSupportedLocales) {
        expect(docsHtmlFor(tag), contains(kBrandCss), reason: tag);
        expect(mcpExplainerHtmlFor(tag), contains(kBrandCss), reason: tag);
        expect(landingHtmlFor(tag), contains(kBrandCss), reason: tag);
      }
    });
  });

  group('HTTP surfaces negotiate', () {
    late Handler handler;
    late Directory buildDir;

    setUp(() {
      handler = buildLoreServer(
        api: InMemoryLoreApi(),
        tokenVerifier: UnconfiguredTokenVerifier(),
        staticDir:
            (buildDir = Directory.systemTemp.createTempSync('lore_i18n')).path,
      );
      // The shell no longer carries a prerendered landing (owner feedback
      // 2026-12-16) — the fixture is just an app shell.
      File('${buildDir.path}/index.html').writeAsStringSync('''
<!doctype html>
<html>
<body>
<div id="app">flutter app</div>
</body>
</html>
''');
    });

    tearDown(() => buildDir.deleteSync(recursive: true));

    Future<Response> get(final String path,
        {final String? acceptLanguage, final String? lang}) async {
      final uri = Uri.parse('http://localhost$path').replace(
          queryParameters:
              lang == null ? null : <String, String>{'lang': lang});
      return handler(Request('GET', uri, headers: <String, String>{
        if (acceptLanguage != null) 'accept-language': acceptLanguage,
      }));
    }

    test('/docs serves the requested locale with vary', () async {
      final response = await get('/docs', acceptLanguage: 'es-ES,es;q=0.9');
      expect(response.statusCode, 200);
      expect(response.headers['vary'], contains('accept-language'));
      final body = await response.readAsString();
      expect(body, contains('Cada hash tiene una historia.'));
      expect(body, contains('lang="es"'));
    });

    test('/docs?lang= overrides Accept-Language', () async {
      final response = await get('/docs', acceptLanguage: 'es', lang: 'de');
      expect(await response.readAsString(),
          contains('Jeder Hash hat eine Geschichte.'));
    });

    test('/llms.txt serves the requested locale', () async {
      final response = await get('/llms.txt', acceptLanguage: 'fr');
      expect(response.statusCode, 200);
      expect(await response.readAsString(),
          contains('Chaque hash a une histoire.'));
    });

    test('GET /mcp explainer serves the requested locale', () async {
      final response = await get('/mcp', acceptLanguage: 'zh');
      expect(response.statusCode, 200);
      expect(response.headers['vary'], contains('accept-language'));
      final body = await response.readAsString();
      // The explainer weaves the tagline into its lead sentence (no
      // terminal period there — the em-dash continues the sentence).
      expect(body, contains('每个哈希都有一个故事'));
      expect(body, contains('lang="zh"'));
      expect(body, contains('lore_get_artifact'));
    });

    test('/.well-known/mcp.json stays English regardless of locale', () async {
      final response = await get('/.well-known/mcp.json', acceptLanguage: 'ja');
      expect(
          await response.readAsString(), contains('Every hash has a story.'));
    });

    test('root serves the localized landing page directly', () async {
      // Owner brief 2026-12-16: `/` answers the server-rendered landing
      // (full document, with the file-drop flow), not the app shell.
      final es = await get('/', acceptLanguage: 'es');
      expect(es.statusCode, 200);
      expect(es.headers['vary'], contains('accept-language'));
      var body = await es.readAsString();
      expect(body, contains('Cada hash tiene una historia.'));
      expect(body, contains('md5(')); // client-side hash lib ships.
      expect(body, isNot(contains('ENGLISH LANDING')));

      final en = await get('/');
      body = await en.readAsString();
      expect(body, contains('Every hash has a story.'));

      // Unsupported locale falls back to the English landing.
      final ja = await get('/', acceptLanguage: 'ja');
      expect(await ja.readAsString(), contains('Every hash has a story.'));
    });

    test('deep links serve the shell as-is with the noindex fence', () async {
      // Owner feedback 2026-12-16: the landing is NOT part of the app
      // shell anymore — no prerender, no locale swap. The shell carries
      // only the quiet boot state while Flutter loads.
      final deep =
          await get('/0123456789abcdef0123456789abcdef', acceptLanguage: 'de');
      expect(deep.statusCode, 200);
      expect(deep.headers['x-robots-tag'], 'noindex, nofollow');
      // Verbatim passthrough: no locale swap, no prerender surgery.
      final body = await deep.readAsString();
      expect(body, contains('<div id="app">flutter app</div>'));
      expect(body.trim(), startsWith('<!doctype html>'));
    });

    test('marker-less index.html passes through untouched', () async {
      File('${buildDir.path}/index.html')
          .writeAsStringSync('<!doctype html><title>Lore</title>');
      // `/` answers the server-rendered landing now, so the shell
      // passthrough lives on the deep-link fallback.
      final response =
          await get('/0123456789abcdef0123456789abcdef', acceptLanguage: 'fr');
      expect(response.statusCode, 200);
      expect(
          await response.readAsString(), '<!doctype html><title>Lore</title>');
      expect(response.headers['vary'], isNull);
    });
  });
}
