import 'dart:async';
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
    expect(find.byIcon(Icons.chevron_left_rounded), findsNothing);
    await tester.tap(find.byIcon(Icons.chevron_right_rounded));
    await tester.pumpAndSettle();
    expect(find.text("2 / 2"), findsOneWidget);
    expect(find.byIcon(Icons.chevron_right_rounded), findsNothing);
    await tester.tap(find.byIcon(Icons.chevron_left_rounded));
    await tester.pumpAndSettle();
    expect(find.text("1 / 2"), findsOneWidget);
    await tester.drag(find.byType(PageView), const Offset(-550, 0));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    await tester.tap(find.byType(PageView));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.close_rounded), findsOneWidget);
    expect(find.byIcon(Icons.chevron_left_rounded).hitTestable(), findsNothing);
    await tester.tap(find.byIcon(Icons.circle).first);
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.circle).last);
    await tester.pumpAndSettle();
    expect(find.text('2 / 2').hitTestable(), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.byIcon(Icons.circle), findsNothing);
    await tester.tap(find.byType(InteractiveViewer));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.circle), findsNWidgets(2));
    await tester.drag(find.byType(InteractiveViewer), const Offset(170, 0));
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
  });
  testWidgets(
    'adjacent originals are fetched once and slow swipes keep the viewer visible',
    (tester) async {
      final pending = Completer<http.Response>();
      final calls = <String>[];
      final api = ApiPrayerTopicRepository(
        baseUri: Uri.parse('https://example.org'),
        accessToken: () async => 'token',
        isSignedIn: () => true,
        httpClient: MockClient((req) async {
          if (req.url.queryParameters['size'] == 'FULL') {
            final id = req.url.pathSegments.last;
            calls.add(id);
            if (id == 'b') return pending.future;
          }
          return http.Response.bytes(bytes, 200);
        }),
      );
      addTearDown(api.dispose);
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: TopicGallery(api, topic))),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(PageView));
      await tester.pumpAndSettle();
      expect(calls, ['a', 'b']);
      await tester.drag(find.byType(InteractiveViewer), const Offset(-200, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(find.text('2 / 2'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      pending.complete(http.Response.bytes(bytes, 200));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(InteractiveViewer), const Offset(200, 0));
      await tester.pumpAndSettle();
      expect(calls, ['a', 'b']);
      expect(find.text('1 / 2'), findsNWidgets(2));
    },
  );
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

  testWidgets('photo grid can change cover by immediate drag on narrow phone', (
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
    final grid = find.byWidgetPredicate((w) => w is Draggable);
    expect(grid, findsNWidgets(2));
    await tester.tap(grid.last);
    await tester.pumpAndSettle();
    expect(find.byType(ChoiceChip), findsNothing);
    expect(await draft.upload(repository), ['a', 'b']);
    for (final from in [1, 0]) {
      final start = tester.getCenter(grid.at(from));
      final end = tester.getCenter(grid.at(1 - from));
      final drag = await tester.startGesture(start);
      await drag.moveTo(Offset.lerp(start, end, .3)!);
      await tester.pump(const Duration(milliseconds: 16));
      await drag.moveTo(end);
      await tester.pump();
      await drag.up();
      await tester.pumpAndSettle();
      expect(
        await draft.upload(repository),
        from == 1 ? ['b', 'a'] : ['a', 'b'],
      );
    }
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
