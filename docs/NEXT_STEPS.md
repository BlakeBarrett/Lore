# Lore — next steps (written 2026-12-13, branch `main-2.0`)

Resume doc for the next agent session. Everything below is verified fact as of
last night unless marked otherwise.

## Where we are

- Branch `main-2.0` (pushed to origin) is the launch branch; PR → `main` comes
  at ship time with an independent model review. Latest commits:
  - `08df51d` feat(server): Firestore via metadata-server ADC on Cloud Run
  - `c29dd08` fix(server): path-prefix dispatch; API 404s stay JSON, never SPA
  - `3e9f2f0` fix(server): build web on host/CI; drop cache mounts podman can't honor
- **Cloud Run is live and proven against prod Firestore**: service
  `lore-server`, region `us-central1`, revision `lore-server-00003-qc9`
  (image tag `:r3` = `latest`), URL
  `https://lore-server-gsqcrag3lq-uc.a.run.app`. Verified: `/health`, `/ready`,
  SPA served at `/`, API 404s are JSON, `/mcp` 501, artifact created in prod
  Firestore read back 200 via `/v1/artifacts/<md5>`, remarks query 200.
  The container needs **no** `GOOGLE_APPLICATION_CREDENTIALS` — it uses
  metadata-server ADC with the default compute SA (`roles/editor`).
- Server package: 84 tests (incl. the new `/mcp` suite), `dart analyze`
  clean (run in `server/`).
- Client app: merged on main-2.0, 223 tests, Google-only auth, privacy
  screen + account deletion shipped.
- Firebase provisioning is complete (see CLAUDE.md): Firestore nam5,
  immutable-remarks rules, composite index, Anonymous+Email+Password+Google,
  "Lore web" OAuth client. Blaze attached.

## #1 — Custom domain loreapp.xyz — LIVE ✅ (www pending one DNS record)

State as of 2026-12-13 ~06:30:

- **`https://loreapp.xyz` is LIVE**: SPA served (`<title>Lore</title>`),
  JSON 404 envelopes, and the full live-Firestore smoke passed against the
  custom origin (artifact read 200, remarks 200, cleanup 200s). Managed
  cert serving valid HTTPS (mapping condition may still read
  CertificatePending — lag, harmless).
- `loreapp.xyz` verified in Search Console (apex TXT
  `google-site-verification=K4Zz…` — keep it). Apex A records at Namecheap:
  `216.239.32.21 / .34.21 / .36.21 / .38.21`.
- **www**: mapping created; parking A record deleted; **one record still
  missing at Namecheap: `CNAME`, Host `www`, Value `ghs.googlehosted.com.`**
  Then verify `curl -sI https://www.loreapp.xyz/health`.
- **Still open (console, Hermes/Blake):** add `loreapp.xyz` AND
  `www.loreapp.xyz` to **Firebase Auth → Settings → Authorized domains**.
  Without this, Google Sign-In fails on the new origin. OAuth client JS
  origins already include `https://loreapp.xyz`; `www` origin may need
  adding at console.cloud.google.com → Credentials → "Lore web".
- Then update `firebase.json`/docs if the app's self-URL or OAuth config
  references the `.run.app` host anywhere.

Until the domain is live end-to-end, Google Sign-In cannot work in
production (the `.run.app` URL is not an authorized origin; `loreapp.xyz` is).

## #2 — firestore.rules — policy changed & RESOLVED 2026-12-12

Owner decision: **artifact and remark reads are PUBLIC** (guests see full
history); posting remarks requires sign-in (anonymous-auth OK); artifacts/
remarks immutable; favorites private. Repo `firestore.rules` edited (one-time
owner-authorized Claude edit, supersedes the divergence question above) and
deployed to prod — verified unauthenticated: artifact read passes rules,
remarks query 200, artifact create still 403. **No-edit rule stands
going forward.** Guests now load artifacts signed-out on loreapp.xyz; the
client still maps permission-denied on writes to a generic "Could not load"
— worth a follow-up to say "please sign in".

## #2b — Dev environment — IN PROGRESS 2026-12-13 (one DNS record + console items open)

Owner decisions: `dev.loreapp.xyz` on a SEPARATE container; **same Firestore
as prod (canonical persistence)** — dev is for exercising upcoming API/MCP/
web endpoints, not for a data sandbox (smoke-test hygiene rules still apply!);
whitelist of humans (Blake only, for now).

