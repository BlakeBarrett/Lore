# Lore v1 Launch Plan (target: Dec 31, 2026)

Working branch: `main-2.0` (cut from `firebase-backend` = `main` + Firebase migration).
Goal: publicly launchable **Flutter web app on Firebase Hosting** with real Firestore
backend, Google Sign-In auth, and versioned security rules. Mobile (Android/iOS) is
explicitly deferred; `Lore-NG` (Go rewrite, sibling repo) is explicitly out of scope
for this launch.

Launch-scope decisions:
- **Google Sign-In is the primary (only) v1 auth.** Email-link is broken end-to-end
  (no link-arrival handler, placeholder deep-link URLs, free-tier 5/day cap) and is
  cut from v1.
- **Web only.** No store submissions this cycle.
- Security rules live in-repo and deploy from CI. No console-pasted rules.

Work packages (each = one or more conventional commits on `main-2.0`):

## WP-APP — App-layer correctness (DONE on main-2.0; follow-up open: state-based rebuild for app-bar image errorBuilder)
- [x] Wire the auth state stream into `LoreController` (`lib/lore_app.dart:124` does
      not pass `authStateChanges` that `AppConfig` exposes at `lib/app_config.dart:70`);
      favorites must load on sign-in and clear on sign-out in production, not just tests.
- [x] Desktop drag-drop must hash **file contents**, not the path string
      (`lib/file_drop_handlers.dart:29-30` → `lib/lore_controller.dart:38-46`);
      route dropped paths through `Artifact.fromFile`.
- [x] `calculateMD5` must propagate I/O/hashing errors instead of returning `''`
      (`lib/md5_utils.dart:20-24`); no empty-key artifact docs may reach Firestore.
- [x] Favorite toggle must reflect backend outcome, not optimistic UI
      (`lib/lore_app_bar.dart:151-154`, `lib/lore_controller.dart:206-224`); signed-out
      tap needs feedback, not a silent no-op.
- [x] Confirmation dialog before irreversible remark deletion.
- [x] Stop "last opener renames the artifact": `saveArtifact` must not overwrite
      `name`/`path` on every load (`lib/lore_controller.dart:170`).
- [x] Remark entry: keep text on save failure; disable submit while in flight
      (`lib/remark_entry_widget.dart:54-56`).
- [x] Hash-failure vs not-found UX: don't render an unnamed empty artifact for a
      nonexistent md5 (`lib/lore_controller.dart:40-41`).
- [x] Fix app-bar image preview flag bug (`lib/lore_app_bar.dart:228-231` sets
      `hasImagePreview = true` in the catch).

## WP-DATA — Data layer & CLI (DONE on main-2.0)
- [x] **Delete remarks by document ID, not by remark text.** `Remark.id` is now the
      Firestore doc id (String) in both repos; null-id deletes refuse (no text-match
      fallback).
- [x] Reject `userId: ''` rows: `saveRemark` throws when unsigned in both repos.
- [x] saveArtifact create-if-absent in both repos (plugin get-then-set; REST commit
      with `exists:false` precondition, 409 tolerated).
- [x] Favorites: doc ID `{uid}_{md5}` for atomic/idempotent add, exact-doc delete;
      REST batchGet chunked at 100.
- [x] REST `Artifact.md5sum` always keyed off doc id (matches plugin path).
- [x] CLI token refresh sends `?key=<apiKey>`; session file written 0600 atomically
      (no chmod subprocess). NOTE: `?key=` and commit document-name format need a
      live-API smoke test once Firestore is provisioned.
