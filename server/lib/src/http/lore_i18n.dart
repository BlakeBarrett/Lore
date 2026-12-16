import 'lore_i18n_messages.dart';

/// Locale handling for Lore's server-rendered public surface (owner
/// decision 2026-12-14: /docs, /llms.txt, the landing page and the GET
/// /mcp explainer negotiate via `Accept-Language`, with a `?lang=` query
/// override for testing and shareable links).
///
/// Scope decision: the JSON surfaces stay English — `/.well-known/mcp.json`
/// is a machine descriptor and JSON-RPC `instructions`/tool descriptions
/// have no locale signal (MCP has no language negotiation); agents parse
/// English best. The HTML/markdown surfaces localize; English additionally
/// lives in `web/index.html` itself (the prerendered landing between the
/// LANDING markers) so the Firebase-Hosting copy of the bundle keeps a
/// no-JS face without any server involvement.

/// Locales this server can serve, in preference order.
const List<String> kSupportedLocales = <String>[
  'en',
  'es',
  'fr',
  'pt-BR',
  'de',
  'zh',
  'ar',
];

/// Right-to-left locales (drives `dir="rtl"` on the HTML pages).
const Set<String> kRtlLocales = <String>{'ar'};

/// Resolves the locale to serve for one request.
///
/// [queryTag] (the `?lang=` parameter) wins when it names a supported
/// locale; otherwise [acceptLanguage] is parsed per RFC 9110 (q-values,
/// `q=0` means "never", `*` falls back to English). Matching is exact
/// first (case-insensitive), then primary-subtag (`pt` → `pt-BR`,
/// `en-GB` → `en`, `zh-TW` → `zh`); anything else gets English.
String negotiateLocale({final String? acceptLanguage, final String? queryTag}) {
  final query = queryTag?.trim();
  if (query != null && query.isNotEmpty) {
    final exact = _matchLocale(query);
    if (exact != null) return exact;
  }
  for (final tag in _parseAcceptLanguage(acceptLanguage)) {
    final match = _matchLocale(tag);
    if (match != null) return match;
  }
  return 'en';
}

/// Exact (case-insensitive) then primary-subtag match; null when unknown.
String? _matchLocale(final String tag) {
  final lower = tag.toLowerCase();
  for (final locale in kSupportedLocales) {
    if (locale.toLowerCase() == lower) return locale;
  }
  final primary = lower.split('-').first;
  for (final locale in kSupportedLocales) {
    if (locale.toLowerCase().split('-').first == primary) return locale;
  }
  return null;
}

/// RFC 9110 Accept-Language: tags with q-values, highest q first;
/// `q=0` entries dropped; `*` kept last (resolves to English).
List<String> _parseAcceptLanguage(final String? header) {
  if (header == null || header.trim().isEmpty) return const <String>[];
  final entries = <_LocaleEntry>[];
  for (final part in header.split(',')) {
    final bits = part.split(';');
    final tag = bits.first.trim();
    if (tag.isEmpty) continue;
    var q = 1.0;
    for (final param in bits.skip(1)) {
      final kv = param.split('=');
      if (kv.length == 2 && kv[0].trim().toLowerCase() == 'q') {
        q = double.tryParse(kv[1].trim()) ?? 0.0;
      }
    }
    if (q <= 0) continue; // explicitly unacceptable.
    entries.add(_LocaleEntry(tag, q));
  }
  entries.sort((final a, final b) => b.q.compareTo(a.q));
  return entries.map((final e) => e.tag).toList();
}

class _LocaleEntry {
  const _LocaleEntry(this.tag, this.q);
  final String tag;
  final double q;
}

/// The message bundle for [tag] (English fallback for missing keys —
/// completeness is pinned by a test, so the fallback never fires in
/// practice).
Map<String, String> messagesFor(final String tag) {
  final messages = loreMessages[tag.toLowerCase()];
  if (messages == null) return loreMessages['en']!;
  final merged = Map<String, String>.of(loreMessages['en']!);
  merged.addAll(messages);
  return merged;
}

bool _isRtl(final String tag) => kRtlLocales.contains(tag);

/// The full pitch (tagline + body) for [tag] — one source, every surface.
String pitchFor(final String tag) {
  final m = messagesFor(tag);
  return '${m['tagline']} ${m['pitchBody']}';
}

// ------------------------------------------------------------------ templates
//
// Structure/CSS lives here ONCE; locales supply prose only (values may
// carry inline HTML — they are constants we author, not user input).
// Code blocks, URLs and commands are never translated.

