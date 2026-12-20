import 'package:amenmoa_front/features/prayer_topics/data/prayer_topic_repository.dart';
import 'package:amenmoa_front/features/prayer_topics/domain/prayer_topic.dart';
import 'package:amenmoa_front/features/prayer_topics/presentation/prayer_people_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

class _FriendRepository
    implements PrayerTopicRepository, PrayerFriendshipRepository {
  final requests = <PrayerPerson>[
    const PrayerPerson(userId: 'incoming', name: '은혜'),
  ];
  final friends = <PrayerPerson>[];
  final sent = <String>[];
  @override
  bool get isAvailable => true;
  @override
  Future<List<PrayerPerson>> loadFriendRequests() async => List.of(requests);
  @override
  Future<List<PrayerPerson>> loadFriends() async => List.of(friends);
  @override
  Future<List<PrayerPerson>> searchMembers(String query) async => [
    const PrayerPerson(userId: 'found', name: '믿음'),
  ];
  @override
  Future<void> requestFriend(String userId) async => sent.add(userId);
  @override
  Future<void> acceptFriend(String requesterId) async {
    friends.add(requests.singleWhere((person) => person.userId == requesterId));
    requests.removeWhere((person) => person.userId == requesterId);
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
  testWidgets(
    'friend request acceptance refreshes selectable companions and request can be sent',
    (tester) async {
      final repository = _FriendRepository();
      List<PrayerPerson>? selection;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  selection = await pickPrayerCompanions(
                    context,
                    repository: repository,
                    selected: const [],
                  );
                },
                child: const Text('열기'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      expect(find.text('등록된 친구가 없어요.'), findsOneWidget);
      await tester.tap(find.text('친구 추가·요청 확인'));
      await tester.pumpAndSettle();
      expect(find.text('받은 친구 요청'), findsOneWidget);
      await tester.tap(find.text('수락'));
      await tester.pumpAndSettle();
      expect(repository.friends.single.userId, 'incoming');
      expect(find.text('은혜님과 친구가 되었어요.'), findsOneWidget);
      final query = find.descendant(
        of: find.byType(Dialog).last,
        matching: find.byType(TextField),
      );
      await tester.enterText(query, '믿음');
      await tester.pump(const Duration(milliseconds: 301));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('친구 요청'));
      await tester.tap(find.text('친구 요청'));
      await tester.pumpAndSettle();
      expect(repository.sent, ['found']);
      expect(find.text('요청 보냄'), findsOneWidget);
      await tester.tap(find.text('완료'));
      await tester.pumpAndSettle();
      expect(find.text('은혜'), findsOneWidget);
      await tester.tap(find.text('은혜'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1명 선택 완료'));
      await tester.pumpAndSettle();
      expect(selection!.single.userId, 'incoming');
      expect(tester.takeException(), isNull);
    },
  );
}
