import 'dart:convert';

import 'package:amenmoa_front/features/prayer_feed/feed_member_page.dart';
import 'package:amenmoa_front/features/prayer_topics/data/prayer_topic_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<List<http.Request>> profile(
    WidgetTester tester, {
    bool mine = false,
  }) async {
    final writes = <http.Request>[];
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 660);
    addTearDown(tester.view.reset);
    final repository = ApiPrayerTopicRepository(
      baseUri: Uri.parse('https://amenmoa.example'),
      accessToken: () async => 'token',
      isSignedIn: () => true,
      httpClient: MockClient((request) async {
        if (request.method != 'GET') {
          writes.add(request);
          return http.Response('', 204);
        }
        if (request.url.path.endsWith('/topics')) {
          return http.Response('{"items":[]}', 200);
        }
        return http.Response(
          jsonEncode({
            'id': '17',
            'userName': 'prayer-friend',
            'mine': mine,
            'followed': !mine,
            'followers': 12,
            'following': 7,
            'topicCount': 3,
          }),
          200,
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: FeedMemberPage(repository: repository, memberId: '17'),
      ),
    );
    await tester.pumpAndSettle();
    return writes;
  }

  testWidgets(
    'profile menus keep account reports distinct from blocks and posts',
    (tester) async {
      final writes = await profile(tester);
      expect(find.text('사용자 차단'), findsNothing);
      expect(find.text('사용자 신고'), findsNothing);
      expect(
        tester.getCenter(find.text('12')).dy,
        tester.getCenter(find.text('3')).dy,
      );
      await tester.tap(find.byTooltip('프로필 옵션'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('사용자 신고'));
      await tester.pumpAndSettle();
      final send = find.widgetWithText(FilledButton, '신고 보내기');
      expect(tester.widget<FilledButton>(send).onPressed, isNull);
      await tester.tap(find.text('다른 사람 사칭'));
      await tester.pumpAndSettle();
      expect(writes, isEmpty);
      tester.view.physicalSize = const Size(660, 320);
      await tester.pumpAndSettle();
      await tester.ensureVisible(send);
      await tester.pumpAndSettle();
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(writes.single.method, 'PUT');
      expect(writes.single.url.path, '/api/v1/prayer-feed/members/17/report');
      expect(jsonDecode(writes.single.body), {'reason': 'IMPERSONATION'});
      expect(find.text('신고가 접수됐어요.'), findsOneWidget);
    },
  );

  testWidgets('cancelled block and unfollow make no requests', (tester) async {
    final writes = await profile(tester);
    await tester.tap(find.byTooltip('프로필 옵션'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('사용자 차단'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '팔로잉'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('닫기'));
    await tester.pumpAndSettle();
    expect(writes, isEmpty);
  });

  testWidgets('own profile has no report or block actions', (tester) async {
    await profile(tester, mine: true);
    expect(find.byTooltip('프로필 옵션'), findsNothing);
    expect(find.text('프로필 사진 변경'), findsOneWidget);
  });
}
