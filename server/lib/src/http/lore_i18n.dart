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

/// The ONE brand stylesheet shared by every server-rendered HTML
/// surface (landing, /docs, /privacy, GET /mcp). The app shell
/// (web/index.html) carries only the quiet boot state — no landing, no
/// CSS mirror (owner feedback 2026-12-16, third pass).
///
/// Palette + shape = the Flutter app's Material 3 theme as CSS (owner
/// briefs 2026-12-16): the app builds `ColorScheme.fromSeed(seedColor:
/// LoreApp.primarySurface)` — deepOrange.shade900 `#BF360C`, AA 5.6:1
/// against white — so the `--md-*` tokens below are that scheme's tonal
/// family (primary/on-primary buttons, surface containers, outline
/// hairlines, M3 shape corners), and the dark block mirrors the app's
/// dark `fromSeed` (warm near-black surfaces, light-orange primary with
/// dark on-primary). Type follows the M3 scale (regular/medium weights,
/// not black display type).
/// Font: the system stack — the Privacy page promises no third-party
/// requests, so no webfonts — with `ui-monospace` + tabular numerals
/// reserved for hashes and commands, the product's actual material
/// rather than decoration.
/// Everything scopes to `.lore-page` so the landing block can ship
/// inline inside index.html and retire with the app boot.
const String kBrandCss = '''
.lore-page {
  /* Material 3 tonal tokens from the app's #BF360C seed. */
  --md-primary: #BF360C;          /* LoreApp.primarySurface (deepOrange 900) */
  --md-on-primary: #FFFFFF;       /* the app's onPrimary text */
  --md-primary-strong: #8C2808;   /* pressed/hover tone */
  --md-primary-container: #FFDBD0;
  --md-on-primary-container: #340700;
  --md-surface: #FFFBFF;
  --md-surface-c: #F7ECE8;        /* surfaceContainer */
  --md-surface-h: #F1E3DF;        /* surfaceContainerHigh */
  --md-on-surface: #211A18;
  --md-on-surface-variant: #54433E;
  --md-surface-variant: #DED4D0;  /* outlineVariant — hairline dividers */
  --md-outline: #87736D;
  color-scheme: light;
  max-width: 46em;
  margin: 0 auto;
  padding: 0 1.25em 3em;
  color: var(--md-on-surface);
  font: 16px/1.6 system-ui, -apple-system, "Segoe UI", Roboto, sans-serif;
  -webkit-font-smoothing: antialiased;
}
/* Header = the app's AppBar: an elevated surface strip, full width. */
.lore-top {
  display: flex;
  flex-wrap: wrap;
  gap: .4em 1em;
  align-items: center;
  justify-content: space-between;
  margin: 0 -1.25em 1.8em;
  padding: .8em 1.25em;
  background: var(--md-surface-c);
  border-bottom: 1px solid var(--md-surface-variant);
}
.lore-wordmark {
  /* M3 display-small: large, regular weight, no gimmicks. */
  font-size: 2em;
  line-height: 1.2;
  font-weight: 400;
  color: var(--md-primary);
  text-decoration: none;
}
/* Nav = filled buttons, the app bar's own primary + onPrimary pair. */
.lore-nav { display: flex; flex-wrap: wrap; gap: .5em; font-size: .9em; }
.lore-nav a {
  display: inline-block;
  padding: .4em 1.15em;
  border-radius: 999px;
  background: var(--md-primary);
  color: var(--md-on-primary);
  font-weight: 500;
  text-decoration: none;
}
.lore-nav a:hover {
  background: var(--md-primary-strong);
  color: var(--md-on-primary);
}
/* :where(a) holds this generic body-link rule at low specificity so the
   filled nav/action pills keep their own on-primary foreground. Without
   it this red link color wins the cascade (same specificity, later
   source) and paints the pills red-on-red — blank labels. External
   review 2026-12-21 + screenshot: blank header/example pills. */
.lore-page :where(a) {
  color: var(--md-primary);
  text-decoration-thickness: 1px;
  text-underline-offset: 2px;
}
.lore-page :where(a):hover { color: var(--md-primary-strong); }
/* M3 type scale: headline-medium page title, title-large sections,
   regular-to-medium weights (Material, not 800-black display type). */
.lore-page h1 {
  font-size: 2em;
  line-height: 1.25;
  font-weight: 400;
  margin: .3em 0 .35em;
}
.lore-page h2 {
  font-size: 1.35em;
  line-height: 1.3;
  font-weight: 500;
  margin: 2.2em 0 .5em;
}
.lore-page h3 { font-size: 1.05em; font-weight: 500; margin: 1.6em 0 .4em; }
.lore-page .pitch { font-size: 1.15em; }
.lore-page .muted { color: var(--md-on-surface-variant); font-size: .92em; }
.lore-page code, .lore-page pre, .lore-hash {
  font-family: ui-monospace, "SF Mono", Menlo, Consolas, monospace;
  /* Hashes are data, not prose: digits align like the app's ledger. */
  font-variant-numeric: tabular-nums;
}
.lore-page code {
  font-size: .88em;
  background: var(--md-surface-h);
  color: var(--md-on-surface);
  padding: .1em .35em;
  border-radius: 6px;
}
/* Code blocks are M3 elevated containers: tonal fill, 12px shape, no rule. */
.lore-page pre {
  direction: ltr;
  text-align: left;
  background: var(--md-surface-c);
  padding: 1em 1.2em;
  border-radius: 12px;
  overflow-x: auto;
  font-size: .85em;
  line-height: 1.5;
}
.lore-page pre code { background: none; padding: 0; }
/* Hashes are the product's material: always monospace, always the brand
   color, and isolated LTR so they read correctly inside RTL prose. */
.lore-hash {
  color: var(--md-primary);
  direction: ltr;
  unicode-bidi: isolate;
  overflow-wrap: anywhere;
}
/* The one memorable element: a real artifact with its real first
   remark — presented as the M3 card the app itself would render. */
.lore-card {
  margin: 1.8em 0;
  padding: 1.1em 1.3em;
  background: var(--md-surface-c);
  border-radius: 16px;
}
.lore-card figcaption {
  font-size: 1.1em;
  font-weight: 500;
  color: var(--md-primary);
  margin-bottom: .35em;
}
.lore-card p { margin: .35em 0; }
/* The remark reads as a list item inside the card: tonal container,
   primary leading edge, 12px shape. */
.lore-card blockquote {
  margin: .9em 0 0;
  padding: .8em 1.1em;
  background: var(--md-surface-h);
  border-inline-start: 3px solid var(--md-primary);
  border-radius: 12px;
}
.lore-card blockquote p { font-size: 1.05em; margin: 0; }
.lore-card blockquote .attrib {
  color: var(--md-on-surface-variant);
  font-size: .85em;
  margin-top: .4em;
}
.lore-card blockquote .attrib code { background: none; padding: 0; }
.lore-foot {
  margin-top: 3em;
  padding-top: 1.2em;
  border-top: 1px solid var(--md-surface-variant);
}
.lore-foot p { margin: 0; color: var(--md-on-surface-variant); }
/* The landing leads the page at `/`. */
#landing { margin-top: 1.2em; }
/* First-screen lookup actions (external review 2026-12-20): a file
   picker, an example link and a hash-paste form — M3 filled pills.
   The picker is a real <input type=file> (visually hidden, focus
   reflected onto its label pill) so keyboard + assistive tech get a
   genuine control, not a drag-only shortcut. */
.lore-actions {
  display: flex;
  flex-wrap: wrap;
  gap: .6em;
  align-items: center;
  margin: 1.4em 0 .5em;
}
.lore-action {
  display: inline-block;
  padding: .55em 1.3em;
  border: none;
  border-radius: 999px;
  background: var(--md-primary);
  color: var(--md-on-primary);
  font: inherit;
  font-weight: 500;
  text-decoration: none;
  cursor: pointer;
}
.lore-action:hover {
  background: var(--md-primary-strong);
  color: var(--md-on-primary);
}
.lore-action:focus-visible {
  outline: 3px solid var(--md-primary);
  outline-offset: 2px;
}
.lore-visually-hidden {
  position: absolute;
  width: 1px;
  height: 1px;
  margin: -1px;
  padding: 0;
  border: 0;
  clip: rect(0 0 0 0);
  clip-path: inset(50%);
  overflow: hidden;
  white-space: nowrap;
}
/* Focus on the hidden input reflects onto its label pill. */
.lore-file-input:focus-visible + .lore-action {
  outline: 3px solid var(--md-primary);
  outline-offset: 2px;
}
.lore-hash-form {
  display: flex;
  flex-wrap: wrap;
  gap: .5em;
  align-items: center;
}
/* Visible on-screen label (external review 2026-12-21): the accessible
   name doubles as the hint, and unlike the placeholder it stays put
   after the field is filled. */
.lore-hash-form > label { font-weight: 500; }
.lore-hash-form input {
  font: inherit;
  font-family: ui-monospace, "SF Mono", Menlo, Consolas, monospace;
  font-variant-numeric: tabular-nums;
  padding: .5em .9em;
  border: 1px solid var(--md-outline);
  border-radius: 999px;
  background: var(--md-surface);
  color: var(--md-on-surface);
  max-width: 22em;
}
.lore-hash-form input:focus-visible {
  outline: 3px solid var(--md-primary);
  outline-offset: 2px;
}
@media (prefers-color-scheme: dark) {
  body { background: #1D1A19; }
  .lore-page {
    /* The app's dark fromSeed: warm near-black containers, an orange
       200-ish primary with dark onPrimary (AA-safe both directions). */
    --md-primary: #FFB4A2;
    --md-on-primary: #4C1400;
    --md-primary-strong: #FFCCBC;
    --md-primary-container: #7A2400;
    --md-on-primary-container: #FFDBD0;
    --md-surface: #1D1A19;
    --md-surface-c: #262020;
    --md-surface-h: #312A28;
    --md-on-surface: #E6E1DF;
    --md-on-surface-variant: #D8C6C0;
    --md-surface-variant: #463E3B;
    --md-outline: #A6908A;
    color-scheme: dark;
  }
}''';

