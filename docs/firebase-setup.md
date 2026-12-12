# Firebase Backend Setup Guide — Flutter Web App "Lore"

*Researched 2026-10-11 against current official docs (firebase.google.com, cloud.google.com, docs.flutter.dev, flutterfire_cli README). Console UI labels follow current docs, which now place Firestore under **Databases & Storage** and Auth under **Security > Authentication** in the Firebase console left-nav (older builds show "Build > Firestore Database / Authentication"). Items that could not be confirmed against an official source are marked **[UNVERIFIED]**.*

## 0. Repo state this guide starts from

- Backend code is fully Firebase (`FirebaseLoreRepo` over `cloud_firestore` + email-link/Google Firebase Auth); the Supabase repo and tests are gone. CI's "Configure Supabase env" step now just sets `SUPABASE_PROJECT_URL/DOMAIN` from `secrets.FIREBASE_PROJECT_ID` for integration tests.
- `lib/firebase_options.dart` is a **stub** (`projectId: 'stub-project-id'`) so unit tests and CI build without secrets. Section 6 replaces it with real values — do not commit those without deciding you want them in the repo (they are public-by-design, see Section 2).
- The standalone CLI (`bin/lore`, built by `tool/build_console.dart`) does **not** use `firebase_options.dart` at all: it authenticates over Firebase's public REST APIs and reads `FIREBASE_PROJECT_ID` (always) and `FIREBASE_WEB_API_KEY` (for `lore login`) from the environment. After creating the project below, `export` both; the web API key is the `apiKey` from Section 2.
- The legacy `supabase.env` file at the repo root is no longer read by anything; delete it when convenient.
- Firestore layout: collection `artifacts` (doc id = lower-case md5, fields `name`, `md5`, optional `sha256`), collection `remarks` (`text`, `userId`, `artifactMd5`, `createdAt` server-timestamp), collection `favorites` (`userId`, `artifactMd5`).

---

## 1. Create the Firebase project

1. Go to `console.firebase.google.com` → **Add project** (the Firestore quickstart confirms this is the entry point).
2. Enter a project name (display only; changeable later). Optionally attach a Google Cloud organization/folder.
3. **Google Analytics**: toggle off — not needed for Firestore/Auth, and Analytics has its own separate terms and data region. Skipping it avoids a second irreversible data-region choice (Analytics region ≠ Firestore region).
4. Click **Create project**.
5. **Project ID**: chosen/auto-suggested at creation and **immutable** — pick something you can live on URLs (e.g. `lore-<suffix>`), since it appears in `<project-id>.web.app`, `<project-id>.firebaseapp.com`, and your Firestore bucket name.

**Data location (the critical, irreversible choice).** Per the Firestore locations docs: *"once you provision a database instance, you cannot change its location setting"* — and the *default* Firestore database inherits/sets the project's *"location for default Google Cloud resources"*, which is also immutable. You will be prompted for this when you create the Firestore database (step 3) if it wasn't pinned during project creation; whatever you answer first locks all three (App Engine, default Firestore, legacy default bucket).

- Current official multi-region choices: `nam5` (US Central), `nam7` (US Central+East), `eur3` (Europe); plus ~30 single regions (`us-east4`, `europe-west3`, `asia-northeast1`, …).
- **`nam4` and the legacy `europe-west` (as a multi-region name) no longer appear in the current locations list — treat them as legacy; don't expect to see them.** For a US audience pick `nam5`; for EU data-residency pick `eur3` or a single EU region (`europe-west3`). Multi-region gives 99.999% SLA vs 99.99% regional.
- If the location picker is greyed out, your project already has a default-resource location set (e.g. from an earlier bucket/App Engine).

Spark (free) plan is sufficient to start; Firestore email-link sending limits (Section 5) are the main reason you might later move to Blaze.

---

## 2. Register the Web app and get `firebaseConfig`

