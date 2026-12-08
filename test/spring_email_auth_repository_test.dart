import 'dart:convert';

import 'package:amenmoa_front/features/auth/data/spring_email_auth_repository.dart';
import 'package:amenmoa_front/features/auth/domain/session_repository.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _tokens(String suffix) => http.Response(
  jsonEncode({
    'accessToken': 'access-$suffix',
    'refreshToken': 'refresh-$suffix',
    'expiresIn': 900,
  }),
  200,
);

http.Response _profile() => http.Response.bytes(
  utf8.encode('{"id":42,"email":"member@example.com","nickname":"모아"}'),
  200,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final apiOrigin = Uri.parse('https://dev.amenmoa.example');
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('signs in, rotates once, restores the account, and logs out', () async {
    var refreshes = 0;
    var loggedOut = false;
    var accessExpired = false;
    final client = MockClient((request) async {
      switch ((request.method, request.url.path)) {
        case ('POST', '/api/v1/auth/login'):
          expect(jsonDecode(request.body), {
            'email': 'member@example.com',
            'password': 'example-password',
          });
          expect(request.followRedirects, isFalse);
          return _tokens('first');
        case ('GET', '/api/v1/me'):
          if (accessExpired &&
              request.headers['authorization'] == 'Bearer access-first') {
            return http.Response('', 401);
          }
          expect(
            request.headers['authorization'],
            'Bearer access-${accessExpired ? 'second' : 'first'}',
          );
          return _profile();
        case ('POST', '/api/v1/auth/refresh'):
          refreshes++;
          expect(jsonDecode(request.body), {'refreshToken': 'refresh-first'});
          return _tokens('second');
        case ('POST', '/api/v1/auth/logout'):
          expect(request.headers['authorization'], 'Bearer access-second');
          loggedOut = true;
          return http.Response('', 204);
        default:
          throw StateError(
            'Unexpected request ${request.method} ${request.url.path}',
          );
      }
    });

    final repository = SpringEmailAuthRepository(
      apiOrigin: apiOrigin,
      client: client,
    );
    expect(repository.supportsSignup, isFalse);
    final session = await repository.signInWithEmail(
      email: ' member@example.com ',
      password: 'example-password',
    );
    expect(session.userId, 'spring:${apiOrigin.origin}:42');
    expect(session.email, 'member@example.com');
    expect(session.hasNickname, isTrue);

    accessExpired = true;
    final reopened = SpringEmailAuthRepository(
      apiOrigin: apiOrigin,
      client: client,
    );
    final restored = await Future.wait([
      reopened.restoreSession(),
      reopened.restoreSession(),
    ]);
    expect(restored.map((session) => session?.userId), [
      session.userId,
      session.userId,
    ]);
    expect(refreshes, 1);
    await reopened.signOut();
    expect(loggedOut, isTrue);
    expect(await reopened.restoreSession(), isNull);
  });

  test('offline Spring logout clears the saved session', () async {
    var revokeAttempts = 0;
    final client = MockClient((request) async {
      switch (request.url.path) {
        case '/api/v1/auth/login':
          return _tokens('first');
        case '/api/v1/me':
          return _profile();
        case '/api/v1/auth/logout':
          revokeAttempts++;
          throw http.ClientException('offline');
        default:
          throw StateError('Unexpected request ${request.url.path}');
      }
    });

    final repository = SpringEmailAuthRepository(
      apiOrigin: apiOrigin,
      client: client,
    );
    await repository.signInWithEmail(
      email: 'member@example.com',
      password: 'example-password',
    );
    await repository.signOut();
    expect(revokeAttempts, 1);
    expect(await repository.restoreSession(), isNull);
  });

  test('uses the Supabase UUID for a linked account in Spring mode', () async {
    const supabaseUserId = 'ddeb27fb-d9a0-4624-be4d-4615062daed4';
    final repository = SpringEmailAuthRepository(
      apiOrigin: apiOrigin,
      client: MockClient((request) async {
        if (request.method == 'POST') return _tokens('linked');
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'id': 42,
              'email': 'member@example.com',
              'nickname': '모아',
              'supabaseUserId': supabaseUserId,
            }),
          ),
          200,
        );
      }),
    );

    final session = await repository.signInWithEmail(
      email: 'member@example.com',
      password: 'fallback-example-password',
    );
    expect(session.userId, supabaseUserId);
    expect((await repository.restoreSession())?.userId, supabaseUserId);
  });

  test('uses a separate secure storage entry for each server', () async {
    final client = MockClient((request) async {
      if (request.method == 'POST') return _tokens('first');
      return _profile();
    });
    final repository = SpringEmailAuthRepository(
      apiOrigin: apiOrigin,
      client: client,
    );
    await repository.signInWithEmail(
      email: 'member@example.com',
      password: 'example-password',
    );

    final anotherServer = SpringEmailAuthRepository(
      apiOrigin: Uri.parse('https://prod.amenmoa.example'),
      client: MockClient(
        (_) async => throw StateError('Found a token from dev'),
      ),
    );
    expect(await anotherServer.restoreSession(), isNull);
  });
}
