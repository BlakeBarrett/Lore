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

## WP-DATA — Data layer & CLI
- [ ] **Delete remarks by document ID, not by remark text.** Populate `Remark.id`
      from Firestore `doc.id` in both repos (`lib/repo/firebase_lore_repo.dart:75-81`,
      `lib/repo/firestore_rest_repo.dart:455`); delete via `doc(doc.id).delete()`
      (`firebase_lore_repo.dart:113-121`, `firestore_rest_repo.dart:213-220`).
- [ ] Reject `userId: ''` rows: require auth client-side before `saveRemark`
      (`firebase_lore_repo.dart:99-100`, `firestore_rest_repo.dart:183`).
- [ ] Favorites: use doc ID `{uid}_{md5}` for atomic add / idempotent toggle
      (`firebase_lore_repo.dart:139-153`, `firestore_rest_repo.dart:231-262`);
      fix REST batchGet 100-doc cap by chunking (`firestore_rest_repo.dart:298-302`).
- [ ] REST `Artifact.md5sum` must always key off doc id, same as plugin path
      (`firestore_rest_repo.dart:441` vs `firebase_lore_repo.dart:37`).
- [ ] CLI token refresh: add required `?key=<apiKey>` param
      (`lib/repo/firestore_rest_repo.dart:591-607`); write session file 0600 atomically
      (no world-readable TOCTOU window, `firestore_rest_repo.dart:609-625`).
- [ ] Delete dead Supabase-schema decoders `Artifact.fromMap`, `Remark.fromMap`
      (+ their tests); remove `md5Convert` (`lib/md5_utils.dart:27-31`).
- [ ] Keep plugin and REST repo behavior aligned; update tests in `test/repo/`.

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

## WP-AUTH — Google Sign-In (after WP-APP + real Firebase config)
- [ ] Google Sign-In as primary auth on web (`firebase_auth`
      `signInWithPopup`/`signInWithRedirect`), replaces email-link in v1 UX.
- [ ] Remove/stub email-link code paths: `onOtpSubmitted` dead stage-2 UI
      (`lib/auth_widget.dart:94-116`), placeholder ActionCodeSettings
      (`lib/app_config.dart:183-192`).
- [ ] Blocked on: real Firebase project with Firestore enabled + OAuth client in
      Google Cloud console (**user action**), then `flutterfire configure` to replace
      the stub `lib/firebase_options.dart`.

## LAUNCH — Compliance & final gate (last week)
- [ ] Privacy policy page hosted on the site.
- [ ] In-app account deletion (delete user's remarks/favorites + Firebase Auth account).
- [ ] Enable Crashlytics (free; constitution error-tracking minimum).
- [ ] Smoke-test the 13-row table in `docs/firebase-setup.md` §8 against production.
- [ ] Dogfood on live site; tag `v1.0.0`; merge `main-2.0` → `main` with a
      non-self review pass (arrange an independent model review of the PR).

## Constitution gaps consciously deferred to v2
Three-environment separation, OpenAPI spec + MCP gateway, Sentry (Crashlytics
substituted), structured logging, data-export endpoint, regional data residency,
dependency scanning in CI (Dependabot config is cheap — may fit week 3).
