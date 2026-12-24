# lore_server

Lore's Cloud Run "server" (owner decision 2026-12-12): ONE container that
serves the Flutter web build, the MCP endpoint `/mcp` (the normal agent
path), and the equivalent `/v1` REST JSON API next to Firestore.
Standalone Dart package — it never imports the Flutter app, and the app
keeps talking to Firestore directly for the v1 launch. API contract:
[`docs/openapi.yaml`](../docs/openapi.yaml).

## Layout

```
bin/server.dart        Cloud Run entrypoint (env-driven, see below)
lib/lore_server.dart   public surface (buildLoreServer, LoreApi, TokenVerifier …)
lib/src/api/           LoreApi seam: Firestore REST impl + in-memory impl
lib/src/auth/          Firebase ID-token verification (Google certs, injectable)
lib/src/http/          shelf wiring: routes, error envelope, request-id, static SPA
lib/src/mcp/           MCP server (stateless Streamable HTTP) + rate limiter
lib/src/api/agent_store.dart  agent accounts (issued bearer tokens, hashed)
tool/issue_agent_token.dart   owner-run agent-token issuer / revoker
test/                  hermetic suite (no network, no credentials)
Dockerfile             multi-stage web build + AOT server binary (context = repo root)
```

## MCP endpoint (`/mcp`)

Stateless Streamable HTTP (JSON-RPC 2.0 over POST; GET answers a
human-readable explainer; DELETE 405; notifications 202). Tools:
`lore_get_artifact {hash}` and `lore_get_remarks {hash}` — public, no
auth — plus `lore_post_remark {hash, text, name?}`, listed in `tools/list`
only for
requests carrying a valid agent bearer (`Authorization: Bearer lore_agent_…`)
and answered with a tool-level auth error otherwise. Agent writes are
additionally throttled per agent (1/s sustained, burst 5, **per instance**).
Reads are rate limited per client IP (20 req/s sustained, burst 40,
**per instance**; 429 + `Retry-After`). `Host`/`Origin` are checked against
`MCP_ALLOWED_HOSTS` (DNS-rebinding guard; loopback always passes). Full
MCP OAuth / AP2 remain the endgame — see docs/NEXT_STEPS.md.

## Agent tokens (writes by scripts and AI agents)

