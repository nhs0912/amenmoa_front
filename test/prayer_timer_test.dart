import 'package:amenmoa_front/features/experience/experience.dart';
import 'package:amenmoa_front/features/experience/prayer_timer.dart';
import 'package:amenmoa_front/features/experience/prayer_timer_journal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('free prayer caps time if a suspended tab misses the pause prompt', () {
    var time = DateTime.utc(2026, 12, 9);
    final clock = PrayerTimerClock(
      now: () => time,
      idleLimit: const Duration(minutes: 30),
    )..resume();
    time = time.add(const Duration(hours: 3));
    expect(clock.elapsed.inMinutes, 30);
    expect(clock.needsConfirmation, isTrue);
    expect(clock.running, isFalse);
    clock.resume();
    time = time.add(const Duration(minutes: 2));
    expect(clock.elapsed.inMinutes, 32);
    expect(clock.running, isTrue);
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('count up measures wall time through a pause and a suspended app', () {
    var time = DateTime.utc(2026, 12, 9);
    final timer = PrayerTimerClock(now: () => time)..resume();
    time = time.add(const Duration(minutes: 2));
    expect(timer.displaySeconds, 120);

    timer.pause();
    time = time.add(const Duration(minutes: 8));
    expect(timer.displaySeconds, 120);

    timer.resume();
    time = time.add(const Duration(seconds: 30));
    expect(timer.displaySeconds, 150);
  });

  test('timer preferences are restored for the same account', () async {
    final store = PrayerStore(userId: 'member');
    await store.load();
    store.prayerTimerMode = PrayerTimerMode.countDown;
    store.prayerTimerGoalMinutes = 15;
    store.prayerTimerTitleScale = 1.3;
    store.prayerTimerBodyScale = 0.85;
    store.prayerLiveActivity = true;
    store.androidLiveUpdates = false;
    await store.save();

    final restored = PrayerStore(userId: 'member');
    await restored.load();
    expect(restored.prayerTimerMode, PrayerTimerMode.countDown);
    expect(restored.prayerTimerGoalMinutes, 15);
    expect(restored.prayerTimerTitleScale, 1.3);
    expect(restored.prayerTimerBodyScale, 0.85);
    expect(restored.prayerLiveActivity, isTrue);
    expect(restored.androidLiveUpdates, isFalse);
    store.dispose();
    restored.dispose();
  });

  testWidgets('settings save a one-minute custom countdown', (tester) async {
    final store = PrayerStore(userId: 'member')
      ..prayerTimerMode = PrayerTimerMode.countDown;
    addTearDown(store.dispose);
    await tester.pumpWidget(MaterialApp(home: ProfileScreen(store: store)));
    await tester.tap(find.text('설정'));
    await tester.pumpAndSettle();

    final goalPicker = find.byWidgetPredicate(
      (widget) =>
          widget is DropdownButtonFormField<int> &&
          widget.decoration.labelText == '목표 시간',
    );
    final customInput = find.byType(TextFormField);
    expect(customInput, findsNothing);
    await tester.scrollUntilVisible(goalPicker, 180);
    await tester.pumpAndSettle();
    await tester.tap(goalPicker);
    await tester.pumpAndSettle();
    await tester.tap(find.text('직접 입력').last);
    await tester.pumpAndSettle();

    await tester.ensureVisible(customInput);
    await tester.enterText(customInput, '1');
    final save = find.text('목표 시간 저장');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();

    final restored = PrayerStore(userId: 'member');
    addTearDown(restored.dispose);
    await tester.runAsync(restored.load);
    expect(restored.prayerTimerMode, PrayerTimerMode.countDown);
    expect(restored.prayerTimerGoalMinutes, 1);
    expect(restored.prayerTimerUsesCustomGoal, isTrue);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      MaterialApp(
        home: TimerPage(
          store: restored,
          title: '감사',
          kind: '개인 기도',
          now: () => DateTime.utc(2026, 12, 12),
        ),
      ),
    );
    expect(find.text('01:00'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('adjusting and switching a countdown preserves prayer time', (
    tester,
  ) async {
    final store = PrayerStore()
      ..prayerTimerMode = PrayerTimerMode.countDown
      ..prayerTimerGoalMinutes = 5;
    addTearDown(store.dispose);
    var time = DateTime.utc(2026, 12, 12);
    await tester.pumpWidget(
      MaterialApp(
        home: TimerPage(
          store: store,
          title: '감사',
          kind: '개인 기도',
          now: () => time,
        ),
      ),
    );
    time = time.add(const Duration(seconds: 30));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('04:30'), findsOneWidget);
    await tester.tap(find.text('+1분'));
    await tester.pump();
    expect(find.text('05:30'), findsOneWidget);
    await tester.tap(find.text('−1분'));
    await tester.pump();
    expect(find.text('04:30'), findsOneWidget);
    await tester.tap(find.text('경과 시간으로 전환'));
    await tester.pump();
    expect(find.text('00:30'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a short timer screen can page through a prayer and dim', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 460));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = PrayerStore();
    var now = DateTime.utc(2026, 12, 11);
    final body = List.filled(20, '오늘도 가족과 이웃이 평안하기를 기도합니다.').join('\n');
    const lastLine = '마지막 기도 문장입니다.';
    await tester.pumpWidget(
      MaterialApp(
        home: TimerPage(
          store: store,
          title: '오늘의 기도',
          body: '$body\n$lastLine',
          now: () => now,
          kind: '개인 기도',
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(Scrollable), findsNothing);
    expect(find.text('기도 마치기').hitTestable(), findsOneWidget);
    final keepScreenOn = find.widgetWithText(OutlinedButton, '화면 유지');
    final dimMode = find.widgetWithText(OutlinedButton, '어두운 모드');
    expect(keepScreenOn.hitTestable(), findsOneWidget);
    expect(dimMode.hitTestable(), findsOneWidget);
    expect(find.text('꺼짐'), findsNWidgets(2));
    await tester.tap(find.text('전체 보기'));
    await tester.pump();

    final nextPage = find.byWidgetPredicate(
      (widget) => widget is IconButton && widget.tooltip == '다음 페이지',
    );
    expect(find.text('기도 상세'), findsOneWidget);
    now = now.add(const Duration(seconds: 7));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('00:07'), findsOneWidget);
    var pageTurns = 0;
    while (tester.widget<IconButton>(nextPage).onPressed != null &&
        pageTurns < 20) {
      await tester.tap(nextPage);
      await tester.pump();
      pageTurns++;
    }
    expect(pageTurns, greaterThan(0));
    expect(find.textContaining(lastLine), findsOneWidget);
    expect(find.byType(Scrollable), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.tap(dimMode);
    await tester.pump();
    expect(find.textContaining(lastLine), findsNothing);
    expect(find.text('기도 중'), findsOneWidget);
    expect(find.text('켜짐'), findsOneWidget);
    await tester.tap(dimMode);
    await tester.pump();
    expect(find.text('오늘의 기도'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    store.dispose();
  });

  testWidgets('basket keeps time separately when revisiting a request', (
    tester,
  ) async {
    final store = PrayerStore();
    var now = DateTime.utc(2026, 12, 11);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => openPage(
                context,
                TimerPage(
                  store: store,
                  title: '첫 기도',
                  kind: '기도바구니',
                  now: () => now,
                  basket: const [
                    (id: '31', title: '첫 기도', body: '첫 내용', author: 'friend'),
                    (id: '32', title: '둘째 기도', body: '둘째 내용', author: 'friend'),
                  ],
                ),
              ),
              child: const Text('시작'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('시작'));
    await tester.pumpAndSettle();
    now = now.add(const Duration(seconds: 10));
    await tester.tap(find.byTooltip('다음 기도제목'));
    await tester.pump();
    expect(find.text('둘째 기도'), findsOneWidget);
    expect(find.text('00:00'), findsOneWidget);
    now = now.add(const Duration(seconds: 20));
    await tester.tap(find.byTooltip('이전 기도제목'));
    await tester.pump();
    expect(find.text('00:10'), findsOneWidget);
    now = now.add(const Duration(seconds: 5));
    await tester.tap(find.text('기도 마치기'));
    await tester.pumpAndSettle();
    expect(
      {for (final entry in store.entries) entry.topicId: entry.seconds},
      {'31': 15, '32': 20},
    );
    store.dispose();
  });

  testWidgets('finishing prayer saves the time without asking for a memo', (
    tester,
  ) async {
    final store = PrayerStore();
    var time = DateTime.utc(2026, 12, 9);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => openPage(
                context,
                TimerPage(
                  store: store,
                  title: '감사',
                  kind: '개인 기도',
                  now: () => time,
                ),
              ),
              child: const Text('시작'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('시작'));
    await tester.pumpAndSettle();
    time = time.add(const Duration(seconds: 75));

    final finish = find.text('기도 마치기');
    await tester.ensureVisible(finish);
    await tester.tap(finish);
    await tester.pumpAndSettle();

    expect(find.byType(TimerPage), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    expect(store.entries.single.seconds, 75);
    expect(store.entries.single.note, isEmpty);
    store.dispose();
  });

  testWidgets('timer toolbar back saves the completed prayer', (tester) async {
    final store = PrayerStore();
    var now = DateTime.utc(2026, 12, 9);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => openPage(
                context,
                TimerPage(
                  store: store,
                  title: '기도',
                  kind: '개인 기도',
                  now: () => now,
                ),
              ),
              child: const Text('시작'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('시작'));
    await tester.pumpAndSettle();
    now = now.add(const Duration(seconds: 45));
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();

    expect(find.byType(TimerPage), findsNothing);
    expect(store.entries.single.seconds, 45);
    store.dispose();
  });

  testWidgets('five seconds after the goal the timer saves and closes once', (
    tester,
  ) async {
    final store = PrayerStore();
    var now = DateTime.utc(2026, 12, 9, 12);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => openPage(
                context,
                TimerPage(
                  store: store,
                  title: '목표 기도',
                  kind: '개인 기도',
                  now: () => now,
                  roomGoalMinutes: 1,
                ),
              ),
              child: const Text('시작'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('시작'));
    await tester.pumpAndSettle();

    now = now.add(const Duration(minutes: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('5초 뒤 자동으로 저장합니다'), findsOneWidget);
    final fill = find.descendant(
      of: find.widgetWithText(FilledButton, '기도 마치기'),
      matching: find.byType(FractionallySizedBox),
    );
    expect(tester.widget<FractionallySizedBox>(fill).widthFactor, 1);
    expect(store.entries, isEmpty);
    await tester.pump(const Duration(seconds: 4));
    expect(find.textContaining('1초 뒤 자동으로 저장합니다'), findsOneWidget);
    expect(
      tester.widget<FractionallySizedBox>(fill).widthFactor,
      closeTo(.2, .01),
    );
    expect(store.entries, isEmpty);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(find.byType(TimerPage), findsNothing);
    expect(store.entries.single.seconds, 60);
    expect(store.entries.single.date, now);
    store.dispose();
  });

  test('an interrupted timer recovers an expired goal and the last free prayer checkpoint', () async {
    final journal = PrayerTimerJournal('');
    final now = DateTime.now();
    final goalAt = now.subtract(const Duration(minutes: 1));
    final checkpoint = now.subtract(const Duration(minutes: 2));
    await journal.write(
      PrayerTimerDraft(
        entry: PrayerEntry('goal', '목표', 4, checkpoint, '', '개인 기도'),
        goalAt: goalAt,
        goalSeconds: 60,
      ),
    );
    await journal.write(
      PrayerTimerDraft(
        entry: PrayerEntry('free', '자유', 12, checkpoint, '', '개인 기도'),
      ),
    );
    final store = PrayerStore();
    await store.load();
    expect(
      {for (final entry in store.entries) entry.id: entry.seconds},
      {'goal': 60, 'free': 12},
    );
    expect(
      store.entries.firstWhere((entry) => entry.id == 'goal').date,
      goalAt.toUtc(),
    );
    expect(await journal.load(), isEmpty);
    await store.recoverTimers();
    expect(store.entries, hasLength(2));
    store.dispose();
  });

  testWidgets(
    'a restored timer uses its original ID and includes locked time',
    (tester) async {
      final store = PrayerStore();
      final startedAt = DateTime.utc(2026, 12, 11);
      final now = startedAt.add(const Duration(minutes: 2));
      final draft = PrayerTimerDraft(
        entry: PrayerEntry(
          'restored',
          '감사',
          5,
          startedAt.add(const Duration(seconds: 5)),
          '',
          '개인 기도',
          startedAt: startedAt,
        ),
        runningSince: startedAt,
        accumulatedMilliseconds: 0,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => openPage(
                  context,
                  TimerPage(
                    store: store,
                    title: '감사',
                    kind: '개인 기도',
                    restoredTimer: draft,
                    now: () => now,
                  ),
                ),
                child: const Text('복원'),
              ),
            ),
          ),
        ),
      );
      expect(draft.canResumeAt(now), isTrue);
      await tester.tap(find.text('복원'));
      await tester.pumpAndSettle();
      expect(find.text('02:00'), findsOneWidget);
      await tester.tap(find.text('기도 마치기'));
      await tester.pumpAndSettle();
      expect(store.entries.single.id, 'restored');
      expect(store.entries.single.seconds, 120);
      expect(store.entries.single.startedAt, startedAt);
      await tester.pumpWidget(const SizedBox());
      store.dispose();
    },
  );

  testWidgets(
    'a long lock-screen prayer draft remains resumable after 45 minutes',
    (tester) async {
      final store = PrayerStore();
      final startedAt = DateTime.utc(2026, 12, 16, 10, 0);
      final now = startedAt.add(const Duration(minutes: 45));
      final draft = PrayerTimerDraft(
        entry: PrayerEntry(
          'long-locked',
          '오랜 기도',
          10,
          startedAt.add(const Duration(seconds: 10)),
          '',
          '개인 기도',
          startedAt: startedAt,
        ),
        runningSince: startedAt,
        accumulatedMilliseconds: 0,
      );
      expect(draft.canResumeAt(now), isTrue);
      await tester.pumpWidget(
        MaterialApp(
          home: TimerPage(
            store: store,
            title: '오랜 기도',
            kind: '개인 기도',
            restoredTimer: draft,
            now: () => now,
          ),
        ),
      );
      await tester.pump();
      expect(find.text('45:00'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      store.dispose();
    },
  );

  testWidgets('countdown completes at zero after the device resumes', (
    tester,
  ) async {
    final store = PrayerStore();
    store.prayerTimerMode = PrayerTimerMode.countDown;
    store.prayerTimerGoalMinutes = 5;
    var time = DateTime.utc(2026, 12, 9);
    await tester.pumpWidget(
      MaterialApp(
        home: TimerPage(
          store: store,
          title: '감사',
          kind: '개인 기도',
          now: () => time,
        ),
      ),
    );
    expect(find.text('05:00'), findsOneWidget);

    time = time.add(const Duration(minutes: 8));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('00:00'), findsOneWidget);
    expect(find.text('목표 시간 완료'), findsOneWidget);
    final button = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, '기도 이어가기'),
    );
    expect(button.onPressed, isNull);

    await tester.pumpWidget(const SizedBox());
    store.dispose();
  });

  testWidgets(
    'mobile lock screen retries a rejected start once',
    (tester) async {
      const channel = MethodChannel('com.amenmoa/prayer_activity');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var attempts = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'update') attempts++;
        return false;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      expect(PrayerLiveActivity.enabledByDefault, isTrue);
      final activity = PrayerLiveActivity('test');
      activity.update(PrayerTimerClock()..resume());
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 2));
      expect(attempts, 2);
      activity.end();
      await tester.pump();
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );

  testWidgets('Android cover keeps the same timer when folded and unfolded', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 780);
    addTearDown(tester.view.reset);
    final store = PrayerStore()..prayerLiveActivity = false;
    var now = DateTime.utc(2026, 12, 1);
    await tester.pumpWidget(
      MaterialApp(
        home: TimerPage(
          store: store,
          title: '가족을 위한 기도',
          kind: '개인 기도',
          now: () => now,
        ),
      ),
    );
    now = now.add(const Duration(seconds: 17));
    tester.view.physicalSize = const Size(360, 306);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(clockLabel(17)), findsOneWidget);
    await tester.tap(find.byIcon(Icons.pause));
    await tester.pump();
    expect(find.byIcon(Icons.play_arrow), findsOneWidget);
    now = now.add(const Duration(seconds: 8));
    tester.view.physicalSize = const Size(360, 780);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(clockLabel(17)), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    store.dispose();
  }, variant: const TargetPlatformVariant({TargetPlatform.android}));

  testWidgets(
    'Android can enable a previously disabled lock screen during prayer',
    (tester) async {
      const channel = MethodChannel('com.amenmoa/prayer_activity');
      final calls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final store = PrayerStore()..prayerLiveActivity = false;
      await tester.pumpWidget(
        MaterialApp(
          home: TimerPage(store: store, title: '기도', kind: '개인 기도'),
        ),
      );
      expect(calls, isEmpty);
      await tester.tap(find.text('잠금 화면 켜기'));
      await tester.pump();
      expect(store.prayerLiveActivity, isTrue);
      expect(calls.single.method, 'update');
      expect(calls.single.arguments['title'], '기도');
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      store.dispose();
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );

  testWidgets(
    'iOS activity uses lifecycle updates and omits the prayer topic',
    (tester) async {
      const channel = MethodChannel('com.amenmoa/prayer_activity');
      final calls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final store = PrayerStore()..prayerLiveActivity = true;
      await tester.pumpWidget(
        MaterialApp(
          home: TimerPage(store: store, title: '비공개 기도제목', kind: '개인 기도'),
        ),
      );
      await tester.pump(const Duration(seconds: 3));
      expect(calls.map((call) => call.method), ['update']);
      expect(calls.single.arguments['title'], '기도 타이머');

      await tester.tap(find.text('일시정지'));
      await tester.pump();
      expect(calls.last.arguments['running'], isFalse);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(calls.map((call) => call.method), ['update', 'update', 'end']);
      expect(
        calls.last.arguments['sessionId'],
        calls.first.arguments['sessionId'],
      );
      store.dispose();
    },
    variant: const TargetPlatformVariant({TargetPlatform.iOS}),
  );

  testWidgets(
    'timer adjusts prayer title and body text sizes independently and saves',
    (tester) async {
      final store = PrayerStore(userId: 'member');
      addTearDown(store.dispose);
      const title = '가족의 평안을 위한 기도';
      const body = '오늘도 건강과 평안으로 지켜 주세요.';
      await tester.pumpWidget(
        MaterialApp(
          home: TimerPage(
            store: store,
            title: title,
            body: body,
            kind: '개인 기도',
            now: () => DateTime.utc(2026, 12, 12),
          ),
        ),
      );

      double titleFontSize() => tester
          .widget<Text>(
            find.byWidgetPredicate(
              (widget) => widget is Text && widget.semanticsLabel == title,
            ),
          )
          .style!
          .fontSize!;
      double bodyFontSize() =>
          tester.widget<Text>(find.text(body)).style!.fontSize!;

      expect(titleFontSize(), closeTo(22, .01));
      expect(bodyFontSize(), closeTo(14, .01));

      await tester.tap(find.byTooltip('글씨 크기'));
      await tester.pumpAndSettle();

      expect(find.text('기도 글씨 크기'), findsOneWidget);
      expect(find.text('기도 제목'), findsOneWidget);
      expect(find.text('기도 내용'), findsOneWidget);
      expect(find.text('100%'), findsNWidgets(2));
      expect(find.text('기본값'), findsNothing);

      await tester.tap(find.byTooltip('기도 제목 크게'));
      await tester.pump();
      await tester.tap(find.byTooltip('기도 제목 크게'));
      await tester.pump();
      await tester.tap(find.byTooltip('기도 내용 작게'));
      await tester.pump();

      expect(find.text('130%'), findsOneWidget);
      expect(find.text('85%'), findsOneWidget);
      expect(find.text('기본값'), findsOneWidget);
      expect(titleFontSize(), closeTo(22 * 1.3, .01));
      expect(bodyFontSize(), closeTo(14 * 0.85, .01));

      final restored = PrayerStore(userId: 'member');
      addTearDown(restored.dispose);
      await tester.runAsync(restored.load);
      expect(restored.prayerTimerTitleScale, 1.3);
      expect(restored.prayerTimerBodyScale, 0.85);

      await tester.tap(find.text('기본값'));
      await tester.pump();
      expect(find.text('100%'), findsNWidgets(2));
      expect(find.text('기본값'), findsNothing);
      expect(titleFontSize(), closeTo(22, .01));
      expect(bodyFontSize(), closeTo(14, .01));

      await tester.tap(find.byTooltip('닫기'));
      await tester.pumpAndSettle();
      expect(find.text('기도 글씨 크기'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'reader view applies scaled title and body sizes safely on compact screens',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 460));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final store = PrayerStore()
        ..prayerTimerTitleScale = 1.75
        ..prayerTimerBodyScale = 1.5;
      addTearDown(store.dispose);
      const title = '오늘의 감사 기도제목';
      final body = List.filled(8, '하루를 지켜 주심에 감사드립니다.').join('\n');
      await tester.pumpWidget(
        MaterialApp(
          home: TimerPage(
            store: store,
            title: title,
            body: body,
            kind: '개인 기도',
            now: () => DateTime.utc(2026, 12, 12),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byTooltip('글씨 크기'), findsOneWidget);

      await tester.tap(find.text('전체 보기'));
      await tester.pump();
      expect(find.text('기도 상세'), findsOneWidget);
      expect(tester.takeException(), isNull);

      final readerText = tester.widget<Text>(
        find.byWidgetPredicate(
          (widget) =>
              widget is Text &&
              widget.textSpan != null &&
              widget.textSpan!.toPlainText().contains(title),
        ),
      );
      final spans = (readerText.textSpan! as TextSpan).children!;
      expect(
        (spans.first as TextSpan).style!.fontSize,
        closeTo(20 * 1.75, .01),
      );
      expect((spans.last as TextSpan).style!.fontSize, closeTo(17 * 1.5, .01));

      await tester.tap(find.byTooltip('글씨 크기'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('기도 내용 작게'));
      await tester.pump();
      expect(store.prayerTimerBodyScale, 1.3);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byTooltip('닫기'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(OutlinedButton, '어두운 모드'));
      await tester.pump();
      expect(find.byTooltip('글씨 크기'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
    },
  );
}
