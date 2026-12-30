import 'dart:convert';
import 'dart:io';

import 'package:amenmoa_front/features/prayer_feed/feed_presentation.dart';

import 'package:amenmoa_front/features/prayer_feed/prayer_feed.dart'
    show PrayerRoom;
import 'package:amenmoa_front/features/experience/prayer_timer_journal.dart';

import 'package:amenmoa_front/features/experience/experience.dart';
import 'package:amenmoa_front/features/experience/prayer_timer.dart';
import 'package:amenmoa_front/features/prayer_feed/prayer_rooms.dart';
import 'package:amenmoa_front/features/prayer_topics/data/prayer_topic_repository.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('waiting room exchanges greetings without joining prayer', (
    tester,
  ) async {
    final methods = <String>[];
    final api = ApiPrayerTopicRepository(
      baseUri: Uri.parse('https://amenmoa.example'),
      accessToken: () async => 'token',
      isSignedIn: () => true,
      httpClient: MockClient((request) async {
        expect(
          request.url.path,
          startsWith('/api/v1/prayer-feed/rooms/7/waiting/'),
        );
        methods.add(request.method);
        if (request.method == 'DELETE') return http.Response('', 204);
        return http.Response(
          jsonEncode([
            {
              'id': '1',
              'userName': 'me',
              'mine': true,
              'greeting': jsonDecode(request.body)['greeting'],
            },
            {'id': '2', 'userName': 'hope', 'mine': false, 'greeting': 'SMILE'},
          ]),
          200,
        );
      }),
    );
    final room = PrayerRoom.fromJson({
      'id': '7',
      'title': 'test',
      'activeCount': 0,
      'open': false,
      'startsAt': DateTime.now()
          .add(const Duration(minutes: 5))
          .toIso8601String(),
    });
    await tester.pumpWidget(
      MaterialApp(home: RoomCountdown(room, repository: api)),
    );
    await tester.pumpAndSettle();
    expect(find.text('@hope'), findsOneWidget);
    expect(find.text('😊'), findsNWidgets(2));
    await tester.ensureVisible(find.text('👋'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('👋'));
    await tester.pumpAndSettle();
    expect(find.text('👋'), findsNWidgets(2));
    await tester.tap(find.text('👋').last);
    await tester.pumpAndSettle();
    expect(find.text('👋'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(methods, ['PUT', 'PUT', 'PUT', 'DELETE']);
  });

  test('room session survives a browser journal round trip', () {
    final start = DateTime.utc(2026, 12, 11);
    final draft = PrayerTimerDraft(
      roomId: '7',
      session: 'room-session',
      runningSince: start,
      accumulatedMilliseconds: 0,
      entry: PrayerEntry('id', 'title', 0, start, '', '기도방'),
    );
    final saved = PrayerTimerDraft.fromJson(
      jsonDecode(jsonEncode(draft.toJson())) as Map<String, dynamic>,
    );
    expect(saved.roomId, '7');
    expect(saved.session, 'room-session');
    expect(saved.canResumeAt(start.add(const Duration(minutes: 6))), isTrue);
    expect(saved.runningSince, start);
  });
  testWidgets('countdown returns ready at zero', (tester) async {
    final room = PrayerRoom.fromJson({
      'id': '1',
      'title': 'test',
      'activeCount': 0,
      'open': false,
      'startsAt': DateTime.now().toIso8601String(),
    });
    bool? ready;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              ready = await Navigator.push<bool>(
                context,
                MaterialPageRoute(builder: (_) => RoomCountdown(room)),
              );
            },
            child: const Text('enter'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('enter'));
    await tester.pumpAndSettle();
    expect(ready, true);
  });

  testWidgets('shows the live roster before joining and while the timer runs', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = PrayerStore();
    addTearDown(store.dispose);
    const base = '/api/v1/prayer-feed';
    const room = {
      'id': '7',
      'title': '저녁 기도',
      'activeCount': 2,
      'open': true,
      'restricted': false,
    };
    final people = <Map<String, Object>>[
      {'id': '8', 'userName': 'grace', 'name': '은혜', 'mine': true},
      {'id': '9', 'userName': 'hope', 'avatarVersion': 'v1'},
    ];
    final sizes = <String?>[];
    final image = File('assets/design/prayer-forest.jpg').readAsBytesSync();
    final repository = ApiPrayerTopicRepository(
      baseUri: Uri.parse('https://amenmoa.example'),
      accessToken: () async => 'test-token',
      isSignedIn: () => true,
      httpClient: MockClient((request) async {
        if (request.url.path == '$base/members/9/avatar') {
          expect(request.url.queryParameters['version'], 'v1');
          sizes.add(request.url.queryParameters['size']);
          return http.Response.bytes(image, 200);
        }
        if (request.url.path.startsWith('$base/rooms/7/presence/')) {
          return http.Response('', 204);
        }
        final result = switch (request.url.path) {
          '$base/rooms' => [room],
          '$base/rooms/7' => room,
          '$base/rooms/7/participants' => {
            'activeCount': people.length,
            'people': people,
          },
          _ => throw StateError('Unexpected request ${request.url.path}'),
        };
        return http.Response(
          jsonEncode(result),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              PrayerRoomDirectory(repository: repository, store: store),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('LIVE'), findsOneWidget);
    await tester.tap(find.text('참여자 2명'));
    await tester.pumpAndSettle();
    expect(find.text('@grace'), findsOneWidget);
    final avatars = find.byType(FeedAvatar);
    expect(tester.widget<FeedAvatar>(avatars.first).onTap, isNull);
    expect(sizes, ['SMALL']);
    await tester.tap(avatars.last);
    await tester.pumpAndSettle();
    expect(sizes, ['SMALL', 'FULL']);
    await tester.tap(find.byIcon(Icons.close_rounded).last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('닫기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('같이 기도하기'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('기도방 친구 초대'), findsOneWidget);
    await tester.tap(find.byTooltip('참여자 2명'));
    await tester.pumpAndSettle();
    expect(find.text('@hope'), findsOneWidget);
    await tester.tap(find.byTooltip('닫기'));
    await tester.pumpAndSettle();
    expect(find.textContaining('님이 들어왔어요.'), findsNothing);

    Future<void> waitForNotice(String text) async {
      final notice = find.text(text);
      for (var step = 0; step < 60 && notice.evaluate().isEmpty; step++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(notice, findsOneWidget);
    }

    people.add({'id': '10', 'userName': 'faith'});
    await waitForNotice('@faith 님이 들어왔어요.');
    await tester.pump(const Duration(milliseconds: 2800));
    expect(find.text('@faith 님이 들어왔어요.'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('@faith 님이 들어왔어요.'), findsNothing);

    people.add({'id': '11', 'userName': 'joy'});
    await waitForNotice('@joy 님이 들어왔어요.');
    await tester.tap(find.text('OK'));
    await tester.pump();
    expect(find.text('@joy 님이 들어왔어요.'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
    'syncs live prayer room timer to leader start time while recording only participated time',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final store = PrayerStore()
        ..prayerTimerMode = PrayerTimerMode.countDown
        ..prayerTimerGoalMinutes = 10;
      addTearDown(store.dispose);
      const base = '/api/v1/prayer-feed';
      final serverNow = DateTime.utc(2026, 12, 16, 12, 5, 0);
      final leaderStartedAt = DateTime.utc(2026, 12, 16, 12, 0, 0);
      final room = {
        'id': '12',
        'title': '함께 드리는 라이브 기도',
        'activeCount': 2,
        'open': true,
        'restricted': false,
        'liveStartedAt': leaderStartedAt.toIso8601String(),
      };
      final repository = ApiPrayerTopicRepository(
        baseUri: Uri.parse('https://amenmoa.example'),
        accessToken: () async => 'test-token',
        isSignedIn: () => true,
        httpClient: MockClient((request) async {
          if (request.url.path.startsWith('$base/rooms/12/presence/')) {
            return http.Response('', 204);
          }
          final result = switch (request.url.path) {
            '$base/rooms' => [room],
            '$base/rooms/12' => room,
            '$base/rooms/12/participants' => {
              'activeCount': 2,
              'people': [
                {'id': '1', 'userName': 'leader', 'mine': false},
                {'id': '2', 'userName': 'me', 'mine': true},
              ],
              'liveStartedAt': leaderStartedAt.toIso8601String(),
              'serverNow': serverNow.toIso8601String(),
            },
            _ => throw StateError('Unexpected request ${request.url.path}'),
          };
          return http.Response(
            jsonEncode(result),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                PrayerRoomDirectory(repository: repository, store: store),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('같이 기도하기'));
      await tester.pumpAndSettle();

      // Displays synced live clock around 05:00, not 00:00 or 10:00 countdown.
      expect(find.text('라이브 기도 시간'), findsOneWidget);
      expect(find.text('05:00'), findsOneWidget);
      expect(find.textContaining('내 참여 시간 00:00'), findsOneWidget);
      expect(find.text('남은 시간으로 전환'), findsNothing);

      // Finish immediately; personal recorded time is only participated duration (0s), not 300s.
      await tester.tap(find.text('기도 마치기'));
      await tester.pumpAndSettle();
      expect(store.entries, hasLength(1));
      expect(store.entries.single.seconds, lessThan(10));
    },
  );

  testWidgets('keeps goal prayer room as an individual countdown timer', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = PrayerStore();
    addTearDown(store.dispose);
    const base = '/api/v1/prayer-feed';
    final room = {
      'id': '15',
      'title': '15분 목표 기도방',
      'goalMinutes': 15,
      'activeCount': 1,
      'open': true,
      'restricted': false,
    };
    final repository = ApiPrayerTopicRepository(
      baseUri: Uri.parse('https://amenmoa.example'),
      accessToken: () async => 'test-token',
      isSignedIn: () => true,
      httpClient: MockClient((request) async {
        if (request.url.path.startsWith('$base/rooms/15/presence/')) {
          return http.Response('', 204);
        }
        final result = switch (request.url.path) {
          '$base/rooms' => [room],
          '$base/rooms/15' => room,
          '$base/rooms/15/participants' => {
            'activeCount': 1,
            'people': [
              {'id': '2', 'userName': 'me', 'mine': true},
            ],
          },
          _ => throw StateError('Unexpected request ${request.url.path}'),
        };
        return http.Response(
          jsonEncode(result),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              PrayerRoomDirectory(repository: repository, store: store),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('라이브 기도방'));
    await tester.pumpAndSettle();
    expect(find.text('15분 목표 기도방'), findsNothing);
    await tester.tap(find.text('목표기도방'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('같이 기도하기'));
    await tester.pumpAndSettle();

    expect(find.text('남은 기도 시간'), findsOneWidget);
    expect(find.text('15:00'), findsOneWidget);
    expect(find.text('라이브 기도 시간'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