1. Firebase console → ⚙ **Project settings** (gear, top-left of left-nav) → **Your apps** → click **`</>` (Web)**.
2. Enter an app nickname (e.g. `lore-web`) → **Register app**.
3. Copy the shown snippet:
   ```js
   const firebaseConfig = {
     apiKey: "AIza…",                 // web API key (public by design)
     authDomain: "<project-id>.firebaseapp.com",
     projectId: "<project-id>",
     storageBucket: "<project-id>.firebasestorage.app",
     messagingSenderId: "1234567890",
     appId: "1:1234567890:web:abcdef…"
   };
   ```
4. **App ID vs API key** (both safe to ship):
   - `appId` (`1:…:web:…`) uniquely identifies *this app* to Firebase services (quota attribution, Crashlytics, etc.).
   - `apiKey` is a **routing identifier, "public by design"** — per Firebase's API-keys page, *"API keys for Firebase services only identify your Firebase project … Authorization is handled through … Firebase Security Rules, and Firebase App Check"*. It is auto-created as **"Browser key (auto created by Firebase)"** and auto-restricted to Firebase APIs. Verify/tune at **Google Cloud console → APIs & Services → Credentials** (`console.cloud.google.com/apis/credentials`).
   - **HTTP referrer restrictions**: on that key you can set *Application restrictions → HTTP referrers* to `https://lore.app/*`, `https://<project-id>.web.app/*`, `http://localhost:*` (dev). Do this only to stop quota abuse — Firebase docs explicitly say restrictions/App Check are hardening, not secrets; keep the API-restriction allowlist Firebase-only (never add e.g. Generative Language API). [Exact GCP Credentials UI labels are stable Google Cloud UI, unchanged.]
   - The `localhost` dev origin fits here: add `http://localhost:<port>` referrers; Flutter web dev server ports vary (`flutter run -d chrome --web-port 8080` to pin one).

You don't strictly need to do this step manually — `flutterfire configure` (Section 6) auto-creates a web app if none exists — but doing it first gives you the App ID to pin with `--web-app-id`.

---

## 3. Enable Cloud Firestore, indexes

### Create database (console flow, current docs)
1. Firebase console → **Databases & Storage → Firestore** (older console: *Build → Firestore Database*) → **Add database** / **Create database**.
2. Select **Standard edition** → **Next**. (2026 console adds **Standard vs Enterprise** editions; Standard is the right default for a Firebase client SDK app; Enterprise targets Datastore/Mongo-compat/ petabyte workloads.)
3. **Database ID**: keep `(default)`.
4. **Location**: pick the region/multi-region decided in Section 1 — **irreversible**.
5. **Rule starting mode**: choose **Production mode** ("Denies all reads and writes from mobile and web clients"), not Test mode — you have a real rules draft in Section 4 to paste immediately. Test mode is open read/write to anyone until you replace it.
6. **Create**.

**Native vs Datastore mode:** you only see a mode choice if you go the Enterprise/Google-Cloud route. A Firestore-only app using `cloud_firestore` **must use Firestore in Native mode** — it's the mode that serves the Firestore API, security rules, realtime `onSnapshot` listeners and web SDK; Datastore mode rejects Firestore API requests entirely. The Firebase console default "Add database" (Standard) flow creates a Native-mode Firestore database — just don't pick "Datastore" anywhere. Google's own guidance: *"Use Firestore in Native mode for all new applications (server, mobile, and web)."*

### Composite index for `remarks`
Required because `where artifactMd5 == X` + `orderBy createdAt DESCENDING` is an equality+range query across two fields.

- **Easiest (official flow):** run the query once — the client throws a `FAILED_PRECONDITION` error **containing a direct "create index" console link**; open it and click **Create** with the fields pre-populated.
- **Manual:** **Databases & Storage → Firestore → Indexes tab → Add Index** → Collection ID `remarks` → Field 1 `artifactMd5` **Ascending**, Field 2 `createdAt` **Descending** → Query scope: **Collection** → **Create** (builds in minutes; status shown under *Composite Indexes*).
- **As code** (recommended for CI): `firestore.indexes.json` + `firebase deploy --only firestore:indexes`:
  ```json
  { "indexes": [ { "collectionGroup": "remarks", "queryScope": "COLLECTION",
      "fields": [ { "fieldPath": "artifactMd5", "order": "ASCENDING" },
                  { "fieldPath": "createdAt",   "order": "DESCENDING" } ] } ],
    "fieldOverrides": [] }
  ```

