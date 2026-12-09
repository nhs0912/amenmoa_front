import 'dart:convert';

import 'package:amenmoa_front/app/app_shell.dart';
import 'package:amenmoa_front/features/prayer_topics/data/prayer_topic_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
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
  });
}