/// The ONE brand stylesheet shared by every server-rendered HTML surface
/// and the prerendered landing: `web/index.html` mirrors this block
/// VERBATIM between its LANDING markers, and `lore_i18n_test.dart` pins
/// the two together so they cannot drift.
///
/// Palette = the Flutter app's own (owner brief 2026-12-16): the app
/// bar's deepOrange.shade900 `#BF360C` ([LoreApp.primarySurface] — AA
/// 5.6:1 against white) on paper white with warm neutrals; the dark
/// scheme seeds from deepOrange 300 `#FF8A65` on a warm near-black.
/// Type: the system stack — the Privacy page promises no third-party
/// requests, so no webfonts — with `ui-monospace` reserved for hashes
/// and commands, the product's actual material rather than decoration.
/// Everything scopes to `.lore-page` so the landing block can ship
/// inline inside index.html and retire with the app boot.
const String kBrandCss = '''
.lore-page {
  --lore-brand: #BF360C;
  --lore-brand-strong: #8C2808;
  --lore-wash: #FBE9E7;
  --lore-edge: #EADCD6;
  --lore-ink: #212121;
  --lore-ink-soft: #5F5551;
  max-width: 46em;
  margin: 0 auto;
  padding: 0 1.25em 3em;
  color: var(--lore-ink);
  font: 16px/1.65 system-ui, -apple-system, "Segoe UI", sans-serif;
}
.lore-top {
  display: flex;
  flex-wrap: wrap;
  gap: .3em 1.5em;
  align-items: baseline;
  justify-content: space-between;
  padding: 1.1em 0 .9em;
  border-bottom: 1px solid var(--lore-edge);
  margin-bottom: 1.6em;
}
.lore-wordmark {
  font-size: 1.25em;
  font-weight: 800;
  letter-spacing: -.01em;
  color: var(--lore-brand);
  text-decoration: none;
}
.lore-nav { display: flex; gap: 1.2em; font-size: .95em; }
.lore-page a {
  color: var(--lore-brand);
  text-decoration-thickness: 1px;
  text-underline-offset: 2px;
}
.lore-page a:hover, .lore-wordmark:hover { color: var(--lore-brand-strong); }
.lore-page h1 {
  font-size: 2.3em;
  line-height: 1.15;
  font-weight: 800;
  letter-spacing: -.02em;
  margin: .3em 0 .35em;
}
.lore-page h2 { font-size: 1.3em; font-weight: 700; margin: 2.2em 0 .5em; }
.lore-page h3 { font-size: 1.05em; font-weight: 700; margin: 1.6em 0 .4em; }
.lore-page .pitch { font-size: 1.15em; }
.lore-page .muted { color: var(--lore-ink-soft); font-size: .92em; }
.lore-page code, .lore-page pre, .lore-hash {
  font-family: ui-monospace, "SF Mono", Menlo, Consolas, monospace;
}
.lore-page code {
  font-size: .88em;
  background: var(--lore-wash);
  padding: .1em .35em;
  border-radius: 4px;
}
.lore-page pre {
  direction: ltr;
  text-align: left;
  background: var(--lore-wash);
  border: 1px solid var(--lore-edge);
  padding: .9em 1.1em;
  border-radius: 8px;
  overflow-x: auto;
  font-size: .85em;
  line-height: 1.5;
}
.lore-page pre code { background: none; padding: 0; }
/* Hashes are the product's material: always monospace, always the brand
   color, and isolated LTR so they read correctly inside RTL prose. */
.lore-hash {
  color: var(--lore-brand);
  direction: ltr;
  unicode-bidi: isolate;
  overflow-wrap: anywhere;
}
/* The one memorable element: a real artifact with its real first
   remark — what Lore actually looks like, above the fold. */
.lore-card {
  margin: 1.8em 0;
  background: var(--lore-wash);
  border: 1px solid var(--lore-edge);
  border-inline-start: 3px solid var(--lore-brand);
  border-radius: 10px;
  padding: 1em 1.25em;
}
.lore-card figcaption { font-weight: 700; margin-bottom: .35em; }
.lore-card p { margin: .35em 0; }
.lore-card blockquote {
  margin: .9em 0 0;
  padding-inline-start: 1em;
  border-inline-start: 2px solid var(--lore-edge);
}
.lore-card blockquote p { font-size: 1.05em; }
.lore-card blockquote footer {
  color: var(--lore-ink-soft);
  font-size: .85em;
  margin-top: .3em;
}
.lore-card blockquote footer code { background: none; padding: 0; }
.lore-foot {
  margin-top: 3em;
  padding-top: 1em;
  border-top: 1px solid var(--lore-edge);
}
.lore-foot p { margin: 0; }
/* The prerendered landing sits above the booting app shell. */
#landing { margin-top: 1.2em; }
@media (prefers-color-scheme: dark) {
  body { background: #1C1210; }
  .lore-page {
    --lore-brand: #FF8A65;
    --lore-brand-strong: #FFAB91;
    --lore-wash: rgba(255, 138, 101, .10);
    --lore-edge: #3E2B24;
    --lore-ink: #F3E9E6;
    --lore-ink-soft: #C4B1AA;
  }
}''';

