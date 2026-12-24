import 'package:lore/account_deletion.dart';
import 'package:lore/agent_tokens_screen.dart';
import 'package:lore/app_config.dart';
import 'package:lore/auth_widget.dart';
import 'package:lore/deployment_gate.dart';
import 'package:lore/dev_lock_screen.dart';
import 'package:lore/drawer_widget.dart';
import 'package:lore/file_drop_handlers.dart';
import 'package:lore/lore_app_bar.dart';
import 'package:lore/lore_controller.dart';
import 'package:lore/privacy_policy_screen.dart';
import 'package:lore/repo/firebase_lore_repo.dart';
import 'package:lore/remark.dart';
import 'package:lore/remark_entry_widget.dart';
import 'package:lore/remark_list_widget.dart';
import 'package:lore/url_router.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:lore/l10n/app_localizations.dart';
import 'package:lore/l10n/app_localizations_en.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';

/// The public example artifact (Coldplay — Viva La Vida) — the same hash the
/// server-rendered surfaces advertise (kExampleMd5 in the server's
/// public_surface.dart); the scaffold tap test pins this literal.
const String kExampleArtifactHash = '4fa74482cf4a3c95ed11e18696a628ac';

class LoreApp extends StatelessWidget {
  const LoreApp({super.key, this.gate});

  /// This deployment's access policy (fetched from /v1/gate at startup).
  /// Null = unknown/unlocked: the app behaves exactly as it always has.
  /// Only dev deployments with DEV_ALLOWED_UIDS set ever report locked,
  /// so the lock screen is unreachable on prod.
  final DeploymentGate? gate;

  /// App-bar / header surface. WCAG 2.1 AA (1.4.3) needs >= 4.5:1 for the
  /// small text rendered on it (md5 subtitle at titleSmall, 12–14px).
  /// White on plain deepOrange (Colors.deepOrange, #FF5722) is only ~2.2:1
  /// and even opaque white on deepOrange.shade700 (#E64A19) is ~3.9:1 —
  /// both fail AA for normal text. deepOrange.shade900 (#BF360C) with
  /// opaque white measures (1.0+.05)/(0.1414+.05) ≈ 5.6:1: AA for normal
  /// text and AAA for large text. (Contrast math: relative luminance per
  /// WCAG, L = 0.2126R'+0.7152G'+0.0722B' with sRGB linearization.)
  static const Color primarySurface = Color(0xFFBF360C); // deepOrange.shade900

  /// Text drawn on [primarySurface]. Previously Colors.white70, whose 70%
  /// alpha blended into the orange drops the effective contrast to ~2.2:1.
  /// Opaque white keeps every on-primary style at the 5.6:1 measured above.
  static const TextTheme onPrimaryTextTheme =
      TextTheme(bodyMedium: TextStyle(color: Colors.white, fontSize: 18));

  /// The app's light theme — the only one in effect (`themeMode` is pinned
  /// to light). Extracted as a static so widget tests can assert against
  /// the real palette (e.g. the Agent Tokens app-bar title convention).
  static ThemeData buildLightTheme() => ThemeData(
        useMaterial3: true,
        primarySwatch: Colors.blueGrey,
        primaryColor: primarySurface,
        // onPrimary drives AppBar foreground/icons so its text and the md5
        // subtitle inherit the AA-passing opaque-white scheme.
        colorScheme: ColorScheme.fromSeed(
          seedColor: primarySurface,
          primary: primarySurface,
          onPrimary: Colors.white,
        ),
        primaryTextTheme: onPrimaryTextTheme.copyWith(
          titleSmall: const TextStyle(color: Colors.white),
          titleMedium: const TextStyle(color: Colors.white),
          titleLarge: const TextStyle(color: Colors.white),
          displayLarge: const TextStyle(color: Colors.white),
          displaySmall: const TextStyle(color: Colors.white),
        ),
      );

