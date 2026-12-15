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

const String _landingCss = '''
        /* Light-mode text color lives HERE, not inline: an inline color
           would beat the dark-mode override below (inline styles outrank
           stylesheet rules), leaving #111-on-#111 in dark mode. */
        #landing { color: #111; }
        #landing h1 { font-size: 1.7em; margin-bottom: .2em; }
        #landing .pitch { font-size: 1.15em; }
        #landing pre { background: rgba(127,127,127,.14); padding: .8em 1em;
                       border-radius: 8px; overflow-x: auto;
                       font-family: ui-monospace, Menlo, Consolas, monospace;
                       font-size: .9em; }
        #landing code { font-family: ui-monospace, Menlo, Consolas, monospace;
                        font-size: .9em; }
        #landing a { color: #06c; }
        #landing h2 { margin-top: 1.8em; font-size: 1.2em; }
        #landing .muted { opacity: .75; font-size: .95em; }
        @media (prefers-color-scheme: dark) {
          body { background: #111; }
          #landing { color: #eee; }
          #landing a { color: #6cf; }
        }''';

/// The landing page (the `<div id="landing">` block that
/// `web/index.html` prerenders for English and the server swaps in for
/// every other locale between the LANDING markers).
String landingHtmlFor(final String tag) {
  final m = messagesFor(tag);
  final rtl = _isRtl(tag);
  return '''
<div id="landing" style="max-width:44em;margin:2em auto;padding:0 1.25em;font:16px/1.6 system-ui,-apple-system,sans-serif;${rtl ? 'direction:rtl;' : ''}">
      <style>$_landingCss
        #landing pre { direction: ltr; text-align: left; }${rtl ? '\n        #landing ul { padding-right: 0; }' : ''}
      </style>
      <h1>Lore</h1>
      <p class="pitch">
        <strong>${pitchFor(tag)}</strong>
      </p>
      <p>
        ${m['lead']}
      </p>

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

      <h2>${m['tryTitle']}</h2>
      <p>
        ${m['tryBody']}
      </p>
      <p class="muted">
        ${m['footer']} · ${m['privacyLink']}
      </p>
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
<style>
  :root { color-scheme: light dark; }
  body { max-width: 46em; margin: 2em auto; padding: 0 1em;
         font: 16px/1.6 system-ui, -apple-system, sans-serif; }
  h1 { font-size: 1.6em; } h2 { margin-top: 2em; }
  code, pre { font-family: ui-monospace, "SF Mono", Menlo, Consolas, monospace;
              font-size: 0.9em; }
  pre { background: rgba(127,127,127,.12); padding: .8em 1em; border-radius: 8px;
        overflow-x: auto; direction: ltr; text-align: left; }
  a { color: #06c; }
  @media (prefers-color-scheme: dark) { a { color: #6cf; } }
  .muted { opacity: .75; }
</style>
</head>
<body>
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

<p class="muted">${m['machineFooter']} · ${m['privacyLink']}</p>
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
  return '<!DOCTYPE html>\n<html lang="$tag"${rtl ? ' dir="rtl"' : ''}>\n<head>\n'
      '<meta charset="utf-8">\n'
      '<meta name="viewport" content="width=device-width, initial-scale=1">\n'
      '<title>${m['expTitle']}</title>\n'
      '<style>body{max-width:44em;margin:2em auto;padding:0 1em;'
      'font:16px/1.6 system-ui,sans-serif}${rtl ? ';direction:rtl' : ''}'
      '}code,pre{font-family:ui-monospace,Menlo,Consolas,monospace;'
      'font-size:.9em}pre{background:rgba(127,127,127,.12);padding:.8em 1em;'
      'border-radius:8px;overflow-x:auto;direction:ltr;text-align:left}</style>\n'
      '</head>\n<body>\n'
      '<h1>${m['expTitle']}</h1>\n'
      '<p>${m['expP1']}</p>\n'
      '<p>${m['expP2']}</p>\n'
      '<p>${m['expConnectLabel']}</p>\n'
      '<pre>claude mcp add --transport http lore '
      'https://loreapp.xyz/mcp</pre>\n'
      '<p>${m['expDocsLine']}</p>\n'
      '</body>\n</html>\n';
}