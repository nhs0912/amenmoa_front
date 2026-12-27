import 'package:amenmoa_front/features/prayer_feed/reaction_buttons.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('my reaction replaces the outline beside the total', (
    tester,
  ) async {
    for (final code in ['PRAY', 'PRAISE', 'HEART', null]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReactionSummary(
              selected: code,
              counts: {
                'HEART': code == 'HEART' ? 2 : 1,
                if (code != null && code != 'HEART') code: 1,
              },
              onReact: (_) {},
            ),
          ),
        ),
      );
      expect(find.text(code == null ? '1' : '2'), findsOneWidget);
      expect(
        find.byIcon(Icons.favorite_border),
        code == null ? findsOneWidget : findsNothing,
      );
      if (code == 'HEART') {
        expect(find.byIcon(Icons.favorite), findsOneWidget);
      } else if (code != null) {
        expect(find.text(reactionIcons[code]!), findsOneWidget);
      }
    }
  });

  testWidgets(
    'existing reactions never intercept a heart tap or drag selection',
    (tester) async {
      final events = <String>[];
      const counts = {'PRAY': 2};
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ReactionSummary(
                    selected: null,
                    counts: counts,
                    onReact: events.add,
                  ),
                  ReactionPeople(
                    counts: counts,
                    onPeople: () => events.add('people'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final heart = find.byIcon(Icons.favorite_border);
      await tester.tap(heart);
      await tester.tap(find.byType(ReactionPeople));
      expect(events, ['HEART', 'people']);
      final finger = await tester.startGesture(tester.getCenter(heart));
      await tester.pump(const Duration(milliseconds: 650));
      await tester.pump();
      final praise = find.text('🙌');
      expect(tester.getCenter(praise).dy, lessThan(tester.getCenter(heart).dy));
      await finger.moveTo(tester.getCenter(praise));
      await tester.pump();
      await finger.up();
      await tester.pumpAndSettle();
      expect(events, ['HEART', 'people', 'PRAISE']);
      expect(praise, findsNothing);
    },
  );
}
