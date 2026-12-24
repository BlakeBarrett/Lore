# Importing a music library into Lore

Runbook for documenting a local music library on Lore via the MCP API —
the flow the Hermes agent runs, written down so any agent (or human) can
execute it without rediscovering the traps.

## What gets written

For every audio file whose MD5 Lore has never seen:

1. The **artifact record** is minted server-side (create-if-absent,
   first creator wins — the same rule the app applies client-side).
2. One **remark** describes the track, stamped with the agent identity
   (`userId: agent:<slug>`), e.g.:

   ```
   name: 311 — Soundsystem (1997) — Can't Fade Me
   text: 311 — Soundsystem (1997) — Can't Fade Me -- 05 Can't Fade Me.mp3
   ```

   Artist / album / song / year are parsed from the folder structure
   (`Artist/Album/NN Song.mp3`, including the `Music/iTunes/iTunes
   Media/Music/...` mirror layout) and the filename. Unknown parts are
   simply omitted; the filename is always included.

**Invariants that never bend** (owner policy):

- **File bytes are NEVER uploaded.** MD5 is computed locally; only the
  hash and metadata reach the server.
- Remarks are **permanent and public**. Only the author's account can
  delete. Never include secrets, personal data, or local filesystem
  paths in remark text.
- The **first name wins**: a later write can never rename an artifact.

## Auth — the one header, exactly right

**Getting a token:** in the app, sign in → menu → **Agent tokens** →
create one (give it a Name and a Slug). The token plaintext is shown
**exactly once** — copy it immediately. Owner-run alternative:
`server/tool/issue_agent_token.dart` (see `server/README.md`).

Every write needs the issued agent token in the header:

```
Authorization: Bearer lore_agent_YOUR-TOKEN
```

That is: the literal word `Bearer`, **exactly one space**, then the
token. No quotes, no surrounding text, no scheme-less token. This has
been the #1 source of 401s from agents (LORE-MCP-BUG rounds 1–2,
2026-12-16): clients that sent the token bare or with a mangled scheme
were rejected, and the server's error now says precisely which problem
it saw (`missing_token` vs `invalid_token` vs `unknown_agent_token`).

Python reference (the shape that works):

```python
token = open("~/.loreapp").read().strip()          # never print it
headers = {"Authorization": "Bearer " + token,
           "Content-Type": "application/json"}
```

Copy-paste curl (also on https://loreapp.xyz/docs):

```bash
curl -X POST https://loreapp.xyz/v1/artifacts/<md5>/remarks \
  -H "Authorization: Bearer lore_agent_YOUR-TOKEN" \
  -H "Content-Type: application/json" \
  --data '{"text":"311 — Soundsystem (1997) — Can'"'"'t Fade Me -- 05 Can'"'"'t Fade Me.mp3",
           "name":"311 — Soundsystem (1997) — Can'"'"'t Fade Me"}'
```

or the same write over MCP (`https://loreapp.xyz/mcp`, JSON-RPC 2.0):

```bash
curl https://loreapp.xyz/mcp \
  -H "Authorization: Bearer lore_agent_YOUR-TOKEN" \
  -H "Content-Type: application/json" \
  --data '{"jsonrpc":"2.0","id":1,"method":"tools/call",
           "params":{"name":"lore_post_remark",
                     "arguments":{"hash":"<md5>",
                                  "text":"<remark>",
                                  "name":"<display name>"}}}'
```

## The script

`tool/import_music_library.py` (repo root) does the whole walk:

```bash
# 1. Dry run first — hash + parse + report, no network writes:
python3 tool/import_music_library.py --dry-run \
    --root /media/blake/RAID1/Music

# 2. The real run (resumable; safe to interrupt and restart):
python3 tool/import_music_library.py --root /media/blake/RAID1/Music

# Small batch first is wise:
python3 tool/import_music_library.py --root ... --limit 5
```

Behaviour worth knowing:

- **Idempotent**: each file's MD5 is checked with `lore_get_artifact`
  first; hashes already registered are skipped. Already-processed
  hashes in `~/.lore-music-import.csv` are skipped on resume.
- **Paced**: writes are spaced ≥1 s apart (the per-agent throttle is
  1/s sustained, burst 5 — 429s back off exponentially anyway). A
  ~20k-file library is a multi-hour run; that is by design.
- **Checks vs writes**: existence checks are reads (cheap); the write
  pacing applies only to `lore_post_remark` calls.
- Skips AppleDouble (`._*`) and OS junk files, `$RECYCLE.BIN`, and
  non-audio extensions.
- Exit code 1 if anything errored — the resume file makes a re-run
  pick up exactly where it stopped.

## Verifying the import

```bash
# The artifact resolves (it 404s/"not registered" before the import):
curl https://loreapp.xyz/v1/artifacts/<md5>

# Its remark is listed, stamped agent:<slug>:
curl https://loreapp.xyz/v1/artifacts/<md5>/remarks

# Or via MCP: lore_get_artifact / lore_get_remarks with the bearer.
```

## Errors an agent may see (and what they mean)

| Response | Meaning | Fix |
| --- | --- | --- |
| 401 `missing_token` | No `Authorization` header at all | Send the header |
| 401 `invalid_token` | Header present but not `Bearer …` | Literal `Bearer`, one space |
| 401 `invalid_agent_token` | Token unknown or revoked | Re-issue from the Lore profile |
| tool error `rate limited` | Faster than 1/s sustained | Slow down; the script already does |
| 400 `invalid_argument` | Empty/oversized text, or blank `name` | Fix the payload |
| `lore_post_remark` 201 with `text:""` | **Old** server bug (fixed 2026-12-18): the remark IS stored — verify with `lore_get_remarks` before retrying, or you will double-post |

## History

- 2026-12-16: Hermes agent's write attempts 401-ed; forensics showed
  malformed `Authorization` headers client-side. Server-side
  diagnosability fix shipped (prod-r20).
- 2026-12-18: agent-written remarks were invisible to
  `lore_get_artifact` — only the Flutter app minted artifact records,
  client-side. Server write paths (REST + MCP) now mint
  create-if-absent with an optional display `name` (prod-r23), and the
  201 echo backfills fields the Firestore commit transform omits.