/// The shared header: Lore wordmark + the localized nav exposing the
/// public surface (/docs, /mcp, /privacy). Every HTML page carries it so
/// the surfaces cover and expose each other.
String _loreNav(final Map<String, String> m) => '''
      <header class="lore-top">
        <a class="lore-wordmark" href="/">Lore</a>
        <nav class="lore-nav">
          <a href="/app">${m['navApp']}</a>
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
      <main>
      <h1>${m['tagline']}</h1>
      <p class="pitch">
        <strong>${m['pitchBody']}</strong>
      </p>
      <p>
        ${m['lead']}
      </p>
      <div class="lore-actions">
        <input type="file" id="lore-file-input"
               class="lore-visually-hidden lore-file-input">
        <label class="lore-action" for="lore-file-input">${m['chooseFile']}</label>
        <a class="lore-action" href="/4fa74482cf4a3c95ed11e18696a628ac">${m['tryExample']}</a>
        <form class="lore-hash-form" id="lore-hash-form">
          <label for="lore-hash-input">${m['pasteHashLabel']}</label>
          <input type="text" id="lore-hash-input" inputmode="text" autocapitalize="none"
                 autocomplete="off" spellcheck="false" maxlength="32"
                 placeholder="${m['pasteHashPlaceholder']}">
          <button type="submit" class="lore-action">${m['goLabel']}</button>
        </form>
      </div>
      <p class="muted">${m['hashLocalNote']}</p>
      <p class="muted">${m['dropHint']}</p>
      <p id="lore-drop-status" role="status" class="muted"
         data-hashing="${m['dropHashing']}"
         data-invalid="${m['hashInvalid']}"></p>

      <figure class="lore-card">
        <figcaption>${m['tryTitle']}</figcaption>
        <p>${m['tryBody']}</p>
        <blockquote>
          <p>Fun fact: "Viva La Vida" is built on a chord progression very
          close to Johann Pachelbel's "Canon in D" — one of the most
          recognizable progressions in Western music — which is part of why
          it felt so instantly familiar.</p>
          <p class="attrib">— <code>agent:hermes</code> · 2026-12-21</p>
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

</main>
${_loreFooter('${m['footer']} · ${m['privacyLink']}')}
    </div>''';
}

