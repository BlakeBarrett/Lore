import 'dart:async';

import 'package:lore/remark.dart';
import 'package:lore/remark_entry_widget.dart';
import 'package:lore/remark_list_widget.dart';
import 'package:flutter/material.dart';
import 'package:lore/l10n/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';

import 'test_utils.dart';

void main() {
  group('RemarkList', () {
    testWidgets('renders correctly', (final WidgetTester tester) async {
      // Build the RemarkList in a testable widget.
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              RemarkList(
                remarks: const <Remark>[],
                userId: 'user-id',
                onDeleteRemark: (final _) {},
              ),
            ],
          ),
        ),
      ));

      // Verify that the RemarkList is rendered.
      expect(find.byType(RemarkList), findsOneWidget);
    });

    testWidgets('shows the localized no-remarks empty state',
        (final WidgetTester tester) async {
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              RemarkList(
                remarks: const <Remark>[],
                userId: 'user-id',
                onDeleteRemark: (final _) {},
                emptyMessage: 'No remarks yet.',
              ),
            ],
          ),
        ),
      ));

      expect(find.text('No remarks yet.'), findsOneWidget);
    });

    testWidgets('localizes the onboarding dummy conversation',
        (final WidgetTester tester) async {
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (final context) {
              final remarks =
                  localizedOnboardingRemarks(AppLocalizations.of(context)!);
              expect(remarks.length, Remark.dummyData.length);
              expect(remarks.first.text, 'First!');
              expect(remarks[3].text, contains('Drop a file'));
              return const SizedBox.shrink();
            },
          ),
        ),
      ));
    });

    testWidgets('deletion is irreversible: menu asks for confirmation first',
        (final WidgetTester tester) async {
      final Remark own = Remark('mine', 'me', DateTime.utc(2026), 'doc-1');
      int deleteCalls = 0;

      Future<void> pumpList(final WidgetTester tester) async {
        await tester.pumpWidget(MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                RemarkList(
                  remarks: <Remark>[own],
                  userId: 'me',
                  onDeleteRemark: (final _) => deleteCalls++,
                ),
              ],
            ),
          ),
        ));
      }

      Future<void> openMenuAndPickDelete(final WidgetTester tester) async {
        await tester.tap(find.byType(PopupMenuButton<String>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
      }

      await pumpList(tester);

      // Choose 'Delete' in the menu: the confirm dialog appears, nothing is
      // deleted yet.
      await openMenuAndPickDelete(tester);
      expect(find.text('Delete remark?'), findsOneWidget);
      expect(deleteCalls, 0);

      // Cancel dismisses without deleting.
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Delete remark?'), findsNothing);
      expect(deleteCalls, 0);

      // Confirming performs the deletion.
      await openMenuAndPickDelete(tester);
      await tester.tap(find.widgetWithText(TextButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Delete remark?'), findsNothing);
      expect(deleteCalls, 1);
    });

    testWidgets('delete menu button exposes a tooltip label (WCAG 4.1.2)',
        (final WidgetTester tester) async {
      final Remark own = Remark('mine', 'me', DateTime.utc(2026), 'doc-1');

      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              RemarkList(
                remarks: <Remark>[own],
                userId: 'me',
                onDeleteRemark: (final _) {},
              ),
            ],
          ),
        ),
      ));

      final PopupMenuButton<String> menu =
          tester.widget<PopupMenuButton<String>>(
              find.byType(PopupMenuButton<String>));
      // The icon-only menu button carries the required accessible tooltip.
      expect(menu.tooltip, 'Delete remark');
    });

    group('CommentInputArea', () {
      Future<void> pumpEntry(
        final WidgetTester tester,
        final RemarkEntryWidget widget,
      ) =>
          tester.pumpWidget(MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: widget),
          ));

      testWidgets('CommentInputArea calls onSubmitted with correct value',
          (final WidgetTester tester) async {
        String testValue = '';
        Future<bool> onSubmitted(final String value) async {
          testValue = value;
          return true;
        }

        await pumpEntry(tester, RemarkEntryWidget(onSubmitted: onSubmitted));

        // Enter text into the CommentInputArea.
        await tester.enterText(find.byType(TextField), 'Test remark');

        // Submit the remark.
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();

        // Verify that onSubmitted was called with the correct value, and a
        // successful save clears the field.
        expect(testValue, 'Test remark');
        expect(
            tester.widget<TextField>(find.byType(TextField)).controller?.text,
            isEmpty);
      });

      testWidgets('a failed save keeps the draft text',
          (final WidgetTester tester) async {
        final List<String> submitted = [];
        Future<bool> onSubmitted(final String value) async {
          submitted.add(value);
          return false; // backend rejected the remark
        }

        await pumpEntry(tester, RemarkEntryWidget(onSubmitted: onSubmitted));
        await tester.enterText(find.byType(TextField), 'My draft');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();

        expect(submitted, ['My draft']);
        // Regression: the old code cleared the field before the save
        // resolved, so a failure silently destroyed the user's text.
        expect(
            tester.widget<TextField>(find.byType(TextField)).controller?.text,
            'My draft');
      });

      testWidgets('submits are blocked while a save is in flight',
          (final WidgetTester tester) async {
        final List<String> submitted = [];
        final gate = Completer<bool>();
        Future<bool> onSubmitted(final String value) async {
          submitted.add(value);
          return gate.future;
        }

        await pumpEntry(tester, RemarkEntryWidget(onSubmitted: onSubmitted));
        await tester.enterText(find.byType(TextField), 'Once only');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump(); // submit accepted, save in flight

        // A second submit while in flight must be ignored.
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        expect(submitted, ['Once only']);

        gate.complete(true);
        await tester.pumpAndSettle();
        expect(submitted, ['Once only']);
        expect(
            tester.widget<TextField>(find.byType(TextField)).controller?.text,
            isEmpty);
      });

      testWidgets(
          'CommentInputArea calls onLogin when tapped and enabled is false',
          (final WidgetTester tester) async {
        final MockFunction onLogin = MockFunction();

        await pumpEntry(
          tester,
          RemarkEntryWidget(
            enabled: false, // CommentInputArea is disabled
            onLogin: onLogin.call,
            onSubmitted: (final _) async => true,
          ),
        );

        // Tap the CommentInputArea.
        await tester.tap(find.byType(TextField));

        // Verify that the onLogin function is called.
        verify(onLogin()).called(1);
      });
    });
  });
}
