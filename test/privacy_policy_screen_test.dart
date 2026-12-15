import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lore/l10n/app_localizations.dart';
import 'package:lore/privacy_policy_screen.dart';

/// The in-app privacy policy screen (SPA route — see the file header in
/// lib/privacy_policy_screen.dart for why it is not a hosting path).
void main() {
  Future<void> openPolicy(final WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (final BuildContext context) => Scaffold(
          body: TextButton(
            onPressed: () => PrivacyPolicyScreen.show(context),
            child: const Text('open-policy'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open-policy'));
    await tester.pumpAndSettle();
  }

  group('PrivacyPolicyScreen', () {
    testWidgets('renders the title, effective date, and every section',
        (final WidgetTester tester) async {
      await openPolicy(tester);

      expect(find.byType(PrivacyPolicyScreen), findsOneWidget);
      expect(find.text('Privacy Policy'), findsOneWidget);
      expect(find.textContaining('Last updated:'), findsOneWidget);

      for (final heading in [
        'What we collect',
        'Why we collect it',
        'Where your data is stored',
        'Signing in with Google',
        'How long we keep it',
        'No ads, no third-party analytics',
        'Security',
        'Contact',
      ]) {
        expect(find.text(heading), findsOneWidget, reason: heading);
      }

      // Scroll to the bottom: the contact section must be reachable.
      for (var i = 0;
          i < 10 &&
              find.textContaining('[OWNER CONTACT EMAIL').evaluate().isEmpty;
          i++) {
        await tester.drag(
            find.byType(SingleChildScrollView), const Offset(0, -400));
        await tester.pumpAndSettle();
      }
      expect(find.textContaining('[OWNER CONTACT EMAIL'), findsOneWidget);
    });

    testWidgets(
        'discloses that remarks are un-editable, author-deletable, and '
        'survive account deletion', (final WidgetTester tester) async {
      await openPolicy(tester);

      for (var i = 0;
          i < 10 &&
              find
                  .textContaining('Remarks:')
                  .evaluate()
                  .isEmpty;
          i++) {
        await tester.drag(
            find.byType(SingleChildScrollView), const Offset(0, -400));
        await tester.pumpAndSettle();
      }
      // Both halves of the retention disclosure (policy 2026-12-12): remarks
      // are never editable but the author may delete their own, and account
      // deletion keeps remarks.
      expect(
          find.textContaining('a remark can never be edited. You may delete '
              'your own remarks at any time; nobody else can.'),
          findsOneWidget);
      expect(
          find.textContaining(
              'remarks you posted are NOT deleted with it — they remain '
              'publicly visible, attributed to your account\'s user ID'),
          findsOneWidget);
    });

    testWidgets('the screen is pushed and popped as an SPA route',
        (final WidgetTester tester) async {
      await openPolicy(tester);
      expect(find.byType(PrivacyPolicyScreen), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(PrivacyPolicyScreen), findsNothing);
      expect(find.text('open-policy'), findsOneWidget);
    });
  });
}
