import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:lore/app_config.dart';
import 'package:lore/deployment_gate.dart';
import 'package:lore/dev_lock_screen.dart';
import 'package:lore/lore_app.dart';
import 'package:lore/lore_controller.dart';
import 'package:lore/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils.dart';

/// Dev-only lock screen: the full-app front door for locked deployments.
/// Tests cover the three states (signed out/anon → sign-in button; wrong
/// account → denial + logout; allowlisted → app renders) and the scaffold
/// wiring that swaps the app for the screen.
class _FakeUser implements User {
  _FakeUser({required this.uid, this.isAnonymous = false});

  @override
  final String uid;

  @override
  final bool isAnonymous;

  /// The controller's auth-event debugPrint reads email.
  @override
  String? get email => null;

  @override
  dynamic noSuchMethod(final Invocation invocation) =>
      throw UnimplementedError('_FakeUser: $invocation not stubbed');
}

const DeploymentGate kLocked =
    DeploymentGate(locked: true, allowlistUids: <String>{'alice'});
const DeploymentGate kUnlocked =
    DeploymentGate(locked: false, allowlistUids: <String>{});

void main() {
  AppConfig.instance = AppConfig.forTesting();
  AppConfig.setMockServices(auth: FakeFirebaseAuth());

  Future<void> pumpLock(
    final WidgetTester tester, {
    required final User? user,
    final Future<void> Function()? onSignIn,
    final Future<void> Function()? onSignOut,
  }) async {
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: DevLockScreen(
        gate: kLocked,
        user: user,
        onSignIn: onSignIn,
        onSignOut: onSignOut,
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('signed-out visitor sees the Google sign-in button',
      (final WidgetTester tester) async {
    var signInCalls = 0;
    await pumpLock(tester, user: null, onSignIn: () async => signInCalls++);

    expect(find.text('Private development environment'), findsOneWidget);
    expect(find.text('Sign in with Google'), findsOneWidget);
    // No logout offered to someone who is not signed in.
    expect(find.text('Logout'), findsNothing);

    await tester.tap(find.text('Sign in with Google'));
    await tester.pumpAndSettle();
    expect(signInCalls, 1);
  });

  testWidgets('the silent anonymous guest also sees the sign-in button',
      (final WidgetTester tester) async {
    await pumpLock(tester, user: _FakeUser(uid: 'anon-1', isAnonymous: true));
    expect(find.text('Sign in with Google'), findsOneWidget);
    expect(find.text('Logout'), findsNothing);
  });

  testWidgets('a signed-in non-allowlisted account is told so, with logout',
      (final WidgetTester tester) async {
    var signOutCalls = 0;
    await pumpLock(tester,
        user: _FakeUser(uid: 'bob'), onSignOut: () async => signOutCalls++);

    expect(find.text('Private development environment'), findsOneWidget);
    expect(
        find.text(
            "The signed-in account is not on this deployment's allowlist."),
        findsOneWidget);
    expect(find.text('Sign in with Google'), findsNothing);

    await tester.tap(find.text('Logout'));
    await tester.pumpAndSettle();
    expect(signOutCalls, 1);
  });

  testWidgets('a failed sign-in stays on the screen with a retry hint',
      (final WidgetTester tester) async {
    await pumpLock(tester,
        user: null, onSignIn: () async => throw Exception('popup closed'));
    await tester.tap(find.text('Sign in with Google'));
    await tester.pumpAndSettle();
    expect(find.text('Sign-in failed. Please try again.'), findsOneWidget);
    // Still on the lock screen, button re-enabled for a retry.
    expect(find.text('Sign in with Google'), findsOneWidget);
  });

  group('scaffold wiring', () {
    late FakeLoreRepo repo;

    setUp(() => repo = FakeLoreRepo());

    Future<void> pumpScaffold(final WidgetTester tester,
        final LoreController controller, final DeploymentGate? gate) async {
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: LoreScaffoldWidget(controller: controller, gate: gate),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('locked + signed out: the app is replaced by the lock screen',
        (final WidgetTester tester) async {
      final controller = LoreController(repo: repo);
      addTearDown(controller.dispose);
      await pumpScaffold(tester, controller, kLocked);
      expect(find.text('Private development environment'), findsOneWidget);
      expect(find.byTooltip('Search by hash or URL'), findsNothing);
    });

    testWidgets('locked + allowlisted session: the normal app renders',
        (final WidgetTester tester) async {
      final controller = LoreController(
        repo: repo,
        authStateChanges: Stream.value(_FakeUser(uid: 'alice')),
      );
      addTearDown(controller.dispose);
      await pumpScaffold(tester, controller, kLocked);
      expect(find.text('Private development environment'), findsNothing);
      expect(find.byTooltip('Search by hash or URL'), findsOneWidget);
    });

    testWidgets('unlocked gate: behavior is untouched',
        (final WidgetTester tester) async {
      final controller = LoreController(repo: repo);
      addTearDown(controller.dispose);
      await pumpScaffold(tester, controller, kUnlocked);
      expect(find.byTooltip('Search by hash or URL'), findsOneWidget);
      expect(find.text('Private development environment'), findsNothing);
    });

    testWidgets('no gate (null): behavior is untouched',
        (final WidgetTester tester) async {
      final controller = LoreController(repo: repo);
      addTearDown(controller.dispose);
      await pumpScaffold(tester, controller, null);
      expect(find.byTooltip('Search by hash or URL'), findsOneWidget);
    });
  });
}
