import 'package:amenmoa_front/app/app_shell.dart';
import 'package:amenmoa_front/features/experience/experience.dart';
import 'package:amenmoa_front/features/prayer_feed/home_feed_page.dart';
import 'package:amenmoa_front/features/prayer_feed/prayer_activity_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets('a prayer calendar date shows its goal and recorded time', (
    tester,
  ) async {
    final store = PrayerStore();
    addTearDown(store.dispose);
    await store.setDailyPrayerGoal(5);
    final today = DateTime.now();
    store.entries.add(
      PrayerEntry('calendar-day', '기도', 360, today, '', '개인 기도'),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(children: [OwnPrayerCalendar(store: store)]),
        ),
      ),
    );
    await tester.tap(find.text('${today.day}'));
    await tester.pumpAndSettle();
    expect(find.textContaining('기도 시간 · 6분'), findsOneWidget);
    expect(find.textContaining('목표 시간 · 5분'), findsOneWidget);
  });

  testWidgets('the timer topic menu adds and removes basket entries', (
    tester,
  ) async {
    final store = PrayerStore();
    addTearDown(store.dispose);
    const title = '평안을 위한 기도';
    store.topics.add(title);

    await tester.pumpWidget(MaterialApp(home: SetupPage(store: store)));
    final picker = find.byKey(const ValueKey('setup-prayer-topic'));
    final option = find.descendant(
      of: find.byType(DropdownMenuItem<BasketTopic>),
      matching: find.text(title),
    );

    Future<void> chooseTitle() async {
      await tester.tap(picker);
      await tester.pumpAndSettle();
      await tester.tap(option.hitTestable());
      await tester.pumpAndSettle();
    }

    await chooseTitle();
    expect(store.prayerBasket.values.single.title, title);
    expect(
      tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
      isTrue,
    );

    await chooseTitle();
    expect(store.prayerBasket, isEmpty);
    expect(find.byType(CheckboxListTile), findsNothing);
  });

  testWidgets('home sets a prayer goal and tracks recorded time', (
    tester,
  ) async {
    final store = PrayerStore();
    addTearDown(store.dispose);
    await store.load();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: store,
            builder: (_, _) => HomeFeedPage(store: store, repository: null),
          ),
        ),
      ),
    );
    final gauge = find.byType(LinearProgressIndicator);
    expect(find.text('오늘 내가 모은 기도'), findsOneWidget);
    expect(gauge, findsNothing);
    await tester.tap(find.text('목표 설정'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byWidgetPredicate(
        (widget) => widget is CheckedPopupMenuItem<int> && widget.value == 10,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('목표 10분 · 0%'), findsOneWidget);

    await store.add(PrayerEntry('1', '감사', 300, DateTime.now(), '', '개인 기도'));
    await tester.pumpAndSettle();
    expect(tester.widget<LinearProgressIndicator>(gauge).value, 0.5);
    expect(find.text('목표 10분 · 50%'), findsOneWidget);
    await store.add(PrayerEntry('2', '감사', 360, DateTime.now(), '', '개인 기도'));
    await tester.pumpAndSettle();
    expect(tester.widget<LinearProgressIndicator>(gauge).value, 1.0);
    expect(find.text('목표 10분 · 달성'), findsOneWidget);
  });

  testWidgets('profile sign-in controls are available from settings', (
    tester,
  ) async {
    final store = PrayerStore();
    addTearDown(store.dispose);
    var openedPassword = false;
    await tester.pumpWidget(
      MaterialApp(
        home: ProfileScreen(
          store: store,
          authenticated: true,
          socialButtons: const Text('로그인 계정 연결'),
          onEditSpringPassword: () => openedPassword = true,
        ),
      ),
    );
    expect(find.text('로그인 계정 연결'), findsNothing);
    expect(find.text('이메일 로그인 비밀번호'), findsNothing);
    await tester.tap(find.text('설정'));
    await tester.pumpAndSettle();
    expect(find.text('로그인 계정 연결'), findsOneWidget);
    await tester.tap(find.text('이메일 로그인 비밀번호'));
    expect(openedPassword, isTrue);
  });

  testWidgets('first prayer opens setup and links to the saved daily record', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 940);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: AppShell()));
    await tester.pumpAndSettle();
    expect(find.text('첫 기도를 시작해 보세요'), findsOneWidget);
    await tester.tap(find.text('기도 시작'));
    await tester.pumpAndSettle();
    expect(find.text('기도 타이머 설정'), findsOneWidget);
    expect(find.text('첫 기도'), findsOneWidget);
    await tester.tap(find.text('기도 시작').hitTestable());
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    await tester.ensureVisible(find.text('기도 마치기'));
    await tester.tap(find.text('기도 마치기'));
    await tester.pumpAndSettle();
    expect(find.text('오늘 기록에 저장됐어요.'), findsOneWidget);
    await tester.tap(find.text('기록 보기'));
    await tester.pumpAndSettle();
    expect(find.text('기도의 발자취'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('첫 기도'),
      140,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('첫 기도'), findsOneWidget);
    final startText = find.textContaining(RegExp(r'^시작 .+ · .+:'));
    await tester.ensureVisible(startText);
    expect(startText, findsOneWidget);
    await tester.tap(find.text('첫 기도'));
    await tester.pumpAndSettle();
    expect(find.text('기도 기록 상세'), findsOneWidget);
    expect(find.text('기도한 날짜'), findsOneWidget);
    expect(find.text('기도 방식'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('기도').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('최근 기도 기록'), findsOneWidget);
    expect(startText, findsOneWidget);
  });

  testWidgets('five storyboard tabs navigate on small and enlarged screens', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 667);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(const MaterialApp(home: AppShell()));
    await tester.pumpAndSettle();
    expect(find.text('기도 피드'), findsOneWidget);
    for (final pair in {
      '모임': '내 그룹',
      '기도': '마음을 모으는 기도',
      '기록': '기도의 발자취',
      '프로필': '내 프로필',
    }.entries) {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(pair.key),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(pair.value), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
  testWidgets('brand returns to the feed and preserves tab history', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: AppShell()));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('프로필'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('brand-home')));
    await tester.pumpAndSettle();
    expect(find.text('기도 피드'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('내 프로필'), findsOneWidget);
  });
  testWidgets('toolbar back returns to the previous tab', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: AppShell()));
    await tester.pumpAndSettle();

    final tabs = find.byType(NavigationBar);
    await tester.tap(find.descendant(of: tabs, matching: find.text('기도')));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: tabs, matching: find.text('프로필')));
    await tester.pumpAndSettle();

    expect(find.text('내 프로필'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('마음을 모으는 기도'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('기도 피드'), findsOneWidget);
    expect(find.byType(BackButton), findsNothing);
  });

  test(
    'records persist and duplicate session saves do not double count',
    () async {
      final store = PrayerStore();
      await store.load();
      final entry = PrayerEntry(
        'session-1',
        '감사',
        120,
        DateTime.now(),
        '평안',
        '개인 기도',
      );
      await store.add(entry);
      await store.add(entry);
      final restored = PrayerStore();
      await restored.load();
      expect(restored.entries.length, 1);
      expect(restored.todaySeconds, 120);
      expect(restored.entries.single.note, '평안');
      store.dispose();
      restored.dispose();
    },
  );
  testWidgets('timer pauses, resumes and saves elapsed time', (tester) async {
    final store = PrayerStore();
    await store.load();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => openPage(
                context,
                TimerPage(store: store, title: '감사', kind: '개인 기도'),
              ),
              child: const Text('시작'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('시작'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('일시정지'));
    await tester.pump();
    expect(find.text('잠시 쉬는 중'), findsOneWidget);
    await tester.tap(find.text('기도 이어가기'));
    await tester.pump();
    expect(find.text('기도 중'), findsOneWidget);
    await tester.tap(find.text('기도 마치기'));
    await tester.pumpAndSettle();
    expect(find.byType(TimerPage), findsNothing);
    expect(store.entries.length, 1);
    expect(store.entries.single.title, '감사');
    await tester.pumpWidget(const SizedBox());
    store.dispose();
  });
}
