import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:amenmoa_front/features/prayer_topics/presentation/prayer_date_picker.dart';

void main() {
  Widget pickerApp(Future<void> Function(BuildContext) open) => MaterialApp(
    locale: const Locale('ko'),
    supportedLocales: const [Locale('ko')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () => open(context),
          child: const Text('선택'),
        ),
      ),
    ),
  );

  testWidgets('important date applies one day and cancel returns no change', (
    tester,
  ) async {
    DateTime? result;
    await tester.pumpWidget(
      pickerApp((context) async {
        result = await pickPrayerDay(
          context,
          initialDate: DateTime(2026, 11, 12),
        );
      }),
    );
    await tester.tap(find.text('선택'));
    await tester.pumpAndSettle();
    expect(find.text('중요한 날 선택'), findsOneWidget);
    await tester.tap(find.text('20'));
    await tester.tap(find.text('날짜 적용'));
    await tester.pumpAndSettle();
    expect(result, DateTime(2026, 11, 20));
    await tester.tap(find.text('선택'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(result, isNull);
  });

  testWidgets('period edits endpoints and prevents reversed date ranges', (
    tester,
  ) async {
    DateTimeRange? result;
    await tester.pumpWidget(
      pickerApp((context) async {
        result = await pickPrayerPeriod(
          context,
          initialRange: DateTimeRange(
            start: DateTime(2026, 11, 12),
            end: DateTime(2026, 11, 13),
          ),
        );
      }),
    );
    await tester.tap(find.text('선택'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('20'));
    await tester.pumpAndSettle();
    // Picking the start advances to the end calendar and disables earlier days.
    expect(
      tester
          .widget<CalendarDatePicker>(find.byType(CalendarDatePicker))
          .firstDate,
      DateTime(2026, 11, 20),
    );
    await tester.tap(find.text('25'));
    await tester.tap(find.text('날짜 적용'));
    await tester.pumpAndSettle();
    expect(result?.start, DateTime(2026, 11, 20));
    expect(result?.end, DateTime(2026, 11, 25));
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact dialog fits small screens and enlarged text', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final size in [const Size(320, 667), const Size(800, 480)]) {
      tester.view.physicalSize = size;
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      await tester.pumpWidget(
        pickerApp((context) async {
          await pickPrayerPeriod(context);
        }),
      );
      await tester.tap(find.text('선택'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$size');
      expect(find.text('날짜 적용').hitTestable(), findsOneWidget);
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
    }
  });
}
