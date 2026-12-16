import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lore/agent_tokens_screen.dart';
import 'package:lore/app_config.dart';
import 'package:lore/lore_app.dart';
import 'package:lore/l10n/app_localizations.dart';

import 'test_utils.dart';

/// Regression guard for the Agent Tokens screen's app-bar title (owner
/// report 2026-12-15: the title rendered dark-on-primary instead of the
/// app's white on-primary convention). The screen is pumped with the app's
/// REAL light theme so the assertion is against the actual palette.
void main() {
  testWidgets(
      'app-bar title uses the primary (white) text style, not the default',
      (final WidgetTester tester) async {
    // Signed in with a fake user so the screen's _load() runs. FakeUser's
    // getIdToken is unstubbed and throws, which the screen catches — so no
    // network call and no pending timer; the app bar still renders, which
    // is all this test asserts. (A signed-out pump would setState
    // synchronously inside initState, which is not safe to assert on.)
    AppConfig.setMockServices(
        auth: FakeFirebaseAuth(currentUser: FakeUser()));
    addTearDown(() => AppConfig.setMockServices(auth: FakeFirebaseAuth()));

    await tester.pumpWidget(MaterialApp(
      theme: LoreApp.buildLightTheme(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const AgentTokensScreen(),
    ));
    await tester.pumpAndSettle();

    // The title carries an explicit style drawn from the primary text
    // theme — not the AppBar's default (dark) title style.
    final title = tester.widget<Text>(
      find.descendant(of: find.byType(AppBar), matching: find.byType(Text)),
    );
    final convention = LoreApp.buildLightTheme()
        .primaryTextTheme
        .titleLarge!
        .color;

    expect(convention, Colors.white, reason: 'on-primary convention is white');
    expect(title.style, isNotNull, reason: 'title must set an explicit style');
    expect(title.style!.color, convention);
  });

  testWidgets('the create form explains Name vs Slug',
      (final WidgetTester tester) async {
    AppConfig.setMockServices(
        auth: FakeFirebaseAuth(currentUser: FakeUser()));
    addTearDown(() => AppConfig.setMockServices(auth: FakeFirebaseAuth()));

    await tester.pumpWidget(MaterialApp(
      theme: LoreApp.buildLightTheme(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const AgentTokensScreen(),
    ));
    await tester.pumpAndSettle();

    // Owner report 2026-12-16: nothing explained what the two fields do.
    expect(find.textContaining('human-friendly label'), findsOneWidget);
    expect(find.textContaining('agent:<slug>'), findsOneWidget);
    expect(find.textContaining('can never be reused'), findsOneWidget);
  });
}