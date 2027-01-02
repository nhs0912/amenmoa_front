import 'dart:convert';

import 'package:amenmoa_front/app/app_shell.dart';
import 'package:amenmoa_front/app/native_links.dart';
import 'package:amenmoa_front/features/auth/presentation/startup_gate.dart';
import 'package:amenmoa_front/features/prayer_feed/guest_prayer_page.dart';
import 'package:amenmoa_front/features/prayer_topics/data/prayer_topic_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final invite = 'A-_' * 14 + 'b';
  final prayer = '0123456789ABCDEF' * 2;
  final guest = Uri.parse('https://www.amenmoa.com/pray/$prayer');

  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => pendingLink.value = null);

  test('only the three HTTPS destinations accept valid tokens', () {
    for (final host in ['app', 'www']) {
      expect(
        parseNativeLink(
          Uri.parse('https://$host.amenmoa.com/invite/$invite?src=qr'),
        ),
        (kind: LinkKind.invite, token: invite),
      );
    }
    expect(parseNativeLink(guest), (kind: LinkKind.prayer, token: prayer));
    for (final link in [
      'http://www.amenmoa.com/invite/$invite',
      'https://www.amenmoa.com.example.org/invite/$invite',
      'https://user@www.amenmoa.com/invite/$invite',
      'https://www.amenmoa.com:9443/invite/$invite',
      'https://app.amenmoa.com/pray/$prayer',
      'https://app.amenmoa.com/invite/short',
      'https://www.amenmoa.com/pray/${prayer.toLowerCase()}',
      'https://www.amenmoa.com/pray/$prayer/content',
      'com.amenmoa.app://auth/callback?code=abc',
    ]) {
      expect(parseNativeLink(Uri.parse(link)), isNull, reason: link);
    }
  });

  testWidgets('signed out guest can open prayer on launch and while running', (
    tester,
  ) async {
    pendingLink.value = parseNativeLink(guest);
    await tester.pumpWidget(
      const MaterialApp(
        home: StartupGate(minimumSplashDuration: Duration.zero),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('기도제목 보기'), findsOneWidget);
    expect(pendingLink.value, isNull);
    await tester.pageBack();
    await tester.pumpAndSettle();
    pendingLink.value = parseNativeLink(guest);
    await tester.pumpAndSettle();
    expect(find.byType(GuestPrayerPage), findsOneWidget);
  });

  testWidgets(
    'guest reveals, starts and retries finish without account credentials',
    (tester) async {
      String? id;
      var finishes = 0;
      final client = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.followRedirects, isFalse);
        expect(request.headers.containsKey('authorization'), isFalse);
        expect(
          request.url.toString(),
          startsWith('https://www.amenmoa.com/api/v1/pray/$prayer/'),
        );
        final body = jsonDecode(request.body) as Map;
        switch (request.url.pathSegments.last) {
          case 'content':
            return http.Response('{"title":"Family","body":"Peace"}', 200);
          case 'start':
            id = body['guest'] as String;
            return http.Response('{"session":"test-session"}', 200);
          case 'finish':
            expect(body, {
              'guest': id,
              'session': 'test-session',
              'seconds': 1,
            });
            if (++finishes == 1) return http.Response('', 503);
            return http.Response('{"seconds":1}', 200);
          default:
            throw StateError('unexpected request');
        }
      });
      addTearDown(client.close);
      await tester.pumpWidget(
        MaterialApp(
          home: GuestPrayerPage(token: prayer, client: client),
        ),
      );
      expect(find.text('Family'), findsNothing);
      for (final label in ['기도제목 보기', '기도 시작', '기도 마치기', '기록 저장 다시 시도']) {
        if (label == '기도 마치기') await tester.pump(const Duration(seconds: 1));
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }
      expect(find.text('Family'), findsOneWidget);
      expect(find.text('함께 기도해 주셔서 감사해요.'), findsOneWidget);
      expect(finishes, 2);
    },
  );

  testWidgets('invites wait for sign-in and then use discovery once per link', (
    tester,
  ) async {
    final seen = <String>[];
    final api = ApiPrayerTopicRepository(
      baseUri: Uri.parse('https://www.amenmoa.com'),
      accessToken: () async => 'session',
      isSignedIn: () => true,
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('/accept-link')) {
          seen.add(jsonDecode(request.body)['token'] as String);
        }
        return http.Response('{}', 503);
      }),
    );
    addTearDown(api.dispose);
    pendingLink.value = (kind: LinkKind.invite, token: invite);
    await tester.pumpWidget(
      const MaterialApp(home: AppShell(key: ValueKey('guest'))),
    );
    await tester.pumpAndSettle();
    expect(pendingLink.value?.token, invite);
    await tester.pumpWidget(
      MaterialApp(
        home: AppShell(
          key: const ValueKey('member'),
          userId: 'member',
          feedRepository: api,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(seen, [invite]);
    expect(pendingLink.value, isNull);
    final next = 'x' * 43;
    pendingLink.value = (kind: LinkKind.invite, token: next);
    await tester.pumpAndSettle();
    expect(seen, [invite, next]);
  });
}
