# CLAUDE.md — Lore project notes

## Firebase / GCP provisioning status (2026-12-12)

Backend for project `lore-5b6b8` was provisioned via the Firebase + Google Cloud
consoles (Firebase CLI logged in as blake.dude@gmail.com; `.firebaserc` default
project = `lore-5b6b8`). Verified state below.

### Firestore
- Database: `(default)`, Standard edition, region **nam5** (locked — cannot be
  changed later), Production mode, Spark plan.
- Security rules: deployed from repo `firestore.rules` (deployed
  2026-12-14, matching commit 3d8814f). Policy: **artifact and remark reads
  are PUBLIC** (owner decision 2026-12-12 — anyone can read an artifact's
  history without signing in); posting remarks requires sign-in (anonymous-
  auth users included); a remark's text can never be edited (update denied
  for everyone) but **the author may delete their own remark** (owner
  decision 2026-12-13, second policy pass — delete allowed only when
  `resource.data.userId == request.auth.uid`); artifact create requires
  sign-in, immutable after; favorites remain owner-private. NOTE: the
  public-read and author-delete changes were owner-authorized Claude edits
  of `firestore.rules` — the no-edit rule stands otherwise.
- Composite index: deployed from `firestore.indexes.json` — collectionGroup
  `remarks`, fields `artifactMd5` ASCENDING + `createdAt` DESCENDING.
  Status: **Enabled**.

### Authentication
- Providers enabled: **Anonymous**, Email/Password, Google.
- Branding configured (app name "Lore", support email blake.dude@gmail.com).

