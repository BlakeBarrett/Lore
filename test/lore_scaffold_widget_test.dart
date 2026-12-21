import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:lore/app_config.dart';
import 'package:lore/artifact.dart';
import 'package:lore/lore_app.dart';
import 'package:lore/lore_controller.dart';
import 'package:lore/l10n/app_localizations.dart';
import 'package:lore/privacy_policy_screen.dart';
import 'package:lore/remark.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils.dart';

// Root-view tests for LoreScaffoldWidget: the widget is pumped with an
// injected LoreController built on the hand-written FakeLoreRepo, so no
// backend is real — AppConfig.forTesting carries no Firebase services and
// the repo is the fake. The injection seam is the `controller:` param (the
// widget does not dispose injected controllers). Platform-bound paths
// (FilePicker, desktop/web drop handlers) are deliberately not exercised:
// AppConfig.forTesting reports isDesktop=false/isWeb=false, so the bare
// Scaffold is built.
void main() {
  // AppConfig.instance is read unconditionally during build (platform flags,
  // drawer/logout closures). Assign the test singleton exactly once —
  // `static late final` tolerates a single assignment per isolate. The mock
  // auth keeps `AppConfig.isLoggedIn` (read during build) off the real
  // FirebaseAuth.instance singleton, which is un-initialised in tests.
  AppConfig.instance = AppConfig.forTesting();
  AppConfig.setMockServices(auth: FakeFirebaseAuth());

  late FakeLoreRepo repo;
  late LoreController controller;

  Future<void> pumpScaffold(final WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: LoreScaffoldWidget(controller: controller),
    ));
    await tester.pumpAndSettle();
  }

  setUp(() {
    repo = FakeLoreRepo();
    controller = LoreController(repo: repo);
  });

  tearDown(() => controller.dispose);

  group('LoreScaffoldWidget (root view)', () {
    testWidgets('initial render: app bar + search bar and the empty-state card',
        (final WidgetTester tester) async {
      await pumpScaffold(tester);

      // App chrome: title in the app bar, search field present.
      expect(find.text('Lore'), findsWidgets);
      expect(find.byTooltip('Search by hash or URL'), findsOneWidget);

      // artifact == null → the clear empty state renders (external
      // review 2026-12-20 §1.2) — the dummy conversation is gone.
      expect(find.text('Nothing open yet'), findsOneWidget);
      expect(find.text('Open the example'), findsOneWidget);
      expect(find.text('First!'), findsNothing);
    });

    testWidgets('the empty-state example button looks up the example hash',
        (final WidgetTester tester) async {
      await pumpScaffold(tester);
      await tester.tap(find.text('Open the example'));
      await tester.pumpAndSettle();
      // The fake repo knows nothing about the example hash: the
      // controller lands on the first-remark invitation for it — and
      // the lookup used the advertised example hash (peer review
      // 2026-12-20: pin the literal, not just the click).
      expect(repo.loadedMd5s, contains('4fa74482cf4a3c95ed11e18696a628ac'));
      expect(find.text('Be the first to tell this story'), findsOneWidget);
    });

    testWidgets('controller.select updates the title area and remarks list',
        (final WidgetTester tester) async {
      repo.remarksToReturn = [
        const Remark.simple(text: 'a great find', id: 'doc-1'),
        const Remark.simple(text: 'agreed', id: 'doc-2'),
      ];
      await pumpScaffold(tester);

      await controller.select('hello lore');
      await tester.pumpAndSettle();

      // FlexibleSpaceBar title shows the artifact name, subtitle its md5.
      expect(find.text('hello lore'), findsWidgets);
      // The artifact's remarks render in the thread.
      expect(find.text('a great find'), findsOneWidget);
      expect(find.text('agreed'), findsOneWidget);
      // Onboarding copy is gone once something is selected.
      expect(find.text('First!'), findsNothing);
    });

    testWidgets('a failed select shows the localized load-error SnackBar',
        (final WidgetTester tester) async {
      await pumpScaffold(tester);

      repo.throwOnSaveArtifact = StateError('db down');
      await controller.select('hello lore');
      await tester.pump(); // let the listener fire the SnackBar

      // LoreErrorKind.load → ARB errorLoading.
      expect(find.text('Could not load.'), findsOneWidget);
      // One SnackBar per errorSerial: no duplicate while it is on screen.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    testWidgets(
        'a failed favorite shows the save-error SnackBar '
        '(kind → ARB mapping)', (final WidgetTester tester) async {
      await pumpScaffold(tester);
      await controller.select(Artifact(path: 'known.txt', md5sum: 'deadbeef'));

      repo.throwOnAddToFavorites = StateError('nope');
      await controller.toggleFavorite();
      await tester.pump();
      // LoreErrorKind.save → ARB errorSaving.
      expect(find.text('Could not save. Please try again.'), findsOneWidget);
      // Remove the SnackBar deterministically (ScaffoldMessenger keeps a
      // pending dismiss timer otherwise) and let it settle away.
      ScaffoldMessenger.of(tester.element(find.byType(Scaffold)))
          .removeCurrentSnackBar();
      await tester.pumpAndSettle();
      expect(find.text('Could not save. Please try again.'), findsNothing);
    });

    testWidgets('a signed-out favorite tap shows the sign-in SnackBar',
        (final WidgetTester tester) async {
      // Anonymous repo: the tap must not be a silent no-op (WP-APP).
      repo = FakeLoreRepo(userId: null);
      controller.dispose();
      controller = LoreController(repo: repo);
      await pumpScaffold(tester);
      await controller.select(Artifact(path: 'known.txt', md5sum: 'deadbeef'));
      await tester.pumpAndSettle();

      await controller.toggleFavorite();
      await tester.pump(); // let the listener fire the SnackBar

      // LoreErrorKind.authRequired → ARB signInToFavorites.
      expect(
          find.text('Please sign in to favorite artifacts.'), findsOneWidget);
    });

    testWidgets(
        'an unknown-md5 search opens the first-remark invitation, no SnackBar',
        (final WidgetTester tester) async {
      await pumpScaffold(tester);

      await controller.select(
          '000102030405060708090a0b0c0d0e0f'); // valid md5 shape, repo miss
      await tester.pumpAndSettle();

      // Owner brief 2026-12-16: the dead-end "No artifact" notice is gone;
      // the invitation is the state (P1 regression pin).
      expect(find.text('No artifact with that hash was found.'), findsNothing);
      expect(find.text('Be the first to tell this story'), findsOneWidget);
      // The hash itself is shown so the visitor knows what they're minting.
      expect(find.text('000102030405060708090a0b0c0d0e0f'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      // The invitation replaces the body: no onboarding dummies either.
      expect(find.text('First!'), findsNothing);
    });

    testWidgets(
        'isCalculating shows the LinearProgressIndicator, and it '
        'disappears when the load finishes', (final WidgetTester tester) async {
      final gate = Completer<void>();
      repo.loadRemarksGate = gate.future;
      await pumpScaffold(tester);
      expect(find.byType(LinearProgressIndicator), findsNothing);

      final pending = controller.select('hello lore');
      await tester.pump(); // busy flag published

      expect(find.byType(LinearProgressIndicator), findsOneWidget);

      gate.complete();
      await pending;
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsNothing);
    });

    testWidgets('drawer shows the favorites empty state',
        (final WidgetTester tester) async {
      // Anonymous repo: no Gravatar fetch and the sign-in header path.
      repo = FakeLoreRepo(userId: null);
      controller.dispose();
      controller = LoreController(repo: repo);
      await pumpScaffold(tester);

      tester.state<ScaffoldState>(find.byType(Scaffold)).openDrawer();
      await tester.pumpAndSettle();

      expect(find.byType(Drawer), findsOneWidget);
      expect(find.text('No favorite artifacts yet.'), findsOneWidget);
    });

    testWidgets('privacy policy is reachable from the drawer',
        (final WidgetTester tester) async {
      // email: '' → placeholder avatar, no Gravatar network fetch.
      repo = FakeLoreRepo(email: '');
      controller.dispose();
      controller = LoreController(repo: repo);
      await pumpScaffold(tester);
      tester.state<ScaffoldState>(find.byType(Scaffold)).openDrawer();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Privacy Policy'));
      await tester.pumpAndSettle();

      // The policy screen replaced the scaffold on the same navigator…
      expect(find.byType(PrivacyPolicyScreen), findsOneWidget);
      // …and the load-bearing disclosure (remarks survive account deletion)
      // is rendered in plain text.
      expect(find.text('Privacy Policy'), findsOneWidget);
      expect(find.textContaining('remarks you posted are NOT deleted'),
          findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(PrivacyPolicyScreen), findsNothing);
    });
  });

  // Guests hold a silent ANONYMOUS session (AppConfig.ensureSignedIn) so they
  // can comment, but the drawer must not present them as signed-in users:
  // the account actions are for real accounts, and the server rejects
  // anonymous agent-token issuance anyway (owner report 2026-12-15).
  group('guest drawer (anonymous session)', () {
    Future<void> pumpGuestScaffold(final WidgetTester tester) async {
      repo = FakeLoreRepo(email: '');
      controller.dispose();
      controller = LoreController(repo: repo);
      AppConfig.setMockServices(
          auth: FakeFirebaseAuth(currentUser: FakeUser(anonymous: true)));
      addTearDown(() => AppConfig.setMockServices(auth: FakeFirebaseAuth()));
      await pumpScaffold(tester);
      tester.state<ScaffoldState>(find.byType(Scaffold)).openDrawer();
      await tester.pumpAndSettle();
    }

    testWidgets('header offers sign-in and account actions are disabled',
        (final WidgetTester tester) async {
      await pumpGuestScaffold(tester);

      // The header is the sign-in affordance, not an account email.
      expect(find.text('Sign in'), findsWidgets);

      // Logout / Agent tokens / Delete account render but are disabled — a
      // guest must not be able to trigger account management.
      for (final label in <String>[
        'Logout',
        'Agent tokens',
        'Delete account',
      ]) {
        final tile =
            tester.widget<ListTile>(find.widgetWithText(ListTile, label));
        expect(tile.enabled, isFalse, reason: '$label should be disabled');
      }
    });
  });

  // Account deletion, exercised through the real wiring: drawer item →
  // confirmation dialog → LoreController.deleteAccount (favorites via the
  // fake repo, then AppConfig.deleteUser through the mocked FirebaseAuth).
  group('account deletion (root view)', () {
    late FakeUser user;
    late List<String> callLog;

    /// Signs the AppConfig seam in: currentUser → [FakeUser] so
    /// AppConfig.isLoggedIn is true and user.delete() is observable.
    /// `email: ''` keeps the drawer header on the placeholder icon (no
    /// Gravatar network image in the test zone).
    Future<void> pumpSignedInScaffold(final WidgetTester tester) async {
      callLog = [];
      user = FakeUser(callLog: callLog);
      repo = FakeLoreRepo(email: '', callLog: callLog);
      controller.dispose();
      controller = LoreController(repo: repo);
      AppConfig.setMockServices(auth: FakeFirebaseAuth(currentUser: user));
      addTearDown(() => AppConfig.setMockServices(auth: FakeFirebaseAuth()));
      await pumpScaffold(tester);
      tester.state<ScaffoldState>(find.byType(Scaffold)).openDrawer();
      await tester.pumpAndSettle();
    }

    testWidgets('cancel in the dialog gates the destructive action',
        (final WidgetTester tester) async {
      await pumpSignedInScaffold(tester);

      await tester.tap(find.text('Delete account'));
      await tester.pumpAndSettle();

      // The consequence-stating dialog is up before anything happens.
      expect(find.text('Delete your account?'), findsOneWidget);
      expect(
          find.textContaining(
              'they remain permanently, attributed to your account'),
          findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(repo.deleteUserFavoritesCalls, 0);
      expect(user.deleteCalls, 0);
    });

    testWidgets('confirming deletes favorites then the auth user',
        (final WidgetTester tester) async {
      await pumpSignedInScaffold(tester);

      await tester.tap(find.text('Delete account'));
      await tester.pumpAndSettle();
      // The confirm button shares its label with the (now-popped) drawer
      // item; the drawer is gone so the dialog owns the text.
      await tester.tap(find.text('Delete account'));
      await tester.pumpAndSettle();

      expect(repo.deleteUserFavoritesCalls, 1);
      expect(user.deleteCalls, 1);
      expect(callLog, ['repo.deleteUserFavorites', 'auth.delete']);
      expect(find.text('Your account has been deleted.'), findsOneWidget);

      // Let the success SnackBar time out so no pending timer leaks.
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
    });

    testWidgets(
        'requires-recent-login surfaces the localized re-sign-in '
        'guidance', (final WidgetTester tester) async {
      callLog = [];
      user = FakeUser(
        callLog: callLog,
        deleteError: FirebaseAuthException(
          code: 'requires-recent-login',
          message: 'This operation is sensitive and requires recent '
              'authentication.',
        ),
      );
      repo = FakeLoreRepo(email: '', callLog: callLog);
      controller.dispose();
      controller = LoreController(repo: repo);
      AppConfig.setMockServices(auth: FakeFirebaseAuth(currentUser: user));
      addTearDown(() => AppConfig.setMockServices(auth: FakeFirebaseAuth()));
      await pumpScaffold(tester);
      tester.state<ScaffoldState>(find.byType(Scaffold)).openDrawer();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Delete account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete account'));
      await tester.pumpAndSettle();

      expect(
          find.text('For security, deleting your account requires a recent '
              'sign-in. Please sign out, sign back in, and try again.'),
          findsOneWidget);
      // Favorites work was already done; the retry after re-sign-in is safe.
      expect(repo.deleteUserFavoritesCalls, 1);

      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
    });
  });
}
