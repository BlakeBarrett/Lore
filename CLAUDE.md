# CLAUDE.md — Lore project notes

## Firebase / GCP provisioning status (2026-12-12)

Backend for project `lore-5b6b8` was provisioned via the Firebase + Google Cloud
consoles (Firebase CLI logged in as blake.dude@gmail.com; `.firebaserc` default
project = `lore-5b6b8`). Verified state below.

### Firestore
- Database: `(default)`, Standard edition, region **nam5** (locked — cannot be
  changed later), Production mode, Spark plan.
- Security rules: deployed from repo `firestore.rules`. Remarks policy is
  **view + add only** — any signed-in user (including Firebase anonymous-auth
  users) can read and create remarks; **update and delete are denied for
  everyone, owner or not**. Decision rationale: anonymous remarks allowed, but
  immutable. Artifacts/favorites rules unchanged.
  - NOTE: this `firestore.rules` edit is deployed to Firestore but was
    **uncommitted** in the working tree at the time of writing — review and
    commit it.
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
  until the client signs them in anonymously (rules already permit it).
- Delete-remark UI will now fail server-side (rules deny deletes) — decide
  whether to remove/disable that UI.
- `docs/firebase-setup.md` §4 rules text is stale (predates the view+add-only
  change) — sync it with `firestore.rules`.
- Wire the web client ID (above) into `web/index.html` as the google_sign_in
  meta tag, then continue the WP-AUTH chain: `flutterfire configure` to replace
  the stub `firebase_options.dart`.