Agents write through MCP: call `lore_post_remark` on `/mcp` with the
same issued agent bearer (`Authorization: Bearer <token>`); writes are
stamped `userId: agent:<slug>`. The equivalent REST endpoint is
`POST /v1/artifacts/<md5>/remarks`, which accepts a Firebase ID token
**or** an issued agent token.
Manage agents through `/v1/agents` (Firebase-token auth, owner-scoped —
the app's profile panel) or the CLI:

```sh
cd server
FIREBASE_PROJECT_ID=lore-5b6b8 GOOGLE_APPLICATION_CREDENTIALS=/path/key.json \
  dart run tool/issue_agent_token.dart --slug hermes --name Hermes --owner <uid>
```

The plaintext token is printed once; only its SHA-256 hash is stored
(collection `agents`, server-managed — clients are default-denied by
Firestore rules). The same token works on `/mcp` via the `Authorization`
header.

```sh
curl -sX POST http://localhost:8080/mcp -H content-type:application/json \
  -d '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"curl","version":"0"}}}'
curl -sX POST http://localhost:8080/mcp -H content-type:application/json \
  -d '{"jsonrpc":"2.0","id":2,"method":"tools/list"}'
# Claude Code: claude mcp add --transport http lore http://localhost:8080/mcp
```

## Local dev (no credentials, no Firebase project)

```sh
cd server
dart pub get
dart run bin/server.dart        # http://localhost:8080
```

With no `GOOGLE_APPLICATION_CREDENTIALS` (and not on Cloud Run) the API is an
`InMemoryLoreApi` (data dies with the process) and mutations answer 503
(`auth_unconfigured`) unless you also set `FIREBASE_PROJECT_ID` (then token
verification is live). On Cloud Run (`K_SERVICE` set) with
`FIREBASE_PROJECT_ID`, the API is Firestore-backed automatically via the
metadata server and the container's own service account — no key file.
`/` answers a "no web build" hint until you point `STATIC_DIR` at a build:

```sh
(cd .. && flutter build web)
STATIC_DIR=../build/web dart run bin/server.dart
```

Tests / lint / format:

```sh
dart test          # hermetic: fake key sources, MockClient, in-memory API
dart analyze       # must stay clean
dart format --output=none --set-exit-if-changed .
```

## Environment variables

| Var | Default | Meaning |
| --- | --- | --- |
| `PORT` | `8080` | listen port (Cloud Run injects it) |
| `FIREBASE_PROJECT_ID` | — | OIDC audience for ID tokens + Firestore database id. Unset ⇒ mutations 503 |
| `GOOGLE_APPLICATION_CREDENTIALS` | — | service-account JSON path (ADC). Set ⇒ Firestore-backed API; unset on Cloud Run ⇒ Firestore via metadata server; unset elsewhere ⇒ in-memory |
| `STATIC_DIR` | `static/web` | web build served at `/` (Docker puts it there); absent dir ⇒ dev hint |
| `FIREBASE_SIGNING_KEYS_URL` | Firebase cert endpoint | override for the ID-token signing-key source (JWKS or kid→PEM-map) |
| `MCP_ALLOWED_HOSTS` | `loreapp.xyz` | comma-separated `Host` values accepted at `/mcp` (loopback always allowed) |
| `DEV_ALLOWED_UIDS` | — (no gate) | comma-separated Firebase uids allowed to call `/v1` and `/mcp` (dev whitelist; `/health`, `/ready`, `/v1/gate`, shell stay open) |

## Dev uid gate + lock screen

When `DEV_ALLOWED_UIDS` is set, `/v1` and `/mcp` demand a verified Firebase
ID token whose uid is on the list (401 anonymous, 403 naming the uid when
off-list). The web client also probes `GET /v1/gate` (ungated; discloses
nothing secret — uids are public in every remark) and, when `locked: true`,
replaces the whole app with a Google sign-in front door until an allowlisted
account signs in. Prod never sets the var, so prod always reports
`locked: false` and the lock screen can never render there (owner decision
2026-12-13: the lock page is a dev-only affordance). The server gate is the
enforcement; the lock screen is the friendly layer.

The server refuses to boot if credentials are set without a project id
(half-configured backend beats silent fallback).

## Deploy (live: lore-server + lore-server-dev in us-central1)

1. **Console (done):** Blaze; Cloud Run + Artifact Registry + Cloud Build
   APIs; docker repo `lore`; region us-central1. loreapp.xyz domain mapping
   and Firebase Auth authorized domains are live.
2. `flutter build web --release --no-tree-shake-icons` on host/CI first (the Dockerfile copies
   `build/web`; see `.github/workflows/deploy-cloudrun.yml`).
3. Push to `us-central1-docker.pkg.dev/lore-5b6b8/lore/lore-server` and deploy
   with `.github/workflows/deploy-cloudrun.yml` (`workflow_dispatch` only;
   its header lists the required secrets/IAM). No
   `GOOGLE_APPLICATION_CREDENTIALS` needed on Cloud Run — the metadata
   server provides credentials for the container's service account (which
   needs `datastore.user`; the default compute SA has `roles/editor`).
   Dev (`lore-server-dev`) uses the same flow with a `dev-rN` tag; note dev
   shares prod's Firestore and rules.
4. Domain mapping: loreapp.xyz is mapped to the prod service; any new host
   must be added to `MCP_ALLOWED_HOSTS` and Firebase Auth authorized
   domains.

The stack has run on Cloud Run since 2026-12-12 (prod + dev); cert
fetching, Firestore service-account traffic and the Docker build are
exercised in production, and the hermetic suite stays the pre-deploy gate.