### `favorites` two-equality queries — no index to create
`where(userId == U)` and `where(userId == U, artifactMd5 == M) [limit 1]` need **no composite index**: Firestore auto-creates single-field indexes for every field, and *"for queries with multiple equality (`==`) clauses … Cloud Firestore can re-use existing indexes"* (index merging / zigzag merge join). Automatic single-field indexes always satisfy pure-equality AND queries. Only add a composite `(userId ASC, artifactMd5 ASC)` later if those merges show latency at scale.

---

## 4. Firestore Security Rules (paste into **Databases & Storage → Firestore → Rules**, then **Publish**; or `firestore.rules` + `firebase deploy --only firestore:rules`)

```
rules_version = '2';
service cloud.firestore {
  match /databases/{database}/documents {

    // artifacts: doc id = md5; app upserts via set(). Read-only delete: none needed.
    match /artifacts/{artifactId} {
      allow read: if request.auth != null;
      allow create, update: if request.auth != null;   // md5 is content-addressed; no owner field
      allow delete: if false;
    }

    // remarks: signed-in users create remarks as themselves; project-wide read
    // (the app looks remarks up by text across users).
    match /remarks/{remarkId} {
      allow read: if request.auth != null;
      allow create: if request.auth != null
        && request.resource.data.userId == request.auth.uid
        && request.resource.data.keys().hasAll(['artifactMd5', 'userId', 'text']);
      allow update: if false;

      // Option A (keeps current client working): the client deletes a remark by
      // querying `where(text == X).limit(1)` with no userId filter, so any
      // authenticated user could delete anyone's remark. Ship this only as a
      // stopgap; it is exactly the abuse surface rules exist to close.
      allow delete: if request.auth != null;

      // Option B (recommended, tiny client change): add
      //   .where('userId', isEqualTo: user.uid)
      // to the delete-lookup query, then tighten to:
      // allow delete: if request.auth != null
      //   && resource.data.userId == request.auth.uid;
    }

    // favorites: strictly per-user (app already always filters userId == self,
    // so the userId-scoped read below never breaks a query).
    match /favorites/{favoriteId} {
      allow read: if request.auth != null
        && resource.data.userId == request.auth.uid;
      allow create: if request.auth != null
        && request.resource.data.userId == request.auth.uid;
      allow delete: if request.auth != null
        && resource.data.userId == request.auth.uid;
      allow update: if false;
    }
  }
}
```

