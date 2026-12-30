import 'dart:io';

import 'package:amenmoa_front/features/prayer_feed/feed_presentation.dart';

import 'package:amenmoa_front/features/prayer_feed/prayer_feed.dart';
import 'package:amenmoa_front/features/prayer_feed/topic_photos.dart';
import 'package:amenmoa_front/features/prayer_topics/data/prayer_topic_repository.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final topic = FeedTopic.fromJson({
    'id': '42',
    'author': 'user',
    'mine': true,
    'title': 'title',
    'body': '',
    'visibility': 'PRIVATE',
    'createdAt': '2026-12-01',
    'photoIds': ['a', 'b'],
    'tagMembers': {
      '@grace': {'id': '77', 'avatarVersion': 'v1'},
    },
  });
  final bytes = File('assets/design/prayer-forest.jpg').readAsBytesSync();
  final repository = ApiPrayerTopicRepository(
    baseUri: Uri.parse('https://example.org'),
    accessToken: () async => 'token',
    isSignedIn: () => true,
    httpClient: MockClient((req) async {
      if (!req.url.path.endsWith('/avatar')) {
        expect(req.url.path, startsWith('/api/v1/prayer-feed/42/photos/'));
      }
      return http.Response.bytes(bytes, 200);
    }),
  );
  test('preserve, reorder and remove existing photos; cap at ten', () async {
    final draft = PhotoDraft(topic);
    addTearDown(draft.dispose);
    expect(
      () => draft.add(List.generate(9, (_) => XFile('unused'))),
      throwsA(isA<PrayerTopicFailure>()),
    );
    draft.move(0, 1);
    expect(await draft.upload(repository), ['b', 'a']);
    draft.remove(1);
    expect(await draft.upload(repository), ['b']);
  });
  testWidgets('card pages open at selected photo and swipe in full screen', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: TopicGallery(repository, topic))),
    );
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
    await tester.drag(find.byType(PageView), const Offset(-550, 0));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    await tester.tap(find.byType(PageView));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.close_rounded), findsOneWidget);
    await tester.drag(find.byType(InteractiveViewer), const Offset(170, 0));
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
  });
  testWidgets('retry uploads only the failed file', (tester) async {
    var calls = 0;
    final api = ApiPrayerTopicRepository(
      baseUri: Uri.parse('https://example.org'),
      accessToken: () async => 'token',
      isSignedIn: () => true,
      httpClient: MockClient((req) async {
        expect(req.method, 'POST');
        expect(req.url.path, '/api/v1/prayer-feed/photos');
        expect(req.headers['Content-Type'], 'image/png');
        expect(req.bodyBytes.take(4), [137, 80, 78, 71]);
        calls++;
        if (calls == 2) return http.Response('{}', 503);
        return http.Response('{"id":"$calls"}', 200);
      }),
    );
    final draft = PhotoDraft(null)
      ..add([XFile.fromData(bytes), XFile.fromData(bytes)]);
    addTearDown(draft.dispose);
    await tester.runAsync(() async {
      await expectLater(draft.upload(api), throwsA(isA<PrayerTopicFailure>()));
      expect(await draft.upload(api), ['1', '3']);
      expect(calls, 3);
    });
  });

  testWidgets('photo grid can change cover by tap and drag on narrow phone', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 680);
    addTearDown(tester.view.reset);
    final draft = PhotoDraft(topic);
    addTearDown(draft.dispose);
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: PhotoStrip(draft, repository, false))),
    );
    await tester.pumpAndSettle();
    final tiles = find
        .byWidgetPredicate((w) => w is LongPressDraggable)
        .evaluate();
    expect(tiles.length, 2);
    await tester.tapAt(
      tester.getCenter(
        find.byWidgetPredicate((w) => w is LongPressDraggable).last,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, '1'));
    await tester.pumpAndSettle();
    expect(await draft.upload(repository), ['b', 'a']);
    final grid = find.byWidgetPredicate((w) => w is LongPressDraggable);
    final drag = await tester.startGesture(tester.getCenter(grid.first));
    await tester.pump(const Duration(milliseconds: 650));
    await drag.moveTo(tester.getCenter(grid.last));
    await tester.pump();
    await drag.up();
    expect(await draft.upload(repository), ['a', 'b']);
    await tester.pumpAndSettle();
  });
  testWidgets('only known mentions have a profile avatar', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Wrap(
            children: [
              FeedTag(repository, topic, '@grace'),
              FeedTag(repository, topic, 'hope'),
            ],
          ),
        ),
      ),
    );
    final avatar = tester.widget<FeedAvatar>(find.byType(FeedAvatar));
    expect(avatar.memberId, '77');
    expect(avatar.version, 'v1');
    expect(find.text('#hope'), findsOneWidget);
  });
}
