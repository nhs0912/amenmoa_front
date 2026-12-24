import 'dart:convert';

import 'package:amenmoa_front/features/prayer_topics/data/prayer_topic_repository.dart';
import 'package:amenmoa_front/features/prayer_topics/domain/prayer_topic.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  ApiPrayerTopicRepository repository(
    http.Client client, {
    bool signedIn = true,
  }) => ApiPrayerTopicRepository(
    baseUri: Uri.parse('http://localhost:8080'),
    accessToken: () async => 'supabase-access-token',
    isSignedIn: () => signedIn,
    httpClient: client,
  );

  test('room link uses signed requests and never includes the token in the acceptance URL', () async {
    final repo = repository(
      MockClient((request) async {
        expect(
          request.headers['Authorization'],
          'Bearer supabase-access-token',
        );
        if (request.url.path.endsWith('/rooms/4/link')) {
          if (request.method == 'DELETE') return http.Response('', 204);
          expect(request.method, 'POST');
          return http.Response(
            '{"url":"https://www.amenmoa.com/invite/sample"}',
            200,
          );
        }
        expect(request.url.path, '/api/v1/prayer-feed/accept-link');
        expect(jsonDecode(request.body), {'token': 'sample'});
        return http.Response('{"roomId":"4"}', 200);
      }),
    );
    addTearDown(repo.dispose);
    expect(
      await repo.createRoomLink('4'),
      'https://www.amenmoa.com/invite/sample',
    );
    expect(await repo.acceptRoomLink('sample'), '4');
    await repo.revokeRoomLink('4');
  });

  test(
    'save sends all fields to the backend with verified-session bearer token',
    () async {
      final topic = PrayerTopic(
        '시험을 위한 기도',
        body: '평안을 위해 기도합니다.',
        dDay: DateTime(2026, 11, 26),
        start: DateTime(2026, 11, 2),
        end: DateTime(2026, 11, 22),
        weekdays: {1, 2, 3, 4, 5},
        scheduleNote: '저녁 예배 후',
        visibility: '친구만 공개',
        allFriends: false,
        companions: [const PrayerPerson(userId: 'friend-id', name: '친구')],
        targets: [const PrayerPerson(name: '동생')],
      );
      var calls = 0;
      final repo = repository(
        MockClient((request) async {
          calls++;
          expect(request.method, 'POST');
          expect(request.url.path, '/api/prayer-topics');
          expect(
            request.headers['Authorization'],
            'Bearer supabase-access-token',
          );
          final body = jsonDecode(request.body);
          expect(body, {'requestId': 'same-request', 'topic': topic.toJson()});
          return http.Response(
            jsonEncode({...topic.toJson(), 'id': 'saved-id'}),
            201,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      addTearDown(repo.dispose);
      final result = await repo.createTopic(topic, requestId: 'same-request');
      expect(calls, 1);
      expect(result.id, 'saved-id');
      expect(result.prayerDayCount, 15);
      expect(result.dDay, topic.dDay);
      expect(result.targets.single.name, '동생');
    },
  );

  test('search safely encodes names and lists actual friends', () async {
    final repo = repository(
      MockClient((request) async {
        if (request.url.path == '/api/members') {
          expect(request.url.queryParameters['query'], '김 & 은혜');
        } else {
          expect(request.url.path, '/api/friends');
        }
        return http.Response(
          jsonEncode([
            {'userId': 'member', 'name': '은혜'},
          ]),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    addTearDown(repo.dispose);
    expect((await repo.searchMembers(' 김 & 은혜 ')).single.name, '은혜');
    expect((await repo.loadFriends()).single.userId, 'member');
    expect(await repo.searchMembers('  '), isEmpty);
  });

  test(
    'signed-out calls never transmit and server errors remain retryable',
    () async {
      var calls = 0;
      final signedOut = repository(
        MockClient((_) async {
          calls++;
          return http.Response('[]', 200);
        }),
        signedIn: false,
      );
      addTearDown(signedOut.dispose);
      await expectLater(
        signedOut.loadTopics(),
        throwsA(isA<PrayerTopicFailure>()),
      );
      expect(calls, 0);
      for (final status in [401, 409, 503]) {
        final repo = repository(
          MockClient(
            (_) async => http.Response(
              jsonEncode({'message': '서버에서 확인한 오류'}),
              status,
              headers: {'content-type': 'application/json; charset=utf-8'},
            ),
          ),
        );
        await expectLater(
          repo.createTopic(
            const PrayerTopic('기도', body: '내용'),
            requestId: 'same',
          ),
          throwsA(isA<PrayerTopicFailure>()),
        );
        repo.dispose();
      }
    },
  );
}
