import 'package:amenmoa_front/app/app.dart';
import 'package:amenmoa_front/app/localization/app_language.dart';
import 'package:amenmoa_front/features/auth/domain/session_repository.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _LanguageTestSessionRepository
    implements SessionRepository, LanguagePreferenceRepository {
  _LanguageTestSessionRepository(this._session);

  AppSession? _session;
  final List<(String userId, String language)> saved = [];

  @override
  Future<AppSession?> restoreSession() async => _session;

  @override
  Future<void> signOut() async {
    _session = null;
  }

  @override
  Future<void> savePreferredLanguage(String userId, String languageCode) async {
    saved.add((userId, languageCode));
    final current = _session;
    if (current != null && current.userId == userId) {
      _session = AppSession(
        userId: current.userId,
        expiresAt: current.expiresAt,
        email: current.email,
        nickname: current.nickname,
        name: current.name,
        preferredLanguage: languageCode,
      );
    }
  }
}

void main() {
  test('resolveSystemLocale detects language and country automatically', () {
    expect(
      AppLanguage.resolveSystemLocale(const [Locale('ko', 'KR')]),
      const Locale('ko'),
    );
    expect(
      AppLanguage.resolveSystemLocale(const [Locale('ja', 'JP')]),
      const Locale('ja'),
    );
    expect(
      AppLanguage.resolveSystemLocale(const [Locale('en', 'US')]),
      const Locale('en'),
    );
    expect(
      AppLanguage.resolveSystemLocale(const [Locale('fr', 'JP')]),
      const Locale('ja'),
    );
    expect(
      AppLanguage.resolveSystemLocale(const [Locale('es', 'KR')]),
      const Locale('ko'),
    );
    expect(
      AppLanguage.resolveSystemLocale(const [Locale('de', 'DE')]),
      const Locale('en'),
    );
  });

  testWidgets('initial app language follows device locale automatically', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.platformDispatcher.localesTestValue = const [Locale('ja', 'JP')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);

    await tester.pumpWidget(
      const AmenMoaApp(
        showGuestBrowsing: true,
        minimumSplashDuration: Duration.zero,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('アーメンモアを始める'), findsOneWidget);
  });

  testWidgets(
    'account preferred language overrides device locale and persists',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 820);
      tester.platformDispatcher.localesTestValue = const [Locale('ko', 'KR')];
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);

      final repo = _LanguageTestSessionRepository(
        AppSession(
          userId: 'user-ja',
          expiresAt: DateTime.now().add(const Duration(hours: 1)),
          nickname: '테스터',
          preferredLanguage: 'ja',
        ),
      );

      await tester.pumpWidget(
        AmenMoaApp(
          sessionRepository: repo,
          minimumSplashDuration: Duration.zero,
        ),
      );
      await tester.pumpAndSettle();

      // Account's saved language (ja) overrides Korean device locale.
      await tester.tap(find.byIcon(Icons.person_outline));
      await tester.pumpAndSettle();
      await tester.tap(find.text('設定'));
      await tester.pumpAndSettle();

      // Changing language in settings saves it to the account.
      await tester.tap(find.byType(DropdownButton<Locale>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('English').last);
      await tester.pumpAndSettle();

      expect(find.text('Settings'), findsOneWidget);
      expect(repo.saved, [('user-ja', 'en')]);

      // Signing out from Settings restores device locale (Korean).
      final signOut = find.text('Sign out');
      await tester.scrollUntilVisible(
        signOut,
        300,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(signOut);
      await tester.pumpAndSettle();
      expect(find.text('아멘모아 시작하기'), findsOneWidget);
    },
  );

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
    tester.platformDispatcher.localesTestValue = const [Locale('ko', 'KR')];
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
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
    tester.platformDispatcher.localesTestValue = const [Locale('ko', 'KR')];
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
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
      tester.platformDispatcher.localesTestValue = const [Locale('ko', 'KR')];
      tester.platformDispatcher.textScaleFactorTestValue = 1.35;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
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