/// blueimp-md5 2.19.0 — (c) Sebastian Tschan, MIT License.
/// Client-side hashing for the landing page's file drop: the file's
/// bytes NEVER leave the machine (owner invariant, CLAUDE.md) — only
/// the computed hash navigates. Embedded minified so the landing keeps
/// its no-build, no-CDN, no-third-party-request face, with ONE
/// deliberate modification: `o()` (the plain-hash entry) no longer
/// applies the stock UTF-8 pre-encoding (`n=r(n)`), so the lib hashes
/// the RAW BYTES of the latin-1 string the drop flow builds. Stock
/// blueimp hashes strings-as-text, which would UTF-8-encode every byte
/// >= 0x80 and produce a wrong digest for binary files. The HMAC path
/// (`u`) is untouched; ASCII input is unaffected either way.
const String _md5LibJs =
    '!function(n){"use strict";function d(n,t){var r=(65535&n)+(65535&t);return(n>>16)+(t>>16)+(r>>16)<<16|65535&r}function f(n,t,r,e,o,u){return d((u=d(d(t,n),d(e,u)))<<o|u>>>32-o,r)}function l(n,t,r,e,o,u,c){return f(t&r|~t&e,n,t,o,u,c)}function g(n,t,r,e,o,u,c){return f(t&e|r&~e,n,t,o,u,c)}function v(n,t,r,e,o,u,c){return f(t^r^e,n,t,o,u,c)}function m(n,t,r,e,o,u,c){return f(r^(t|~e),n,t,o,u,c)}function c(n,t){var r,e,o,u;n[t>>5]|=128<<t%32,n[14+(t+64>>>9<<4)]=t;for(var c=1732584193,f=-271733879,i=-1732584194,a=271733878,h=0;h<n.length;h+=16)c=l(r=c,e=f,o=i,u=a,n[h],7,-680876936),a=l(a,c,f,i,n[h+1],12,-389564586),i=l(i,a,c,f,n[h+2],17,606105819),f=l(f,i,a,c,n[h+3],22,-1044525330),c=l(c,f,i,a,n[h+4],7,-176418897),a=l(a,c,f,i,n[h+5],12,1200080426),i=l(i,a,c,f,n[h+6],17,-1473231341),f=l(f,i,a,c,n[h+7],22,-45705983),c=l(c,f,i,a,n[h+8],7,1770035416),a=l(a,c,f,i,n[h+9],12,-1958414417),i=l(i,a,c,f,n[h+10],17,-42063),f=l(f,i,a,c,n[h+11],22,-1990404162),c=l(c,f,i,a,n[h+12],7,1804603682),a=l(a,c,f,i,n[h+13],12,-40341101),i=l(i,a,c,f,n[h+14],17,-1502002290),c=g(c,f=l(f,i,a,c,n[h+15],22,1236535329),i,a,n[h+1],5,-165796510),a=g(a,c,f,i,n[h+6],9,-1069501632),i=g(i,a,c,f,n[h+11],14,643717713),f=g(f,i,a,c,n[h],20,-373897302),c=g(c,f,i,a,n[h+5],5,-701558691),a=g(a,c,f,i,n[h+10],9,38016083),i=g(i,a,c,f,n[h+15],14,-660478335),f=g(f,i,a,c,n[h+4],20,-405537848),c=g(c,f,i,a,n[h+9],5,568446438),a=g(a,c,f,i,n[h+14],9,-1019803690),i=g(i,a,c,f,n[h+3],14,-187363961),f=g(f,i,a,c,n[h+8],20,1163531501),c=g(c,f,i,a,n[h+13],5,-1444681467),a=g(a,c,f,i,n[h+2],9,-51403784),i=g(i,a,c,f,n[h+7],14,1735328473),c=v(c,f=g(f,i,a,c,n[h+12],20,-1926607734),i,a,n[h+5],4,-378558),a=v(a,c,f,i,n[h+8],11,-2022574463),i=v(i,a,c,f,n[h+11],16,1839030562),f=v(f,i,a,c,n[h+14],23,-35309556),c=v(c,f,i,a,n[h+1],4,-1530992060),a=v(a,c,f,i,n[h+4],11,1272893353),i=v(i,a,c,f,n[h+7],16,-155497632),f=v(f,i,a,c,n[h+10],23,-1094730640),c=v(c,f,i,a,n[h+13],4,681279174),a=v(a,c,f,i,n[h],11,-358537222),i=v(i,a,c,f,n[h+3],16,-722521979),f=v(f,i,a,c,n[h+6],23,76029189),c=v(c,f,i,a,n[h+9],4,-640364487),a=v(a,c,f,i,n[h+12],11,-421815835),i=v(i,a,c,f,n[h+15],16,530742520),c=m(c,f=v(f,i,a,c,n[h+2],23,-995338651),i,a,n[h],6,-198630844),a=m(a,c,f,i,n[h+7],10,1126891415),i=m(i,a,c,f,n[h+14],15,-1416354905),f=m(f,i,a,c,n[h+5],21,-57434055),c=m(c,f,i,a,n[h+12],6,1700485571),a=m(a,c,f,i,n[h+3],10,-1894986606),i=m(i,a,c,f,n[h+10],15,-1051523),f=m(f,i,a,c,n[h+1],21,-2054922799),c=m(c,f,i,a,n[h+8],6,1873313359),a=m(a,c,f,i,n[h+15],10,-30611744),i=m(i,a,c,f,n[h+6],15,-1560198380),f=m(f,i,a,c,n[h+13],21,1309151649),c=m(c,f,i,a,n[h+4],6,-145523070),a=m(a,c,f,i,n[h+11],10,-1120210379),i=m(i,a,c,f,n[h+2],15,718787259),f=m(f,i,a,c,n[h+9],21,-343485551),c=d(c,r),f=d(f,e),i=d(i,o),a=d(a,u);return[c,f,i,a]}function i(n){for(var t="",r=32*n.length,e=0;e<r;e+=8)t+=String.fromCharCode(n[e>>5]>>>e%32&255);return t}function a(n){var t=[];for(t[(n.length>>2)-1]=void 0,e=0;e<t.length;e+=1)t[e]=0;for(var r=8*n.length,e=0;e<r;e+=8)t[e>>5]|=(255&n.charCodeAt(e/8))<<e%32;return t}function e(n){for(var t,r="0123456789abcdef",e="",o=0;o<n.length;o+=1)t=n.charCodeAt(o),e+=r.charAt(t>>>4&15)+r.charAt(15&t);return e}function r(n){return unescape(encodeURIComponent(n))}function o(n){return i(c(a(n),8*n.length))}function u(n,t){return function(n,t){var r,e=a(n),o=[],u=[];for(o[15]=u[15]=void 0,16<e.length&&(e=c(e,8*n.length)),r=0;r<16;r+=1)o[r]=909522486^e[r],u[r]=1549556828^e[r];return t=c(o.concat(a(t)),512+8*t.length),i(c(u.concat(t),640))}(r(n),r(t))}function t(n,t,r){return t?r?u(t,n):e(u(t,n)):r?o(n):e(o(n))}"function"==typeof define&&define.amd?define(function(){return t}):"object"==typeof module&&module.exports?module.exports=t:n.md5=t}(this);';

