import 'dart:convert';

import 'package:amenmoa_front/app/app_shell.dart';
import 'package:amenmoa_front/app/theme/theme_toggle_button.dart';
import 'package:amenmoa_front/app/theme/app_theme.dart';
import 'package:amenmoa_front/app/localization/english_copy.dart';
import 'package:amenmoa_front/app/localization/japanese_copy.dart';
import 'package:amenmoa_front/features/experience/experience.dart';
import 'package:amenmoa_front/features/experience/prayer_timer.dart';
import 'package:amenmoa_front/features/prayer_feed/prayer_rooms.dart';
import 'package:amenmoa_front/features/prayer_feed/world_prayers.dart';
import 'package:amenmoa_front/features/prayer_topics/data/prayer_topic_repository.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('navigation copy has translations and matching placeholders', () {
    expect(englishCopy.keys, unorderedEquals(japaneseCopy.keys));
    for (final key in [
      '홈',
      '함께',
      '기도',
      '기록',
      '프로필',
      '전체',
      '내 모임',
      '팔로잉',
      '기도방',
      '지금 기도하기',
      '함께 기도하기',
      '우리 소그룹 연결하기',
      '입장',
      '{count}명',
      '지금 입장하기',
      'QR 초대',
      '기도 보관함',
      '저장한 기도',
      '하트 누른 기도',
      '리포스트',
      '내 기도',
      '방금 {time} 함께 기도했어요.',
      '오늘 {done} / {goal}분',
      '오늘 {done}분 · 목표 설정',
      '연속 {days}일째 기도 중',
      '오늘의 기도를 시작해 보세요',
      '오늘 기도 시작',
      '타이머 바로 시작',
      '빠른 시간 설정',
      '{minutes}분',
      '자유',
      '오늘 마음에 담은 기도제목',
      '담은 기도제목이 없어요.',
      '새 기도제목 나누기',
    ]) {
      Set<String> placeholders(String text) =>
          RegExp(r'{[a-zA-Z]+}')
              .allMatches(text)
              .map((match) => match[0]!)
              .toSet();
      for (final copy in [englishCopy, japaneseCopy]) {
        expect(copy[key], isNotEmpty, reason: key);
        expect(placeholders(copy[key]!), placeholders(key), reason: key);
      }
    }
  });
  testWidgets('theme shortcut in profile updates the theme selector', (
    tester,
  ) async {
    final old = AppTheme.mode.value;
    addTearDown(() => AppTheme.mode.value = old);
    await tester.pumpWidget(const MaterialApp(home: AppShell()));
    await tester.pumpAndSettle();
    expect(find.byType(ThemeToggleButton), findsNothing);
    await tester.tap(find.widgetWithText(NavigationDestination, '프로필'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('설정'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(ThemeToggleButton));
    await tester.tap(find.byType(ThemeToggleButton));
    await tester.pumpAndSettle();
    expect(AppTheme.mode.value, ThemeMode.dark);
    expect(find.text('다크 모드'), findsOneWidget);
  });
  testWidgets(
    'home filters, live room, invitation and remembered Together segment',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 900);
      addTearDown(tester.view.reset);
      final sources = <String>[];
      var active = 0;
      final api = ApiPrayerTopicRepository(
        baseUri: Uri.parse('https://example.org'),
        accessToken: () async => 'token',
        isSignedIn: () => true,
        httpClient: MockClient((request) async {
          const feed = '/api/v1/prayer-feed';
          final path = request.url.path;
          if (path == feed) sources.add(request.url.queryParameters['source']!);
          final data = switch (path) {
            feed => {'items': []},
            '$feed/rooms' => [
              {
                'id': '7',
                'title': '함께 감사',
                'open': true,
                'mine': true,
                'activeCount': active,
              },
            ],
            '$feed/rooms/7/link' => {'url': 'https://example.org/invite/7'},
            '$feed/groups' ||
            '$feed/following' ||
            '$feed/groups/discover' ||
            '$feed/members/recommended' ||
            '$feed/group-invitations' => [],
            _ => null,
          };
          return http.Response(
            jsonEncode(data),
            data == null ? 404 : 200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      addTearDown(api.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: AppShell(userId: 'member', feedRepository: api),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Finder tab(String title) =>
          find.widgetWithText(NavigationDestination, title);
      expect(find.byType(ThemeToggleButton), findsNothing);
      expect(find.byType(ChoiceChip), findsNWidgets(3));
      expect(find.text('입장'), findsNothing);
      expect(find.text('우리 소그룹 연결하기'), findsOneWidget);
      for (final title in ['내 모임', '팔로잉', '전체']) {
        await tap(find.widgetWithText(ChoiceChip, title));
      }
      expect(sources, ['ALL', 'GROUPS', 'FOLLOWING', 'ALL']);
      active = 4;
      await tap(find.byTooltip('피드 새로고침'));
      expect(find.text('함께 감사'), findsOneWidget);
      expect(find.text('4명'), findsOneWidget);
      expect(find.text('입장'), findsOneWidget);
      await tap(tab('함께'));
      expect(find.byType(PrayerRoomDirectory), findsOneWidget);
      await tap(find.text('QR 초대'));
      await tap(find.text('새 링크 만들기'));
      expect(tester.takeException(), isNull);
      expect(find.byType(QrImageView), findsOneWidget);
      Navigator.pop(tester.element(find.byType(QrImageView)));
      await tester.pumpAndSettle();
      await tap(find.text('내 모임'));
      expect(find.byType(PrayerRoomDirectory), findsNothing);
      await tap(tab('기도'));
      expect(find.byType(PrayerRoomDirectory), findsNothing);
      expect(find.byType(WorldPrayers), findsNothing);
      await tap(tab('함께'));
      expect(find.text('가입한 모임'), findsOneWidget);
      await tap(find.text('기도방'));
      expect(find.byType(PrayerRoomDirectory), findsOneWidget);
    },
  );
  testWidgets(
    'a selected prayer and duration start directly and survive tab switches',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'prayerBasket': [
          jsonEncode({
            'id': '31',
            'title': '건강과 평안',
            'body': '평안',
            'author': '친구',
          }),
        ],
      });
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 920);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(home: AppShell()));
      await tester.pumpAndSettle();
      Future<void> tab(String title) async {
        await tester.tap(find.widgetWithText(NavigationDestination, title));
        await tester.pumpAndSettle();
      }

      await tab('기도');
      await tester.tap(find.text('15분'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('건강과 평안'));
      await tester.pumpAndSettle();
      await tab('홈');
      await tab('기도');
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '15분'))
            .selected,
        isTrue,
      );
      await tester.tap(find.text('타이머 바로 시작'));
      await tester.pumpAndSettle();
      expect(find.byType(SetupPage), findsNothing);
      final timer = tester.widget<TimerPage>(find.byType(TimerPage));
      expect(timer.timerOptions, (
        mode: PrayerTimerMode.countDown,
        minutes: 15,
      ));
      expect(timer.topicId, '31');
      expect(timer.body, '평안');
      await tester.pump(const Duration(seconds: 2));
      await tester.tap(find.text('기도 마치기').hitTestable());
      await tester.pumpAndSettle();
      expect(timer.store.entries.single.topicId, '31');
    },
  );
}
