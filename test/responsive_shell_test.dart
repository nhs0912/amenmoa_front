import 'package:amenmoa_front/app/app_shell.dart';
import 'package:amenmoa_front/features/auth/domain/session_repository.dart';
import 'package:amenmoa_front/features/auth/presentation/email_auth_pages.dart';
import 'package:amenmoa_front/features/auth/presentation/nickname_page.dart';
import 'package:amenmoa_front/features/experience/experience.dart';
import 'package:flutter/material.dart';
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
    expect(tester.getSize(find.byType(NavigationBar)).height, 68);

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