/// `GET /` — the landing page as a FULL HTML document (owner brief
/// 2026-12-16, second pass). Root used to serve the app shell with the
/// landing prerendered inside it, but Flutter booted and retired the
/// landing within a second (owner report: dev "looked identical" in
/// Safari). Now root answers this page directly, and it carries the
/// file-drop flow itself: drop a file, the browser computes its MD5
/// (blueimp-md5, embedded above), and the page navigates to `/<md5>` —
/// the app shell for that deep link opens the artifact's history
/// immediately. The app itself lives behind /app.
String landingPageHtmlFor(final String tag) {
  final m = messagesFor(tag);
  final rtl = _isRtl(tag);
  return '''
<!DOCTYPE html>
<html lang="$tag"${rtl ? ' dir="rtl"' : ''}>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Lore — ${m['tagline']}</title>
<meta name="description" content="${m['metaDesc']}">
<style>
/* Drop feedback: a dashed brand outline while a file hovers the page. */
body.lore-dropping { outline: 3px dashed #BF360C; outline-offset: -8px; }
/* Keep the live region in the accessibility tree even while empty
   (WCAG 2.2 4.1.3: a live region must be exposed before it populates,
   or screen readers may not announce it). Collapse margins, not
   display. (a11y expert 2026-12-21) */
#lore-drop-status:empty { margin: 0; }
</style>
</head>
<body>
${landingHtmlFor(tag)}
<script>
/* blueimp-md5 2.19.0 (c) Sebastian Tschan — MIT License. */
$_md5LibJs
</script>
<script>
/* The lookup flows (owner brief 2026-12-16 + external review
   2026-12-20): hashing happens HERE, in the browser — the bytes are
   never uploaded. Three routes to the same place: drag-and-drop, the
   file picker, or pasting a hash. The navigation target is the
   artifact deep link, so the app opens straight onto the hash's
   history. */
(function () {
  var status = document.getElementById('lore-drop-status');
  var fileInput = document.getElementById('lore-file-input');
  var hashForm = document.getElementById('lore-hash-form');
  var hashInput = document.getElementById('lore-hash-input');

  function hashAndGo(file) {
    status.textContent = status.getAttribute('data-hashing');
    // Yield a frame so the status paints before the synchronous hash
    // blocks the tab (large files take a moment).
    setTimeout(function () {
      file.arrayBuffer().then(function (buf) {
        // The embedded lib hashes the RAW BYTES of a latin-1 string, so
        // bridge the file's bytes through one (chunked: fromCharCode
        // has an argument-count ceiling). Hashing the ArrayBuffer
        // directly would hash the text "[object ArrayBuffer]".
        var bytes = new Uint8Array(buf);
        var s = '';
        for (var i = 0; i < bytes.length; i += 8192) {
          s += String.fromCharCode.apply(null, bytes.subarray(i, i + 8192));
        }
        // ?name= carries the file's name so an unknown hash opens the
        // first-remark invitation and the first remark mints the
        // artifact record with a real name (owner brief 2026-12-16).
        location.assign('/' + md5(s) + '?name=' + encodeURIComponent(file.name));
      }, function () {
        status.textContent = '';
      });
    }, 30);
  }

  document.addEventListener('dragover', function (e) {
    e.preventDefault();
    document.body.classList.add('lore-dropping');
  });
  document.addEventListener('dragleave', function (e) {
    if (!e.relatedTarget) document.body.classList.remove('lore-dropping');
  });
  document.addEventListener('drop', function (e) {
    e.preventDefault();
    document.body.classList.remove('lore-dropping');
    var files = e.dataTransfer && e.dataTransfer.files;
    if (!files || !files.length) return;
    hashAndGo(files[0]);
  });

  // The picker route: same hashing path as the drop.
  fileInput.addEventListener('change', function () {
    if (fileInput.files && fileInput.files.length) hashAndGo(fileInput.files[0]);
    // Nit (peer review 2026-12-20): clear the input so re-selecting the
    // SAME file after an aborted hash still fires change.
    fileInput.value = '';
  });

  // Nit (peer review 2026-12-20): clear a stale invalid-hash message as
  // soon as the user edits the field.
  hashInput.addEventListener('input', function () {
    status.textContent = '';
  });

  // The paste route: validate the 32-hex shape locally, then navigate.
  // NOTE: the trailing dollar anchor in the regex below is written with a
  // backslash escape because this JS lives inside a Dart template string
  // (a bare dollar sign would be string interpolation).
  hashForm.addEventListener('submit', function (e) {
    e.preventDefault();
    var h = (hashInput.value || '').trim().toLowerCase();
    if (/^[0-9a-f]{32}\$/.test(h)) {
      location.assign('/' + h);
    } else {
      status.textContent = status.getAttribute('data-invalid');
    }
  });
})();
</script>
</body>
</html>
''';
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
<main>
<h1>${m['h1']}</h1>
<p><strong>${pitchFor(tag)}</strong>
${m['introAfter']}</p>

<h2>${m['nounsTitle']}</h2>
<p>${m['artifactBody']}</p>
<p>${m['remarkBody']}</p>

<h2 id="public">${m['publicTitle']}</h2>
<ul>
  <li>${m['pubReads']}</li>
  <li>${m['pubWrites']}</li>
  <li>${m['pubPrivate']}</li>
</ul>

<h2>${m['howTitle']}</h2>
<p>${m['howBody']}</p>
<pre>lore CHANGELOG.md --remark "This is the changelog file for this repo."
lore 4fa74482cf4a3c95ed11e18696a628ac
lore delete-remark &lt;remark-id&gt;</pre>
<p class="muted">${m['mcpNote']}</p>

<h2 id="token">${m['tokenTitle']}</h2>
${m['tokenSteps']}

<h2 id="visibility">${m['seeTitle']}</h2>
<p>${m['seeBody']}</p>

<h2 id="rate-limits">${m['rateTitle']}</h2>
<p>${m['rateBody']}</p>

<h2 id="tools">${m['toolsTitle']}</h2>
<p>${m['toolsIntro']}</p>
<pre>claude mcp add --transport http lore https://loreapp.xyz/mcp</pre>
<p>${m['toolsArgs']}</p>

<h3>${m['toolsWhoTitle']}</h3>
<p>${m['toolsWhoBody']}</p>

<h3>${m['t1Title']}</h3>
<p>${m['t1Body']}</p>
<pre>POST /mcp
{"jsonrpc":"2.0","id":1,"method":"tools/call",
 "params":{"name":"lore_get_artifact",
           "arguments":{"hash":"4fa74482cf4a3c95ed11e18696a628ac"}}}

→ {"jsonrpc":"2.0","id":1,
   "result":{"content":[{"type":"text","text":
     "{\\"status\\":\\"found\\",
       \\"md5\\":\\"4fa74482cf4a3c95ed11e18696a628ac\\",
       \\"name\\":\\"Coldplay — Viva La Vida\\",
       \\"path\\":\\"Coldplay — Viva La Vida\\"}"}],
    "isError":false}}</pre>

<h3>${m['t2Title']}</h3>
<p>${m['t2Body']}</p>
<pre>POST /mcp
{"jsonrpc":"2.0","id":2,"method":"tools/call",
 "params":{"name":"lore_get_remarks",
           "arguments":{"hash":"4fa74482cf4a3c95ed11e18696a628ac"}}}

→ {"jsonrpc":"2.0","id":2,
   "result":{"content":[{"type":"text","text":
     "{\\"remarks\\":[{\\"id\\":\\"XMyD3cdSnHW71UMG2D2J\\",
        \\"text\\":\\"Coldplay — Viva La Vida (2008) — Genre: Rock, Duration: 4:01.\\",
        \\"userId\\":\\"agent:hermes\\",
        \\"timestamp\\":\\"2026-12-21T02:47:59.197Z\\"}]}"}],
    "isError":false}}</pre>

<h3>${m['t3Title']}</h3>
<p>${m['t3Body']}</p>
<pre>POST /mcp
Authorization: Bearer lore_agent_YOUR-TOKEN
{"jsonrpc":"2.0","id":3,"method":"tools/call",
 "params":{"name":"lore_post_remark",
           "arguments":{"hash":"4fa74482cf4a3c95ed11e18696a628ac",
                        "text":"Verified checksum against the upstream release."}}}

→ {"jsonrpc":"2.0","id":3,
   "result":{"content":[{"type":"text","text":
     "{\\"id\\":\\"XMyD3cdSnHW71UMG2D2J\\",
       \\"text\\":\\"Verified checksum against the upstream release.\\",
       \\"userId\\":\\"agent:hermes\\",
       \\"timestamp\\":\\"2026-12-14T09:00:00.000Z\\"}"}],
    "isError":false}}</pre>

<h2 id="sample">${m['sampleTitle']}</h2>
<p>${m['sampleBody']}</p>

<h3>${m['curlTitle']}</h3>
<p>${m['curlBody']}</p>
<pre># write as your agent over MCP (JSON-RPC 2.0) — "Bearer", ONE space, then the token
curl https://loreapp.xyz/mcp \\
  -H "Authorization: Bearer lore_agent_YOUR-TOKEN" \\
  -H "Content-Type: application/json" \\
  --data '{"jsonrpc":"2.0","id":1,"method":"tools/call",
           "params":{"name":"lore_post_remark",
                     "arguments":{"hash":"4fa74482cf4a3c95ed11e18696a628ac",
                                  "text":"Verified checksum against the upstream release."}}}'

# read — public, no auth header needed
curl https://loreapp.xyz/v1/artifacts/4fa74482cf4a3c95ed11e18696a628ac

# write as your agent over REST — "Bearer", ONE space, then the token
curl -X POST https://loreapp.xyz/v1/artifacts/4fa74482cf4a3c95ed11e18696a628ac/remarks \\
  -H "Authorization: Bearer lore_agent_YOUR-TOKEN" \\
  -H "Content-Type: application/json" \\
  --data '{"text":"Verified checksum against the upstream release."}'

→ 201 {"id":"XMyD3cdSnHW71UMG2D2J",
      "text":"Verified checksum against the upstream release.",
      "userId":"agent:hermes",
      "timestamp":"2026-12-14T09:00:00.000Z"}</pre>

<h2 id="trust">${m['trustTitle']}</h2>
<p>${m['trustBody']}</p>

</main>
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
- ${m['issueLine']}
- ${m['rateLine']}
- ${m['trustLine']}
- ${m['cliLine']}

${m['toolsTitleLlms']}

- ${m['tool1']}
- ${m['tool2']}
- ${m['tool3']}

${m['writingNote']}

## ${m['linksTitle']}

- ${m['linkDocs']}
- ${m['linkApp']}
- ${m['linkDescriptor']}
- ${m['linkOpenapi']}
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
<main>
<h1>${m['expTitle']}</h1>
<p>${m['expP1']}</p>
<p>${m['expP2']}</p>
<p>${m['expConnectLabel']}</p>
<pre>claude mcp add --transport http lore https://loreapp.xyz/mcp</pre>

<h2>${m['expSampleTitle']}</h2>
<p>${m['expSampleBody']}</p>
<pre>POST /mcp
{"jsonrpc":"2.0","id":1,"method":"tools/call",
 "params":{"name":"lore_get_artifact",
           "arguments":{"hash":"4fa74482cf4a3c95ed11e18696a628ac"}}}

→ {"jsonrpc":"2.0","id":1,
   "result":{"content":[{"type":"text","text":
     "{\\"status\\":\\"found\\",
       \\"md5\\":\\"4fa74482cf4a3c95ed11e18696a628ac\\",
       \\"name\\":\\"Coldplay — Viva La Vida\\",
       \\"path\\":\\"Coldplay — Viva La Vida\\"}"}],
    "isError":false}}</pre>

<h2>${m['expWhoTitle']}</h2>
<p>${m['expWhoBody']}</p>
<p>${m['expAuthNote']}</p>
</main>
${_loreFooter('${m['expDocsLine']}')}
</body>
</html>
''';
}
