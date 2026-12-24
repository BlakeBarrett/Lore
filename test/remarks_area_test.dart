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
      await tester.pumpWidget(const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              RemarkList(
                remarks: <Remark>[],
                userId: 'user-id',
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
      await tester.pumpWidget(const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              RemarkList(
                remarks: <Remark>[],
                userId: 'user-id',
                emptyMessage: 'No remarks yet.',
              ),
            ],
          ),
        ),
      ));

      expect(find.text('No remarks yet.'), findsOneWidget);
    });

    testWidgets(
        'labels every remark as a contributor claim with visible attribution',
        (final WidgetTester tester) async {
      await tester.pumpWidget(const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              RemarkList(
                remarks: [Remark('A real note', 'alice123', null)],
                userId: 'me',
              ),
            ],
          ),
        ),
      ));
      // Owner decision 2026-12-21: remarks read like social comments —
      // no claim caption; authorship stays visible in the subtitle.
      expect(find.textContaining('Contributor claim'), findsNothing);
      expect(find.text('alice123'), findsOneWidget);
    });

    testWidgets('author-only delete: affordance renders for own remarks only',
        (final WidgetTester tester) async {
      // Policy 2026-12-12: remarks are permanent except the author may
      // delete their own (rules enforce authorship). The row must offer the
      // affordance ONLY for the current user's own, document-backed remark.
      final Remark own = Remark('mine', 'me', DateTime.utc(2026), 'doc-1');
      final Remark theirs =
          Remark('theirs', 'other', DateTime.utc(2026), 'doc-2');

      Future<void> pump(final WidgetTester tester,
          {final Future<bool> Function(Remark)? onDelete}) async {
        await tester.pumpWidget(MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                RemarkList(
                  remarks: <Remark>[own, theirs],
                  userId: 'me',
                  onAuthorDelete: onDelete,
                ),
              ],
            ),
          ),
        ));
      }

      await pump(tester, onDelete: (final r) async => true);
      expect(find.text('mine'), findsOneWidget);
      // Exactly one delete button — on my row, not on the other's.
      expect(find.byIcon(Icons.delete_outline), findsOneWidget);

      // No handler supplied (e.g. signed-out): affordance disappears.
      await pump(tester);
      expect(find.byIcon(Icons.delete_outline), findsNothing);
    });

    testWidgets('delete confirms before calling, cancels silently',
        (final WidgetTester tester) async {
      final deleted = <Remark>[];
      final own = Remark('mine', 'me', DateTime.utc(2026), 'doc-1');

      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              RemarkList(
                remarks: <Remark>[own],
                userId: 'me',
                onAuthorDelete: (final r) async {
                  deleted.add(r);
                  return true;
                },
              ),
            ],
          ),
        ),
      ));

      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();
      expect(find.text('Delete your remark?'), findsOneWidget);

      // Cancel first: nothing deleted.
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(deleted, isEmpty);

      // Then confirm: the handler runs for exactly this remark.
      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(deleted.map((final r) => r.id), ['doc-1']);
    });

    testWidgets('agent remarks carry an Agent badge; id-less rows never delete',
        (final WidgetTester tester) async {
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              RemarkList(
                remarks: [
                  const Remark('From an agent', 'agent:hermes', null),
                  const Remark('From a person', 'alice123', null),
                ],
                userId: 'me',
                onAuthorDelete: (final r) async => true,
              ),
            ],
          ),
        ),
      ));
      // External review 2026-12-20 §2.2: agent authorship is visible.
      expect(find.text('Agent'), findsOneWidget);
      expect(find.text('agent:hermes'), findsOneWidget);
      // Rows without a document id are never deletable.
      expect(find.byIcon(Icons.delete_outline), findsNothing);
    });

    group('CommentInputArea', () {
      testWidgets('shows the pre-post public disclosure',
          (final WidgetTester tester) async {
        await tester.pumpWidget(MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: RemarkEntryWidget(
              onSubmitted: (final String value) async => true,
            ),
          ),
        ));
        // External review 2026-12-20 §2.3: what becomes public is
        // stated persistently, before the post is committed.
        expect(find.textContaining('public'), findsWidgets);
      });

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
