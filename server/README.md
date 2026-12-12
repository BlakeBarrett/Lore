# lore_server

Lore's Cloud Run "server" (owner decision 2026-12-12): ONE container that
serves the Flutter web build **and** the `/v1` JSON API next to Firestore.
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
test/                  57 tests — all hermetic (no network, no credentials)
Dockerfile             multi-stage web build + AOT server binary (context = repo root)
```

## Local dev (no credentials, no Firebase project)

```sh
cd server
dart pub get
dart run bin/server.dart        # http://localhost:8080
```

With no `GOOGLE_APPLICATION_CREDENTIALS` the API is an `InMemoryLoreApi`
(data dies with the process) and mutations answer 503 (`auth_unconfigured`)
unless you also set `FIREBASE_PROJECT_ID` (then token verification is live).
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
| `GOOGLE_APPLICATION_CREDENTIALS` | — | service-account JSON path (ADC). Set ⇒ Firestore-backed API; unset ⇒ in-memory |
| `STATIC_DIR` | `static/web` | web build served at `/` (Docker puts it there); absent dir ⇒ dev hint |
| `FIREBASE_SIGNING_KEYS_URL` | Firebase cert endpoint | override for the ID-token signing-key source (JWKS or kid→PEM-map) |

The server refuses to boot if credentials are set without a project id
(half-configured backend beats silent fallback).

## Deploy (blocked on console work — APIs not enabled yet)

1. **Console (user/Hermes):** upgrade `lore-5b6b8` to Blaze; enable Cloud
   Run + Artifact Registry + Cloud Build APIs; create docker repo `lore`;
   pick region + custom domain (add it to Firebase Auth authorized domains).
2. Build from the **repo root**: `docker build -f server/Dockerfile -t lore-server .`
   (stage 1 `flutter build web`, stage 2 `dart compile exe`, runtime is
   `debian:bookworm-slim` with the binary + `/static/web`).
3. Push to `<region>-docker.pkg.dev/<project>/lore/lore-server` and deploy
   with `.github/workflows/deploy-cloudrun.yml` (`workflow_dispatch` only;
   its header lists the required secrets/IAM and the Secret Manager wiring
   for `GOOGLE_APPLICATION_CREDENTIALS`).
4. Domain mapping: map the chosen domain to the service, then the app's
   Firebase/Google OAuth redirect config must include it.

**Not yet verified against live infra** (the whole point of the "scaffold"
status): real Google cert fetching, real Firestore service-account traffic,
the Docker build itself, and the deploy workflow. Everything hermetic is
tested; first contact with GCP happens with a human watching.
