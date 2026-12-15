import 'package:shelf/shelf.dart';

import 'lore_i18n.dart';

/// Lore's self-explaining public surface: `/docs`, `/llms.txt` and
/// `/.well-known/mcp.json` (owner brief 2026-12-14, MCP-IMPROVEMENTS.md —
/// "a person or an AI agent arriving cold can answer three questions in
/// under a minute: what is Lore, why would I use it, how do I connect").
///
/// These are server-rendered (not part of the Flutter bundle) so they work
/// for any client — no JavaScript, no SPA boot — and stay verifiably in
/// sync with the server's own behaviour: the copy describes exactly what
/// this codebase does today. Where a feature does not exist yet (writing
/// via MCP, other hash formats, private artifacts, team spaces) the pages
/// say so instead of implying it.
///
/// The HTML/markdown surfaces are localized (owner decision 2026-12-14):
/// the locale is negotiated from `Accept-Language` with a `?lang=` query
/// override (see lore_i18n.dart). `/.well-known/mcp.json` stays English —
/// it is a machine descriptor.

/// The public production origin every page points at (dev deployments
/// serve the same copy; loreapp.xyz is the canonical address).
const String kPublicOrigin = 'https://loreapp.xyz';

/// The tagline and the full pitch, shared verbatim by every surface
/// (home page, /docs, /llms.txt, README, meta tags — owner workshop
/// 2026-12-14). Advertise "hash", never a specific algorithm: the idea
/// is format-agnostic (MD5 today; SHA-256, BLAKE2, address-style ids
/// planned). Vocabulary (owner workshop 2026-12-14): "remark" is the
/// product's formal noun; "comment" is the common-parlance synonym and
/// people-facing copy pairs them as "remarks and comments".
///
/// English is the canonical text and lives in the `en` message bundle
/// (lore_i18n_messages.dart) — these getters keep every English consumer
/// in sync with it.
String get kTagline => loreMessagesEn['tagline']!;
String get kPitch => pitchFor('en');

/// A real, currently-registered artifact visitors can try (verified
/// against prod 2026-12-14: hello-world.txt, one remark).
const String kExampleMd5 = '3e25960a79dbc69b674cd4ec67a72c62';

/// The English bundle (single source of the canonical English text).
Map<String, String> get loreMessagesEn => messagesFor('en');

/// The locale to serve for [request]: `?lang=` override wins, else
/// `Accept-Language` negotiation, else English.
String localeOf(final Request request) => negotiateLocale(
      acceptLanguage: request.headers['accept-language'],
      queryTag: request.url.queryParameters['lang'],
    );

const Map<String, String> _varyAcceptLanguage = <String, String>{
  'vary': 'accept-language',
};

/// `GET /docs` — the real documentation page.
Response docsPage(final Request request) => Response.ok(
      docsHtmlFor(localeOf(request)),
      headers: <String, String>{
        'content-type': 'text/html; charset=utf-8',
        ..._varyAcceptLanguage,
      },
    );

/// `GET /llms.txt` — the emerging llms.txt convention: a markdown
/// orientation file for AI agents (https://llmstxt.org).
Response llmsTxt(final Request request) => Response.ok(
      llmsTxtFor(localeOf(request)),
      headers: <String, String>{
        'content-type': 'text/plain; charset=utf-8',
        ..._varyAcceptLanguage,
      },
    );

/// `GET /.well-known/mcp.json` — machine-readable MCP server descriptor.
/// English by design: agents parse it, browsers never render it.
Response mcpWellKnown(final Request request) => Response.ok(
      _mcpJson,
      headers: <String, String>{'content-type': 'application/json; charset=utf-8'},
    );

// ------------------------------------------------------------------- content

String get _mcpJson => '''
{
  "name": "lore-mcp",
  "tagline": "$kTagline",
  "endpoint": "$kPublicOrigin/mcp",
  "transport": "streamable-http",
  "auth": "none",
  "readOnly": true,
  "tools": [
    {
      "name": "lore_get_artifact",
      "description": "Is this hash known to Lore, and what is the record?"
    },
    {
      "name": "lore_get_remarks",
      "description": "Read the public remarks and comments left on a hash, newest first."
    }
  ],
  "docs": "$kPublicOrigin/docs",
  "llmsTxt": "$kPublicOrigin/llms.txt"
}
''';