**Access model CORRECTED 2026-12-13 (owner observation + decision):** the
Cloud Run edge IAM gate CANNOT do interactive browser sign-in — anonymous
browsers get an immediate 403 page with no accounts.google.com redirect
(probed with full browser headers; `gcloud auth print-identity-token`
clients pass). Owner chose: dev is **public at the edge** and the whitelist
lives in our code — server middleware `requireAllowedUid` gated on
`DEV_ALLOWED_UIDS` (uid allowlist on `/v1` + `/mcp`; `/health`, `/ready` and
the static shell stay open). Prod never sets the var ⇒ gate absent. The
edge IAM binding (`user:blake.dude@gmail.com` → run.invoker) is harmless
but now redundant for browsers; keep or drop at taste.

**Lock screen ADDED 2026-12-13 (owner: "block the homepage with an OAuth
login screen" — client-side variant chosen):** `GET /v1/gate` (ungated;
`{locked, allowlistUids}`) lets the web SPA show ONLY a Google sign-in
front door on locked deployments until an allowlisted, non-anonymous account
signs in; a signed-in wrong account gets a "private development environment"
notice + logout. **Dev-only by construction:** prod never sets
`DEV_ALLOWED_UIDS` ⇒ always reports `locked: false` ⇒ lock screen unreachable
on prod (pinned by tests). Server uid gate remains the enforcement.

State:
- Service `lore-server-dev` (us-central1), scale-to-zero, public edge
  (allUsers invoker) + app-layer uid gate. dev-r2 verified: anon shell 200,
  anon `/v1` + `/mcp` 401, off-list token 403 naming uid, health 200.
  env `FIREBASE_PROJECT_ID=lore-5b6b8`, `DEV_ALLOWED_UIDS=<Blake uid>`,
  `MCP_ALLOWED_HOSTS=dev.loreapp.xyz,loreapp.xyz,lore-server-dev-746892433042.us-central1.run.app`.
- Lock screen ships in dev-r3; `feat/dev-uid-gate` merged to main-2.0
  2026-12-13 and deployed to prod as r8 (lore-server-00010-9kw) — prod
  reports `locked: false`, lock screen unreachable there by design.
- Since then, both dev and prod have shipped: Google avatar (prod r9),
  artifact deep-link URLs (owner: segment suppressed 2026-12-13 — the
  address is the bare root hash `/<md5>`; the server 301s the earlier
  `/artifact/<md5>` shape; suppression reviewed on dev-r9, prod r12), and
  the in-repo `LoreSearchBar` replacing
  the abandoned `anim_search_bar` (centered-geometry fix + hint-clip fix,
  reviewed on dev-r8, prod r11 = lore-server-00013-pw7).
- Firefox Focus (iOS) white-page report 2026-12-13: root cause still open;
  dev+prod now render a visible startup-failure screen / JS banner instead
  of white (lib/startup_error.dart + web/index.html error listener) so the
  next failed visit reports the cause. Owner retry pending.
- Domain mapping created (`gcloud beta run domain-mappings create` — this
  gcloud version needs **beta** for domain-mappings). Cert issued ~50 min
  after DNS landed; Blake reports browser resolution still pending.
- **Done (Blake, 2026-12-13):** `dev.loreapp.xyz` added to Firebase Auth
  authorized domains + "Lore web" OAuth JS origins — Google sign-in popup
  works on dev.
- Dev deploy flow = same as prod but tag `dev-rN` and service
  `lore-server-dev`; built from whatever branch is under test. gcloud note:
  this version has no `run services create` (use `deploy`), and
  `--set-env-vars` can't carry commas in values (use YAML `services replace`).
- Reminder: dev shares prod Firestore AND `firestore.rules` — server-side
  experiments needing rule changes can't be isolated here; rules remain
  Blake+Hermes-owned.

## #2c — MCP server at loreapp.xyz/mcp — LIVE 2026-12-13 (r6; prod now r14 = lore-server-00014-rz6)

**Agent writes LANDED 2026-12-14 (owner decision):** issued agent tokens
(`lore_agent_…`, SHA-256-hashed in the server-managed `agents` collection)
authenticate `lore_post_remark` on `/mcp` and agent-bearer writes on
`POST /v1/artifacts/<md5>/remarks`; remarks are stamped `agent:<slug>`.
Management: `/v1/agents` (app profile panel) + `server/tool/
issue_agent_token.dart`. Per-agent write throttle (1/s, burst 5, per
instance). Option (a) below was chosen for WRITES; (b)/(c) remain open for
human-scale auth and paid tiers. **Prod-shipped 2026-12-15**: dev
r14–r23, prod `lore-server-00017-vx7` (image `prod-r15`, `main-2.0`
`2f06e55`) — includes the agent-write work plus the app-shell cache
headers, guest-aware drawer, and Agent Tokens styling fixes; smoke
verified on loreapp.xyz. No prod agent tokens issued yet (`agents`
collection empty).

