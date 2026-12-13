import 'dart:convert';

import 'package:amenmoa_front/features/experience/experience.dart';
import 'package:amenmoa_front/features/prayer_feed/prayer_rooms.dart';
import 'package:amenmoa_front/features/prayer_topics/data/prayer_topic_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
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
      {'id': '9', 'userName': 'hope'},
    ];
    final repository = ApiPrayerTopicRepository(
      baseUri: Uri.parse('https://amenmoa.example'),
      accessToken: () async => 'test-token',
      isSignedIn: () => true,
      httpClient: MockClient((request) async {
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
}