Notes: `request.resource.data` = proposed doc, `resource.data` = existing doc. Rule `read` is evaluated per candidate doc, so any query must be provably within its allowed set (that's why the favorites rule pairs with the always-`userId==self` client queries). The `where(text == X)` remarks lookup works under `allow read: if request.auth != null` since it's unconditional for authed users. Field-name caveat: Firestore rejects **leading `_` field names** — your current fields are fine.

---

## 5. Firebase Authentication

Entry: **Security → Authentication** → **Get started**. Then **Sign-in method** tab.

### (a) Email link (passwordless) — exact toggles
1. **Sign-in method** tab → enable **Email/Password** → (the docs state email/password *must* be enabled for email link to work).
2. Same section → enable **Email link (passwordless sign-in)** → **Save**.
3. **Authorized domains** — **Authentication → Settings tab → Authorized domains → Add domain**: add `lore.app` **and** `www.lore.app` (if used) **and** `localhost` for dev. The `<project-id>.firebaseapp.com` / `.web.app` default Hosting domains are present automatically; current docs state *"Google strongly discourages the use of localhost in production projects. If you choose to authorize localhost, you can manually add it"* — i.e., new projects (April 28, 2025 onward: **new projects no longer pre-authorize localhost [UNVERIFIED exact date/announcement — community-sourced]**) expect you to add it.
4. **CRITICAL for production — configure sending email** (Firebase's default Google-operated sender is a dev convenience: per the official limits page, **email-link sign-in emails are capped at 5/day on Spark**, and default-sent links are heavily spam-foldered; email-link is effectively non-functional in production without your own SMTP):
   - Path: **Authentication → Templates tab → SMTP settings → Add credentials** [exact 2026 label of the panel/button: **UNVERIFIED** — this is the long-standing console path; docs confirm the underlying setting exists as `sendEmail.method: DEFAULT | CUSTOM_SMTP` with an SMTP block].
   - Fields: Host, Port, Username, Password (+ sender address comes from the templates). Gmail: `smtp.gmail.com`, port 465/587, username = your address, password = **App Password** (requires 2-step verification; plain account passwords no longer work). SendGrid: `smtp.sendgrid.net:587`, username `apikey`, password = API key. Click **Verify**.
5. **"Sign in with link" email template**: **Authentication → Templates → Email types → "Sign in with link"** → pencil icon → edit sender name/address, subject, body; `%LINK%` is the placeholder that renders the sign-in URL. "Customize action URL" lets you self-host the handler page (only needed if you don't want the Firebase-hosted `__/auth/action` page).
6. **Deep-link/handle URL for a web app**: your `ActionCodeSettings.url` (`https://lore.app/signin`) must be an authorized domain. Flow for web: email contains a link to `https://<project-id>.firebaseapp.com/__/auth/action?mode=signIn&oobCode=…&apiKey=…&continueUrl=https://lore.app/signin`; the Firebase-hosted intermediate page forwards the user back to `lore.app/signin` with `oobCode`/`mode`/`apiKey` query params, where your app calls `isSignInWithEmailLink(window.location.href)`-equivalent (`FirebaseAuth.instance.isSignInWithEmailLink(Uri.base…)` in Dart) then `signInWithEmailLink(email, link)`. Your Hosting **SPA rewrite already present** serves `/signin` correctly — no extra rewrite needed; keep `handleCodeInApp: true`.

### (b) Google provider
1. **Sign-in method** tab → **Google** → toggle **Enable** → pick a support email → **Save**. If the console shows a banner to **enable the Firebase Authentication API / upgrade to Identity Platform**, click it — on new 2026 projects Auth is provisioned on Identity Platform foundations, so this is usually already done. [Whether this prompt still appears at all on fresh projects: **UNVERIFIED**.]
2. **Is a Google Cloud OAuth consent screen needed?** With Firebase's default Google provider, **no manual GCP OAuth client is needed for the Firebase-popup flow** — Firebase's web SDK handles the OAuth dance on `<project-id>.firebaseapp.com/__/auth/handler` using Google-managed credentials; the Firebase console manages the OAuth brand/consent behind the scenes (the Firebase CLI even lets you declare it: `auth.providers.googleSignIn.{oAuthBrandDisplayName, supportEmail, authorizedRedirectUris}` in `firebase.json`, then `firebase deploy --only auth`; *"If you're using Firebase Hosting with the default domain, it will be authorized automatically."*).
3. **But your code passes a Google *ID token* (`GoogleAuthProvider.credential(idToken:)`), and on Flutter *web* the Dart `google_sign_in` native-style flow is not the same thing.** Current options for a Flutter web app to obtain a Google ID token:
   - **Option A (simplest, recommended given your code shape already supports it): drop the manual token on web and let the Firebase SDK drive the flow** — `FirebaseAuth.instance.signInWithProvider(GoogleAuthProvider())` (web popup/redirect; FlutterFire's own web guidance). No OAuth client, no consent screen; requires only provider-enabled + authorized domains.
   - **Option B: `google_sign_in` official plugin** (`google_sign_in`, web implementation `google_sign_in_web`, backed by Google Identity Services). Requires a **Web OAuth client ID** (Google Cloud → APIs & Services → Credentials → *Create credentials → OAuth client (Web)*; the consent screen/brand you configure once) + `<meta name="google-signin-client_id" content="…apps.googleusercontent.com">` in `web/index.html` + Authorized JavaScript origins for your site and `http://localhost:<port>`. On web, idTokens arrive via the GIS button/One-Tap auth events (`renderButton` / `authenticationEvents`; the plugin deliberately does not return an idToken from its OAuth implicit `signIn()`), then feed your existing `GoogleAuthProvider.credential(idToken: …)`.
   - **Option C: Google Identity Services directly** via `package:google_identity_services_web` (Dart wrapper for `accounts.google.com/gsi/client`): `initialize(clientId: …)` + One Tap `prompt()` → `credential` JWT → same `GoogleAuthProvider.credential(idToken:)`.
   - Gotcha for B/C: the ID token's audience (client ID) must be one your Firebase project trusts (same Google Cloud project), and GIS auth must run on a page whose origin is authorized — and Firebase rejects `signInWithCredential` tokens that were issued against a mismatched client.

For sensitive-op reauth your existing `EmailAuthProvider.credentialWithLink(...)` reauth path is the documented one for email-link users.

---

## 6. Generate `lib/firebase_options.dart` (replace the stub)

```bash
npm install -g firebase-tools                 # flutterfire requires firebase-tools present
firebase login                                # browser Google login; no vault involved
dart pub global activate flutterfire_cli      # current CLI: flutterfire_cli 1.4.x
cd /home/blake/Src/blakebarrett/Lore
flutterfire configure --project=<project-id> --platforms=web
```

- Flags verified against the flutterfire_cli README: `--yes` (no prompts; auto-rewrites only the selected platform sections), `--project=`, `--platforms=web` (`web` is a valid value), `--web-app-id=1:…:web:…` (pin the app from Section 2; otherwise it reuses the first web app or creates one), `--display-name`, `--out=<path>` (default `firebase_options.dart`).
- Official docs confirm the workflow **generates `firebase_options.dart` into your `lib/` directory** — i.e. it rewrites your stub in place at `lib/firebase_options.dart`. If your imports resolve elsewhere, force it: `--out=lib/firebase_options.dart`.
- What it writes: a `DefaultFirebaseOptions` class with a `web` `FirebaseOptions` containing `apiKey`, `appId`, `messagingSenderId`, `projectId`, `storageBucket` (newer CLIs also emit `appIdHash`) — the same values as the console's `firebaseConfig` [exact emitted field set today: verify once on first run]. `Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform)` stays unchanged. Re-run `flutterfire configure` whenever you add a Firebase product (Auth/Firestore enablement already happened, so one run after Section 5 suffices); `flutterfire reconfigure` refreshes service files in place from `.firebaserc`/`firebase.json`.
- **If flutterfire can't be used** (CI without interactive login, proxy issues): hand-write the same class from the console snippet —
  ```dart
  class DefaultFirebaseOptions {
    static FirebaseOptions get currentPlatform => web;
    static const FirebaseOptions web = FirebaseOptions(
      apiKey: 'AIza…',
      appId: '1:…:web:…',
      messagingSenderId: '…',
      projectId: '<project-id>',
      storageBucket: '<project-id>.firebasestorage.app',
      authDomain: '<project-id>.firebaseapp.com',
    );
  }
  ```
  (`authDomain` param exists in current firebase_core `FirebaseOptions`; if your pinned firebase_core 4.15 rejects a param, drop it — web Auth defaults to `<project>.firebaseapp.com`.) Keep the file identical in shape to what the CLI generates so future `flutterfire configure` runs don't diff-conflict.

---

## 7. Firebase Hosting for the Flutter web build

```bash
npm install -g firebase-tools        # if not already
firebase login
cd /home/blake/Src/blakebarrett/Lore
firebase use --add                   # pick <project-id>; writes/updates .firebaserc  (sets default project)
```

**`firebase init hosting` on an EXISTING firebase.json (your case):** it's safe and non-destructive if you answer the re-affirming prompts — the CLI loads your current `hosting` block, shows existing values as defaults, and rewrites config you already have:
- `? Select default project …` → `<project-id>`
- `? Use an existing site? / site for hosting` → **default** (your existing site)
- `? What do you want to use as your public directory? (public)` → accept/keep **`build/web`**
- `? Configure as a single-page app (rewrite all urls to /index.html)?` → **Yes** (preserves your SPA rewrite)
- `? Set up automatic builds and deploys with GitHub?` → **No** (your CI already has the Firebase Deploy workflow) [this prompt's exact current wording: **UNVERIFIED**]
- `? File build/web/index.html already exists. Overwrite?` → **No** ← the one foot-gun; answering Yes clobbers Flutter's `index.html` with Firebase's welcome page.
- Files it writes: **`firebase.json`** (re-serialized hosting config — your `site`, `public`, `rewrites` are preserved as answers above) and **`.firebaserc`** (project alias). Nothing else for `--only hosting`. Alternatively, since your `firebase.json` is already correct, **skip `init` entirely**: `firebase use --add` + deploy is enough.
- Do **not** use `firebase init hosting:…` with the "web frameworks" (`webframeworks` experiment, `source:` instead of `public:`) Flutter integration on a working static config — that path is for framework SSR and would replace your `public`/`rewrites` block.

Build & deploy:
```bash
flutter build web                   # → build/web/
firebase deploy --only hosting
```
`--web-renderer`: **omit it.** The HTML renderer was deprecated in 3.19 and removed in early-2025 stables; current default build mode is CanvasKit-only, with `skwasm` opt-in via `flutter build web --wasm` (runtime auto-selects skwasm/canvaskit). Your CI flag needs no renderer argument; `--web-renderer html` no longer works on 3.47.x.

**Auth-domain interaction:** your Hosting site's default domains (`<project-id>.web.app`, `<project-id>.firebaseapp.com`) are **auto-authorized** for Auth — they're pre-populated in **Authentication → Settings → Authorized domains** (and the Firebase CLI provider config docs state the Hosting default domain "will be authorized automatically"). A **custom domain** connected under **Hosting → Custom domains** is *not* added automatically to Auth — add `lore.app` there yourself (Section 5a step 3), or sign-in fails with `auth/unauthorized-domain`.

---

## 8. Post-setup smoke-test checklist

| # | Check | Proof it worked |
|---|-------|-----------------|
| 1 | Project + region | Console shows Firestore DB `(default)` at your chosen location: **Databases & Storage → Firestore → Data**; location listed in DB settings. |
| 2 | Web app registered | ⚙ Project settings → Your apps → web app with real `appId`; `flutterfire configure` prints "Created/Wrote lib/firebase_options.dart". |
| 3 | flutterfire output sane | `grep AIzaSy lib/firebase_options.dart` shows the **real** key (not `AIzaSyB…`), `grep projectId` shows real id — stub gone. |
| 4 | Firestore reachable, prod rules live | **Firestore → Rules** shows your rules, "Published"; unauthenticated read from a console-incognito tab of the deployed URL is denied; app (signed-out) sees permission-denied, not data. |
| 5 | Composite index | **Firestore → Indexes → Composite Indexes**: `remarks` `artifactMd5 ASC, createdAt DESC` status **Enabled (green)**; remarks list screen loads ordered results. |
| 6 | Auth providers on | **Authentication → Sign-in method**: "Email/Password — Enabled", "Email link (passwordless sign-in) — Enabled", "Google — Enabled"; **Authentication → Users**: test user appears after flow. |
| 7 | Authorized domains | **Authentication → Settings → Authorized domains** lists `<project-id>.firebaseapp.com`, `lore.app`, `localhost`. |
| 8 | SMTP configured | **Authentication → Templates → SMTP settings** shows your host + "Verified"; run `sendSignInLinkToEmail` from the deployed site → email arrives from **your sender address**, not `noreply@<project-id>.firebaseapp.com` [UNVERIFIED exact default-sender string]. |
| 9 | Email-link e2e | Request link → open on lore.app → `isSignInWithEmailLink` true → `signInWithEmailLink` succeeds → user card shows your email; repeat-open of same link fails (code single-use) = expected. |
| 10 | Google e2e | Google sign-in completes → same-email account links; in **Authentication → Users**, provider shows Google. |
| 11 | Rules behavior matrix | As user A: create own remark/favorite ✅, create with spoofed `userId` ❌ (`permission-denied`), delete own favorite ✅, delete artifacts ❌; signed-out ❌ everywhere. Console **Rules → Playground** simulates all of these without touching real data. |
| 12 | Hosting | `firebase deploy --only hosting` → printed URL; `https://<project-id>.web.app` serves the app; deep link `/signin` hard-refresh returns the app (SPA rewrite) with HTTP 200. |
| 13 | CI | GitHub Actions "Deploy to Firebase" run green on the new project id; `firebase apps:list` / `firebase hosting:channel:list` (if preview channels) confirm. |

---

## Sources (fetched 2026-10-11)

- https://firebase.google.com/docs/firestore/quickstart — Create database console flow, test/production mode, Add project
- https://firebase.google.com/docs/firestore/manage-databases — current Add database flow (Standard/Enterprise editions, rules starting mode)
- https://cloud.google.com/datastore/docs/firestore-or-datastore — Native vs Datastore mode recommendation
- https://firebase.google.com/docs/firestore/locations — location immutability, default-GCP-resource location dependency, current region list
- https://firebase.google.com/docs/firestore/query-data/indexing — console error-link + Indexes → Add Index flow
- https://firebase.google.com/docs/firestore/query-data/index-overview — automatic single-field indexes; index merging for multi-equality queries
- https://docs.cloud.google.com/datastore/docs/concepts/optimize-indexes — zigzag merge join (index merging mechanics)
- https://firebase.google.com/docs/firestore/security/get-started (+ quickstart rule snippets) — rules syntax/production template
- https://firebase.google.com/docs/projects/api-keys — web API key "public by design", auto Firebase restrictions, Credentials page checks
- https://firebase.google.com/docs/auth/web/email-link-auth — enable toggles ("Email/Password", "Email link (passwordless sign-in)"), authorized domains incl. localhost guidance, ActionCodeSettings, hosted action link (updated 2026-09)
- https://firebase.google.com/docs/auth/flutter/email-link-auth — Flutter email-link flow incl. `EmailAuthProvider.credentialWithLink` reauth
- https://firebase.google.com/docs/auth/limits — email-link sign-in emails: 5/day Spark vs 25,000/day Blaze
- https://firebase.google.com/docs/auth/custom-email-handler — Templates tab, pencil icon, "customize action URL"; SMTP/custom-template context
- https://firebase.google.com/docs/auth/email-custom-domain — Templates page, custom SMTP inheritance note (confirms custom SMTP settings exist)
- https://docs.cloud.google.com/identity-platform/docs/reference/rest/v2/Config — `sendEmail.method: DEFAULT|CUSTOM_SMTP` + Smtp block
- https://firebase.google.com/docs/auth/configure-providers-cli — `auth.providers` in firebase.json (emailPassword, googleSignIn brand/supportEmail/redirect URIs; Hosting default domain auto-authorized)
- https://docs.cloud.google.com/identity-platform/docs/web/google — Google provider + ID-token credential pattern
- https://firebase.google.com/docs/auth/flutter/federated-auth — google_sign_in usage; web popup/redirect via Firebase SDK
- https://firebase.flutter.dev/docs/overview + https://firebase.google.com/docs/flutter/setup — flutterfire install/configure; writes `firebase_options.dart` into `lib/`
- https://github.com/invertase/flutterfire_cli/blob/main/README.md — flags: `--yes`, `--project`, `--platforms`, `--web-app-id`, `--display-name`, `--out`; reconfigure
- https://firebase.google.com/docs/hosting/frameworks/flutter — webframeworks `source:` path (what to avoid here)
- https://firebase.google.com/docs/hosting/test-preview-deploy — emulator/serve/deploy commands
- https://docs.flutter.dev/platform-integration/web/renderers — default canvaskit build mode, `--wasm`/skwasm; html renderer removal context (flutter-announce)
- https://pub.dev/packages/google_sign_in_web — GIS-backed web implementation, idToken behavior, client-id meta tag + localhost origins
- Community/secondary (for `firebase init hosting` transcript & localhost-authorized-domains date, both flagged): Stack Overflow flutter-web hosting threads; deverrors.com

**Honest caveats:** (1) exact 2026 console labels for the SMTP panel and the possible "Enable Firebase Authentication API/Identity Platform" prompt could not be verified from official docs — flagged inline; (2) the April 2025 "localhost no longer default-authorized" date is community-sourced; (3) the precise field set emitted in the generated web `FirebaseOptions` (e.g. `appIdHash`) should be eyeballed on first `flutterfire configure` run.