/// The shared header: Lore wordmark + the localized nav exposing the
/// public surface (/docs, /mcp, /privacy). Every HTML page carries it so
/// the surfaces cover and expose each other.
String _loreNav(final Map<String, String> m) => '''
      <header class="lore-top">
        <a class="lore-wordmark" href="/">Lore</a>
        <nav class="lore-nav">
          <a href="/docs">${m['navDocs']}</a>
          <a href="/mcp">${m['navMcp']}</a>
          <a href="/privacy">${m['navPrivacy']}</a>
        </nav>
      </header>''';

/// The shared footer line (machine-readable links + privacy).
String _loreFooter(final String line) => '''
      <footer class="lore-foot">
        <p class="muted">$line</p>
      </footer>''';

/// The landing page (the `<div id="landing">` block that
/// `web/index.html` prerenders for English and the server swaps in for
/// every other locale between the LANDING markers).
String landingHtmlFor(final String tag) {
  final m = messagesFor(tag);
  final rtl = _isRtl(tag);
  return '''
<div id="landing" class="lore-page"${rtl ? ' style="direction:rtl"' : ''}>
      <style>$kBrandCss
      </style>
${_loreNav(m)}
      <h1>${m['tagline']}</h1>
      <p class="pitch">
        <strong>${m['pitchBody']}</strong>
      </p>
      <p>
        ${m['lead']}
      </p>

      <figure class="lore-card">
        <figcaption>${m['tryTitle']}</figcaption>
        <p>${m['tryBody']}</p>
        <blockquote>
          <p>"First!"</p>
          <footer>— <code>7rXlnPBWVCbDWRZFFxAhlGaqveg1</code> · 2026-12-13</footer>
        </blockquote>
      </figure>

      <h2>${m['whyTitle']}</h2>
      <ul>
        <li><strong>${m['use1Title']}</strong> ${m['use1Body']}</li>
        <li><strong>${m['use2Title']}</strong> ${m['use2Body']}</li>
        <li><strong>${m['use3Title']}</strong> ${m['use3Body']}</li>
      </ul>

      <h2>${m['connectTitle']}</h2>
      <p>
        ${m['connectBody']}
      </p>
      <p>${m['ccLabel']}</p>
      <pre>claude mcp add --transport http lore https://loreapp.xyz/mcp</pre>
      <p>${m['cdLabel']}</p>
      <pre>{
  "mcpServers": {
    "lore": {
      "command": "npx",
      "args": ["mcp-remote", "https://loreapp.xyz/mcp"]
    }
  }
}</pre>

${_loreFooter('${m['footer']} · ${m['privacyLink']}')}
    </div>''';
}