### OAuth (Google Auth Platform → Clients)
- Web OAuth client created, name **"Lore web"**.
- Client ID: `746892433042-m7e3msvalanpj2kjuibnb3b1eu2ipc4n.apps.googleusercontent.com`
- Authorized JavaScript origins: `https://loreapp.xyz`,
  `https://lore-5b6b8.web.app`, `https://lore-5b6b8.firebaseapp.com`,
  `http://localhost:8080`. No redirect URIs (implicit / Google Identity
  Services flow doesn't use them).
- Client secret JSON was downloaded by the user. It lives **outside the repo**
  at `~/Src/blakebarrett/client_secret_746892433042-m7e3msvalanpj2kjuibnb3b1eu2ipc4n.apps.googleusercontent.com.json`
  (chmod 600; that dir is on the Btrfs root, not the RAID1 mirror — RAID is
  mounted at `/media/blake/RAID1`). The web/GIS flow does not use the secret.

### Known gaps / next steps
- App does **not** call `signInAnonymously` yet — guests cannot post remarks
  until the client signs them in anonymously (rules already permit it). Guest
  READS are no longer blocked: artifact/remark reads went public 2026-12-12.
- Invariant (owner decision, 2026-12-12): **file bytes are NEVER uploaded.**
  MD5/SHA-256 are computed client-side; only hashes + metadata reach the
  server. Any future feature that would transmit file content is out of
  policy unless the owner re-approves.
- ~~Delete-remark UI will now fail server-side~~ RESOLVED 2026-12-14: the
  owner confirmed author-only remark deletion is intended; rules redeployed
  from `firestore.rules` (author-delete) and all copy synced (app ARB,
  /docs i18n messages, /privacy page).
- ~~`docs/firebase-setup.md` §4 rules text is stale~~ RESOLVED 2026-12-14:
  §4 now describes the deployed policy and points at `firestore.rules`.
- Public Privacy Policy lives at **`/privacy`** (server-rendered, English;
  `privacyPage` in `server/lib/src/http/public_surface.dart`). It mirrors
  the in-app policy screen (`lib/l10n/app_en.arb`, privacy* keys) — keep
  the two in sync when editing either. Use it as the OAuth consent-screen
  privacy URL.
- `lib/firebase_options.dart` now ships real `lore-5b6b8` values (no longer
  a stub — regenerated 2026-12-14 audit). The web client ID meta-tag idea in
  `web/index.html` was never needed: the app signs in through firebase_auth,
  which reads the web client from `firebase_options.dart`. Sign-in verified
  working on prod (remarks exist with real userIds).

## Public surface brand identity (2026-12-16)

Owner brief 2026-12-16: the landing page and every server-rendered public
surface (`/docs`, `/privacy`, GET `/mcp` explainer) wear the Flutter app's
own palette — deepOrange.shade900 `#BF360C` (`LoreApp.primarySurface`) on
white, dark mode seeded from deepOrange 300. One stylesheet
(`kBrandCss` in `server/lib/src/http/lore_i18n.dart`) is the single
source. **The landing exists ONLY at `/`** (owner feedback 2026-12-16,
second pass): the app shell (`web/index.html`, served for `/app` and
`/<md5>` deep links) must NOT wear the landing while Flutter loads — it
carries a quiet branded boot state (`#lore-boot`) instead. The old
prerender-in-index.html + LORE-LANDING markers + `tool/gen_landing.dart`
mirror mechanism is GONE (deleted); `lore_i18n_test.dart` pins that the
shell has `#lore-boot` and no landing region. Also:
`/.well-known/security.txt` (RFC 9116,
contact mirrors the privacy page — renew `Expires:` annually) and
localized nav keys (`navDocs`/`navMcp`/`navPrivacy`, plus `navApp`) exposing
the public surfaces from every page header. The stale "read-only MCP" claim
in the landing (agent tokens made writes live 2026-12-14) is fixed and
pinned by a regression test.

**Root IS the landing (owner brief 2026-12-16, second pass)**: the app
shell answering `/` meant Flutter booted and retired the landing within
a second — owners saw "nothing different" in Safari. Now
`GET /` answers the server-rendered full landing document directly
(`landingPage` in `public_surface.dart`, via `landingPageHtmlFor`),
`/index.html` 301s to `/`, and the app lives behind `/app` and the
`/<md5>` deep links (the shell keeps the noindex fence there). The
landing carries its own **file-drop flow**: embedded blueimp-md5 (MIT,
inlined as `_md5LibJs` in `lore_i18n.dart`) hashes the dropped file
**in the browser** — bytes are never uploaded (owner invariant intact) —
then navigates to `/<md5>?name=<file>`. `static_files_test.dart` pins
root behavior.

**The shell does not wear the landing (owner feedback 2026-12-16, third
pass)**: while the app loads at `/app` or a deep link, owners saw the
"Every hash has a story" landing again as a loading screen. The landing
exists ONLY at `/` now; `web/index.html` carries a quiet branded boot
state (`#lore-boot`: wordmark + spinner) that the Flutter app replaces
on startup.

**First-remark flow (owner P1, 2026-12-16):** an unknown hash must NEVER
say "No artifact found" — it opens the invitation "Be the first to tell
this story" (`beTheFirstTitle`/`beTheFirstBody` ARB keys). The landing
drop appends `?name=<file>` to the deep link; `parseNameParam` +
`ArtifactUrlRouter.fileNameInCurrentLocation()` carry it; the controller's
`addRemark` mints the artifact record (create-if-absent, name from the
hint) when `notFoundMd5` is set — a visit alone creates nothing. Do not
revert the miss state to a dead-end notice.

## Agent-authored remarks (2026-12-14)

Owner decision 2026-12-14: agents (and API users) can post remarks via
**issued agent tokens** — long-lived bearers `lore_agent_<random>`; only
their SHA-256 hashes are stored, in the new Firestore **`agents`**
collection (doc id = slug). The collection is SERVER-MANAGED ONLY:
`firestore.rules` has no `match` block for it, so clients are
default-denied — all access goes through `FirestoreAgentStore` on the
service account (which also bypasses rules for remark writes). Do NOT add
a rules `match` for `agents` without owner sign-off.

- Surfaces: `POST /v1/artifacts/<md5>/remarks` accepts a Firebase ID token
  OR an agent bearer (`requireWriter` in `server/lib/src/auth/`); `/mcp`
  gains `lore_post_remark`, listed in `tools/list` only with a valid agent
  bearer. Agent remarks are stamped `userId: agent:<slug>`.
- Management: `/v1/agents` routes (Firebase-token auth, owner-scoped,
  anonymous refused) + the app's drawer → "Agent tokens" screen
  (`lib/agent_tokens_screen.dart`) + `server/tool/issue_agent_token.dart`
  (owner-run CLI: `--slug --name --owner`, `--revoke`, `--list`). Token
  plaintext is shown exactly once at issuance.
- Per-agent write throttle: 1/s sustained, burst 5, per Cloud Run instance
  (`RateLimiter` in `buildLoreServer`).
- DEPLOYED: dev r14–r23 during development; **prod 2026-12-15** at
  `lore-server-00017-vx7` (image `prod-r15`) from `main-2.0` (`2f06e55`).
  **2026-12-16 hotfix**: agent/remark creation returned 500 on prod because
  Firestore commit bodies used `/v1`-prefixed document resource names; fixed
  in `87b043a` (resource-name root split in both stores) + agent-token form
  Name/Slug explainer copy in `15397a1`. Deployed to
  **prod `lore-server-00019-jkv` (`prod-r17`)** and
  **dev `lore-server-dev-00034-f5h` (`dev-r28`)**, smoke-verified.
  Since the first prod ship (`prod-r13`) the following also reached prod:
  app-shell `Cache-Control: no-cache` (stale-build fix), guest-aware
  drawer (anonymous sessions see sign-in, not account actions), white
  Agent Tokens app-bar title + body-styling polish, and the hash/alias
  work. Smoke-verified on loreapp.xyz. Full MCP OAuth / AP2 remain the
  endgame for human-scale auth and paid tiers. (Stale claim corrected
  2026-12-16: the owner HAS issued an agent — `hermes` — via the app
  panel on 2026-12-16; the `agents` collection is no longer empty.)
- **2026-12-16 (later)**: **prod `lore-server-00020-ncw` (`prod-r18`)** from
  `main-2.0` (`cf0b5a6`) — the public-surface trio reached prod: branded
  root-is-landing with in-browser file drop (patched blueimp-md5,
  byte-exact), `?name=` deep-link hint, and the first-remark invitation
  (unknown hash = opening, never "No artifact found"). Owner-validated on
  dev first; prod smoke-verified same day.
- **2026-12-16 (evening)**: **prod `lore-server-00021-rtb` (`prod-r19`)**
  from `main-2.0` (`ad118a4`, owner-authorized) — the app shell stopped
  wearing the landing as a loading screen: `/` is the only landing home
  (server-rendered), the shell carries the quiet `#lore-boot` state;
  prerender markers + locale swap + gen_landing tool deleted.
- **2026-12-16 (Hermes write-failure investigation, `e1a7dcd`)**: the
  owner's Hermes agent session reported every write 401-ing
  (`LORE-MCP-BUG.md`, untracked — do NOT commit; parts of its "evidence"
  were fabricated by the reporting agent: its requestIds appear nowhere
  in Cloud Logging). Forensics: prod ran correct code; the issued
  `hermes` agent exists, active, and the server's exact tokenHash
  lookup resolves it; the real failing requests (Python-urllib,
  01:16–01:19 UTC) prove the client did NOT send a well-formed
  `Authorization: Bearer <token>` header. The server's actual fault was
  diagnosability, now fixed: requireAuth/requireWriter never conflate a
  wrong-scheme Authorization header with a missing one (401
  `invalid_token` naming the Bearer requirement instead), and MCP
  write-tool auth errors carry the REASON + `[code=… requestId=…]` for
  log correlation. Live-token validated read-only (tools/list shows
  `lore_post_remark` on prod AND dev with the issued `hermes` token —
  the token was never the problem). **Deployed dev `lore-server-dev-00041-lgh`
  (`dev-r34`) and prod `lore-server-00022-qfq` (`prod-r20`, owner-authorized
  2026-12-16, smoke-verified)**. NOTE: on **dev**, `/v1` is wrapped by the
  human uid gate (DEV_ALLOWED_UIDS), so agent REST writes 401 there
  regardless of token validity — `/mcp` is exempt (owner decision
  2026-12-14). Prod has no gate; agent writes work.
- **2026-12-16 (curl docs)**: `/docs` gained a copy-paste curl section
  (`curlTitle`/`curlBody`, all 7 locales — the code block itself lives in
  the template, never translated): public read, REST agent write, and MCP
  agent write, all showing the literal `Bearer` + one space. Same example
  added to `createRemark` in `docs/openapi.yaml` (`0956c95`). Deployed dev
  `lore-server-dev-00042-bpm` (`dev-r35`) and **prod
  `lore-server-00023-2ss` (`prod-r21`, owner-authorized mid-turn,
  smoke-verified)** en+de.
- **2026-12-16 (docs hygiene + boot watermark)**: public docs no longer
  name source files — the premature CLI blurb (`dart
  tool/build_console.dart`) and its `lore login` block are gone from all
  7 locales (the CLI ships later; re-add copy when it exists), and
  openapi.yaml's two source paths became capability descriptions
  (`151cfb9`). The shell's `#lore-boot` state carries the Lore book
  (`icons/Icon-512.png`) as a 16%-opacity background watermark
  (`7ccac93`). Deployed dev `lore-server-dev-00043-2lg` (`dev-r36`),
  smoke-verified; shipped to prod with dev-r37 (below).
- **2026-12-17 (Material 3 restyle, `eefc0fa`)**: owner brief "make the
  HTML website look more like the Flutter app — Material Design, same
  color scheme." `kBrandCss` is now the app's `ColorScheme.fromSeed
  (#BF360C)` theme expressed as `--md-*` CSS tokens: pill filled-button
  nav (primary + onPrimary), surface-container app-bar header and code
  blocks, tonal card with primary-edged remark, outline-variant
  hairlines, M3 type scale (regular/medium weights replace the 800s),
  tabular numerals on hashes, dark scheme = warm near-black with
  light-orange primary + dark on-primary. One sheet, all surfaces
  (/docs, /privacy, GET /mcp, landing, 410). Tests needed no changes —
  they pin `#BF360C`, `.lore-page` and verbatim inclusion only. Deployed
  dev `lore-server-dev-00045-bcb` (`dev-r37`), smoke-verified on all
  four surfaces; **prod `lore-server-00025-cdb` (`prod-r22`, owner-
  authorized, smoke-verified)** — together with the docs-hygiene +
  boot-watermark changes above.
- **2026-12-18 (agent music-import enablement)**: the owner's Hermes
  agent couldn't complete "document my music library via MCP". Root
  cause found by running the owner's prompt ourselves: the server write
  paths never minted artifact records (only the Flutter app did,
  client-side), so agent-written remarks were invisible to
  `lore_get_artifact` / `GET /v1/artifacts/<md5>`. Fixes:
  (1) **server-side mint** — REST + MCP write paths now
  `mintArtifact` create-if-absent (first creator wins, app's field
  shape, `exists:false` precondition, benign races are no-ops) with an
  optional display `name` honoured only at mint time (`df18f09`,
  dev-r38 + **prod-r23 `lore-server-00026-jps`**). (2) **honest 201
  echo** — a Firestore commit carrying the createdAt transform can echo
  a document without its fields (prod pilot answered `text:""` while
  the remark stored fine); `createRemark` backfills from the write
  inputs (`06063e6`; deploy pending). (3) **`tool/import_music_library.
  py`** — resumable, paced (1/s), dry-run-capable importer + runbook
  `docs/music-import.md` (the Bearer-header trap, mint semantics,
  error table). Pilot track (311 — Soundsystem) verified end-to-end
  across dev AND prod (shared Firestore). NOTE: the first attempt's edits silently vanished from
  disk mid-session (external revert, cause unidentified) — re-verify
  file state after Edit before trusting a success receipt here.
- **2026-12-19 (external MCP-surface audit — accuracy pass)**: an outside
  review of the public MCP/API surface filed six complaints; verdicts after
  verifying each against the repo AND live prod: (1) REAL — public copy
  never said an agent posting to an unknown hash REGISTERS it (server-side
  mint had shipped 2026-12-18 but docs still said "created by a
  signed-in user"): fixed in /docs + /llms.txt (all 7 locales), MCP
  `instructions` + `lore_post_remark` description, and the mcp.json
  descriptor — every surface now states "no separate registration step,
  first writer wins, optional name labels it". (2) REAL — /llms.txt
  claimed humans can post via a `lore` CLI that does not ship: claim
  deleted from all 7 locales (the README's Console section stays — it
  documents `tool/build_console.dart`, which exists). (3) HALF-REAL —
  `docs/openapi.yaml` describes the CURRENT /v1 API (the "old /api/v1
  generation" claim was wrong) but was unreachable publicly: now served
  at **`GET /openapi.yaml`** from the verbatim embed
  `server/lib/src/http/openapi_spec.dart` (Docker carries only server/),
  linked from /docs footer, /llms.txt, mcp.json, and MCP instructions;
  `openapi_spec_test.dart` pins embed == repo file byte-for-byte.
  (4) NOT REPRODUCIBLE — mcp.json's auth string reads
  `Bearer lore_agent_<token> (issue one from your Lore profile)` in prod
  AND in every commit that touched it (`git log -S`); never truncated.
  Follow-up same day: **token-issuance docs** — every surface said
  "issue one from your Lore profile" but nowhere gave the steps. Now
  /docs has a "Getting an agent token" section (sign in → menu →
  **Agent tokens** → create → **shown only once**, revocable in the same
  panel; the app UI is English-only, so the label is quoted as-is in all
  7 locales), /llms.txt gained an `issueLine` bullet, and mcp.json /
  MCP instructions / README / docs/music-import.md name the same flow.
  Pinned by a public_surface_test regression test. (5) NUMBERS VERIFIED, COPY WAS INCOMPLETE — live self-test (80
  concurrent /mcp initialize calls): 46×200 / 34×429, matching the
  documented burst-40 + 20/s-per-IP token bucket; but /docs and llms.txt
  omitted the per-agent write throttle (1/s sustained, burst 5, per
  instance — `agentWriteLimiter` in app.dart) and wrongly implied REST
  writes are unthrottled: both fixed. (6) The review's sixth item ("the
  repo describes a different product") arrived truncated in the owner's
  paste — unanswered. Regression pins added to `public_surface_test.dart`
  (registration truth in all 7 locales, no CLI claim, openapi links).
  Server suite: 213 pass. **Deployed (owner-authorized 2026-12-19): dev
  `lore-server-dev-00047-cfj` (`dev-r39`) and prod `lore-server-00027-mx6`
  (`prod-r24`)** — one image, both services; prod also picks up the
  pending honest-201-echo fix (`06063e6`). Smoke-verified on dev (via
  the allowlisted `lore-server-dev-746892433042.us-central1.run.app`
  host — the legacy `a.run.app` URL is NOT in dev's MCP_ALLOWED_HOSTS,
  so /mcp 403s there by design) and on prod: /openapi.yaml byte-identical
  to the repo file, registration/throttle/token-steps copy live in all
  surfaces, CLI claim gone, MCP initialize + read tool + public REST all
  200. NOTE: CI runs only root `flutter test` — `server/test/` runs
  manually (`cd server && dart test`) and in nobody's pipeline; worth
  wiring into ci.yml.
- **2026-12-19 (later): professional-review hardening (`e1ad400`)** —
  second external audit (ran against a stale 2026-12-13 checkout; F1/F2
  were real, most of F5 already covered). Fixed at the spec source
  (`docs/openapi.yaml` — THE source of truth; the embed is the generated
  artifact, drift-pinned; the reviewer's delete-the-yaml idea was
  rejected): `/mcp` description `{md5, text}` → `{hash, text, name?}`
  (+ the legacy `md5` argument alias documented), REPLACE-ME servers →
  loreapp.xyz + live Cloud Run URL (with the /mcp host-guard caveat) +
  localhost. New tests pin the published promises: `rate_limiter_test`
  (default 20/s burst-40 + arithmetic + key isolation), tool inputSchema
  contract, MCP `userId`-argument spoofing. MCP auth-failure guidance
  now gives the concrete issuance steps. New `server/tool/
  local_smoke.dart`: local e2e harness (in-memory backend + throwaway
  agent token) — round-trip verified (mint-on-post, first-writer-wins,
  MCP+REST read-back, unknown-hash semantics, bearer gating). Suite:
  219 pass. **Deployed dev `lore-server-dev-00048-mjh` (`dev-r40`) and
  prod `lore-server-00028-8z6` (`prod-r25`)**, smoke-verified: served
  spec byte-identical to repo, no REPLACE-ME, guidance copy live.
- **2026-12-20 (external product-review batch)**: implemented the
  reviewer checklist from ~/Downloads/LORE-FEEDBACK.md — MCP stable
  `not_found` result + tool annotations + protocol-gated
  structuredContent (2025-03-26 clients stay text-only), landing
  lookup actions (Choose file / Paste hash / Try example, 7 locales),
  /mcp quickstart + docs agent-trust guidance, per-remark attribution +
  contributor-claim caption + Agent badge, pre-post public disclosure,
  empty state replacing the onboarding dummy conversation, /privacy +
  in-app favorites-contradiction fix, LICENSE + README/server-docs
  reconciliation. Peer-reviewed twice with Blake's local :8000 agent
  (`.hermes/scripts/peer_review.py`; findings verified against the repo
  before acting — NOTE: `lore_agent_<token>`-shaped literals get masked
  in content-transfer channels; assemble them at runtime or the pages
  ship `***`). Deployed dev **`lore-server-dev-00049-p9w` (`dev-r41`)**,
  smoke-verified (MCP contract, surfaces, locales, a11y landmarks).
  Prod NOT deployed (owner authorization pending). Public GitHub `main`
  is still 134 commits behind `main-2.0` (no `server/` there) — the
  external reviewer was reading that stale branch; merging is the
  owner's call.

- **CI was dead from 2026-12-12 to 2026-12-16** (`a807c1e` fixes it): the
  deploy job gated on `secrets.FIREBASE_TOKEN != ''` at the JOB-level `if`,
  where GitHub does not allow the `secrets` context — the workflow failed
  to compile and EVERY push reported "No jobs were run" in 0s. Now the job
  gates on the event; the token check is the deploy step's own `if`. The
  never-executed `dart format` gate had accumulated debt: `7e69fd6`
  reformatted the repo (27 files); CI green again (first success since
  09-28 on main).

## 2026-12-23 (F2 + LORE-MCP-BUG completion — two-agent batch)

Blake handed the remaining Lore work to Hermes after Claude Code stalled
mid-session (its uncommitted auth work left an unused import → analyze
red). Division: Blake's local Nemotron (`:8001`, vLLM, OpenAI-compatible)
drove implementation; Hermes reviewed, integrated, and gated on consensus
(reviewer APPROVE after one fix pass; reviews in `.hermes/reviews/`).

- **LORE-MCP-BUG completion**: the shared `parseAuthHeader`/`AuthHeaderShape`
  (absent/noScheme/emptyToken/token) in `auth_middleware.dart` — Claude
  Code's half-finished work, finished here — now also classifies the MCP
  surface: `_resolveAgent` uses it, with a new `emptyCredentials` failure so
  "Bearer with no token" reads as an honest `missing_token` on BOTH surfaces
  (owner wishlist item 1). `requireAllowedUid` lets agent-shaped tokens
  bypass the human dev uid gate (Firebase cannot verify non-JWS agent
  tokens); composition invariant documented (inner must be
  requireWriter-gated or public-by-design).
- **CLI F2 shipped** (plan v3): `ServerRestLoreRepo.postRemark` (REST
  `{text,name?}`, Bearer); credential precedence `LORE_AGENT_TOKEN` →
  cli-session, where an endpoint-answered refresh failure
  (`FirestoreRestException`) is a dead credential → exit 2 while a
  transport failure propagates → exit 5; `serverOriginFromEnvironment`
  strict-origin HTTPS guard (http only localhost/127.0.0.1/::1;
  path/query/fragment refused); exit-code contract 0/1/2/3/4/5/6; 429
  Retry-After retry-once (cap 60s). Lookups stay anonymous; reads never
  attach credentials.
- **Docs restored** (the CLI exists now): /docs howBody CLI sentence +
  shared `<pre>` command block, /llms.txt `cliLine`, 7 locales; README
  Console section rewritten around the positional form. The stale
  "drops the unreleased CLI claim" pin flipped.
- **Deployed**: dev `lore-server-dev-00058-h5g` (`dev-r42`) + prod
  `lore-server-00033-hmf` (`prod-r26`), ONE image, smoke-verified both
  (health/docs/llms/artifact/MCP + the honest empty-credential 401).
  Suites: app 347, server 232, analyze clean both sides. `main-2.0`
  pushed. OPEN: live write-QA not run (no agent token on this machine;
  owner unanswered — least-privilege default).
- **Patch-channel lesson (hit twice this session)**: the display/patch
  channel masks credential-shaped literals (`session.apiKey`,
  `Platform.environment['..._KEY']`, `Bearer <token>`, `lore_agent_…`)
  as `***`. Patch inputs containing them can land corrupted on disk;
  assemble such literals in a script (terminal/execute_code channels are
  not masked) or byte-verify with `od` after patching.
- Note: dev /v1 anonymous reads still 401 (the uid gate wraps the whole
  data surface; prod has no gate → public). Known, documented in
  LORE-MCP-BUG §8; unchanged by this batch.

## 2026-12-23 (later): author-only remark deletion — full surface

Owner brief: users must be able to delete their own remarks. Humans
already could (app UI + REST with a Firebase token); the gaps were the
DELETE route rejecting agent tokens and the CLI having no delete command
(plan v3 had explicitly excluded it — owner reversed that). Shipped:

- `DELETE /v1/remarks/<id>`: requireAuth → requireWriter, identity via
  `writerIdentityOf` (Firebase sub or `agent:<slug>`). Author-only check
  unchanged; routes_test proves it in BOTH directions (agent vs human
  remark, 403 each way). Agent deletes ride agentWriteLimiter.
- CLI: `lore delete-remark <id>` — server REST DELETE, same credential
  precedence + exit codes as the `--remark` write path; console_main
  binds the server backend for it WITHOUT the FIREBASE_PROJECT_ID gate
  (that config is legacy-Firestore-only). 403 messages say
  "authorization", not "authentication" (both write paths).
- Docs: openapi DELETE security += agentAuth (+ `kOpenApiYaml` embed
  regenerated via `.hermes/scripts/regen_openapi_embed.py`; drift pinned
  by openapi_spec_test), README, /docs command block.
- Review: :8001 APPROVE; its second-pass "Dart switch fall-through"
  blocker was false (Dart has no fall-through; zero `break` in the file)
  — rebutted with evidence, reviewer retracted, final APPROVE.
- Deployed dev `lore-server-dev-00059-tst` (`dev-r43`) + prod
  `lore-server-00034-q5r` (`prod-r27`), smoke-verified. The F2 QA
  throwaway remark was deleted live via the new command; its artifact
  record stays (immutable by design — Firestore console only).
- Suites: server 240, app 360, analyze clean. `main-2.0` pushed
  (`01d41fb`).