Read-only tools `lore_get_artifact` / `lore_get_remarks` stay public and
auth-free — see `server/README.md` + `docs/openapi.yaml`. Rate limit: 20
req/s + burst 40 per client IP **per instance** (Cloud Run autoscaling
multiplies this; a shared limiter is part of the follow-on below).

**Follow-on (owner ask 2026-12-13): MCP auth + paid tiers.** ~~Plan needed
for authenticating MCP clients~~ DONE for agent writes (above); still open:
selling unlimited access/speed.
Options on the table: (a) Firebase ID token bearer — works today, tokens
expire hourly so unusable for humans; (b) full MCP OAuth authorization
server — the spec'd path, significant build; (c) **Google AP2 (Agent
Payments Protocol) + Coinbase x402** (HTTP-402 micro-payments, built for
agent/MCP commerce) — the owner's interest for paid unlimited access.
Decide alongside rate-limit enforcement (shared/Redis-backed vs per-instance).

## #3 — LAUNCH_v1_PLAN.md remainder

Master plan lives in `docs/LAUNCH_v1_PLAN.md`; tick items as they land.
Open items (post-launch-week triage is fine):

- **Landing page rework (owner note 2026-12-15):** the prerendered
  no-JS landing in `web/index.html` (swapped per-locale by the server)
  flashes on every load until Flutter mounts, and now reads as more
  visible after the dark-mode contrast fix (`33078b4`). Owner wants a
  proper landing-page pass eventually — decide then whether to keep the
  prerender (no-JS/crawler face), hide it once JS is detected, or
  replace it with a designed splash that matches the app's first paint.
  Files: `web/index.html` (LORE-LANDING markers),
  `server/lib/src/http/lore_i18n.dart` (`landingHtmlFor`/`_landingCss`),
  `lib/lore_app.dart` (first-frame render).
- Privacy-policy owner fields: effective date + contact email in the
  `privacy*` keys of `lib/l10n/app_en.arb`.
- Decide: disable the Email/Password auth provider (owner call).
- Crashlytics enablement (firebase.json already has flutter platforms).
- Rules unit tests (firestore rules emulator — `wp-rules-tests` package idea;
  remember rules-file ownership still applies).
- Gradle wrapper binaries (mobile deferred; low priority).
- ~~GCP budget alert~~ DONE 2026-12-12: budget "Lore monthly" $10/mo scoped
  to lore-5b6b8, thresholds 50%/100%, email alerts to billing admins
  (blake.dude@gmail.com).
- 13-row smoke table (final manual matrix against prod).
- Tag `v1.0.0` + open PR `main-2.0` → `main` with an **independent** model
  review (the localhost:8001 "basalt" model — must not be a self-review).
- Optionally: App Check decision, remove unused Auth providers console-side.

## Agent coordination

- `.hermes/HANDOFF.md` (gitignored) is the Claude↔Hermes channel: requests go
  under **Open requests**, outcomes under **Activity log**. Hermes does not
  type into Claude's terminal.
- Worktrees for sub-agents: `~/Src/blakebarrett/Lore-worktrees/<branch>`.
- Local model servers: localhost:8000/8001 (OpenAI-compatible, "basalt").
- Hermes HTTP agent: 127.0.0.1:8642.

## Hard rules (from Blake / CLAUDE.md)

- Supabase is permanently retired — never reference or re-add it.
- **File bytes are NEVER uploaded to any server.** MD5/SHA-256 computed
  client-side; only hashes + metadata are transmitted. (Owner, 2026-12-12.)
- Do not edit `firestore.rules` (Blake + Hermes own it); make app/server code
  conform to whatever is deployed.
- Firestore smoke-test hygiene: any anon users/artifacts/remarks created
  against prod must be deleted in the same session (owner OAuth token via
  `documents:commit`/DELETE works for cleanup; identitytoolkit
  `accounts:delete` for the anon users).
- Commits: conventional style + `Co-Authored-By: Claude Code <noreply@anthropic.com>`.