/// `GET /docs` for [tag].
String docsHtmlFor(final String tag) {
  final m = messagesFor(tag);
  final rtl = _isRtl(tag);
  return '''
<!DOCTYPE html>
<html lang="$tag"${rtl ? ' dir="rtl"' : ''}>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${m['docTitle']}</title>
<meta name="description" content="${m['metaDesc']}">
<style>$kBrandCss</style>
</head>
<body class="lore-page"${rtl ? ' style="direction:rtl"' : ''}>
${_loreNav(m)}
<h1>${m['h1']}</h1>
<p><strong>${pitchFor(tag)}</strong>
${m['introAfter']}</p>

<h2>${m['nounsTitle']}</h2>
<p>${m['artifactBody']}</p>
<p>${m['remarkBody']}</p>

<h2>${m['publicTitle']}</h2>
<ul>
  <li>${m['pubReads']}</li>
  <li>${m['pubWrites']}</li>
  <li>${m['pubPrivate']}</li>
</ul>

<h2>${m['howTitle']}</h2>
<p>${m['howBody']}</p>
<pre>lore login &lt;your-google-id-token&gt;
lore add-remark &lt;md5&gt; "where this came from, what it is"</pre>
<p class="muted">${m['mcpNote']}</p>

<h2>${m['seeTitle']}</h2>
<p>${m['seeBody']}</p>

<h2>${m['rateTitle']}</h2>
<p>${m['rateBody']}</p>

<h2>${m['toolsTitle']}</h2>
<p>${m['toolsIntro']}</p>
<pre>claude mcp add --transport http lore https://loreapp.xyz/mcp</pre>
<p>${m['toolsArgs']}</p>

<h3>${m['t1Title']}</h3>
<p>${m['t1Body']}</p>
<pre>POST /mcp
{"jsonrpc":"2.0","id":1,"method":"tools/call",
 "params":{"name":"lore_get_artifact",
           "arguments":{"hash":"3e25960a79dbc69b674cd4ec67a72c62"}}}

→ {"jsonrpc":"2.0","id":1,
   "result":{"content":[{"type":"text","text":
     "{\\"md5\\":\\"3e25960a79dbc69b674cd4ec67a72c62\\",
       \\"name\\":\\"hello-world.txt\\",
       \\"path\\":\\"hello-world.txt\\"}"}],
    "isError":false}}</pre>

<h3>${m['t2Title']}</h3>
<p>${m['t2Body']}</p>
<pre>POST /mcp
{"jsonrpc":"2.0","id":2,"method":"tools/call",
 "params":{"name":"lore_get_remarks",
           "arguments":{"hash":"3e25960a79dbc69b674cd4ec67a72c62"}}}

→ {"jsonrpc":"2.0","id":2,
   "result":{"content":[{"type":"text","text":
     "{\\"remarks\\":[{\\"id\\":\\"XMyD3cdSnHW71UMG2D2J\\",
        \\"text\\":\\"First!\\",
        \\"userId\\":\\"7rXlnPBWVCbDWRZFFxAhlGaqveg1\\",
        \\"timestamp\\":\\"2026-12-13T08:25:45.541Z\\"}]}"}],
    "isError":false}}</pre>

<h3>${m['t3Title']}</h3>
<p>${m['t3Body']}</p>
<pre>POST /mcp
Authorization: Bearer lore_agent_YOUR-TOKEN
{"jsonrpc":"2.0","id":3,"method":"tools/call",
 "params":{"name":"lore_post_remark",
           "arguments":{"hash":"3e25960a79dbc69b674cd4ec67a72c62",
                        "text":"Verified checksum against the upstream release."}}}

→ {"jsonrpc":"2.0","id":3,
   "result":{"content":[{"type":"text","text":
     "{\\"id\\":\\"XMyD3cdSnHW71UMG2D2J\\",
       \\"text\\":\\"Verified checksum against the upstream release.\\",
       \\"userId\\":\\"agent:hermes\\",
       \\"timestamp\\":\\"2026-12-14T09:00:00.000Z\\"}"}],
    "isError":false}}</pre>

${_loreFooter('${m['machineFooter']} · ${m['privacyLink']}')}
</body>
</html>
''';
}

/// `GET /llms.txt` for [tag].
String llmsTxtFor(final String tag) {
  final m = messagesFor(tag);
  return '''
# Lore

> ${pitchFor(tag)}

${m['desc']}

## ${m['agentTitle']}

${m['agentIntro']}

- ${m['epLine']}
- ${m['trLine']}
- ${m['authLine']}
- ${m['rateLine']}

${m['toolsTitleLlms']}

- ${m['tool1']}
- ${m['tool2']}
- ${m['tool3']}

${m['writingNote']}

## ${m['linksTitle']}

- ${m['linkDocs']}
- ${m['linkApp']}
- ${m['linkDescriptor']}
- ${m['linkExample']}
''';
}

/// The `GET /mcp` explainer for [tag].
String mcpExplainerHtmlFor(final String tag) {
  final m = messagesFor(tag);
  final rtl = _isRtl(tag);
  return '''
<!DOCTYPE html>
<html lang="$tag"${rtl ? ' dir="rtl"' : ''}>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${m['expTitle']}</title>
<style>$kBrandCss</style>
</head>
<body class="lore-page"${rtl ? ' style="direction:rtl"' : ''}>
${_loreNav(m)}
<h1>${m['expTitle']}</h1>
<p>${m['expP1']}</p>
<p>${m['expP2']}</p>
<p>${m['expConnectLabel']}</p>
<pre>claude mcp add --transport http lore https://loreapp.xyz/mcp</pre>
${_loreFooter('${m['expDocsLine']}')}
</body>
</html>
''';
}