import 'dart:convert';

import 'package:amenmoa_front/app/app_shell.dart';
import 'package:amenmoa_front/features/experience/prayer_record.dart';
import 'package:amenmoa_front/features/prayer_feed/feed_presentation.dart';
import 'package:amenmoa_front/features/prayer_topics/data/prayer_topic_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('relative timestamps cover minutes through years', () {
    final now = DateTime.utc(2026, 12, 9, 18);
    const cases = [
      (Duration(minutes: 10), '10분 전'),
      (Duration(hours: 3), '3시간 전'),
      (Duration(days: 1), '1일 전'),
      (Duration(days: 7), '1주 전'),
      (Duration(days: 21), '3주 전'),
      (Duration(days: 30), '한 달 전'),
      (Duration(days: 365), '1년 전'),
    ];
    for (final (age, label) in cases) {
      expect(relativeFeedTime(now.subtract(age), now), label);
    }
  });

  testWidgets('tapping a relative timestamp switches to exact local time', (
    tester,
  ) async {
    final time = DateTime(2026, 3, 2, 7, 15);
    final relative = relativeFeedTime(time, DateTime.now());
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: FeedTimestamp(time))),
    );
    await tester.tap(find.text(relative));
    await tester.pump();
    expect(find.text('2026년 3월 2일 07:15'), findsOneWidget);
    await tester.tap(find.text('2026년 3월 2일 07:15'));
    await tester.pump();
    expect(find.text(relative), findsOneWidget);
  });

  testWidgets('a public prayer links to a profile and its follower list', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(850, 1000);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    var followed = false;
    Map<String, Object?> member() => {
      'id': '77',
      'userName': 'prayer-friend',
      'name': '기도 친구',
      'mine': false,
      'followed': followed,
      'followers': followed ? 1 : 0,
      'following': 3,
    };
    final repository = ApiPrayerTopicRepository(
      baseUri: Uri.parse('https://amenmoa.example'),
      accessToken: () async => 'test-token',
      isSignedIn: () => true,
      httpClient: MockClient((request) async {
        const feed = '/api/v1/prayer-feed';
        final Object response;
        switch ((request.method, request.url.path)) {
          case ('GET', feed):
            response = {
              'items': [
                {
                  'id': '31',
                  'author': 'prayer-friend',
                  'authorId': '77',
                  'authorName': '기도 친구',
                  'authorFollowed': followed,
                  'title': '모두의 기도',
                  'body': '',
                  'mine': false,
                  'visibility': 'PUBLIC',
                  'createdAt': '2026-12-09T00:00:00Z',
                },
              ],
            };
          case ('PUT', '$feed/members/77/follow'):
            followed = true;
            response = member();
          case ('GET', '$feed/members/77'):
            response = member();
          case ('GET', '$feed/members/77/topics'):
            response = {
              'items': [
                {
                  'id': '33',
                  'author': 'prayer-friend',
                  'title': '프로필의 공개 기도',
                  'body': '',
                  'mine': false,
                  'visibility': 'PUBLIC',
                  'createdAt': '2026-12-09T00:00:00Z',
                },
              ],
            };
          case ('GET', '$feed/members/77/connections'):
            expect(request.url.queryParameters['list'], 'FOLLOWERS');
            response = {
              'items': [
                {
                  ...member(),
                  'id': '88',
                  'userName': 'signed-in',
                  'mine': true,
                },
              ],
            };
          default:
            fail('Unexpected request: ${request.method} ${request.url}');
        }
        return http.Response(
          jsonEncode(response),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    addTearDown(repository.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: AppShell(userId: 'member', feedRepository: repository),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('전체 공개'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '팔로우'));
    await tester.pumpAndSettle();
    expect(find.text('팔로우 취소'), findsOneWidget);
    await tester.tap(find.text('prayer-friend'));
    await tester.pumpAndSettle();
    expect(find.text('@prayer-friend'), findsOneWidget);
    expect(find.text('프로필의 공개 기도'), findsOneWidget);
    expect(find.text('팔로잉 3'), findsOneWidget);
    await tester.tap(find.text('팔로워 1'));
    await tester.pumpAndSettle();
    expect(find.text('@signed-in'), findsOneWidget);
  });

  testWidgets(
    'home queries the selected source and publishes privately by default',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'account:member:dailyPrayerGoalMinutes': 20,
      });
      final sources = <String>[];
      final posts = <Map<String, dynamic>>[];
      final repository = ApiPrayerTopicRepository(
        baseUri: Uri.parse('https://amenmoa.example'),
        accessToken: () async => 'test-token',
        isSignedIn: () => true,
        httpClient: MockClient((request) async {
          expect(request.url.path, '/api/v1/prayer-feed');
          expect(request.headers['Authorization'], 'Bearer test-token');
          if (request.method == 'POST') {
            posts.add(jsonDecode(request.body) as Map<String, dynamic>);
            return http.Response('{}', 201);
          }
          final source = request.url.queryParameters['source']!;
          sources.add(source);
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'id': '31',
                  'author': '기도친구',
                  'title': source == 'FOLLOWING' ? '친구의 기도' : '오늘의 기도제목',
                  'body': '',
                  'mine': false,
                  'visibility': 'FOLLOWERS',
                  'createdAt': '2026-12-09T00:00:00Z',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      addTearDown(repository.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: AppShell(userId: 'member', feedRepository: repository),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('목표 20분 · 0%'), findsOneWidget);
      expect(find.text('오늘의 기도제목'), findsOneWidget);

      await tester.tap(find.text('팔로잉'));
      await tester.pumpAndSettle();
      expect(find.text('친구의 기도'), findsOneWidget);

      await tester.tap(find.text('기도제목 쓰기'));
      await tester.pumpAndSettle();
      expect(find.text('나만 보기'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).first, '새 기도');
      await tester.enterText(
        find.byType(TextFormField).at(2),
        '#감사, 이웃 #Grace grace',
      );
      await tester.ensureVisible(find.text('기도제목 올리기'));
      await tester.tap(find.text('기도제목 올리기'));
      await tester.pumpAndSettle();
      expect(posts.single['title'], '새 기도');
      expect(posts.single['visibility'], 'PRIVATE');
      expect(posts.single['tags'], ['감사', '이웃', 'Grace']);
      expect(posts.single.containsKey('groupId'), isFalse);
      expect(sources, ['ALL', 'FOLLOWING', 'ALL']);
    },
  );

  testWidgets('feed interactions use the server and persist after refresh', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(850, 1000);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final topic = <String, dynamic>{
      'id': '31',
      'author': '기도친구',
      'title': '기도제목 예시',
      'body': '',
      'mine': false,
      'visibility': 'FOLLOWERS',
      'createdAt': '2026-12-09T00:00:00Z',
      'tags': ['감사'],
    };
    final repository = ApiPrayerTopicRepository(
      baseUri: Uri.parse('https://amenmoa.example'),
      accessToken: () async => 'test-token',
      isSignedIn: () => true,
      httpClient: MockClient((request) async {
        expect(request.headers['Authorization'], 'Bearer test-token');
        final path = request.url.path;
        const feed = '/api/v1/prayer-feed';
        Object response = topic;
        switch ((request.method, path)) {
          case ('GET', feed):
            final source = request.url.queryParameters['source'];
            response = {
              'items': [if (source != 'SAVED' || topic['saved'] == true) topic],
            };
          case ('PUT', '$feed/31/reaction'):
            expect(jsonDecode(request.body), {'type': 'HEART'});
            topic['myReaction'] = 'HEART';
            topic['reactionCounts'] = {'HEART': 1};
          case ('PUT', '$feed/31/repost'):
            topic['reposted'] = true;
            topic['repostCount'] = 1;
          case ('PUT', '$feed/31/bookmark'):
            topic['saved'] = true;
          case ('GET', '$feed/31/comments'):
            response = {'items': []};
          case ('POST', '$feed/31/comments'):
            final data = jsonDecode(request.body) as Map<String, dynamic>;
            expect(data['requestId'], isNotEmpty);
            expect(data['body'], '함께 기도합니다');
            topic['commentCount'] = 1;
            response = {
              'id': '15',
              'author': '나',
              'mine': true,
              'body': data['body'],
              'createdAt': '2026-12-09T00:00:00Z',
            };
          case ('PUT', '$feed/31/comments/15/heart'):
            response = {
              'id': '15',
              'author': '나',
              'mine': true,
              'body': '함께 기도합니다',
              'createdAt': '2026-12-09T00:00:00Z',
              'heartCount': 1,
              'hearted': true,
            };
          default:
            fail('Unexpected request: ${request.method} $path');
        }
        return http.Response(
          jsonEncode(response),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    addTearDown(repository.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: AppShell(userId: 'member', feedRepository: repository),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('#감사'), findsOneWidget);

    for (final label in ['좋아요', '리포스트', '기도제목 저장']) {
      await tester.tap(find.byTooltip(label));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('저장한 글'));
    await tester.pumpAndSettle();
    expect(find.text('기도제목 예시'), findsOneWidget);
    expect(find.byTooltip('좋아요 취소'), findsOneWidget);
    expect(find.byTooltip('리포스트 취소'), findsOneWidget);
    expect(find.byTooltip('저장 취소'), findsOneWidget);

    await tester.tap(find.byTooltip('댓글'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '함께 기도합니다');
    await tester.tap(find.text('댓글 올리기'));
    await tester.pumpAndSettle();
    expect(find.text('함께 기도합니다'), findsOneWidget);
    expect(topic['commentCount'], 1);
    await tester.tap(find.byTooltip('댓글 하트'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('댓글 하트 취소'), findsOneWidget);
    expect(find.text('1'), findsWidgets);
  });

  testWidgets('topic timer links the record and opens the participant list', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(850, 1000);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final records = _PrayerRecords();
    final topic = {
      'id': '31',
      'author': '기도친구',
      'title': '함께 기도할 제목',
      'body': '',
      'mine': false,
      'visibility': 'FOLLOWERS',
      'createdAt': '2026-12-09T00:00:00Z',
      'prayerParticipantCount': 2,
      'prayerSeconds': 195,
    };
    var refreshed = false;
    final repository = ApiPrayerTopicRepository(
      baseUri: Uri.parse('https://amenmoa.example'),
      accessToken: () async => 'test-token',
      isSignedIn: () => true,
      httpClient: MockClient((request) async {
        const feed = '/api/v1/prayer-feed';
        final Object response = switch (request.url.path) {
          feed => {
            'items': [topic],
          },
          '$feed/31' => topic,
          '$feed/31/prayer-participants' => {
            'items': [
              {'nickname': '기도친구'},
              {'nickname': '함께하는친구'},
            ],
          },
          _ => fail('Unexpected request: ${request.url}'),
        };
        if (request.url.path == '$feed/31') refreshed = true;
        return http.Response(
          jsonEncode(response),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    addTearDown(repository.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: AppShell(
          userId: 'member',
          feedRepository: repository,
          recordRepository: records,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final summary = find.text('2명이 총 3분 15초 기도했어요');
    await tester.ensureVisible(summary);
    await tester.tap(summary);
    await tester.pumpAndSettle();
    expect(find.text('함께하는친구'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('이 제목으로 기도하기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('기도 마치기'));
    await tester.pumpAndSettle();
    expect(records.entries.single.toJson()['topicId'], '31');
    expect(refreshed, isTrue);
  });
}

class _PrayerRecords implements PrayerRecordRepository {
  final entries = <PrayerEntry>[];

  @override
  Future<void> create(PrayerEntry entry) async => entries.add(entry);

  @override
  Future<void> delete(String id) async =>
      entries.removeWhere((entry) => entry.id == id);

  @override
  Future<void> importEntries(List<PrayerEntry> entries) async =>
      this.entries.addAll(entries);

  @override
  Future<List<PrayerEntry>> load() async => List.of(entries);
}
