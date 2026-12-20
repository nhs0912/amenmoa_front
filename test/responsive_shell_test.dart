import 'dart:convert';

import 'package:amenmoa_front/app/app_shell.dart';
import 'package:amenmoa_front/features/auth/domain/session_repository.dart';
import 'package:amenmoa_front/features/auth/presentation/email_auth_pages.dart';
import 'package:amenmoa_front/features/auth/presentation/nickname_page.dart';
import 'package:amenmoa_front/features/experience/experience.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('small and large iPhone widths keep useful content space', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(const MaterialApp(home: AppShell()));
    await tester.pumpAndSettle();
    Rect card = tester.getRect(find.byType(Paper).first);
    expect(card.left, 12);
    expect(card.right, 308);
    expect(tester.getSize(find.byType(NavigationBar)).height, greaterThan(68));

    tester.view.physicalSize = const Size(430, 932);
    await tester.pumpAndSettle();
    card = tester.getRect(find.byType(Paper).first);
    expect(card.left, 16);
    expect(card.right, 414);
    expect(tester.takeException(), isNull);
  });

  testWidgets('landscape keeps navigation and the selected page usable', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 667);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: AppShell()));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.calendar_month_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('다음 달'));
    await tester.pumpAndSettle();
    final now = DateTime.now();
    final nextMonth = DateTime(now.year, now.month + 1);
    final date = '${nextMonth.year}년 ${nextMonth.month}월';
    expect(find.text(date), findsOneWidget);

    tester.view.physicalSize = const Size(667, 375);
    tester.view.padding = const FakeViewPadding(left: 44, right: 44);
    tester.view.viewPadding = const FakeViewPadding(left: 44, right: 44);
    await tester.pumpAndSettle();

    final rail = find.byType(NavigationRail);
    expect(find.byType(NavigationBar), findsNothing);
    expect(tester.widget<NavigationRail>(rail).selectedIndex, 3);
    expect(tester.getTopLeft(rail).dx, 44);
    expect(find.text(date), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'record totals follow calendar periods and today resets the date',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(430, 940);
      addTearDown(tester.view.reset);

      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day, 12);
      final previousWeek = DateTime(
        today.year,
        today.month,
        today.day - today.weekday % 7 - 1,
        12,
      );
      final previousYear = DateTime(today.year - 1, 1, 1, 12);
      final entries = [
        PrayerEntry('one', '오늘 감사 기도', 600, today, '', '직접 기록'),
        PrayerEntry('two', '오늘 저녁 기도', 120, today, '', '직접 기록'),
        PrayerEntry('three', '지난주 기도', 1800, previousWeek, '', '직접 기록'),
        PrayerEntry('four', '지난해 기도', 3600, previousYear, '', '직접 기록'),
      ];
      SharedPreferences.setMockInitialValues({
        'dailyPrayerGoalMinutes': 10,
        'entries': jsonEncode(entries.map((entry) => entry.toJson()).toList()),
      });
      await tester.pumpWidget(const MaterialApp(home: AppShell()));
      await tester.pumpAndSettle();

      Future<void> tap(Finder finder) async {
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      final todayCell = find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.label ==
                '오늘, ${today.month}월 ${today.day}일, 기도 목표 달성',
      );
      bool? todaySelected() =>
          tester.widget<Semantics>(todayCell).properties.selected;
      final recordsTab = find.widgetWithText(NavigationDestination, '기록');
      await tap(recordsTab);
      expect(todaySelected(), isTrue);
      expect(find.text('1시간 42분 0초'), findsOneWidget);
      expect(find.text('4회 기록 · 3일 기도'), findsOneWidget);
      final recordsList = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.text('오늘 감사 기도'),
        150,
        scrollable: recordsList,
      );
      expect(find.text('오늘 감사 기도'), findsOneWidget);
      expect(find.text('지난주 기도'), findsNothing);
      expect(find.text('목표 달성 · 120%'), findsOneWidget);
      tester.state<ScrollableState>(recordsList).position.jumpTo(0);
      await tester.pumpAndSettle();

      await tap(find.text('연간'));
      final yearMinutes = today.year == previousWeek.year ? 42 : 12;
      expect(find.text('$yearMinutes분 0초'), findsWidgets);
      await tap(find.text('월간'));
      final monthMinutes = today.month == previousWeek.month ? 42 : 12;
      expect(find.text('$monthMinutes분 0초'), findsWidgets);
      await tap(find.text('주간'));
      expect(find.text('12분 0초'), findsWidgets);
      await tap(find.byTooltip('이전 기간'));
      expect(find.text('30분 0초'), findsOneWidget);
      await tap(find.widgetWithText(TextButton, '오늘'));
      expect(find.text('12분 0초'), findsWidgets);
      expect(todaySelected(), isTrue);

      await tap(find.byTooltip('이전 달'));
      expect(todayCell, findsNothing);
      await tap(recordsTab);
      expect(todaySelected(), isTrue);
      await tap(find.widgetWithText(NavigationDestination, '홈'));
      await tap(recordsTab);
      expect(todaySelected(), isTrue);
    },
  );

  testWidgets('record calendar opens manual entry on the chosen red Sunday', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 950);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: AppShell()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('기록'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('이전 달'));
    await tester.pumpAndSettle();

    final now = DateTime.now();
    final month = DateTime(now.year, now.month - 1);
    final sunday = DateTime(
      month.year,
      month.month,
      1 + (7 - month.weekday) % 7,
    );
    final number = find.descendant(
      of: find.byType(GridView),
      matching: find.text('${sunday.day}'),
    );
    expect(tester.widget<Text>(number).style?.color, const Color(0xFFB3261E));
    await tester.tap(number);
    await tester.pumpAndSettle();
    final manual = find.text('직접 기도 기록');
    await tester.ensureVisible(manual);
    await tester.tap(manual);
    await tester.pumpAndSettle();
    expect(
      find.text('${sunday.year}.${sunday.month}.${sunday.day}'),
      findsOneWidget,
    );
    await tester.enterText(find.byType(TextFormField).at(0), '감사 기도');
    await tester.enterText(find.byType(TextFormField).at(1), '3');
    await tester.tap(find.text('기록 저장'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(number).style?.color, const Color(0xFFFFAEAF));
  });

  testWidgets('scroll direction reclaims header and bottom navigation space', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 440);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: AppShell()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('기록'));
    await tester.pumpAndSettle();

    Future<void> scroll(double delta, {bool settle = true}) async {
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: const Offset(180, 215),
          scrollDelta: Offset(0, delta),
        ),
      );
      if (settle) await tester.pumpAndSettle();
    }

    final content = find.byType(ListView).first;
    final initialTop = tester.getTopLeft(content).dy;
    await scroll(170, settle: false);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final midwayTop = tester.getTopLeft(content).dy;
    expect(midwayTop, lessThan(initialTop));
    expect(find.byType(AppBar), findsOneWidget);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(content).dy, lessThan(midwayTop));
    expect(find.byType(AppBar), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);

    final initialBottom = tester.getBottomLeft(content).dy;
    await scroll(-70, settle: false);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final midwayBottom = tester.getBottomLeft(content).dy;
    expect(midwayBottom, greaterThan(initialBottom));
    expect(find.byType(NavigationBar), findsOneWidget);
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(content).dy, greaterThan(midwayBottom));
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    await scroll(-160);
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);

    Future<void> swipe(double delta) async {
      final gesture = await tester.startGesture(const Offset(180, 215));
      for (var step = 0; step < 4; step++) {
        await gesture.moveBy(Offset(0, delta / 4));
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pump(const Duration(milliseconds: 100));
      await gesture.up();
      await tester.pumpAndSettle();
    }

    await swipe(-160);
    expect(find.byType(AppBar), findsNothing);
    await swipe(80);
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets(
    'scrolling to the bottom always shows the bottom navigation bar even after iOS bounce',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(375, 440);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.iOS),
          home: const AppShell(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('기록'));
      await tester.pumpAndSettle();

      Future<void> swipe(double delta) async {
        final gesture = await tester.startGesture(const Offset(180, 215));
        for (var step = 0; step < 5; step++) {
          await gesture.moveBy(Offset(0, delta / 5));
          await tester.pump(const Duration(milliseconds: 40));
        }
        await gesture.up();
        await tester.pumpAndSettle();
      }

      // Scroll down to the bottom and overscroll on iOS so it bounces back.
      await swipe(-450);
      await swipe(-450);
      expect(find.byType(NavigationBar), findsOneWidget);

      // Scroll up slightly near the bottom to hide the bottom bar, then move
      // the remaining few pixels back to the very bottom.
      final scrollable = find.byType(Scrollable).first;
      final position = tester.state<ScrollableState>(scrollable).position;
      position.jumpTo(position.maxScrollExtent - 10);
      await tester.pumpAndSettle();
      await swipe(40);
      expect(find.byType(NavigationBar), findsNothing);

      // Even a short (< 16px) downward scroll that reaches the bottom reveals it.
      final remaining = position.maxScrollExtent - position.pixels;
      position.jumpTo(position.maxScrollExtent - (remaining.clamp(4, 10)));
      await tester.pump();
      await tester.sendEventToBinding(
        const PointerScrollEvent(
          position: Offset(180, 215),
          scrollDelta: Offset(0, 12),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(NavigationBar), findsOneWidget);
    },
  );

  testWidgets('wide iOS fits the home feed next to the rail with safe insets', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(951, 600);
    tester.view.padding = const FakeViewPadding(right: 48);
    tester.view.viewPadding = const FakeViewPadding(right: 48);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.iOS),
        home: const AppShell(),
      ),
    );
    await tester.pumpAndSettle();
    final card = tester.getRect(find.byType(Paper).first);
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(card.width, greaterThan(636));
    expect(card.right, 951 - 48 - 22);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop body remains capped at a readable width', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: AppShell()));
    await tester.pumpAndSettle();

    final card = tester.getRect(find.byType(Paper).first);
    expect(card.left, 322);
    expect(card.width, 636);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('signup and nickname fields fit a phone with keyboard open', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    tester.view.viewInsets = const FakeViewPadding(bottom: 220);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      MaterialApp(
        home: EmailSignUpPage(
          repository: const UnconfiguredSessionRepository(),
          onAuthenticated: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    final pageScroll = find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.down,
    );
    final email = find.byKey(const ValueKey('email-signup-email'));
    await tester.scrollUntilVisible(email, 80, scrollable: pageScroll);
    expect(tester.getSize(email).width, 296);

    await tester.pumpWidget(
      MaterialApp(
        home: NicknamePage(
          onSave: (_) async => throw StateError('Unexpected save'),
          onCompleted: (_) {},
          onSignOut: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    final nickname = find.byKey(const ValueKey('nickname-input'));
    await tester.scrollUntilVisible(nickname, 80, scrollable: pageScroll);
    expect(tester.getSize(nickname).width, 296);
    expect(tester.takeException(), isNull);
  });
}