- [x] CLI `lore get` loads and prints remarks.
- [x] Dead Supabase decoders + `md5Convert` deleted.
- [x] `test/repo/**` updated/extended (suite now 204 tests).
- [ ] One-time cleanup path for legacy favorites docs with auto-generated ids
      (won't match new `{uid}_{md5}` exact-doc lookups). Low priority — backend
      has no data yet; only matters if legacy rows are ever imported.

## WP-INFRA — Backend config, CI, cleanup
- [x] Commit `firestore.rules` (auth required; writes/deletes scoped to
      `request.auth.uid == resource.data.userId`; remarks readable by signed-in users;
      artifacts create-only, update/delete denied — immutable) and
      `firestore.indexes.json` (composite: `remarks.artifactMd5 ASC, createdAt DESC`);
      wired into `firebase.json`.
- [ ] Add rules unit tests (`@firebase/rules-unit-testing` or Dart-side equivalent;
      document in CI if emulator is required). **OPEN — needs emulator/Node setup.**
- [x] Commit `.firebaserc` (default project `lore-5b6b8` — placeholder until Firestore
      is provisioned; `**/.firebaserc` removed from `.gitignore`).
- [x] Purge Supabase remnants: `supabase.env` asset declaration and `flutter_dotenv`
      removed from pubspec; CI placeholder steps deleted. Local `supabase.env`
      (gitignored, held live-looking Supabase key) deleted 2026-12-12 with owner's
      explicit approval.
- [x] CI: push triggers now `[main, main-2.0]`; `flutter build web --release` added.
      Deploy job is **manual `workflow_dispatch` only** (gated on `FIREBASE_TOKEN`),
      not auto-on-push, until the backend is provisioned and secrets configured.
- [ ] Restore Android Gradle wrapper binaries (`gradlew`, `gradle-wrapper.jar`):
      gitignore lines removed, but binaries exist in neither checkout and `gradle`
      isn't installed here. **OPEN — run `gradle wrapper` (Gradle 8.2) once and commit.**
- [x] `FIREBASE_MIGRATION_INSTRUCTIONS.md` → `docs/firebase-setup.md`, README links updated.
- [x] Web shell: real description + brand theme colors in `web/index.html` /
      `web/manifest.json`.
- [x] `MainActivity.kt` moved to `com/blakebarrett/lore/`.
- [x] Version `1.0.0+2`; `CHANGELOG.md` added.

## WP-AUTH — Google Sign-In (DONE on main-2.0 except live smoke test)
- [x] Google Sign-In as sole v1 auth: `LoreRepo.signInWithGoogle()` via
      `signInWithPopup(GoogleAuthProvider())`; single localized button with busy state;
      CLI keeps `lore login` token flow.
- [x] Email-link code paths removed (stage-2 UI, locked-email machinery, placeholder
      ActionCodeSettings, session helper); l10n keys cleaned; 207 tests green.
- [ ] Live Google popup smoke test — blocked on: Firestore provisioned + OAuth client
      (**Hermes/browser action**), then `flutterfire configure` to replace the stub
      `lib/firebase_options.dart`.

## WP-SERVER — Cloud Run "Lore server" (Blake's decision 2026-12-12: Cloud Run hosts
## the app container and answers OAuth/API/MCP; NOT on the Dec-31 launch critical path)
- [x] Scaffold `server/` DONE (merged): shelf server serves web build + `/health`/`/ready`
      + `/v1` artifacts/remarks API backed by Firestore (ADC service account) with
      InMemory dev/test mode; Firebase ID-token middleware (RS256 via Google certs,
      iss/aud checks, injectable for tests); `userId` always taken from `token.sub`;
      OpenAPI 3 spec in `docs/openapi.yaml` (`/mcp` reserved, answers 501). 57 server tests.
- [x] `server/Dockerfile` (multi-stage Flutter-web build → AOT Dart → slim runtime) and
      `deploy-cloudrun.yml` (`workflow_dispatch` only; GCP_PROJECT/GCP_SA_KEY secrets
      documented). **Needs live infra to verify:** docker build, AR repo `lore`, APIs
      enabled, secrets set.
- [ ] Console (**user/Hermes**): upgrade `lore-5b6b8` to Blaze plan (Cloud Run requires
      billing; free tier should cover launch traffic), enable Cloud Run + Artifact
      Registry APIs, choose a custom domain for Cloud Run mapping (or accept the
      `.run.app` URL initially), add the chosen domain to Firebase Auth authorized
      domains.
- [ ] Anonymous posting (post-day-1): rules allow create with `userId == 'anonymous'`
      (no update/delete; read rules to be scoped), abuse story deferred to Cloud Run
      rate limiting.

## LAUNCH — Compliance & final gate (last week)
- [x] Privacy policy: in-app localized screen (SPA route; hosting rewrites rule out
      static paths), linked from drawer + sign-in. **DRAFT — owner must set effective
      date + contact email in lib/l10n/app_en.arb `privacy*` keys before launch.**
- [x] Account deletion: drawer flow with honest consent dialog — deletes favorites
      (bulk chunked) then Firebase Auth account; posted remarks are permanent by
      owner's rules and the dialog + policy disclose this. requires-recent-login
      handled via sign-out/in/retry guidance.
- [ ] Enable Crashlytics (free; constitution error-tracking minimum).
- [ ] Smoke-test the 13-row table in `docs/firebase-setup.md` §8 against production.
- [ ] Dogfood on live site; tag `v1.0.0`; merge `main-2.0` → `main` with a
      non-self review pass (arrange an independent model review of the PR).

## Constitution gaps consciously deferred to v2
Three-environment separation, OpenAPI spec + MCP gateway, Sentry (Crashlytics
substituted), structured logging, data-export endpoint, regional data residency,
dependency scanning in CI (Dependabot config is cheap — may fit week 3).
