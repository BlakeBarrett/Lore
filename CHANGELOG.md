# Changelog

All notable changes to Lore are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## v1.0.0 — 2026-12 (Firebase launch baseline)

The first launch-ready release: Lore moves fully onto Firebase and is
deployable to Firebase Hosting.

### Added
- Firestore security rules (`firestore.rules`): signed-in access only;
  artifacts immutable once created (create allowed, update/delete denied);
  remarks readable by any signed-in user, author-scoped create/delete;
  favorites fully owner-scoped.
- Composite Firestore index (`firestore.indexes.json`): remarks
  `artifactMd5 ASC, createdAt DESC`.
- `.firebaserc` (project `lore-5b6b8`, placeholder until Firestore is
  provisioned) and Firebase wiring in `firebase.json`.
- CI: `flutter build web` in the analyze/test job; manually-triggered
  (`workflow_dispatch`) Firebase deploy job for hosting + Firestore
  rules/indexes, gated on owner-configured credentials so nothing deploys
  automatically yet.
- `docs/firebase-setup.md`: step-by-step Firebase console setup guide.
- `CHANGELOG.md`.

### Changed
- Android sources moved to `com.blakebarrett.lore` (no more
  `com/example` path); Gradle wrapper files no longer gitignored.
- Web shell (`web/index.html`, `web/manifest.json`) carries real Lore
  branding and brand colors (`#BF360C` / `#FF9800`).

### Removed
- All Supabase remnants: `supabase.env` bundled asset, the
  `flutter_dotenv` dependency, and the CI `supabase.env` placeholder
  steps (the Supabase-backed repository was already replaced by
  `FirebaseLoreRepo` on Cloud Firestore + Firebase Auth).
