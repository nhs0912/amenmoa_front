import 'package:amenmoa_front/features/experience/experience.dart';
import 'package:amenmoa_front/features/experience/prayer_timer.dart';
import 'package:flutter/material.dart';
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
    store.prayerLiveActivity = true;
    await store.save();

    final restored = PrayerStore(userId: 'member');
    await restored.load();
    expect(restored.prayerTimerMode, PrayerTimerMode.countDown);
    expect(restored.prayerTimerGoalMinutes, 15);
    expect(restored.prayerLiveActivity, isTrue);
    store.dispose();
    restored.dispose();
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
}
