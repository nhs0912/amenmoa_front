import 'dart:io';

import 'package:amenmoa_front/features/prayer_feed/prayer_feed.dart';
import 'package:amenmoa_front/features/prayer_feed/profile_photo.dart';
import 'package:amenmoa_front/features/prayer_topics/data/prayer_topic_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> open(
    WidgetTester tester, {
    bool mine = false,
    VoidCallback? change,
    bool failFirst = false,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 780);
    addTearDown(tester.view.reset);
    final bytes = File('assets/design/prayer-forest.jpg').readAsBytesSync();
    var count = 0;
    final repository = ApiPrayerTopicRepository(
      baseUri: Uri.parse('https://example.org'),
      accessToken: () async => 'test',
      isSignedIn: () => true,
      httpClient: MockClient((req) async {
        expect(req.url.queryParameters['size'], 'FULL');
        if (failFirst && count++ == 0) return http.Response('{}', 503);
        return http.Response.bytes(bytes, 200);
      }),
    );
    final member = FeedMember.fromJson({
      'id': '17',
      'userName': '소망',
      'mine': mine,
      'avatarVersion': 'v1',
      'followers': 1,
      'following': 2,
      'followed': false,
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                showProfilePhoto(context, repository, member, onChange: change),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('double tap zoom, pan, reset and swipe to dismiss', (
    tester,
  ) async {
    await open(tester, change: () => fail('not owner'));
    expect(find.text('프로필 사진 변경'), findsNothing);
    final view = find.byType(InteractiveViewer);
    await tester.tap(view);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(view);
    await tester.pumpAndSettle();
    expect(find.byTooltip('원래 크기로'), findsOneWidget);
    await tester.drag(view, const Offset(0, 180));
    await tester.pumpAndSettle();
    expect(view, findsOneWidget);
    await tester.tap(find.byTooltip('원래 크기로'));
    await tester.pumpAndSettle();
    await tester.drag(view, const Offset(0, 180));
    await tester.pumpAndSettle();
    expect(view, findsNothing);
  });
  testWidgets('owner can retry then rotate and change the photo', (
    tester,
  ) async {
    var changed = false;
    await open(
      tester,
      mine: true,
      change: () => changed = true,
      failFirst: true,
    );
    await tester.tap(find.text('다시 시도'));
    await tester.pumpAndSettle();
    expect(find.text('프로필 사진 변경'), findsOneWidget);
    tester.view.physicalSize = const Size(740, 320);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('프로필 사진 변경'));
    await tester.pumpAndSettle();
    expect(changed, isTrue);
    expect(find.byType(InteractiveViewer), findsNothing);
  });
}
