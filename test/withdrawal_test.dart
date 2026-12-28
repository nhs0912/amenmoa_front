import 'package:amenmoa_front/features/auth/presentation/withdrawal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('withdrawal timer never wraps around at midnight or goes negative', () {
    expect(withdrawalRemaining(const Duration(days: 7)), '168:00:00');
    expect(withdrawalRemaining(const Duration(milliseconds: 1)), '00:00:01');
    expect(withdrawalRemaining(Duration.zero), '00:00:00');
    expect(withdrawalRemaining(const Duration(seconds: -1)), '00:00:00');
  });

  testWidgets('withdrawal requires explicit acknowledgement', (tester) async {
    final now = DateTime.utc(2026, 12, 28, 12, 10).millisecondsSinceEpoch;
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final result = confirmWithdrawal(
      tester.element(find.byType(Scaffold)),
      now,
    );
    await tester.pumpAndSettle();
    final button = find.byType(FilledButton);
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    final check = find.byType(Checkbox);
    await tester.ensureVisible(check);
    await tester.pumpAndSettle();
    await tester.tap(check);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(await result, now ~/ 60000 + 7 * 24 * 60);
  });
}
