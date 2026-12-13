import 'package:amenmoa_front/app/app.dart';
import 'package:amenmoa_front/app/localization/app_language.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('English localizes known and unknown server errors', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        locale: Locale('en'),
        supportedLocales: [Locale('en')],
        localizationsDelegates: [AppCopy.delegate],
        home: Scaffold(
          body: Column(
            children: [
              UiErrorText('회원 프로필을 찾지 못했어요.'),
              UiErrorText('알 수 없는 서버 오류'),
              Text('한국어로 작성한 기도'),
            ],
          ),
        ),
      ),
    );
    expect(find.text('We couldn’t find that profile.'), findsOneWidget);
    expect(
      find.text('Something went wrong. Try again in a moment.'),
      findsOneWidget,
    );
    expect(find.text('한국어로 작성한 기도'), findsOneWidget);
  });

  testWidgets('settings change the app language and remember it on restart', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 820);
    addTearDown(tester.view.reset);
    const app = AmenMoaApp(
      showGuestBrowsing: true,
      minimumSplashDuration: Duration.zero,
    );

    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('기기 저장 모드로 둘러보기'));
    await tester.tap(find.text('기기 저장 모드로 둘러보기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('프로필'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('설정'));
    await tester.pumpAndSettle();
    expect(find.text('언어'), findsOneWidget);

    await tester.tap(find.byType(DropdownButton<Locale>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('English').last);
    await tester.pumpAndSettle();
    expect(find.text('Language'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('My profile'), findsOneWidget);
    expect(
      find.widgetWithText(NavigationDestination, 'Records'),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
    expect(find.text('Get started'), findsOneWidget);
  });
  testWidgets('Japanese appears in settings and is restored after relaunch', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 820);
    addTearDown(tester.view.reset);
    const app = AmenMoaApp(
      showGuestBrowsing: true,
      minimumSplashDuration: Duration.zero,
    );
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
    final browse = find.text('기기 저장 모드로 둘러보기');
    await tester.ensureVisible(browse);
    await tester.tap(browse);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(NavigationDestination, '프로필'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('설정'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButton<Locale>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('日本語').last);
    await tester.pumpAndSettle();
    expect(find.text('文字サイズ'), findsOneWidget);
    expect(find.text('設定'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
    expect(find.text('アーメンモアを始める'), findsOneWidget);
  });

  testWidgets(
    'large text remains usable in settings and follows opened routes',
    (tester) async {
      SharedPreferences.setMockInitialValues({'textScale': 1.4});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      tester.platformDispatcher.textScaleFactorTestValue = 1.35;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        const AmenMoaApp(
          showGuestBrowsing: true,
          minimumSplashDuration: Duration.zero,
        ),
      );
      await tester.pumpAndSettle();
      final browse = find.text('기기 저장 모드로 둘러보기');
      await tester.ensureVisible(browse);
      await tester.tap(browse);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(NavigationDestination, '프로필'));
      await tester.pumpAndSettle();
      final settings = find.text('설정');
      await tester.ensureVisible(settings);
      await tester.tap(settings);
      await tester.pumpAndSettle();
      final heading = find.text('글씨 크기');
      await tester.ensureVisible(heading);
      expect(
        MediaQuery.textScalerOf(tester.element(heading)).scale(14),
        closeTo(14 * 1.35 * 1.4, .01),
      );
      final larger = find.text('크게');
      await tester.ensureVisible(larger);
      await tester.tap(larger);
      await tester.pumpAndSettle();
      expect(
        MediaQuery.textScalerOf(tester.element(heading)).scale(14),
        closeTo(14 * 1.35 * 1.2, .01),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
