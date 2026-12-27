import 'package:amenmoa_front/features/experience/feedback_button.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Feedback shows both contacts and copy actions on a phone', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Center(child: FeedbackButton())),
      ),
    );
    await tester.tap(find.byType(FeedbackButton));
    await tester.pumpAndSettle();
    expect(find.text('nhs545@hanafos.com'), findsOneWidget);
    expect(find.text('@amenmoa_153'), findsOneWidget);
    expect(find.byIcon(Icons.copy_outlined), findsNWidgets(2));
    tester.view.physicalSize = const Size(568, 320);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('@amenmoa_153'));
    expect(tester.takeException(), isNull);
  });
}
