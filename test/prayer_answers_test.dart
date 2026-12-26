import 'dart:convert';

import 'package:amenmoa_front/features/prayer_feed/prayer_answers.dart';
import 'package:amenmoa_front/features/prayer_feed/prayer_feed.dart';
import 'package:amenmoa_front/features/prayer_topics/data/prayer_topic_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final mine in [true, false]) {
    testWidgets('prayer answers, author = $mine', (tester) async {
      const date = '2026-01-01T00:00:00Z';
      final keys = <String>{};
      final repository = ApiPrayerTopicRepository(
        baseUri: Uri.parse('https://amenmoa.example'),
        accessToken: () async => 'test-token',
        isSignedIn: () => true,
        httpClient: MockClient((request) async {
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
                {'id': '8', 'body': 'Earlier answer', 'createdAt': date},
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
        await tester.longPress(find.byTooltip('반응 선택'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('❤️  1'));
        await tester.pumpAndSettle();
        expect(find.text('❤️'), findsNothing);
        await tester.tap(find.text('댓글 0'));
        await tester.pumpAndSettle();
        expect(find.text('댓글 1'), findsOneWidget);
        return;
      }
      for (final text in ['First', 'Second']) {
        await tester.tap(find.text('기도 응답 쓰기'));
        await tester.pumpAndSettle();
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
