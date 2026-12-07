import 'package:amenmoa_front/app/theme/app_theme.dart';
import 'package:amenmoa_front/features/experience/experience.dart';
import 'package:amenmoa_front/features/prayer_topics/data/prayer_topic_repository.dart';
import 'package:amenmoa_front/features/prayer_topics/presentation/prayer_topic_form.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TopicRepository implements PrayerTopicRepository {
  final List<PrayerTopic> saved = [];
  final List<PrayerTopic> submitted = [];
  final List<String> requestIds = [];
  bool failNextSave = false;

  @override
  bool get isAvailable => true;
  @override
  Future<List<PrayerTopic>> loadTopics() async => List.of(saved);
  @override
  Future<List<PrayerPerson>> loadFriends() async => [];
  @override
  Future<List<PrayerPerson>> searchMembers(String query) async => [];
  @override
  Future<PrayerTopic> createTopic(
    PrayerTopic topic, {
    required String requestId,
  }) async {
    requestIds.add(requestId);
    submitted.add(topic);
    if (failNextSave) {
      failNextSave = false;
      throw const PrayerTopicFailure('저장 연결이 끊겼어요.');
    }
    final result = PrayerTopic.fromJson({
      ...topic.toJson(),
      'id': 'saved-topic',
    });
    saved.add(result);
    return result;
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<PrayerStore> openForm(
    WidgetTester tester,
    _TopicRepository repository,
  ) async {
    final store = PrayerStore(userId: 'owner', topicRepository: repository);
    await store.load();
    addTearDown(store.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        locale: const Locale('ko'),
        supportedLocales: const [Locale('ko')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => addTopic(context, store),
              child: const Text('기도제목 작성'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('기도제목 작성'));
    await tester.pumpAndSettle();
    return store;
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);

  Future<void> tapVisible(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.pumpAndSettle();
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  Future<void> fillRequired(WidgetTester tester) async {
    await tester.enterText(find.byType(TextFormField).at(0), '시험을 준비하는 마음');
    await tester.enterText(
      find.byType(TextFormField).at(1),
      '평안한 마음으로 준비하도록 기도해요.',
    );
    tester.testTextInput.hide();
    await tester.pump();
  }

  testWidgets(
    'important event and recurring prayer period save independently',
    (tester) async {
      final repository = _TopicRepository();
      final store = await openForm(tester, repository);
      await fillRequired(tester);
      await tapVisible(tester, '친구만');
      expect(find.text('모든 친구'), findsOneWidget);
      await tapVisible(tester, '특별 기도');
      await tapVisible(tester, '중요한 날 · D-day');
      await tester.ensureVisible(field('일정 이름'));
      await tester.enterText(field('일정 이름'), '시험 보는 날');
      await tapVisible(tester, '날짜 선택');
      tester
          .widget<CalendarDatePicker>(find.byType(CalendarDatePicker))
          .onDateChanged(DateTime(2026, 11, 26));
      await tester.pumpAndSettle();
      await tester.tap(find.text('날짜 적용'));
      await tester.pumpAndSettle();

      await tapVisible(tester, '기도 기간');
      await tapVisible(tester, '기도 기간 선택');
      tester
          .widget<CalendarDatePicker>(find.byType(CalendarDatePicker))
          .onDateChanged(DateTime(2026, 11, 2));
      await tester.pumpAndSettle();
      tester
          .widget<CalendarDatePicker>(find.byType(CalendarDatePicker))
          .onDateChanged(DateTime(2026, 11, 22));
      await tester.pumpAndSettle();
      await tester.tap(find.text('날짜 적용'));
      await tester.pumpAndSettle();
      await tapVisible(tester, '평일');
      expect(find.text('선택한 기간 중 15일 기도'), findsOneWidget);
      await tester.ensureVisible(field('기도 일정 메모'));
      await tester.enterText(field('기도 일정 메모'), '평일 저녁 예배 후');
      await tester.tap(find.text('기도제목 저장'));
      await tester.pumpAndSettle();

      expect(find.byType(PrayerTopicForm), findsNothing);
      final saved = store.topics.single;
      expect(saved.id, 'saved-topic');
      expect(saved.dDay, DateTime(2026, 11, 26));
      expect(saved.dDayLabel, '시험 보는 날');
      expect(saved.start, DateTime(2026, 11, 2));
      expect(saved.end, DateTime(2026, 11, 22));
      expect(saved.weekdays, {1, 2, 3, 4, 5});
      expect(saved.prayerDayCount, 15);
      expect(saved.scheduleNote, '평일 저녁 예배 후');
      expect(saved.kind, '특별');
      expect(saved.visibility, '친구만 공개');
      expect(saved.allFriends, isTrue);
      expect(saved.companions, isEmpty);
      final preferences = await SharedPreferences.getInstance();
      expect(preferences.getString('account:owner:prayerTopics'), isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('failed save preserves input and retries the same request once', (
    tester,
  ) async {
    final repository = _TopicRepository()..failNextSave = true;
    final store = await openForm(tester, repository);
    await fillRequired(tester);
    await tester.tap(find.text('기도제목 저장'));
    await tester.pumpAndSettle();
    expect(find.byType(PrayerTopicForm), findsOneWidget);
    expect(find.text('저장 연결이 끊겼어요.'), findsOneWidget);
    expect(store.topics, isEmpty);
    expect(repository.saved, isEmpty);
    expect(find.text('시험을 준비하는 마음'), findsOneWidget);
    expect(find.text('평안한 마음으로 준비하도록 기도해요.'), findsOneWidget);

    await tester.tap(find.text('기도제목 저장'));
    await tester.pumpAndSettle();
    expect(repository.requestIds, hasLength(2));
    expect(repository.requestIds[1], repository.requestIds[0]);
    expect(repository.submitted[1].toJson(), repository.submitted[0].toJson());
    expect(repository.saved, hasLength(1));
    expect(store.topics, hasLength(1));
    expect(find.byType(PrayerTopicForm), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'expanded form stays usable on 320px with enlarged text and keyboard',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 667);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await openForm(tester, _TopicRepository());
      await fillRequired(tester);
      await tapVisible(tester, '친구만');
      await tapVisible(tester, '친구 선택');
      await tapVisible(tester, '중요한 날 · D-day');
      await tapVisible(tester, '기도 기간');
      await tapVisible(tester, '주일 제외');
      await tester.ensureVisible(field('기도 일정 메모'));
      await tester.enterText(field('기도 일정 메모'), '월·수·금 저녁 기도');
      tester.view.viewInsets = const FakeViewPadding(bottom: 240);
      await tester.pumpAndSettle();
      expect(find.text('기도제목 저장').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('기도제목 저장'));
      await tester.pumpAndSettle();
      expect(find.text('함께 기도할 친구를 선택해 주세요.'), findsOneWidget);
      expect(find.text('기도제목 저장').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
