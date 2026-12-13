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
- Server package: 58 tests, `dart analyze` clean (run in `server/`).
- Client app: merged on main-2.0, 223 tests, Google-only auth, privacy
  screen + account deletion shipped.
- Firebase provisioning is complete (see CLAUDE.md): Firestore nam5,
  immutable-remarks rules, composite index, Anonymous+Email+Password+Google,
  "Lore web" OAuth client. Blaze attached.

## #1 — Custom domain loreapp.xyz (the current blocker, 2 human steps)

Cloud Run refuses the mapping until `loreapp.xyz` is verified in Google Search
Console to blake.dude@gmail.com (`gcloud domains list-user-verified` confirms
it is NOT yet). DNS is at Namecheap (registrar-servers.com NS; expires
2027-02-16). Zone is prepped: apex `A` is empty (parking record removed),
`www` still points at the old parking IP 192.64.119.254, apex TXT is only
Namecheap SPF.

Full instructions are in `.hermes/HANDOFF.md` → Open requests. Summary:

1. **Search Console** (Chrome as blake.dude@gmail.com):
   <https://search.google.com/search-console/welcome> → add **Domain**
   property `loreapp.xyz` → copy the `google-site-verification=…` TXT value.
2. **Namecheap → loreapp.xyz → Advanced DNS**: add it as `TXT`, Host `@`.
3. Then the agent runs:
   `gcloud beta run domain-mappings create --service=lore-server --domain=loreapp.xyz --region=us-central1 --project=lore-5b6b8`
   → prints Cloud Run's **apex A-record IP(s)** → user adds them at Namecheap
   (`A`, Host `@`) → cert provisions automatically (`domain-mappings describe
   --domain=loreapp.xyz --region=us-central1` to watch; can take ~15 min).
4. After https://loreapp.xyz serves: add `loreapp.xyz` (+`www` if mapped) to
   **Firebase Auth → Settings → Authorized domains** (console-only step —
   Hermes/Blake). The OAuth client's JS origins **already include**
   `https://loreapp.xyz`, so no OAuth-client edit needed for the apex.
   Optional: also verify/map `www.loreapp.xyz` (separate mapping; `www`
   currently still on the parking IP).

Until the domain is live, Google Sign-In cannot work in production (the
`.run.app` URL is not an authorized origin; `loreapp.xyz` is).

## #2 — firestore.rules divergence (owner-managed — do NOT edit)

Blake owns `firestore.rules`; the repo copy lags prod: Hermes described a
newer prod variant (artifact-create uid stamp, `collection=/favorites`
match) that was never written to disk. Last observed prod behavior matches
the *committed* rules (an artifact create with `userId:"1000"` succeeded, so
the uid stamp is not enforced). Action: when Hermes writes the newest file to
disk, just `git add firestore.rules && git commit`. **Claude must not edit
this file.**

## #3 — LAUNCH_v1_PLAN.md remainder

Master plan lives in `docs/LAUNCH_v1_PLAN.md`; tick items as they land.
Open items (post-launch-week triage is fine):

- Privacy-policy owner fields: effective date + contact email in the
  `privacy*` keys of `lib/l10n/app_en.arb`.
- Decide: disable the Email/Password auth provider (owner call).
- Crashlytics enablement (firebase.json already has flutter platforms).
- Rules unit tests (firestore rules emulator — `wp-rules-tests` package idea;
  remember rules-file ownership still applies).
- Gradle wrapper binaries (mobile deferred; low priority).
- GCP budget alert (Blaze is attached; us-central1 egress/run invocations).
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
- Do not edit `firestore.rules` (Blake + Hermes own it); make app/server code
  conform to whatever is deployed.
- Firestore smoke-test hygiene: any anon users/artifacts/remarks created
  against prod must be deleted in the same session (owner OAuth token via
  `documents:commit`/DELETE works for cleanup; identitytoolkit
  `accounts:delete` for the anon users).
- Commits: conventional style + `Co-Authored-By: Claude Code <noreply@anthropic.com>`.
