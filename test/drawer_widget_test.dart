import 'dart:io';
import 'dart:typed_data';

import 'package:lore/drawer_widget.dart';
import 'package:flutter/material.dart';
import 'package:lore/l10n/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:nock/nock.dart';

import 'test_utils.dart';

void main() {
  final Uint8List imageBytes =
      File('assets/Lore_app_icon.png').readAsBytesSync();

  void setupAvatarMockRequest() => nock('https://www.gravatar.com')
      .get('/avatar/55502f40dc8b7c769880b10874abc9d0?s=100')
      .reply(200, imageBytes);

  setUpAll(nock.init);

  setUp(() {
    nock.cleanAll();
    setupAvatarMockRequest();
  });

  tearDown(nock.cleanAll);

  group('DrawerViewWidget', () {
    testWidgets(
        'DrawerViewWidget shows correct email and calls functions correctly',
        (final WidgetTester tester) async {
      final MockFunction onLogout = MockFunction();
      const String testEmail = 'test@example.com';

      // Build the DrawerViewWidget in a testable widget.
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: DrawerWidget(
            userEmail: testEmail,
            authenticated: true,
            favorites: const [],
            onLogout: onLogout.call,
            onShowAuthWidget: MockFunction().call,
            onShowArtifact: (final _) => MockFunction().call,
            onShowPrivacyPolicy: MockFunction().call,
            onShowAgentTokens: MockFunction().call,
            onRequestDeleteAccount: MockFunction().call,
          ),
        ),
      ));

      // Find the email widget.
      final emailFinder = find.text(testEmail);

      // Verify that the email is found.
      expect(emailFinder, findsOneWidget);

      // Tap the Logout list tile and verify onLogout is called.
      await tester.tap(find.text('Logout'));
      verify(onLogout()).called(1);
    });
    testWidgets(
        'DrawerViewWidget shows AuthWidget when header is tapped and user is not authenticated',
        (final WidgetTester tester) async {
      final MockFunction onShowAuthWidget = MockFunction();
      const String testEmail = 'test@example.com';

      // Build the DrawerViewWidget in a testable widget.
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: DrawerWidget(
            userEmail: testEmail,
            authenticated: false, // User is not authenticated
            favorites: const [],
            onShowAuthWidget: onShowAuthWidget.call, // Mocked function
            onLogout: MockFunction().call,
            onShowArtifact: (final _) => MockFunction().call,
            onShowPrivacyPolicy: MockFunction().call,
            onShowAgentTokens: MockFunction().call,
            onRequestDeleteAccount: MockFunction().call,
          ),
        ),
      ));

      // Tap the header.
      await tester.tap(find.byType(DrawerHeader));

      // Verify that the onShowAuthWidget function is called.
      verify(onShowAuthWidget()).called(1);
    });
    testWidgets(
        'DrawerViewWidget does not show AuthWidget when header is tapped and user is authenticated',
        (final WidgetTester tester) async {
      final MockFunction onShowAuthWidget = MockFunction();
      const String testEmail = 'test@example.com';

      // Build the DrawerViewWidget in a testable widget.
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: DrawerWidget(
            userEmail: testEmail,
            authenticated: true, // User is authenticated
            favorites: const [],
            onLogout: MockFunction().call,
            onShowAuthWidget: onShowAuthWidget.call, // Mocked function
            onShowArtifact: (final _) => MockFunction().call,
            onShowPrivacyPolicy: MockFunction().call,
            onShowAgentTokens: MockFunction().call,
            onRequestDeleteAccount: MockFunction().call,
          ),
        ),
      ));

      // Tap the header.
      await tester.tap(find.byType(DrawerHeader));

      // Verify that onShowAuthWidget function is not called.
      verifyNever(onShowAuthWidget());
    });

    testWidgets(
        'unauthenticated header is announced as a labelled Sign in button '
        'and favorites-empty state is visible',
        (final WidgetTester tester) async {
      final SemanticsHandle semantics = tester.ensureSemantics();
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: DrawerWidget(
            userEmail: '',
            authenticated: false,
            favorites: const [],
            onShowAuthWidget: MockFunction().call,
            onLogout: MockFunction().call,
            onShowArtifact: (final _) => MockFunction().call,
            onShowPrivacyPolicy: MockFunction().call,
            onShowAgentTokens: MockFunction().call,
            onRequestDeleteAccount: MockFunction().call,
          ),
        ),
      ));

      // WCAG 4.1.2: sign-in control has an accessible name.
      expect(find.bySemanticsLabel('Sign in'), findsWidgets);
      // Empty state instead of a silent blank list.
      expect(find.text('No favorite artifacts yet.'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets(
        'privacy policy item is present signed-out and invokes '
        'its callback (policy is readable before signing in)',
        (final WidgetTester tester) async {
      final MockFunction onShowPrivacyPolicy = MockFunction();
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: DrawerWidget(
            userEmail: '',
            authenticated: false,
            favorites: const [],
            onShowAuthWidget: MockFunction().call,
            onLogout: MockFunction().call,
            onShowArtifact: (final _) => MockFunction().call,
            onShowPrivacyPolicy: onShowPrivacyPolicy.call,
            onShowAgentTokens: MockFunction().call,
            onRequestDeleteAccount: MockFunction().call,
          ),
        ),
      ));

      await tester.tap(find.text('Privacy Policy'));
      verify(onShowPrivacyPolicy()).called(1);
    });

    testWidgets(
        'delete account item is enabled and invokes its callback '
        'while authenticated', (final WidgetTester tester) async {
      final MockFunction onRequestDeleteAccount = MockFunction();
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: DrawerWidget(
            userEmail: '',
            authenticated: true,
            favorites: const [],
            onShowAuthWidget: MockFunction().call,
            onLogout: MockFunction().call,
            onShowArtifact: (final _) => MockFunction().call,
            onShowPrivacyPolicy: MockFunction().call,
            onShowAgentTokens: MockFunction().call,
            onRequestDeleteAccount: onRequestDeleteAccount.call,
          ),
        ),
      ));

      await tester.tap(find.text('Delete account'));
      verify(onRequestDeleteAccount()).called(1);
    });

    testWidgets(
        'delete account item is disabled while signed out '
        '(tapping does not start the flow)', (final WidgetTester tester) async {
      final MockFunction onRequestDeleteAccount = MockFunction();
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: DrawerWidget(
            userEmail: '',
            authenticated: false,
            favorites: const [],
            onShowAuthWidget: MockFunction().call,
            onLogout: MockFunction().call,
            onShowArtifact: (final _) => MockFunction().call,
            onShowPrivacyPolicy: MockFunction().call,
            onShowAgentTokens: MockFunction().call,
            onRequestDeleteAccount: onRequestDeleteAccount.call,
          ),
        ),
      ));

      // The item is visible but inert while signed out.
      expect(find.text('Delete account'), findsOneWidget);
      await tester.tap(find.text('Delete account'), warnIfMissed: false);
      await tester.pumpAndSettle();
      verifyZeroInteractions(onRequestDeleteAccount);
    });
  });

  // Owner decision 2026-12-13: sign-in is Google-only, so the drawer avatar
  // is the Google account photo; Gravatar (email-derived) and the generic
  // icon are fallbacks, in that order.
  group('drawer avatar (Google photo first)', () {
    const String googlePhoto =
        'https://lh3.googleusercontent.com/a/test-avatar';
    // Distinct from googlePhoto on purpose: the success test caches a 200
    // for that URL in the shared image cache, and a cache hit would skip
    // the network entirely (no error, no fallback).
    const String brokenPhoto =
        'https://lh3.googleusercontent.com/a/broken-avatar';
    const String gravatarUrl = 'https://www.gravatar.com/avatar/'
        '55502f40dc8b7c769880b10874abc9d0?s=100'; // md5(test@example.com)

    Iterable<String> networkImageUrls(final WidgetTester tester) => tester
        .widgetList<Image>(find.byType(Image))
        .map((final Image img) =>
            img.image is NetworkImage ? (img.image as NetworkImage).url : null)
        .whereType<String>();

    Future<void> pumpDrawer(final WidgetTester tester,
        {final String email = 'test@example.com',
        final String photo = ''}) async {
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: DrawerWidget(
            userEmail: email,
            userPhotoUrl: photo,
            authenticated: true,
            favorites: const [],
            onLogout: MockFunction().call,
            onShowAuthWidget: MockFunction().call,
            onShowArtifact: (final _) => MockFunction().call,
            onShowPrivacyPolicy: MockFunction().call,
            onShowAgentTokens: MockFunction().call,
            onRequestDeleteAccount: MockFunction().call,
          ),
        ),
      ));
    }

    testWidgets('Google photo is used when present (no Gravatar fetch)',
        (final WidgetTester tester) async {
      nock('https://lh3.googleusercontent.com')
          .get('/a/test-avatar')
          .reply(200, imageBytes);
      await pumpDrawer(tester, photo: googlePhoto);
      await tester.pump();
      expect(networkImageUrls(tester), contains(googlePhoto));
      expect(
          networkImageUrls(tester)
              .any((final String u) => u.contains('gravatar.com')),
          isFalse);
    });

    testWidgets('without a photo, the email-derived Gravatar is used',
        (final WidgetTester tester) async {
      await pumpDrawer(tester);
      await tester.pump();
      expect(networkImageUrls(tester), contains(gravatarUrl));
    });

    testWidgets('a failed Google photo falls back to Gravatar',
        (final WidgetTester tester) async {
      nock('https://lh3.googleusercontent.com')
          .get('/a/broken-avatar')
          .reply(500, '');
      await pumpDrawer(tester, photo: brokenPhoto);
      await tester.pumpAndSettle();
      expect(networkImageUrls(tester), contains(gravatarUrl));
    });

    testWidgets('no photo and no email: generic account icon',
        (final WidgetTester tester) async {
      await pumpDrawer(tester, email: '', photo: '');
      expect(find.byIcon(Icons.account_circle), findsOneWidget);
      expect(networkImageUrls(tester), isEmpty);
    });
  });
}
