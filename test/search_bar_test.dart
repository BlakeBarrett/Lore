import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lore/search_bar.dart';

/// Geometry + behavior pins for the app-bar search bar (owner report
/// 2026-12-13: the X read as off-center in its bubble). The clear bubble is
/// a fixed box centered by layout, so these hold regardless of font metrics.
void main() {
  Future<void> pumpBar(
    final WidgetTester tester,
    final TextEditingController controller, {
    required final void Function(String) onSubmitted,
  }) =>
      tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            appBar: AppBar(),
            body: Align(
              alignment: Alignment.topLeft,
              child: LoreSearchBar(
                width: 300,
                textController: controller,
                color: Colors.white,
                textFieldColor: Colors.white,
                iconColor: Colors.red,
                helpText: 'Search',
                onSubmitted: onSubmitted,
              ),
            ),
          ),
        ),
      );

  testWidgets('the clear bubble is centered in the expanded pill',
      (final WidgetTester tester) async {
    final TextEditingController controller = TextEditingController();
    addTearDown(controller.dispose);
    await pumpBar(tester, controller, onSubmitted: (final String _) {});

    await tester.tap(find.byType(IconButton));
    await tester.pumpAndSettle();

    final Rect bar = tester.getRect(find.byType(LoreSearchBar));
    const Key bubbleKey = ValueKey<String>('search-clear-bubble');
    final Rect bubble = tester.getRect(find.byKey(bubbleKey));
    expect(bar.height, kSearchBarHeight);
    expect(bubble.size, const Size(36, 36));
    expect(bubble.top - bar.top, closeTo(bar.bottom - bubble.bottom, 0.5),
        reason: 'clear bubble must sit centered in the pill');
    expect(bar.right - bubble.right, 6.0,
        reason: 'clear bubble hugs the pill right edge');
    expect(bubble.left, greaterThan(bar.left),
        reason: 'clear bubble stays inside the pill');
  });

  testWidgets('the input bubble stays inside the pill, between the buttons',
      (final WidgetTester tester) async {
    final TextEditingController controller = TextEditingController();
    addTearDown(controller.dispose);
    await pumpBar(tester, controller, onSubmitted: (final String _) {});

    await tester.tap(find.byType(IconButton));
    await tester.pumpAndSettle();

    final Rect bar = tester.getRect(find.byType(LoreSearchBar));
    final Rect field = tester.getRect(find.byType(TextField));
    expect(field.top, greaterThanOrEqualTo(bar.top));
    expect(field.bottom, lessThanOrEqualTo(bar.bottom));
    // The toggle's opaque Material paints ABOVE the field in the Stack:
    // the field must start at (not under) the toggle's right edge, or the
    // first character of the hint/text is hidden (owner report 2026-12-13).
    final Rect toggle = tester.getRect(find.byType(IconButton));
    expect(field.left, greaterThanOrEqualTo(toggle.right - 0.5));
  });

  testWidgets(
      'clearing a filled field keeps the bar open; empty clears and '
      'collapses', (final WidgetTester tester) async {
    final TextEditingController controller = TextEditingController();
    addTearDown(controller.dispose);
    await pumpBar(tester, controller, onSubmitted: (final String _) {});

    await tester.tap(find.byType(IconButton));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'abc');

    const Key bubbleKey = ValueKey<String>('search-clear-bubble');
    await tester.tap(find.byKey(bubbleKey));
    await tester.pumpAndSettle();
    expect(controller.text, '');
    expect(tester.getRect(find.byType(LoreSearchBar)).width, 300,
        reason: 'a filled clear only empties the field');

    await tester.tap(find.byKey(bubbleKey));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(LoreSearchBar)).width, 48,
        reason: 'clearing an empty field collapses the bar');
  });

  testWidgets('submit searches, clears and collapses',
      (final WidgetTester tester) async {
    final TextEditingController controller = TextEditingController();
    addTearDown(controller.dispose);
    String? submitted;
    await pumpBar(tester, controller,
        onSubmitted: (final String query) => submitted = query);

    await tester.tap(find.byType(IconButton));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'hello');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(submitted, 'hello');
    expect(controller.text, '');
    expect(tester.getRect(find.byType(LoreSearchBar)).width, 48);
  });
}
