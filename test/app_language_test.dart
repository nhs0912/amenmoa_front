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
}
