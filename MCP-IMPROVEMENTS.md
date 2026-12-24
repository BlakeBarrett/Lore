Lore's public surface does not explain itself. https://loreapp.xyz and /docs render only
the word "Lore" to anything that does not run JavaScript, /llms.txt and
/.well-known/mcp.json return 404, and the MCP server at /mcp describes itself in one line.
Fix that so a person or an AI agent arriving cold can answer three questions in under a
minute: what is Lore, why would I use it, how do I connect.

1. Home page: server-render (or prerender) a short landing page that works without
   JavaScript. One sentence on what Lore is (notes and provenance attached to any file,
   keyed by its MD5, so the same file carries the same history wherever it travels).
   Three concrete uses, one of them a team use: a dataset or model file whose notes say
   where it came from, what license it carries, who checked it and what is wrong with it.
   A "Connect" section with the MCP URL and a copy-paste config for Claude Code and
   Claude Desktop. One real example MD5 a visitor can try.

2. /docs: a real page. What an artifact is, what a remark is, what is public and what
   needs sign-in, how to add a remark (app, CLI), the two MCP tools with an example
   request and response each, rate limits, and who can see what I write.

3. MCP server: rewrite the `instructions` string and both tool descriptions so an agent
   knows WHEN to call them, not only what they return. Say: compute the MD5 of a file you
   are about to use, call lore_get_artifact, and read lore_get_remarks before trusting
   the file. State that the tools are read-only and public, what an unknown MD5 returns,
   and how to write remarks (or that writing is not available over MCP yet). Add a GET
   handler on /mcp that returns a short human-readable explanation instead of 405.

4. Discovery: add /llms.txt (what Lore is, the MCP URL, the tool list, links to /docs)
   and /.well-known/mcp.json with the server name, endpoint, transport and auth (none).

5. README: lead with the same one-sentence pitch and the Connect snippet, before the
   Flutter setup.

Keep every claim true to what the code does today. Where a feature does not exist
(writing via MCP, private artifacts, team spaces), say so on the page rather than imply
it. When done, show me the rendered text of the home page, /docs, /llms.txt and the MCP
initialize and tools/list responses.