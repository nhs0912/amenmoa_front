import 'dart:convert';

import 'package:amenmoa_front/app/theme/app_theme.dart';
import 'package:amenmoa_front/features/prayer_feed/feed_comments_page.dart';
import 'package:amenmoa_front/features/prayer_feed/prayer_feed.dart';
import 'package:amenmoa_front/features/prayer_topics/data/prayer_topic_repository.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

FeedTopic _sampleTopic() => FeedTopic.fromJson({
  'id': '10',
  'author': '주님만',
  'authorId': 'u-author',
  'title': '함께 기도해 주세요',
  'body': '감사합니다.',
  'mine': false,
  'visibility': 'PUBLIC',
  'commentsEnabled': true,
  'createdAt': '2026-12-16T00:00:00Z',
});

ApiPrayerTopicRepository _commentsRepository({
  required List<Map<String, dynamic>> comments,
  VoidCallback? onDeleted,
}) => ApiPrayerTopicRepository(
  baseUri: Uri.parse('https://amenmoa.example'),
  accessToken: () async => 'test-token',
  isSignedIn: () => true,
  httpClient: MockClient((request) async {
    if (request.method == 'GET' &&
        request.url.path == '/api/v1/prayer-feed/10/comments') {
      return http.Response(
        jsonEncode({'items': comments, 'nextBefore': null}),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (request.url.path.endsWith('/c-reply-1/reaction/PRAY')) {
      expect(request.method, 'PUT');
      return http.Response(
        jsonEncode({
          ...comments.first,
          'myReaction': 'PRAY',
          'reactionCounts': {'PRAY': 1},
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (request.method == 'DELETE' &&
        request.url.path.startsWith('/api/v1/prayer-feed/10/comments/')) {
      final id = request.url.pathSegments.last;
      comments.removeWhere((item) => item['id'] == id);
      onDeleted?.call();
      return http.Response('', 204);
    }
    return http.Response('Not found: ${request.method} ${request.url}', 404);
  }),
);

void main() {
  testWidgets(
    'replies are collapsed by default when 1+ exist and expand/collapse on tap',
    (tester) async {
      final comments = [
        {
          'id': 'c-reply-1',
          'author': '기도의용사',
          'authorId': 'u-me',
          'mine': true,
          'body': '@주님만 아멘!!!',
          'parentId': 'c-1',
          'parentAuthor': '주님만',
          'heartCount': 0,
          'hearted': false,
          'createdAt': '2026-12-16T00:05:00Z',
        },
        {
          'id': 'c-1',
          'author': '주님만',
          'authorId': 'u-author',
          'mine': false,
          'body': '주여 기도합니다!',
          'parentId': null,
          'parentAuthor': null,
          'heartCount': 1,
          'hearted': true,
          'createdAt': '2026-12-16T00:00:00Z',
        },
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: FeedCommentsPage(
              topic: _sampleTopic(),
              repository: _commentsRepository(comments: comments),
              onChanged: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Parent comment is visible, reply is collapsed behind toggle.
      expect(find.text('주여 기도합니다!'), findsOneWidget);
      expect(find.text('@주님만 아멘!!!'), findsNothing);
      expect(find.text('답글 1개 보기'), findsOneWidget);

      // Tapping toggle expands the replies and shows hide button.
      await tester.tap(find.text('답글 1개 보기'));
      await tester.pumpAndSettle();
      expect(find.text('@주님만 아멘!!!'), findsOneWidget);
      expect(find.text('답글 숨기기'), findsOneWidget);

      expect(find.text('🙏  0'), findsNWidgets(2));
      await tester.tap(find.text('🙏  0').last);
      await tester.pumpAndSettle();
      expect(find.text('🙏  1'), findsOneWidget);
      expect(find.text('🙏  0'), findsOneWidget);

      // Tapping hide collapses replies again.
      await tester.tap(find.text('답글 숨기기'));
      await tester.pumpAndSettle();
      expect(find.text('@주님만 아멘!!!'), findsNothing);
      expect(find.text('답글 1개 보기'), findsOneWidget);
    },
  );

  testWidgets(
    'long press shows Share and Delete popover for own comment and Share only for others',
    (tester) async {
      String? copiedText;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copiedText = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      var deleted = false;
      final comments = [
        {
          'id': 'c-mine',
          'author': '기도의용사',
          'authorId': 'u-me',
          'mine': true,
          'body': '저도 함께 기도해요',
          'parentId': null,
          'parentAuthor': null,
          'heartCount': 0,
          'hearted': false,
          'createdAt': '2026-12-16T00:05:00Z',
        },
        {
          'id': 'c-other',
          'author': '주님만',
          'authorId': 'u-author',
          'mine': false,
          'body': '감사합니다',
          'parentId': null,
          'parentAuthor': null,
          'heartCount': 0,
          'hearted': false,
          'createdAt': '2026-12-16T00:00:00Z',
        },
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: FeedCommentsPage(
              topic: _sampleTopic(),
              repository: _commentsRepository(
                comments: comments,
                onDeleted: () => deleted = true,
              ),
              onChanged: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // No inline delete icon button on the comment list.
      expect(find.byIcon(Icons.delete_outline), findsNothing);

      // Long press on another user's comment: Share only, no Delete.
      await tester.longPress(find.text('감사합니다'));
      await tester.pumpAndSettle();
      expect(find.text('공유'), findsOneWidget);
      expect(find.text('삭제'), findsNothing);

      // Tap Share to copy the comment.
      await tester.tap(find.text('공유'));
      await tester.pumpAndSettle();
      expect(copiedText, '주님만: 감사합니다');
      expect(find.text('댓글을 복사했어요.'), findsOneWidget);

      // Long press on own comment: both Share and Delete are shown.
      await tester.longPress(find.text('저도 함께 기도해요'));
      await tester.pumpAndSettle();
      expect(find.text('공유'), findsOneWidget);
      expect(find.text('삭제'), findsOneWidget);

      // Tap Delete -> confirm dialog -> comment removed.
      await tester.tap(find.text('삭제'));
      await tester.pumpAndSettle();
      expect(find.text('댓글을 삭제할까요?'), findsOneWidget);
      await tester.tap(find.text('삭제'));
      await tester.pumpAndSettle();
      expect(deleted, isTrue);
      expect(find.text('저도 함께 기도해요'), findsNothing);
    },
  );

  testWidgets('highlighted reply automatically expands its parent thread', (
    tester,
  ) async {
    final comments = [
      {
        'id': 'c-reply-1',
        'author': '기도의용사',
        'authorId': 'u-me',
        'mine': true,
        'body': '@주님만 아멘!',
        'parentId': 'c-1',
        'parentAuthor': '주님만',
        'heartCount': 0,
        'hearted': false,
        'createdAt': '2026-12-16T00:05:00Z',
      },
      {
        'id': 'c-1',
        'author': '주님만',
        'authorId': 'u-author',
        'mine': false,
        'body': '기도제목입니다',
        'parentId': null,
        'parentAuthor': null,
        'heartCount': 0,
        'hearted': false,
        'createdAt': '2026-12-16T00:00:00Z',
      },
    ];

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: FeedCommentsPage(
            topic: _sampleTopic(),
            repository: _commentsRepository(comments: comments),
            onChanged: (_) {},
            highlightedCommentId: 'c-reply-1',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('@주님만 아멘!'), findsOneWidget);
    expect(find.text('답글 숨기기'), findsOneWidget);
  });
}
