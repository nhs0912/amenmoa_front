import 'dart:async';
import 'dart:convert';

import 'package:amenmoa_front/app/app_shell.dart';
import 'package:amenmoa_front/app/mobile_push.dart';
import 'package:amenmoa_front/app/theme/app_theme.dart';
import 'package:amenmoa_front/features/prayer_topics/data/prayer_topic_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Push implements MobilePushSource {
  final controller = StreamController<MobilePushEvent>.broadcast();
  String token = 'first';
  @override
  Stream<MobilePushEvent> get events => controller.stream;
  @override
  Future<String?> currentToken() async => token;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets(
    'mobile badges refresh on push and resume, never on a 30 second clock',
    (tester) async {
      final push = _Push();
      var reads = 0;
      final requests = <http.Request>[];
      const feed = '/api/v1/prayer-feed';
      final api = ApiPrayerTopicRepository(
        baseUri: Uri.parse('https://example.org'),
        accessToken: () async => 'jwt',
        isSignedIn: () => true,
        httpClient: MockClient((request) async {
          final path = request.url.path;
          if (path == '$feed/notifications/device-token') {
            requests.add(request);
            return http.Response('', 204);
          }
          if (path == '$feed/notifications/unread') {
            reads++;
            return http.Response('{"unreadCount":1}', 200);
          }
          if (path == '$feed/activity/goal') {
            return http.Response('{"minutes":10,"history":{}}', 200);
          }
          if (path == feed) return http.Response('{"items":[]}', 200);
          return http.Response('[]', 200);
        }),
      );
      addTearDown(api.dispose);
      addTearDown(push.controller.close);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: AppShell(userId: 'u', feedRepository: api, mobilePush: push),
        ),
      );
      await tester.pumpAndSettle();
      expect(reads, 1);
      await tester.pump(const Duration(seconds: 65));
      expect(reads, 1);
      push.controller.add(MobilePushEvent.received);
      await tester.pumpAndSettle();
      expect(reads, 2);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(reads, 3);
      expect(requests, hasLength(1));
      push.token = 'second';
      push.controller.add(MobilePushEvent.tokenChanged);
      await tester.pumpAndSettle();
      push.controller.add(MobilePushEvent.disabled);
      await tester.pumpAndSettle();
      expect(requests.map((r) => r.method), ['PUT', 'PUT', 'DELETE']);
      final bodies = requests.map((r) => jsonDecode(r.body) as Map).toList();
      expect(bodies.first['platform'], 'ANDROID');
      expect(bodies.map((b) => b['token']), ['first', 'second', 'second']);
      expect(bodies.map((b) => b['deviceId']).toSet(), hasLength(1));
      expect(
        requests.every((r) => r.headers['authorization'] == 'Bearer jwt'),
        isTrue,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      expect(push.controller.hasListener, isFalse);
    },
  );

  testWidgets(
    'quick start stays in layout and prayer card whitespace cannot start a session',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final size in [
        const Size(320, 568),
        const Size(375, 812),
        const Size(844, 390),
        const Size(1024, 768),
      ]) {
        tester.view.physicalSize = size;
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(size),
            theme: AppTheme.light,
            home: const AppShell(),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(FloatingActionButton), findsNothing);
        expect(
          find.byKey(const ValueKey('quick-prayer')).hitTestable(),
          findsOneWidget,
        );
        await tester.tap(find.byIcon(Icons.volunteer_activism_outlined).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('오늘 기도 시작'));
        await tester.pumpAndSettle();
        expect(find.text('타이머 바로 시작'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    },
  );
}
