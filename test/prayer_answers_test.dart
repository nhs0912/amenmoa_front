import 'dart:convert';
import 'dart:io';

import 'package:amenmoa_front/features/prayer_feed/topic_photos.dart';

import 'package:amenmoa_front/features/prayer_feed/prayer_answers.dart';
import 'package:amenmoa_front/features/prayer_feed/prayer_feed.dart';
import 'package:amenmoa_front/features/prayer_topics/data/prayer_topic_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test(
    'answer photo order and deletion are independent of topic photos',
    () async {
      final sent = <Object?>[];
      final repository = ApiPrayerTopicRepository(
        baseUri: Uri.parse('https://amenmoa.example'),
        accessToken: () async => 'test-token',
        isSignedIn: () => true,
        httpClient: MockClient((request) async {
          final data = jsonDecode(request.body) as Map<String, dynamic>;
          sent.add(data['photoIds']);
          return http.Response(
            jsonEncode({...data, 'id': '8', 'createdAt': '2026-01-01'}),
            request.method == 'POST' ? 201 : 200,
          );
        }),
      );
      final created = await repository.publishAnswer(
        '31',
        'request',
        'Answer',
        photoIds: ['b', 'a'],
      );
      expect(created.photoIds, ['b', 'a']);
      await repository.updateAnswer('31', '8', 'Answer', photoIds: []);
      expect(sent, [
        ['b', 'a'],
        [],
      ]);
    },
  );
  for (final mine in [true, false]) {
    testWidgets('prayer answers, author = $mine', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const date = '2026-01-01T00:00:00Z';
      final photo = File('assets/design/prayer-forest.jpg').readAsBytesSync();
      final keys = <String>{};
      final repository = ApiPrayerTopicRepository(
        baseUri: Uri.parse('https://amenmoa.example'),
        accessToken: () async => 'test-token',
        isSignedIn: () => true,
        httpClient: MockClient((request) async {
          if (request.url.path.contains('/photos/')) {
            return http.Response.bytes(photo, 200);
          }
          if (request.method == 'PUT' || request.method == 'DELETE') {
            final active = request.method == 'PUT';
            expect(
              request.url.path,
              '/api/v1/prayer-feed/31/answers/8/reaction${active ? '/HEART' : ''}',
            );
            return http.Response(
              jsonEncode({
                'id': '8',
                'body': 'Earlier answer',
                'createdAt': date,
                'myReaction': active ? 'HEART' : null,
                'reactionCounts': {'HEART': active ? 1 : 0},
              }),
              200,
            );
          }
          expect(request.url.path, '/api/v1/prayer-feed/31/answers');
          if (request.method == 'GET') {
            expect(request.url.queryParameters['focus'], mine ? null : '8');
            return http.Response(
              jsonEncode([
                {
                  'id': '8',
                  'body': 'Earlier answer',
                  'createdAt': date,
                  if (mine) 'photoIds': ['c', 'd'],
                },
              ]),
              200,
            );
          }
          final data = jsonDecode(request.body) as Map<String, dynamic>;
          keys.add(data['requestId'] as String);
          return http.Response(
            jsonEncode({
              'id': keys.length.toString(),
              'createdAt': date,
              'body': data['body'],
            }),
            201,
          );
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                PrayerAnswersSection(
                  topic: FeedTopic.fromJson({
                    'id': '31',
                    'title': 'Prayer',
                    'photoIds': ['parent'],
                    'body': '',
                    'mine': mine,
                    'createdAt': date,
                    'author': 'someone',
                    'visibility': 'PUBLIC',
                  }),
                  repository: repository,
                  onComments: (answer, changed) {
                    expect(answer.id, '8');
                    changed(1);
                  },
                  focus: mine ? null : '8',
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Earlier answer'), findsOneWidget);
      if (!mine) {
        expect(find.text('기도 응답 쓰기'), findsNothing);
        await tester.tap(find.byTooltip('반응 선택'));
        await tester.pumpAndSettle();
        expect(find.text('❤️'), findsOneWidget);
        await tester.tap(find.byTooltip('반응 선택'));
        await tester.pumpAndSettle();
        expect(find.text('❤️'), findsNothing);
        await tester.tap(find.text('댓글 0'));
        await tester.pumpAndSettle();
        expect(find.text('댓글 1'), findsOneWidget);
        return;
      }
      expect(tester.widget<TopicGallery>(find.byType(TopicGallery)).ids, [
        'c',
        'd',
      ]);
      await tester.ensureVisible(find.byIcon(Icons.more_horiz));
      await tester.tap(find.byIcon(Icons.more_horiz));
      await tester.pumpAndSettle();
      await tester.tap(find.text('수정'));
      await tester.pumpAndSettle();
      expect(find.text('2 / 10'), findsOneWidget);
      await tester.ensureVisible(find.text('취소'));
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();
      for (final text in ['First', 'Second']) {
        await tester.ensureVisible(find.text('기도 응답 쓰기'));
        await tester.tap(find.text('기도 응답 쓰기'));
        await tester.pumpAndSettle();
        expect(find.text("0 / 10"), findsOneWidget);
        await tester.enterText(find.byType(TextField), text);
        await tester.pump();
        await tester.ensureVisible(find.text('응답 나누기'));
        await tester.tap(find.text('응답 나누기'));
        await tester.pumpAndSettle();
        expect(find.text(text), findsOneWidget);
      }
      expect(keys.length, 2);
    });
  }
}
