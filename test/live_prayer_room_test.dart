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
            'activeCount': 2,
            'people': [
              {'id': '8', 'userName': 'grace', 'name': '은혜'},
              {'id': '9', 'userName': 'hope'},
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
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