  @override
  Widget build(final BuildContext context) {
    final theme = buildLightTheme();

    // Remove the splash screen once the app is fully loaded. Web is
    // skipped: flutter_native_splash is configured `web: false`, so there
    // is no web splash and removeSplashFromWeb() is never injected —
    // calling it on web throws a PlatformException on EVERY build (this
    // sits in build(), so any rebuild re-fired it: the repeated uncaught
    // errors in the owner's console, owner report 2026-12-15). Mirrors the
    // `if (!kIsWeb)` guard around preserve() in main.dart.
    if (!kIsWeb) FlutterNativeSplash.remove();

    return MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      // The delegate is not in scope above MaterialApp; the OS window title
      // uses the template (English) value from the generated class.
      title: AppLocalizationsEn().appTitle,
      theme: theme,
      // Dark theme, if it is ever enabled, must keep the brand: ThemeData.dark()
      // alone falls back to Material's default dark scheme, so surfaces that
      // read colorScheme (the header search bar, scaffold, icons) turn into
      // platform grays instead of Lore orange. Seed it from primarySurface.
      darkTheme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        primarySwatch: Colors.blueGrey,
        primaryColor: primarySurface,
        colorScheme: ColorScheme.fromSeed(
          seedColor: primarySurface,
          brightness: Brightness.dark,
          primary: primarySurface,
          onPrimary: Colors.white,
        ),
        primaryTextTheme: onPrimaryTextTheme,
      ),
      // Lore is light-designed only: ThemeMode.system made the app follow
      // OS-level dark mode (KDE prefer-dark), where the header's search bar
      // and surfaces fell back to system grays — "header is system color
      // again". Pin to light until a real dark palette ships.
      themeMode: ThemeMode.light,
      home: LoreScaffoldWidget(gate: gate),
    );
  }
}

/// The app's root screen. Pure view: all domain state lives in
/// [LoreController]; this widget owns one controller instance (created in
/// `initState`, disposed in `dispose`) and rebuilds via [ListenableBuilder].
class LoreScaffoldWidget extends StatefulWidget {
  /// When [controller] is provided the widget uses it as-is and does NOT
  /// dispose it — ownership (and disposal) stays with the injector. This is
  /// the seam for widget tests (U7). With no controller injected, the
  /// State creates and owns a live one exactly as before.
  ///
  /// [gate] is the deployment's access policy from /v1/gate (null =
  /// unlocked). When locked, the whole scaffold is replaced by
  /// [DevLockScreen] until the signed-in user is allowlisted.
  ///
  /// [urlRouter] is the deep-link routing seam (web: address bar ↔ selected
  /// artifact). Null → a web router on web, a no-op router elsewhere.
  const LoreScaffoldWidget(
      {super.key, this.controller, this.gate, this.urlRouter});

  final LoreController? controller;
  final DeploymentGate? gate;
  final ArtifactUrlRouter? urlRouter;

  @override
  State<StatefulWidget> createState() => _LoreScaffoldWidgetState();
}

class _LoreScaffoldWidgetState extends State<LoreScaffoldWidget> {
  late final LoreController _controller;
  bool _ownsController = true;
  int _lastShownErrorSerial = 0;

  /// Deep-link routing (web only): address bar ↔ selected artifact.
  ArtifactUrlRouter? _urlRouter;

  /// The md5 the address bar last reflects — the push/pop guard so a
  /// selection that MATCHES the current URL never pushes a duplicate entry.
  String? _lastSyncedMd5;

  @override
  void initState() {
    super.initState();
    final injected = widget.controller;
    if (injected != null) {
      _controller = injected;
      _ownsController = false;
    } else {
      final FirebaseLoreRepo repo = FirebaseLoreRepo();
      // Production must pass the same auth stream the controller tests inject:
      // favorites load on sign-in and clear on sign-out only while the
      // controller actually sees auth events (WP-APP).
      _controller = LoreController(
        repo: repo,
        authStateChanges: AppConfig.authStateChanges,
      );
    }
    _controller.addListener(_showErrorIfNeeded);
    _controller.addListener(_syncArtifactUrl);

    // Restore the artifact named in the address bar (deep link / refresh)
    // and re-sync on back/forward. Web only (the factory returns a no-op
    // router elsewhere); tests inject a fake.
    final ArtifactUrlRouter router = widget.urlRouter ?? platformUrlRouter();
    _urlRouter = router;
    final String? initial = router.md5InCurrentLocation();
    if (initial != null) {
      _lastSyncedMd5 = initial;
      // The landing page's drop flow appends ?name=<file> when it
      // navigates to a hash — carry the filename to the controller so a
      // first remark mints the record with a real name (owner brief
      // 2026-12-16). Harmless when the hash resolves: the hint is
      // consumed only by the first-remark path.
      _controller.nameHint = router.fileNameInCurrentLocation();
      // Fire-and-forget: a miss surfaces through the controller's
      // first-remark invitation, like any other selection.
      _controller.select(initial);
    }
    router.onPop((final String? md5) {
      _lastSyncedMd5 = md5;
      if (md5 != null) {
        _controller.select(md5);
      }
      // A pop to a non-artifact path (back to '/'): v1 has no
      // "clear selection" operation — the current artifact stays visible.
    });
  }

