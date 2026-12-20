import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:amenmoa_front/features/prayer_topics/domain/prayer_topic.dart';
import 'package:amenmoa_front/features/prayer_topics/data/prayer_topic_repository.dart';
import 'package:amenmoa_front/features/prayer_topics/presentation/prayer_people_picker.dart';

class FakePeopleRepository implements PrayerTopicRepository {
  final searches = <String>[];
  final pending = <String, Completer<List<PrayerPerson>>>{};
  List<PrayerPerson> friends = [];
  @override
  bool get isAvailable => true;
  @override
  Future<List<PrayerPerson>> loadFriends() async => friends;
  @override
  Future<List<PrayerPerson>> searchMembers(String query) {
    searches.add(query);
    return (pending[query] ??= Completer<List<PrayerPerson>>()).future;
  }

  @override
  Future<List<PrayerTopic>> loadTopics() async => [];
  @override
  Future<PrayerTopic> createTopic(
    PrayerTopic topic, {
    required String requestId,
  }) async => topic;
}

void main() {
  Future<void> launch(
    WidgetTester tester,
    FakePeopleRepository repository, {
    bool friends = false,
    List<PrayerPerson> initial = const [],
    ValueChanged<List<PrayerPerson>?>? onResult,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                final result = friends
                    ? await pickPrayerCompanions(
                        context,
                        repository: repository,
                        selected: initial,
                      )
                    : await pickPrayerTargets(
                        context,
                        repository: repository,
                        selected: initial,
                      );
                onResult?.call(result);
              },
              child: const Text('열기'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'manual target needs completed empty search, stale responses ignored',
    (tester) async {
      final repository = FakePeopleRepository();
      List<PrayerPerson>? result;
      await launch(tester, repository, onResult: (value) => result = value);
      await tester.enterText(find.byType(TextField), '김');
      await tester.pump(const Duration(milliseconds: 301));
      expect(repository.searches, ['김']);
      expect(find.textContaining('이름으로 추가'), findsNothing);
      await tester.enterText(find.byType(TextField), '김은혜');
      await tester.pump(const Duration(milliseconds: 301));
      repository.pending['김']!.complete([
        const PrayerPerson(userId: 'old', name: '오래된 결과'),
      ]);
      await tester.pump();
      expect(find.text('오래된 결과'), findsNothing);
      repository.pending['김은혜']!.complete([]);
      await tester.pumpAndSettle();
      await tester.tap(find.text('“김은혜” 이름으로 추가'));
      await tester.pumpAndSettle();
      expect(find.byType(InputChip), findsOneWidget);
      await tester.tap(find.text('1명 선택 완료'));
      await tester.pumpAndSettle();
      expect(result!.single.name, '김은혜');
      expect(result!.single.userId, isNull);
    },
  );

  testWidgets('failed search retries without pretending no matching member', (
    tester,
  ) async {
    final repository = FakePeopleRepository();
    await launch(tester, repository);
    await tester.enterText(find.byType(TextField), '은혜');
    await tester.pump(const Duration(milliseconds: 301));
    repository.pending['은혜']!.completeError(
      const PrayerTopicFailure('연결을 확인해 주세요.'),
    );
    await tester.pumpAndSettle();
    expect(find.text('연결을 확인해 주세요.'), findsOneWidget);
    expect(find.textContaining('이름으로 추가'), findsNothing);
    repository.pending.remove('은혜');
    await tester.tap(find.text('다시 시도'));
    await tester.pump(const Duration(milliseconds: 301));
    repository.pending['은혜']!.complete([
      const PrayerPerson(userId: 'member', name: '은혜'),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('아멘모아 회원'), findsOneWidget);
  });

  testWidgets(
    'specific friends can be selected together without altering caller selection',
    (tester) async {
      final repository = FakePeopleRepository()
        ..friends = [
          const PrayerPerson(userId: 'a', name: '은혜'),
          const PrayerPerson(userId: 'b', name: '믿음'),
        ];
      final initial = <PrayerPerson>[];
      List<PrayerPerson>? result;
      await launch(
        tester,
        repository,
        friends: true,
        initial: initial,
        onResult: (value) => result = value,
      );
      await tester.tap(find.text('은혜'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('믿음'));
      await tester.pumpAndSettle();
      expect(initial, isEmpty);
      await tester.tap(find.text('2명 선택 완료'));
      await tester.pumpAndSettle();
      expect(result!.map((person) => person.userId), ['a', 'b']);
    },
  );

  testWidgets(
    'narrow picker and keyboard remain scrollable with enlarged text',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 667);
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final repository = FakePeopleRepository()
        ..friends = [
          const PrayerPerson(userId: 'a', name: '은혜'),
          const PrayerPerson(userId: 'b', name: '믿음'),
        ];
      await launch(
        tester,
        repository,
        friends: true,
        initial: [repository.friends.first],
      );
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('믿음'));
      await tester.tap(find.text('믿음'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('2명 선택 완료'), findsOneWidget);
    },
  );
}
