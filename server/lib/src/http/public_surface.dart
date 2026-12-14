import 'package:shelf/shelf.dart';

/// Lore's self-explaining public surface: `/docs`, `/llms.txt` and
/// `/.well-known/mcp.json` (owner brief 2026-12-14, MCP-IMPROVEMENTS.md —
/// "a person or an AI agent arriving cold can answer three questions in
/// under a minute: what is Lore, why would I use it, how do I connect").
///
/// These are server-rendered (not part of the Flutter bundle) so they work
/// for any client — no JavaScript, no SPA boot — and stay verifiably in
/// sync with the server's own behaviour: the copy below describes exactly
/// what this codebase does today. Where a feature does not exist yet
/// (writing via MCP, private artifacts, team spaces) the pages say so
/// instead of implying it.

/// The public production origin every page points at (dev deployments
/// serve the same copy; loreapp.xyz is the canonical address).
const String kPublicOrigin = 'https://loreapp.xyz';

/// The one-sentence pitch, shared by every surface (home page, /docs,
/// /llms.txt, README). Keep them identical.
const String kOneSentencePitch = 'Lore attaches notes and provenance to any '
    'file, keyed by its MD5 — so the same file carries the same history '
    'wherever it travels.';

/// A real, currently-registered artifact visitors can try (verified
/// against prod 2026-12-14: hello-world.txt, one remark).
const String kExampleMd5 = '3e25960a79dbc69b674cd4ec67a72c62';

/// `GET /docs` — the real documentation page.
Response docsPage(final Request request) => Response.ok(
      _docsHtml,
      headers: <String, String>{'content-type': 'text/html; charset=utf-8'},
    );

/// `GET /llms.txt` — the emerging llms.txt convention: a markdown
/// orientation file for AI agents (https://llmstxt.org).
Response llmsTxt(final Request request) => Response.ok(
      _llmsTxt,
      headers: <String, String>{'content-type': 'text/plain; charset=utf-8'},
    );

/// `GET /.well-known/mcp.json` — machine-readable MCP server descriptor.
Response mcpWellKnown(final Request request) => Response.ok(
      _mcpJson,
      headers: <String, String>{'content-type': 'application/json; charset=utf-8'},
    );

// ------------------------------------------------------------------- content

const String _llmsTxt = '''
# Lore

> $kOneSentencePitch

Lore is a public key/value store of file knowledge. The key is a file's MD5;
the value is a provenance record (display name, path, optional SHA-256) plus
an immutable, public remark history anyone signed-in user can append to. The
same bytes always hash to the same MD5, so a file carries its history with it
across machines, teams and time. File contents are never uploaded — only
hashes and metadata are stored.

## Use it from an AI agent (MCP)

Lore runs a public, read-only MCP server (Model Context Protocol):

- Endpoint: $kPublicOrigin/mcp
- Transport: Streamable HTTP (JSON-RPC 2.0 over POST); stateless, no session
- Auth: none — reads are public
- Rate limit: 20 requests/second per client IP (burst 40), per server instance

Tools:

- lore_get_artifact(md5) — look up a file's provenance record by MD5. Error
  result when the MD5 has never been registered ("unknown", not "unsafe").
- lore_get_remarks(md5) — read the remark history for an MD5, newest first;
  empty list when there are none.

Writing is NOT available over MCP yet: remarks are posted through the Lore
web app ($kPublicOrigin, Google sign-in) or the `lore` CLI.

## Links

- Docs (human): $kPublicOrigin/docs
- Web app: $kPublicOrigin
- MCP descriptor: $kPublicOrigin/.well-known/mcp.json
- Example artifact to try: $kPublicOrigin/$kExampleMd5 (hello-world.txt)
''';

const String _mcpJson = '''
{
  "name": "lore-mcp",
  "endpoint": "$kPublicOrigin/mcp",
  "transport": "streamable-http",
  "auth": "none",
  "readOnly": true,
  "tools": [
    {
      "name": "lore_get_artifact",
      "description": "Look up a file's Lore provenance record by MD5."
    },
    {
      "name": "lore_get_remarks",
      "description": "Read the public remark history for a file MD5, newest first."
    }
  ],
  "docs": "$kPublicOrigin/docs",
  "llmsTxt": "$kPublicOrigin/llms.txt"
}
''';

