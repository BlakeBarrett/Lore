import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lore/app_config.dart';
import 'package:lore/auth_widget.dart';
import 'package:lore/l10n/app_localizations.dart';
import 'package:lore/privacy_policy_screen.dart';
import 'package:mockito/mockito.dart';

import 'firebase_auth_test.mocks.dart';

/// Widget tests for the single-button Google sign-in screen. The backend is
/// always injected ([AuthWidget.onSignInWithGoogle]) or mocked through the
/// [AppConfig.setMockServices] seam (for [AuthWidget.showFirebaseAuthWidget])
/// — no Firebase init, no popup, no network.
void main() {
  Widget localized(final Widget child) => MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: child,
      );

  /// Host with a button that pushes [AuthWidget] on a real route, so the
  /// widget's success-path `Navigator.pop` has something to pop.
  Widget hosted(final Future<void> Function() onSignInWithGoogle) =>
      localized(Scaffold(
        body: Builder(
          builder: (final BuildContext context) => TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (final _) => Scaffold(
                  body: AuthWidget(onSignInWithGoogle: onSignInWithGoogle)),
            )),
            child: const Text('open-auth'),
          ),
        ),
      ));

  Future<void> openHosted(
    final WidgetTester tester,
    final Future<void> Function() onSignInWithGoogle,
  ) async {
    await tester.pumpWidget(hosted(onSignInWithGoogle));
    await tester.tap(find.text('open-auth'));
    await tester.pumpAndSettle();
  }

  group('AuthWidget (Google Sign-In)', () {
    testWidgets('renders exactly one localized Google sign-in button',
        (final tester) async {
      await tester.pumpWidget(localized(
          Scaffold(body: AuthWidget(onSignInWithGoogle: () async {}))));

      expect(find.text('Sign in with Google'), findsOneWidget);
      expect(find.byType(FilledButton), findsOneWidget);
      // The email-link stage machinery is gone entirely.
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets('the button is the autofocus target when the route opens',
        (final tester) async {
      await openHosted(tester, () async {});

      // The button's own Focus node is the nearest Focus ancestor of its
      // label — that node must hold focus (WCAG 2.4.3).
      final buttonFocusNode =
          Focus.maybeOf(tester.element(find.text('Sign in with Google')));
      expect(buttonFocusNode, isNotNull);
      expect(buttonFocusNode!.hasFocus, isTrue);
    });

    testWidgets('a successful sign-in calls the callback and closes the screen',
        (final tester) async {
      var calls = 0;
      await openHosted(tester, () async {
        calls++;
      });

      await tester.tap(find.text('Sign in with Google'));
      await tester.pumpAndSettle();

      expect(calls, 1);
      expect(find.byType(AuthWidget), findsNothing);
    });

    testWidgets(
        'while the popup is pending the button shows busy and is disabled',
        (final tester) async {
      final gate = Completer<void>();
      var calls = 0;
      await openHosted(tester, () {
        calls++;
        return gate.future;
      });

      await tester.tap(find.text('Sign in with Google'));
      await tester.pump();

      expect(find.text('Signing in...'), findsOneWidget);
      expect(find.text('Sign in with Google'), findsNothing);
      expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
          isNull);
      // A second tap while busy must not start a second popup.
      await tester.tap(find.text('Signing in...'), warnIfMissed: false);
      await tester.pump();
      expect(calls, 1);

      gate.complete();
      await tester.pumpAndSettle();
      expect(find.byType(AuthWidget), findsNothing); // success → closed
    });

    testWidgets(
        'a failed sign-in keeps the user signed out, retryable, '
        'with a localized error SnackBar', (final tester) async {
      var calls = 0;
      await openHosted(tester, () async {
        calls++;
        throw FirebaseAuthException(
            code: 'popup-closed-by-user', message: 'popup closed');
      });

      await tester.tap(find.text('Sign in with Google'));
      await tester.pumpAndSettle();

      expect(find.text('Sign-in failed. Please try again.'), findsOneWidget);
      // Still on the sign-in screen with the button re-enabled for a retry.
      expect(find.byType(AuthWidget), findsOneWidget);
      expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
          isNotNull);

      await tester.tap(find.text('Sign in with Google'));
      await tester.pumpAndSettle();
      expect(calls, 2);
    });

    testWidgets(
        'links to the privacy policy (readable before any Google '
        'account is shared)', (final tester) async {
      await tester.pumpWidget(localized(
          Scaffold(body: AuthWidget(onSignInWithGoogle: () async {}))));

      expect(find.text('Privacy Policy'), findsOneWidget);

      await tester.tap(find.text('Privacy Policy'));
      await tester.pumpAndSettle();

      expect(find.byType(PrivacyPolicyScreen), findsOneWidget);
      expect(find.textContaining('Last updated:'), findsOneWidget);
    });
  });

  group('showFirebaseAuthWidget (production wiring)', () {
    late MockFirebaseAuth auth;
    late MockUserCredential userCredential;

    setUp(() {
      auth = MockFirebaseAuth();
      userCredential = MockUserCredential();
      AppConfig.setMockServices(auth: auth);
    });

    tearDown(() => AppConfig.clearMockServices());

    Future<void> open(final WidgetTester tester) async {
      await tester.pumpWidget(localized(Scaffold(
        body: Builder(
          builder: (final BuildContext context) => TextButton(
            onPressed: () => AuthWidget.showFirebaseAuthWidget(context),
            child: const Text('open-auth'),
          ),
        ),
      )));
      await tester.tap(find.text('open-auth'));
      await tester.pumpAndSettle();
    }

    testWidgets('opens the Google sign-in route', (final tester) async {
      await open(tester);

      expect(find.byType(AuthWidget), findsOneWidget);
      expect(find.text('Sign in with Google'), findsOneWidget);
      expect(find.text('Authenticate'), findsOneWidget); // route title
    });

    testWidgets(
        'tapping the button calls FirebaseAuth.signInWithPopup with a '
        'Google provider and closes the route on success',
        (final tester) async {
      when(auth.signInWithPopup(any))
          .thenAnswer((final _) async => userCredential);
      await open(tester);

      await tester.tap(find.text('Sign in with Google'));
      await tester.pumpAndSettle();

      final provider = verify(auth.signInWithPopup(captureAny)).captured.single
          as AuthProvider;
      expect(provider, isA<GoogleAuthProvider>());
      expect(find.byType(AuthWidget), findsNothing);
    });

    testWidgets('a popup failure shows the SnackBar and keeps the route open',
        (final tester) async {
      when(auth.signInWithPopup(any)).thenThrow(FirebaseAuthException(
          code: 'account-exists-with-different-credential',
          message: 'conflict'));
      await open(tester);

      await tester.tap(find.text('Sign in with Google'));
      await tester.pumpAndSettle();

      expect(find.text('Sign-in failed. Please try again.'), findsOneWidget);
      expect(find.byType(AuthWidget), findsOneWidget);
    });
  });
}
