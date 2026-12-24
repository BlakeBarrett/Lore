import 'package:flutter_test/flutter_test.dart';
import 'package:lore/startup_error.dart';

void main() {
  testWidgets('startup error screen shows the failure readably',
      (final WidgetTester tester) async {
    await tester.pumpWidget(
      const StartupErrorScreen(error: 'SecurityError: localStorage blocked'),
    );

    expect(find.text('Lore could not start'), findsOneWidget);
    expect(
      find.textContaining('SecurityError: localStorage blocked'),
      findsOneWidget,
      reason: 'the actual error must be visible and selectable',
    );
  });
}