const String _docsHtml = r'''
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Lore docs — what it is, how to use it, how to connect</title>
<meta name="description" content="Lore attaches notes and provenance to any file, keyed by its MD5. What an artifact and a remark are, what is public, how to add a remark, and the two read-only MCP tools.">
<style>
  :root { color-scheme: light dark; }
  body { max-width: 46em; margin: 2em auto; padding: 0 1em;
         font: 16px/1.6 system-ui, -apple-system, sans-serif; }
  h1 { font-size: 1.6em; } h2 { margin-top: 2em; }
  code, pre { font-family: ui-monospace, "SF Mono", Menlo, Consolas, monospace;
              font-size: 0.9em; }
  pre { background: rgba(127,127,127,.12); padding: .8em 1em; border-radius: 8px;
        overflow-x: auto; }
  a { color: #06c; }
  @media (prefers-color-scheme: dark) { a { color: #6cf; } }
  .muted { opacity: .75; }
</style>
</head>
<body>
<h1>Lore docs</h1>
<p><strong>Lore attaches notes and provenance to any file, keyed by its MD5 — so the same file carries the same history wherever it travels.</strong>
Lore is live at <a href="https://loreapp.xyz">loreapp.xyz</a>. File contents
are <em>never</em> uploaded: MD5/SHA-256 hashes are computed on your machine
and only hashes and metadata reach the server.</p>

<h2>The two nouns</h2>
<p><strong>Artifact</strong> — a record keyed by a file's MD5 hash: a display
name, the path it was registered from, and (when known) its SHA-256. An
artifact is created the first time a signed-in user registers the file
through the app or the CLI, and it is immutable afterwards — the name and
path are set by its first creator and never change. The MD5 is the identity;
renaming or moving the file locally does not create a new artifact.</p>
<p><strong>Remark</strong> — an immutable note attached to an artifact's MD5:
text (up to 4096 characters), the author's user id, and a server timestamp.
Remarks are append-only and are shown newest-first. Once posted, a remark
can be neither edited nor deleted — the database rules refuse it.</p>

<h2>What is public, and what needs sign-in</h2>
<ul>
  <li><strong>Public, no sign-in:</strong> reading any artifact and its full
  remark history — in the app, over the REST API
  (<code>GET /v1/artifacts/&lt;md5&gt;</code>,
  <code>GET /v1/artifacts/&lt;md5&gt;/remarks</code>), and over MCP.</li>
  <li><strong>Sign-in required:</strong> registering an artifact and posting
  remarks. Sign-in is Google-only in the app; anonymous guests can read
  everything.</li>
  <li><strong>Private:</strong> your favorites list is visible only to you.
  There are no private artifacts and no team spaces — everything else is
  public by design.</li>
</ul>

<h2>How to add a remark</h2>
<p><strong>Web app:</strong> open <a href="https://loreapp.xyz">loreapp.xyz</a>,
look up the file by its MD5 (or search), sign in with Google, and post.
<strong>CLI:</strong> build the console app (<code>dart
tool/build_console.dart</code> in the repo), then:</p>
<pre>lore login &lt;your-google-id-token&gt;
lore add-remark &lt;md5&gt; "where this file came from, what it is"</pre>
<p class="muted">Writing over MCP is <strong>not available yet</strong> — the
MCP server is deliberately read-only until proper MCP auth lands.</p>

<h2>Who can see what I write</h2>
<p>Everything you post is public and permanent. Your remarks show your
Firebase user id (an opaque string — not your name or email) next to the
text, and that id is readable by anyone. Remarks cannot be removed, so
never post anything you would not defend publicly, and never post secrets,
personal data, or anything you do not have the rights to say.</p>

<h2>Rate limits</h2>
<p>The MCP endpoint allows <strong>20 requests/second per client IP</strong>
with a burst of 40, enforced per server instance (Cloud Run scales
horizontally, so the effective global ceiling is higher). Over budget you
get HTTP 429 with a <code>Retry-After</code> header. The REST API and the
web app are not rate-limited beyond platform defaults.</p>

<h2>The two MCP tools</h2>
<p>Lore runs a public, read-only
<a href="https://modelcontextprotocol.io">MCP</a> server at
<code>https://loreapp.xyz/mcp</code> — Streamable HTTP transport
(JSON-RPC 2.0 over POST), stateless, no auth. Connect it to Claude Code with:</p>
<pre>claude mcp add --transport http lore https://loreapp.xyz/mcp</pre>
<p>Both tools take one argument: <code>md5</code> — 32 hexadecimal
characters, case-insensitive. An MD5 Lore has never seen is an <em>error
result</em> (artifact) or an <em>empty list</em> (remarks): that means
"unknown to Lore", not "safe" or "unsafe".</p>

<h3>lore_get_artifact — is this file known, and what is it?</h3>
<p>Call it before trusting a file: compute its MD5 (<code>md5sum file</code>)
and look it up. Returns the artifact, or an error result when unregistered.</p>
<pre>POST /mcp
{"jsonrpc":"2.0","id":1,"method":"tools/call",
 "params":{"name":"lore_get_artifact",
           "arguments":{"md5":"3e25960a79dbc69b674cd4ec67a72c62"}}}

→ {"jsonrpc":"2.0","id":1,
   "result":{"content":[{"type":"text","text":
     "{\"md5\":\"3e25960a79dbc69b674cd4ec67a72c62\",
       \"name\":\"hello-world.txt\",
       \"path\":\"hello-world.txt\",
       \"sha256\":\"64ec88ca00b268e5ba1a35678a1b5316d212f4f366b2477232534a8aeca37f3c\"}"}],
    "isError":false}}</pre>

<h3>lore_get_remarks — what do people say about this file?</h3>
<p>Call it alongside <code>lore_get_artifact</code>: the remark history is
where provenance, license notes and known problems live. Newest first.</p>
<pre>POST /mcp
{"jsonrpc":"2.0","id":2,"method":"tools/call",
 "params":{"name":"lore_get_remarks",
           "arguments":{"md5":"3e25960a79dbc69b674cd4ec67a72c62"}}}

→ {"jsonrpc":"2.0","id":2,
   "result":{"content":[{"type":"text","text":
     "{\"remarks\":[{\"id\":\"XMyD3cdSnHW71UMG2D2J\",
        \"text\":\"First!\",
        \"userId\":\"7rXlnPBWVCbDWRZFFxAhlGaqveg1\",
        \"timestamp\":\"2026-12-13T08:25:45.541Z\"}]}"}],
    "isError":false}}</pre>

<p class="muted">Machine-readable copies:
<a href="/llms.txt">/llms.txt</a> ·
<a href="/.well-known/mcp.json">/.well-known/mcp.json</a> ·
example artifact: <a href="/3e25960a79dbc69b674cd4ec67a72c62">hello-world.txt</a></p>
</body>
</html>
''';