  /// Keeps the address bar on the selected artifact (owner report
  /// 2026-12-13: the URL never updated, so refreshes dropped the selection).
  void _syncArtifactUrl() {
    final ArtifactUrlRouter? router = _urlRouter;
    if (router == null) return;
    final String? md5 = _controller.artifact?.md5sum;
    if (md5 == null || md5 == _lastSyncedMd5) return;
    _lastSyncedMd5 = md5;
    router.pushArtifact(md5);
  }

  @override
  void dispose() {
    _controller.removeListener(_showErrorIfNeeded);
    _controller.removeListener(_syncArtifactUrl);
    _urlRouter?.dispose();
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  /// Maps a controller failure kind to its localized message.
  /// [LoreController.lastError] carries the developer-facing detail (kept
  /// for debugPrint); the SnackBar shows the ARB string for the failure
  /// class, per U6: the view owns localization, the controller stays
  /// BuildContext-free.
  String _localizedError(final AppLocalizations? l10n) {
    switch (_controller.lastErrorKind) {
      case LoreErrorKind.load:
        return l10n?.errorLoading ?? 'Could not load.';
      case LoreErrorKind.save:
        return l10n?.errorSaving ?? 'Could not save. Please try again.';
      case LoreErrorKind.auth:
        return l10n?.errorAuth ?? 'Authentication failed. Please try again.';
      case LoreErrorKind.notFound:
        return l10n?.artifactNotFound ??
            'No artifact with that hash was found.';
      case LoreErrorKind.authRequired:
        return l10n?.signInToFavorites ??
            'Please sign in to favorite artifacts.';
      case LoreErrorKind.remarkDelete:
        return l10n?.remarkDeleteFailed ??
            'Could not delete your remark. Please try again.';
      case LoreErrorKind.accountDelete:
        return l10n?.accountDeleteFailed ??
            'Could not delete your account. Please try again.';
      case LoreErrorKind.recentLoginRequired:
        return l10n?.accountDeleteRequiresRecentLogin ??
            'For security, deleting your account requires a recent sign-in. '
                'Please sign out, sign back in, and try again.';
      case LoreErrorKind.unknown:
        // Unknown failures get the generic load message, not an auth
        // mislabel (review follow-up: don't imply a login problem).
        return l10n?.errorLoading ?? 'Could not load.';
    }
  }

  /// Drawer "Delete account": gate the destructive sequence behind the
  /// plainly-worded confirmation dialog, then run
  /// [LoreController.deleteAccount] (favorites, then the Auth user). The
  /// auth-state stream clears session state on success; failures reach the
  /// user through the existing kind → ARB SnackBar path (including the
  /// `requires-recent-login` guidance).
  Future<void> _deleteAccountFlow() async {
    final confirmed = await showAccountDeletionConfirmation(context);
    if (!confirmed || !mounted) return;
    final deleted = await _controller.deleteAccount();
    if (deleted && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)?.accountDeleted ??
              'Your account has been deleted.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  /// Surfaces each controller failure exactly once via a SnackBar.
  void _showErrorIfNeeded() {
    final error = _controller.lastError;
    if (error == null || _controller.errorSerial == _lastShownErrorSerial) {
      return;
    }
    _lastShownErrorSerial = _controller.errorSerial;
    if (_controller.lastErrorKind == LoreErrorKind.notFound) {
      // Not a failure with a transient cause: the search DID complete, and
      // the result is "no such artifact". A dismissable SnackBar would be
      // the wrong shape — the persistent not-found banner in the body
      // (keyed off notFoundMd5) is the state announcement.
      return;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(_localizedError(AppLocalizations.of(context))),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(final BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (final BuildContext context, final Widget? _) {
        // Locked deployment (dev only): the entire app is replaced by the
        // lock screen until an allowlisted, non-anonymous user is signed
        // in. The controller's session updates on auth events, so this
        // check re-runs on every sign-in/sign-out.
        final gate = widget.gate;
        if (gate != null && gate.locked && !gate.permits(_controller.session)) {
          return DevLockScreen(gate: gate, user: _controller.session);
        }
        final repo = _controller.repo;
        final artifact = _controller.artifact;
        final scaffold = Scaffold(
          drawer: DrawerWidget(
            // Real (non-anonymous) account only: guests hold a silent
            // anonymous session (AppConfig.ensureSignedIn) so they can
            // comment, but the drawer's account actions (logout, agent
            // tokens, deletion) are for real accounts — show guests the
            // sign-in affordance instead (owner report 2026-12-15).
            authenticated: AppConfig.isRealUser,
            userEmail: repo.userEmail,
            // Google account photo (v1's only sign-in): preferred avatar.
            userPhotoUrl: AppConfig.photoURL ?? '',
            favorites: _controller.favorites,
            onLogout: () => AppConfig.signOut(),
            onShowAuthWidget: () {
              Navigator.of(context).pop();
              AuthWidget.showFirebaseAuthWidget(context);
            },
            onShowArtifact: (final artifact) async {
              Navigator.of(context).pop();
              await _controller.select(artifact);
            },
            onShowPrivacyPolicy: () => PrivacyPolicyScreen.show(context),
            onShowAgentTokens: () => AgentTokensScreen.show(context),
            onRequestDeleteAccount: _deleteAccountFlow,
          ),
          body: CustomScrollView(
            slivers: [
              LoreAppBar(
                artifact: artifact,
                onOpenFileTap: _controller.openFile,
                onSearch: _controller.search,
                onFavoriteTap: _controller.toggleFavorite,
                isFavorite: artifact != null &&
                    _controller.favorites.contains(artifact),
              ),
              if (_controller.notFoundMd5 != null)
                // The hash is unknown: this is the FIRST-REMARK invitation
                // (owner brief 2026-12-16), not a dead-end notice. The
                // remark field below is live — submitting it mints the
                // artifact record. Live region (WCAG 4.1.3) so the state
                // is announced without a transient SnackBar.
                SliverToBoxAdapter(
                  child: Semantics(
                    liveRegion: true,
                    label: AppLocalizations.of(context)?.beTheFirstTitle ??
                        'Be the first to tell this story',
                    child: ListTile(
                      leading: const Icon(Icons.edit_note),
                      title: Text(
                        AppLocalizations.of(context)?.beTheFirstTitle ??
                            'Be the first to tell this story',
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            AppLocalizations.of(context)?.beTheFirstBody ??
                                'Nothing is recorded for this hash yet.',
                          ),
                          const SizedBox(height: 4),
                          SelectableText(
                            _controller.notFoundMd5!,
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(fontFamily: 'monospace'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (_controller.isCalculating)
                // Announce the busy state (WCAG 4.1.3 status messages);
                // the indicator itself is announced live so screen readers
                // pick it up without stealing focus.
                SliverToBoxAdapter(
                  child: Semantics(
                    liveRegion: true,
                    label: AppLocalizations.of(context)?.loadingArtifact,
                    child: const LinearProgressIndicator(),
                  ),
                ),
              if (artifact == null && _controller.notFoundMd5 == null)
                // Clear empty state (external review 2026-12-20 §1.2):
                // choose a file, paste a hash, or open the example —
                // replaces the old onboarding dummy conversation that
                // read like live comments.
                SliverToBoxAdapter(
                  child: ListTile(
                    leading: const Icon(Icons.folder_open),
                    title: Text(AppLocalizations.of(context)?.appEmptyTitle ??
                        'Nothing open yet'),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(AppLocalizations.of(context)?.appEmptyBody ??
                            'Choose a file or paste a hash above.'),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            onPressed: () =>
                                _controller.search(kExampleArtifactHash),
                            child: Text(AppLocalizations.of(context)
                                    ?.appEmptyExample ??
                                'Open the example'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              RemarkList(
                // A genuinely empty thread is an empty list — no dummy
                // conversation anymore (external review 2026-12-20 §1.2);
                // the empty-state card above carries the guidance.
                remarks: artifact?.remarks ?? const <Remark>[],
                userId: repo.userId,
                emptyMessage: _controller.notFoundMd5 != null ||
                        artifact == null
                    ? null
                    : AppLocalizations.of(context)!.noRemarksYet,
                // Author-only delete (rules enforce authorship server-side).
                onAuthorDelete: _controller.deleteRemark,
              ),
            ],
          ),
          floatingActionButton: RemarkEntryWidget(
            enabled: AppConfig.isLoggedIn,
            onLogin: () => AuthWidget.showFirebaseAuthWidget(context),
            onSubmitted: _controller.addRemark,
          ),
          floatingActionButtonLocation:
              FloatingActionButtonLocation.centerDocked,
        );

        return (AppConfig.instance.isDesktop)
            ? DesktopFileDropHandler(
                onCalculating: _controller.setCalculating,
                onDrop: (final values) => _controller.drop(values),
                child: scaffold)
            : (kIsWeb)
                ? WebFileDropHandler(
                    onCalculating: _controller.setCalculating,
                    onDrop: (final value) => _controller.drop([value]),
                    child: scaffold)
                : scaffold;
      },
    );
  }
}
