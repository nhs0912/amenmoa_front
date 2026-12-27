import 'dart:convert';

import 'package:amenmoa_front/features/experience/experience.dart';
import 'package:amenmoa_front/features/prayer_feed/prayer_notification.dart';
import 'package:amenmoa_front/features/prayer_feed/notification_preferences_setting.dart';
import 'package:amenmoa_front/features/prayer_feed/notifications_page.dart';
import 'package:amenmoa_front/features/prayer_topics/data/prayer_topic_repository.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  http.Response jsonResponse(Object value) => http.Response(
    jsonEncode(value),
    200,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  ApiPrayerTopicRepository repository(
    Future<http.Response> Function(http.Request) handle,
  ) {
    final api = ApiPrayerTopicRepository(
      baseUri: Uri.parse('https://amenmoa.example'),
      accessToken: () async => 'test-token',
      isSignedIn: () => true,
      httpClient: MockClient(handle),
    );
    addTearDown(api.dispose);
    return api;
  }

  const feed = '/api/v1/prayer-feed';

  testWidgets('opening an invitation marks it read and loads just that group', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var read = false;
    var notificationChanges = 0;
    final api = repository((request) async {
      switch ((request.method, request.url.path)) {
        case ('GET', '$feed/notifications'):
          return jsonResponse({
            'items': [
              {
                'id': '12',
                'kind': 'GROUP_INVITE',
                'targetId': '4',
                'title': '아침 기도 모임',
                'createdAt': '2026-12-12T09:00:00Z',
                'read': read,
              },
            ],
          });
        case ('PUT', '$feed/notifications/12/read'):
          read = true;
          return http.Response('', 204);
        case ('GET', '$feed/group-invitations'):
          expect(request.url.queryParameters, {'group': '4'});
          return jsonResponse([
            {'id': '4', 'name': '아침 기도 모임', 'inviter': '기도친구'},
          ]);
        default:
          fail('Unexpected request: ${request.method} ${request.url}');
      }
    });
    final store = PrayerStore();
    addTearDown(store.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: NotificationsPage(
          store: store,
          repository: api,
          onRead: () => notificationChanges++,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel('읽지 않음'), findsOneWidget);
    await tester.tap(find.text('새 모임 초대'));
    await tester.pumpAndSettle();
    expect(read, isTrue);
    expect(find.text('가입 요청'), findsOneWidget);
    expect(notificationChanges, 2);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('읽지 않음'), findsNothing);
    semantics.dispose();
  });

  testWidgets('the tagged prayer digest shows per-topic prayer totals', (
    tester,
  ) async {
    final api = repository((request) async {
      switch ((request.method, request.url.path)) {
        case ('GET', '$feed/notifications'):
          return jsonResponse({
            'items': [
              {
                'id': '18',
                'kind': 'MENTION_DIGEST',
                'targetId': '7',
                'title': '2026-12-11',
                'createdAt': '2026-12-11T21:00:00Z',
                'read': false,
              },
            ],
          });
        case ('PUT', '$feed/notifications/18/read'):
          return http.Response('', 204);
        case ('GET', '$feed/notifications/mention-digests/7'):
          return jsonResponse({
            'day': '2026-12-11',
            'topics': [
              {
                'topicId': '41',
                'title': '함께한 기도',
                'participants': 2,
                'seconds': 185,
              },
            ],
          });
        default:
          fail('Unexpected request: ${request.method} ${request.url}');
      }
    });
    final store = PrayerStore();
    addTearDown(store.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: NotificationsPage(store: store, repository: api),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('어제 나를 위한 기도'));
    await tester.pumpAndSettle();
    expect(find.text('함께한 기도'), findsOneWidget);
    expect(find.text('2명 참여 · 3분 5초'), findsOneWidget);
  });

  testWidgets(
    'comment alerts show a preview and open a themed prayer and comments page',
    (tester) async {
      var showPreview = true;
      Map<String, Object?> alert() => {
        'id': '9',
        'kind': 'COMMENT',
        'targetId': '41',
        'title': '기도 제목 예시',
        'createdAt': '2026-12-12T09:00:00Z',
        'read': true,
        'commentId': '7',
        'previewEnabled': showPreview,
        'preview': showPreview ? '함께 기도할게요' : null,
      };
      final api = repository((request) async {
        switch ((request.method, request.url.path)) {
          case ('GET', '$feed/notifications'):
            return jsonResponse({
              'items': [alert()],
            });
          case ('GET', '$feed/notifications/9'):
            return jsonResponse(alert());
          case ('PUT', '$feed/41/open'):
            return jsonResponse({
              'id': '41',
              'author': '기도친구',
              'title': '기도 제목 예시',
              'body': '기도 내용입니다.',
              'createdAt': '2026-12-12T08:00:00Z',
              'mine': false,
              'visibility': 'PUBLIC',
            });
          case ('GET', '$feed/41/comments'):
            return jsonResponse({
              'items': [
                {
                  'id': '7',
                  'author': '함께기도',
                  'body': '함께 기도할게요',
                  'createdAt': '2026-12-12T09:00:00Z',
                  'mine': false,
                },
              ],
            });
          default:
            fail('Unexpected request: ${request.method} ${request.url}');
        }
      });
      final store = PrayerStore();
      addTearDown(store.dispose);
      Widget app(int key, {String? notificationId}) => MaterialApp(
        key: ValueKey(key),
        home: NotificationsPage(
          store: store,
          repository: api,
          initialNotificationId: notificationId,
        ),
      );
      await tester.pumpWidget(app(1));
      await tester.pumpAndSettle();
      expect(find.text('함께 기도할게요'), findsOneWidget);

      showPreview = false;
      await tester.pumpWidget(app(2));
      await tester.pumpAndSettle();
      expect(find.text('함께 기도할게요'), findsNothing);
      expect(find.text('기도 제목 예시'), findsNothing);
      await tester.tap(find.text('내 기도제목에 새 댓글'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, '기도글과 댓글'), findsOneWidget);
      expect(find.text('기도 내용입니다.'), findsOneWidget);
      expect(find.text('함께 기도할게요', findRichText: true), findsOneWidget);
      expect(find.text('기도글 전체 보기'), findsOneWidget);
      await tester.pumpWidget(app(3, notificationId: '9'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, '기도글과 댓글'), findsOneWidget);
      expect(find.text('기도 내용입니다.'), findsOneWidget);
    },
  );

  testWidgets('push preferences save the selected notification category', (
    tester,
  ) async {
    Map<String, Object> settings = {
      'groupInvite': true,
      'comments': false,
      'roomStart': false,
      'pushPreviews': false,
    };
    final api = repository((request) async {
      expect(request.url.path, '$feed/notifications/preferences');
      if (request.method == 'PUT') {
        settings = (jsonDecode(request.body) as Map).cast<String, Object>();
      }
      return jsonResponse(settings);
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: NotificationPreferencesSetting(repository: api),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final comments = find.widgetWithText(SwitchListTile, '댓글·답글');
    await tester.ensureVisible(comments);
    await tester.tap(comments);
    await tester.pumpAndSettle();
    expect(settings, {
      'groupInvite': true,
      'comments': true,
      'roomStart': false,
      'roomInvite': true,
      'mentions': true,
      'mentionDigest': true,
      'followAlerts': true,
      'sharePrayerStart': true,
      'notificationPreviews': true,
      'pushPreviews': false,
      'heartAlerts': true,
      'timerStartAlerts': true,
    });
    final invite = find.widgetWithText(SwitchListTile, '라이브 기도방 초대');
    await tester.ensureVisible(invite);
    await tester.tap(invite);
    await tester.pumpAndSettle();
    expect(settings['roomInvite'], isFalse);
    expect(settings['roomStart'], isFalse);

    final lockScreen = find.byType(DropdownButton<PushPreviewMode>);
    await tester.ensureVisible(lockScreen);
    await tester.tap(lockScreen);
    await tester.pumpAndSettle();
    await tester.tap(find.text('제목만 표시').last);
    await tester.pumpAndSettle();
    expect(settings['pushPreviewMode'], 'TITLE');
    expect(settings['pushPreviews'], isTrue);
    expect(settings['notificationPreviews'], isTrue);
  });
}
