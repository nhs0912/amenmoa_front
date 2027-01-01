import 'dart:async';
import 'dart:convert';

import 'package:amenmoa_front/app/app_shell.dart';
import 'package:amenmoa_front/features/experience/experience.dart'
    show PrayerStore, SetupPage;
import 'package:amenmoa_front/features/experience/prayer_record.dart';
import 'package:amenmoa_front/features/prayer_feed/feed_presentation.dart';
import 'package:amenmoa_front/features/prayer_feed/home_feed_page.dart';
import 'package:amenmoa_front/features/prayer_feed/prayer_feed.dart';
import 'package:amenmoa_front/features/prayer_feed/topic_composer_page.dart';
import 'package:amenmoa_front/features/prayer_topics/data/prayer_topic_repository.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response? _archiveProfile(String path) => switch (path) {
  '/api/v1/prayer-feed/members/me' => http.Response(
    '{"id":"15","userName":"me","mine":true,"followed":false,"followers":0,"following":0}',
    200,
  ),
  '/api/v1/prayer-feed/members/15/topics' => http.Response('{"items":[]}', 200),
  _ => null,
};

void main() {
  testWidgets(
    'quick compose opens from every main tab and cancel preserves the tab',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 760);
      addTearDown(tester.view.reset);
      final repository = ApiPrayerTopicRepository(
        baseUri: Uri.parse('https://example.org'),
        accessToken: () async => 'token',
        isSignedIn: () => true,
        httpClient: MockClient((req) async => http.Response('{}', 503)),
      );
      addTearDown(repository.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: AppShell(userId: 'member', feedRepository: repository),
        ),
      );
      await tester.pumpAndSettle();
      for (var i = 0; i < 5; i++) {
        await tester.tap(find.byType(NavigationDestination).at(i));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('quick-compose')));
        await tester.pumpAndSettle();
        expect(find.byType(TopicComposerPage), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<NavigationBar>(find.byType(NavigationBar))
              .selectedIndex,
          i,
        );
      }
    },
  );

  testWidgets(
    'the prayer feed suggests public accounts and follows from a card',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      var memberId = '2';
      final store = PrayerStore();
      addTearDown(store.dispose);
      const feed = '/api/v1/prayer-feed';
      var followed = false;
      Map<String, Object> profile(
        String id,
        String userName, {
        bool privateProfile = false,
      }) => {
        'id': id,
        'userName': userName,
        'mine': false,
        'followed': followed,
        'privateProfile': privateProfile,
        'followers': 0,
        'following': 0,
      };
      final repository = ApiPrayerTopicRepository(
        baseUri: Uri.parse('https://amenmoa.example'),
        accessToken: () async => 'test-token',
        isSignedIn: () => true,
        httpClient: MockClient((request) async {
          final result = switch ((request.method, request.url.path)) {
            ('GET', feed) => {'items': []},
            ('GET', '$feed/members/recommended') => [
              profile(memberId, memberId == '2' ? 'grace' : 'hope'),
              profile('3', 'private-user', privateProfile: true),
            ],
            ('PUT', '$feed/members/2/follow') => () {
              followed = true;
              return profile('2', 'grace');
            }(),
            _ => throw StateError('Unexpected request ${request.url.path}'),
          };
          return http.Response(
            jsonEncode(result),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      Future<void> openFeed(PrayerStore account) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: HomeFeedPage(store: account, repository: repository),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await openFeed(store);
      expect(find.text('함께 기도할 사람'), findsOneWidget);
      expect(find.text('@grace'), findsOneWidget);
      expect(find.text('@private-user'), findsNothing);
      final header = find.text('함께 기도할 사람');
      final count = find.descendant(
        of: find.byType(Badge),
        matching: find.text('1'),
      );
      await tester.ensureVisible(header);
      await tester.tap(header);
      await tester.pumpAndSettle();
      expect(find.text('@grace'), findsNothing);
      expect(count, findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      final reopened = PrayerStore();
      addTearDown(reopened.dispose);
      await openFeed(reopened);
      expect(count, findsOneWidget);
      expect(find.text('@grace'), findsNothing);

      memberId = '4';
      await tester.pumpWidget(const SizedBox.shrink());
      await openFeed(reopened);
      expect(find.text('@hope'), findsOneWidget);

      memberId = '2';
      await tester.pumpWidget(const SizedBox.shrink());
      await openFeed(reopened);
      await tester.tap(header);
      await tester.pumpAndSettle();
      expect(find.text('@grace'), findsNothing);
      await tester.tap(header);
      await tester.pumpAndSettle();
      expect(find.text('@grace'), findsOneWidget);
      final follow = find.text('팔로우');
      await tester.ensureVisible(follow);
      await tester.tap(follow);
      await tester.pumpAndSettle();
      expect(followed, isTrue);
      expect(find.text('@grace'), findsNothing);
    },
  );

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

  testWidgets(
    'post menu edits and deletes, and the heart filter removes unhearted posts',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(850, 1050);
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      var deleted = false;
      var hearted = true;
      var commentsEnabled = true;
      var visibility = 'PUBLIC';
      var title = '나의 첫 기도';
      Map<String, Object?> topic() => {
        'id': '31',
        'author': '기도친구',
        'mine': true,
        'title': title,
        'body': '함께 기도해요',
        'visibility': visibility,
        'createdAt': '2026-12-09T00:00:00Z',
        'myReaction': hearted ? 'HEART' : null,
        'commentsEnabled': commentsEnabled,
      };
      final repository = ApiPrayerTopicRepository(
        baseUri: Uri.parse('https://amenmoa.example'),
        accessToken: () async => 'test-token',
        isSignedIn: () => true,
        httpClient: MockClient((request) async {
          const feed = '/api/v1/prayer-feed';
          final response = switch ((request.method, request.url.path)) {
            ('GET', feed) => {
              'items': [
                if (!deleted &&
                    (request.url.queryParameters['source'] != 'LIKED' ||
                        hearted))
                  topic(),
              ],
            },
            ('PUT', '$feed/31/settings') => () {
              final settings = jsonDecode(request.body) as Map;
              if (settings.containsKey('visibility')) {
                expect(settings, {'visibility': 'PRIVATE'});
                visibility = 'PRIVATE';
              } else {
                expect(settings, {'commentsEnabled': false});
                commentsEnabled = false;
              }
              return topic();
            }(),
            ('GET', '$feed/31/comments') => {'items': []},
            ('PUT', '$feed/31/open') => {...topic(), 'readerCount': 17},
            ('GET', '$feed/members/me') => {
              'id': '15',
              'userName': 'my-name',
              'mine': true,
              'followed': false,
              'followers': 0,
              'following': 0,
            },
            ('GET', '$feed/members/15/topics') => {
              'items': [topic()],
            },
            ('DELETE', '$feed/31/reaction') => () {
              hearted = false;
              return topic();
            }(),
            ('PUT', '$feed/31') => () {
              final post = jsonDecode(request.body) as Map;
              expect(post['body'], '함께 기도해요');
              expect(post['visibility'], 'PUBLIC');
              expect(post.containsKey('groupId'), isFalse);
              visibility = post['visibility'] as String;
              title = post['title'] as String;
              return topic();
            }(),
            ('DELETE', '$feed/31') => () {
              deleted = true;
              return null;
            }(),
            _ => fail('Unexpected request: ${request.method} ${request.url}'),
          };
          return response == null
              ? http.Response('', 204)
              : http.Response(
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

      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap(find.byIcon(Icons.person_outline).hitTestable().last);
      await tap(find.text(title));
      expect(find.text('기도제목 상세'), findsOneWidget);
      expect(find.text('함께 기도해요'), findsOneWidget);
      expect(find.text('17'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tap(find.text('하트 누른 기도'));
      expect(find.text(title), findsOneWidget);
      await tester.longPress(find.byTooltip('반응 선택'));
      await tester.pumpAndSettle();
      await tap(find.textContaining('❤️').last);
      expect(find.text(title), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tap(find.byIcon(Icons.home_outlined).hitTestable().last);
      await tap(find.byTooltip('기도제목 메뉴'));
      await tap(find.text('댓글 끄기'));
      await tap(find.byTooltip('댓글 꺼짐'));
      expect(find.text('댓글이 꺼져 있어요.'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();

      await tap(find.byTooltip('기도제목 메뉴'));
      await tap(find.text('공개 범위 변경'));
      await tap(find.byType(DropdownButton<FeedVisibility>));
      await tap(find.text('나만 보기').last);
      await tap(find.widgetWithText(FilledButton, '저장'));
      expect(visibility, 'PRIVATE');
      expect(find.text('나만 보기'), findsOneWidget);

      await tap(find.byTooltip('기도제목 메뉴'));
      await tap(find.text('기도제목 수정'));
      expect(find.text('나만 보기'), findsOneWidget);
      await tap(find.byType(DropdownButton<FeedVisibility>));
      await tap(find.text('전체 공개').last);
      await tester.enterText(find.byType(TextFormField).first, '수정한 기도제목');
      await tap(find.text('수정 저장'));
      expect(visibility, 'PUBLIC');
      expect(find.text('수정한 기도제목'), findsOneWidget);
      await tap(find.byTooltip('기도제목 메뉴'));
      await tap(find.text('기도제목 삭제'));
      expect(deleted, isFalse);
      await tap(find.text('삭제'));
      expect(deleted, isTrue);
      expect(find.text('수정한 기도제목'), findsNothing);
    },
  );

  testWidgets(
    'a gathering opens its own feed and defaults new posts to its members',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(850, 1050);
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final posts = <Map>[];
      var transferred = false;
      var approved = false;
      final repository = ApiPrayerTopicRepository(
        baseUri: Uri.parse('https://amenmoa.example'),
        accessToken: () async => 'test-token',
        isSignedIn: () => true,
        httpClient: MockClient((request) async {
          const feed = '/api/v1/prayer-feed';
          final response = switch ((request.method, request.url.path)) {
            ('GET', feed) => {'items': []},
            ('GET', '$feed/groups/discover') => [],
            ('GET', '$feed/group-requests') => [
              {
                'id': '55',
                'groupId': '2',
                'groupName': '신청 모임',
                'nickname': 'newfriend',
                'updatedAt': '2026-12-09T00:00:00Z',
                'status': request.url.queryParameters['received'] != 'true'
                    ? 'REJECTED'
                    : approved
                    ? 'APPROVED'
                    : 'PENDING',
              },
            ],
            ('PUT', '$feed/groups/2/requests/55') => () {
              approved = jsonDecode(request.body)['approve'] == true;
              return {};
            }(),
            ('GET', '$feed/group-invitations') => [],
            ('GET', '$feed/groups/2/announcements') => [],

            ('GET', '$feed/groups') => [
              {'id': '2', 'name': '주일 모임'},
            ],
            ('GET', '$feed/groups/2/topics') => {'items': []},
            ('GET', '$feed/groups/2/members') => [
              {'id': '1', 'nickname': 'leader', 'owner': true, 'mine': true},
              {'id': '42', 'nickname': 'successor', 'name': '기도 멤버'},
            ],
            ('PUT', '$feed/groups/2/owner/42') => () {
              transferred = true;
              return {};
            }(),
            ('POST', feed) => () {
              final post = jsonDecode(request.body) as Map<String, dynamic>;
              posts.add(post);
              return {
                ...post,
                'id': '55',
                'author': 'leader',
                'mine': true,
                'createdAt': '2026-12-09T00:00:00Z',
              };
            }(),
            _ => fail('Unexpected request: ${request.method} ${request.url}'),
          };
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
      await tester.tap(find.widgetWithText(NavigationDestination, '함께'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('모임 가입 요청'));
      await tester.pumpAndSettle();
      expect(find.text('가입 거절'), findsOneWidget);
      await tester.tap(find.text('받은 요청'));
      await tester.pumpAndSettle();
      expect(find.text('@newfriend'), findsOneWidget);
      await tester.tap(find.text('승인'));
      await tester.pumpAndSettle();
      expect(find.text('가입 승인'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('주일 모임'));
      await tester.pumpAndSettle();
      expect(find.text('모임 피드'), findsOneWidget);
      await tester.tap(find.text('기도제목 쓰기'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, '모임의 기도제목');
      expect(find.text('주일 모임 멤버에게 공개'), findsOneWidget);
      await tester.ensureVisible(find.text('기도제목 올리기'));
      await tester.tap(find.text('기도제목 올리기'));
      await tester.pumpAndSettle();
      expect(posts.single['visibility'], 'GROUP');
      expect(posts.single['groupId'], '2');
      expect(find.text('모임 피드'), findsOneWidget);
      await tester.tap(find.text('모임 멤버'));
      await tester.pumpAndSettle();
      final panel = find.byKey(const ValueKey('group-members-panel'));
      expect(tester.getSize(panel).height, lessThan(320));
      for (final label in ['2', '모임장', '나', '@leader', '@successor']) {
        expect(
          find.descendant(of: panel, matching: find.text(label)),
          findsOneWidget,
        );
      }
      await tester.tap(find.byTooltip('닫기').last);
      await tester.pumpAndSettle();
      expect(panel, findsNothing);
      await tester.tap(find.text('모임 멤버'));
      await tester.pumpAndSettle();
      expect(find.text('기도 멤버'), findsOneWidget);
      await tester.tap(find.byTooltip('멤버 관리'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('내보내기'));
      await tester.pumpAndSettle();
      expect(find.text('멤버를 내보낼까요?'), findsOneWidget);
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('모임 멤버'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('멤버 관리'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('모임장 넘기기'));
      await tester.pumpAndSettle();
      expect(transferred, isFalse);
      await tester.tap(find.text('모임장 넘기기'));
      await tester.pumpAndSettle();
      expect(transferred, isTrue);
      expect(find.text('주일 모임'), findsOneWidget);
    },
  );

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
          case ('PUT', '$feed/31/open'):
            response = {
              'id': '31',
              'author': 'prayer-friend',
              'authorId': '77',
              'title': '모두의 기도',
              'body': '자세한 기도 내용',
              'mine': false,
              'visibility': 'PUBLIC',
              'createdAt': '2026-12-09T00:00:00Z',
            };
          case ('PUT', '$feed/members/77/follow'):
            followed = true;
            response = member();
          case ('GET', '$feed/members/77'):
            response = member();
          case ('PUT', '$feed/33/open'):
            response = {
              'id': '33',
              'author': 'prayer-friend',
              'authorId': '77',
              'title': '프로필의 공개 기도',
              'body': '프로필에서 연 상세 내용',
              'mine': false,
              'visibility': 'FOLLOWERS',
              'createdAt': '2026-12-09T00:00:00Z',
            };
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
    await tester.tap(find.text('모두의 기도'));
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();
    expect(find.text('기도제목 상세'), findsOneWidget);
    expect(find.text('자세한 기도 내용'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    Future<void> checkFollowPosition(String label) async {
      for (final size in const [
        Size(375, 812),
        Size(812, 375),
        Size(850, 1000),
      ]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        // Landscape can put the first lazy card outside the build cache.
        final feed = find
            .descendant(
              of: find.byType(HomeFeedPage),
              matching: find.byType(CustomScrollView),
            )
            .first;
        await tester.scrollUntilVisible(
          find.widgetWithText(FeedFollowButton, label),
          120,
          scrollable: find
              .descendant(of: feed, matching: find.byType(Scrollable))
              .first,
        );
        await tester.pumpAndSettle();
        final author = tester.getRect(find.text('prayer-friend'));
        final button = tester.getRect(
          find.widgetWithText(FeedFollowButton, label),
        );
        expect(button.left - author.right, closeTo(14, 1));
        expect(button.center.dy, closeTo(author.center.dy, 1));
        expect(tester.takeException(), isNull);
      }
    }

    await checkFollowPosition('팔로우');
    await tester.tap(find.widgetWithText(FeedFollowButton, '팔로우'));
    await tester.pumpAndSettle();
    expect(find.text('팔로우 취소'), findsOneWidget);
    await checkFollowPosition('팔로우 취소');
    await tester.tap(find.text('prayer-friend'));
    await tester.pumpAndSettle();
    expect(find.text('@prayer-friend'), findsOneWidget);
    expect(find.text('프로필의 공개 기도'), findsOneWidget);
    await tester.tap(find.text('프로필의 공개 기도'));
    await tester.pumpAndSettle();
    expect(find.text('기도제목 상세'), findsOneWidget);
    expect(find.text('프로필에서 연 상세 내용'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('팔로잉'), findsWidgets);
    expect(find.text('3'), findsWidgets);
    await tester.tap(find.text('팔로워'));
    await tester.pumpAndSettle();
    expect(find.text('@signed-in'), findsOneWidget);
  });

  testWidgets(
    'home queries the selected source and publishes privately by default',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(850, 1000);
      addTearDown(tester.view.reset);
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
          if (_archiveProfile(request.url.path) case final profile?) {
            return profile;
          }
          if (request.url.path == '/api/v1/prayer-feed/following') {
            return http.Response(
              '[{"id":"42","nickname":"기도친구"}]',
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          expect(request.url.path, '/api/v1/prayer-feed');
          expect(request.headers['Authorization'], 'Bearer test-token');
          if (request.method == 'POST') {
            final post = jsonDecode(request.body) as Map<String, dynamic>;
            posts.add(post);
            return http.Response(
              jsonEncode({
                ...post,
                'id': 'post-${posts.length}',
                'author': 'my-account',
                'mine': true,
                'createdAt': '2026-12-09T00:00:00Z',
              }),
              201,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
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
                if (source == 'MINE')
                  for (final (index, post) in posts.indexed)
                    {
                      ...post,
                      'id': 'post-${index + 1}',
                      'author': 'my-account',
                      'mine': true,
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
      expect(find.byType(DropdownButton<FeedSource>), findsNothing);
      expect(find.text('오늘의 기도제목'), findsOneWidget);

      await tester.tap(find.widgetWithText(ChoiceChip, '팔로잉'));
      await tester.pumpAndSettle();
      expect(find.text('친구의 기도'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('quick-compose')));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(DropdownButton<FeedVisibility>, '나만 보기'),
        findsOneWidget,
      );
      final titleField = find.byType(TextFormField).first;
      await tester.enterText(titleField, '오늘 기도');
      final editor = tester.widget<EditableText>(
        find.descendant(of: titleField, matching: find.byType(EditableText)),
      );
      editor.controller.selection = const TextSelection.collapsed(offset: 2);
      await tester.tap(find.byTooltip('이모지 추가').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('🙏'));
      await tester.pumpAndSettle();
      expect(editor.focusNode.hasFocus, isTrue);
      expect(editor.controller.text, '오늘🙏 기도');
      expect(
        editor.controller.selection,
        const TextSelection.collapsed(offset: 4),
      );

      await tester.enterText(titleField, '새 기도 @기도');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ActionChip, '@기도친구'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('이모지 추가').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('🙏'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).at(2),
        '#감사, 이웃 #Grace grace',
      );
      await tester.pumpAndSettle();
      final tagBox = find.widgetWithText(InputDecorator, '태그 (선택)');
      for (final tag in ['#감사', '#이웃', '#Grace']) {
        expect(
          find.descendant(
            of: tagBox,
            matching: find.widgetWithText(InputChip, tag),
          ),
          findsOneWidget,
        );
      }
      expect(
        tester
            .widget<TextFormField>(find.byType(TextFormField).at(2))
            .controller!
            .text,
        'grace',
      );
      await tester.ensureVisible(find.text('기도제목 올리기'));
      await tester.tap(find.text('기도제목 올리기'));
      await tester.pumpAndSettle();
      expect(posts.single['title'], '새 기도 @기도친구');
      expect(posts.single['body'], '🙏');
      expect(posts.single['visibility'], 'PRIVATE');
      expect(posts.single['tags'], ['감사', '이웃', 'Grace']);
      expect(posts.single.containsKey('groupId'), isFalse);
      expect(sources, ['ALL', 'FOLLOWING', 'ALL']);
      await tester.tap(find.text('지금 기도하기'));
      await tester.pumpAndSettle();
      expect(find.text('기도바구니'), findsOneWidget);
      await tester.tap(find.text('기도제목 추가'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, '바구니에서 만든 기도');
      await tester.enterText(find.byType(TextFormField).at(1), '함께 기도할 내용');
      await tester.enterText(find.byType(TextFormField).at(2), '@기도친구');
      await tester.ensureVisible(find.text('기도제목 올리기'));
      await tester.tap(find.text('기도제목 올리기'));
      await tester.pumpAndSettle();
      expect(posts.last['tags'], ['@기도친구']);
      expect(
        tester
            .widget<CheckboxListTile>(
              find.widgetWithText(CheckboxListTile, '바구니에서 만든 기도'),
            )
            .value,
        isTrue,
      );
      expect(find.text('기도 순서 1'), findsOneWidget);
      expect(find.text('바구니 기도 시작'), findsOneWidget);

      Navigator.of(tester.element(find.byType(SetupPage))).pop();
      await tester.pumpAndSettle();
      expect(sources.last, 'ALL');
      await tester.tap(find.widgetWithText(NavigationDestination, '기도'));
      await tester.pumpAndSettle();
      expect(find.text('목표 20분 · 0%'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.person_outline).hitTestable().last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('내 기도'));
      await tester.pumpAndSettle();
      expect(sources.last, 'MINE');
      await tester.scrollUntilVisible(
        find.text('바구니에서 만든 기도'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('바구니에서 만든 기도'), findsOneWidget);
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
    final heartMember = {'id': '77', 'nickname': '팔로우하는친구', 'name': '은혜'};
    final firstHeart = Completer<void>();
    final heartRequests = <String>[];
    final repository = ApiPrayerTopicRepository(
      baseUri: Uri.parse('https://amenmoa.example'),
      accessToken: () async => 'test-token',
      isSignedIn: () => true,
      httpClient: MockClient((request) async {
        expect(request.headers['Authorization'], 'Bearer test-token');
        final path = request.url.path;
        const feed = '/api/v1/prayer-feed';
        Object response = topic;
        if (_archiveProfile(request.url.path) case final profile?) {
          return profile;
        }
        switch ((request.method, path)) {
          case ('GET', feed):
            final source = request.url.queryParameters['source'];
            response = {
              'items': [if (source != 'SAVED' || topic['saved'] == true) topic],
            };
          case ('PUT', '$feed/31/reaction'):
            if (jsonDecode(request.body)['type'] == 'PRAISE') {
              topic['myReaction'] = 'PRAISE';
              topic['reactionCounts'] = {'HEART': 1, 'PRAY': 2, 'PRAISE': 1};
              break;
            }
            heartRequests.add(request.method);
            await firstHeart.future;
            expect(jsonDecode(request.body), {'type': 'HEART'});
            topic['myReaction'] = 'HEART';
            topic['reactionCounts'] = {'HEART': 1};
            topic['followedHearts'] = [heartMember];
          case ('DELETE', '$feed/31/reaction'):
            heartRequests.add(request.method);
            topic.remove('myReaction');
            topic.remove('reactionCounts');
            topic.remove('followedHearts');
          case ('GET', '$feed/31/hearts'):
            response = {
              'items': [
                if (request.url.queryParameters['q'] != '없는 이름') heartMember,
              ],
            };
          case ('PUT', '$feed/members/77/follow'):
            response = {
              'id': '77',
              'userName': '팔로우하는친구',
              'name': '은혜',
              'mine': false,
              'followed': true,
              'followers': 1,
              'following': 0,
            };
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
              'author': '기도친구',
              'mine': true,
              'body': data['body'],
              'createdAt': '2026-12-09T00:00:00Z',
            };
          case ('PUT', '$feed/31/comments/15/heart'):
            response = {
              'id': '15',
              'author': '기도친구',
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

    Future<void> doubleTapTitle() async {
      final title = find.text('기도제목 예시');
      await tester.ensureVisible(title);
      await tester.tap(title);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(title);
      await tester.pump();
    }

    await doubleTapTitle();
    expect(heartRequests, ['PUT']);
    expect(find.text('기도제목 상세'), findsNothing);
    final prayerButton = find.ancestor(
      of: find.text('함께 기도하기'),
      matching: find.byWidgetPredicate((widget) => widget is FilledButton),
    );
    expect(tester.widget<FilledButton>(prayerButton).onPressed, isNotNull);
    firstHeart.complete();
    await tester.pumpAndSettle();
    expect(topic['reactionCounts'], {'HEART': 1});
    await doubleTapTitle();
    await tester.pumpAndSettle();
    expect(heartRequests, ['PUT', 'DELETE']);
    expect(topic.containsKey('myReaction'), isFalse);
    Future<void> openReactions() async {
      await tester.ensureVisible(find.byTooltip('반응 선택'));
      await tester.longPress(find.byTooltip('반응 선택'));
      await tester.pumpAndSettle();
    }

    await openReactions();
    await tester.tap(find.text('🙌'));
    await tester.pumpAndSettle();
    expect(find.text('❤️🙏🙌'), findsOneWidget);
    expect(
      find.descendant(of: find.byTooltip('반응 선택'), matching: find.text('4')),
      findsOneWidget,
    );
    final selectedPraise = find.descendant(
      of: find.byTooltip('반응 선택'),
      matching: find.text('🙌'),
    );
    expect(selectedPraise, findsOneWidget);
    await openReactions();
    await tester.tap(find.widgetWithText(IconButton, '🙌'));
    await tester.pumpAndSettle();
    expect(selectedPraise, findsNothing);
    expect(topic.containsKey('myReaction'), isFalse);

    expect(
      find.descendant(
        of: find.byTooltip('리포스트'),
        matching: find.byIcon(Icons.repeat),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byTooltip('기도제목 저장'),
        matching: find.byIcon(Icons.bookmark_border),
      ),
      findsOneWidget,
    );
    await openReactions();
    await tester.tap(find.text('❤️'));
    await tester.pumpAndSettle();
    for (final label in ['리포스트', '기도제목 저장']) {
      await tester.tap(find.byTooltip(label));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byIcon(Icons.person_outline).hitTestable().last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('저장한 기도'));
    await tester.pumpAndSettle();
    expect(find.text('기도제목 예시'), findsOneWidget);
    expect(find.byTooltip('반응 선택'), findsOneWidget);
    expect(find.byTooltip('리포스트 취소'), findsOneWidget);
    expect(find.byTooltip('저장 취소'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byTooltip('리포스트 취소'),
        matching: find.byIcon(Icons.repeat),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byTooltip('저장 취소'),
        matching: find.byIcon(Icons.bookmark),
      ),
      findsOneWidget,
    );
    expect(find.text('팔로우하는친구님이 하트를 눌렀어요'), findsOneWidget);
    await tester.tap(find.byTooltip('반응한 사람'));
    await tester.pumpAndSettle();
    expect(find.text('팔로우하는친구'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '없는 이름');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(find.text('검색 결과가 없어요.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '은혜');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FeedFollowButton, '팔로우'));
    await tester.pumpAndSettle();
    expect(find.text('팔로우 취소'), findsOneWidget);
    await tester.tap(find.byTooltip('닫기'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('댓글'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '함께 기도합니다');
    await tester.pump();
    await tester.tap(find.byTooltip('댓글 올리기'));
    await tester.pumpAndSettle();
    expect(find.text('함께 기도합니다'), findsOneWidget);
    expect(find.text('작성자'), findsOneWidget);
    await tester.tap(find.text('답글 달기'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '@기도친구 ',
    );
    await tester.tap(find.text('🙏'));
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '@기도친구 🙏',
    );
    await tester.tap(find.byTooltip('답글 취소'));
    await tester.pumpAndSettle();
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
      'guestCount': 1,
      'guestSeconds': 50,
    };
    var refreshed = false;
    var timerStarts = 0;
    final repository = ApiPrayerTopicRepository(
      baseUri: Uri.parse('https://amenmoa.example'),
      accessToken: () async => 'test-token',
      isSignedIn: () => true,
      httpClient: MockClient((request) async {
        const feed = '/api/v1/prayer-feed';
        if (request.url.path.startsWith('$feed/31/timer-starts/')) {
          expect(request.method, 'PUT');
          timerStarts++;
          return http.Response('', 204);
        }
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
    final summary = find.text('기도 참여자 총 3명');
    await tester.ensureVisible(summary);
    await tester.tap(summary);
    await tester.pumpAndSettle();
    for (final label in ['총 3명', '회원 2명', '비회원 1명', '4분 5초', '3분 15초', '50초']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('함께하는친구'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('함께 기도하기'));
    await tester.pumpAndSettle();
    expect(find.text('기도 타이머 설정'), findsOneWidget);
    await tester.tap(find.text('기도 시작').hitTestable());
    await tester.pumpAndSettle();
    expect(timerStarts, 1);
    await tester.tap(find.text('일시정지').hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.text('기도 이어가기').hitTestable());
    await tester.pumpAndSettle();
    expect(timerStarts, 1);
    await tester.tap(find.text('기도 마치기'));
    await tester.pumpAndSettle();
    expect(records.entries.single.toJson()['topicId'], '31');
    expect(records.entries.single.topicAuthor, '기도친구');
    expect(records.entries.single.startedAt, isNotNull);
    expect(refreshed, isTrue);
  });

  testWidgets(
    'feed cards stay readable without overflow on narrow screens with large text',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      tester.platformDispatcher.textScaleFactorTestValue = 1.35;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      SharedPreferences.setMockInitialValues({'account:member:textScale': 1.4});
      final store = PrayerStore(userId: 'member')..textScale = 1.4;
      addTearDown(store.dispose);

      final repository = ApiPrayerTopicRepository(
        baseUri: Uri.parse('https://amenmoa.example'),
        accessToken: () async => 'test-token',
        isSignedIn: () => true,
        httpClient: MockClient((request) async {
          final response = switch ((request.method, request.url.path)) {
            ('GET', '/api/v1/prayer-feed') => {
              'items': [
                {
                  'id': '91',
                  'author': '기도의용사_남편',
                  'authorId': '77',
                  'authorName': '기도의용사',
                  'authorFollowed': true,
                  'mine': false,
                  'title': '돈 문제에서 자유로워지기를 바라는 긴 기도제목입니다',
                  'body': '돈이 중심이 아니라 하나님 중심으로 앞으로 나아가며 매일의 삶에서 주님을 의지하게 해주세요.',
                  'visibility': 'GROUP',
                  'groupName': '지은희석',
                  'createdAt': '2026-12-12T00:00:00Z',
                  'tags': ['주님만이', '주님이답', '돈보다은혜'],
                  'myReaction': 'HEART',
                  'reactionCounts': {'HEART': 2},
                  'commentCount': 3,
                  'repostCount': 1,
                  'prayerParticipantCount': 1,
                  'prayerSeconds': 2084,
                  'followedHearts': [
                    {'id': '88', 'nickname': '함께하는친구', 'name': '은혜'},
                  ],
                },
              ],
            },
            ('GET', '/api/v1/prayer-feed/members/recommended') => [],
            _ => fail('Unexpected request: ${request.method} ${request.url}'),
          };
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
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 640),
                textScaler: TextScaler.linear(1.89),
              ),
              child: HomeFeedPage(store: store, repository: repository),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final titleFinder = find.text('돈 문제에서 자유로워지기를 바라는 긴 기도제목입니다');
      await tester.scrollUntilVisible(
        titleFinder,
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(titleFinder, findsOneWidget);
      expect(find.text('#주님만이'), findsOneWidget);
      expect(find.text('#돈보다은혜'), findsOneWidget);
      expect(find.text('지은희석'), findsOneWidget);
      expect(find.widgetWithText(FeedFollowButton, '팔로우 취소'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('함께 기도하기'),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('기도 참여자 총 1명'), findsOneWidget);
      expect(find.text('함께 기도하기'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'composer publishes a prayer topic visible only to selected friends',
    (tester) async {
      const feed = '/api/v1/prayer-feed';
      Map<String, dynamic>? publishedBody;
      final repository = ApiPrayerTopicRepository(
        baseUri: Uri.parse('https://amenmoa.example'),
        accessToken: () async => 'test-token',
        isSignedIn: () => true,
        httpClient: MockClient((request) async {
          if (request.method == 'GET' &&
              request.url.path == '$feed/following') {
            return http.Response(
              jsonEncode([
                {'id': '7', 'nickname': 'grace'},
                {'id': '8', 'nickname': 'hope'},
              ]),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (request.method == 'POST' && request.url.path == feed) {
            publishedBody = jsonDecode(request.body) as Map<String, dynamic>;
            return http.Response(
              jsonEncode({
                'id': '99',
                'author': 'me',
                'authorId': '1',
                'mine': true,
                'title': publishedBody!['title'],
                'body': publishedBody!['body'],
                'visibility': publishedBody!['visibility'],
                'createdAt': '2026-12-16T10:00:00Z',
                'recipients': {'7': 'grace'},
              }),
              201,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          throw StateError('Unexpected ${request.method} ${request.url.path}');
        }),
      );

      await tester.pumpWidget(
        MaterialApp(home: TopicComposerPage(repository: repository)),
      );
      await tester.enterText(find.byType(TextFormField).first, '가까운 친구 기도');
      await tester.tap(find.text('나만 보기'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('지정한 친구만 보기').last);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('기도제목 올리기', skipOffstage: false));
      await tester.pumpAndSettle();
      await tester.tap(find.text('기도제목 올리기'));
      await tester.pump();
      expect(find.text('공개할 친구를 1명 이상 선택해 주세요.'), findsOneWidget);
      expect(publishedBody, isNull);

      await tester.tap(find.text('공개할 친구 선택'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('@grace'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1명 선택 완료'));
      await tester.pumpAndSettle();

      expect(find.text('선택한 친구 1명'), findsOneWidget);
      expect(find.text('@grace'), findsOneWidget);

      await tester.ensureVisible(find.text('기도제목 올리기', skipOffstage: false));
      await tester.pumpAndSettle();
      await tester.tap(find.text('기도제목 올리기'));
      await tester.pumpAndSettle();
      expect(publishedBody?['visibility'], 'FRIENDS');
      expect(publishedBody?['recipientIds'], [7]);
    },
  );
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
