import 'dart:async';
import 'dart:convert';

import 'package:amenmoa_front/features/auth/data/secure_session_storage.dart';
import 'package:amenmoa_front/features/auth/data/supabase_email_auth_repository.dart';
import 'package:amenmoa_front/features/auth/data/supabase_nickname_api.dart';
import 'package:amenmoa_front/features/auth/domain/nickname_availability.dart';
import 'package:amenmoa_front/features/auth/data/supabase_password_login_api.dart';
import 'package:amenmoa_front/features/auth/domain/session_repository.dart';
import 'package:amenmoa_front/features/auth/presentation/social_buttons.dart';
import 'package:amenmoa_front/features/auth/presentation/startup_gate.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const testEmail = 'seoyun@example.com';
const testPassword = 'Peaceful2026!';
const testUserId = 'verified-user-id';
const storageKey = 'test.auth.session';

Map<String, dynamic> userJson({
  bool confirmed = true,
  bool linked = false,
  bool staleMetadata = false,
}) {
  final now = DateTime.now().toUtc().toIso8601String();
  return {
    'id': testUserId,
    'aud': 'authenticated',
    'role': 'authenticated',
    'email': testEmail,
    'email_confirmed_at': confirmed ? now : null,
    'created_at': now,
    'updated_at': now,
    'app_metadata': {
      'provider': 'email',
      'providers': ['email', if (linked || staleMetadata) 'kakao'],
    },
    'user_metadata': <String, dynamic>{},
    'identities': [
      for (final provider in ['email', if (linked) 'kakao'])
        {
          'provider': provider,
          'identity_id': '$provider-id',
          'id': provider,
          'user_id': testUserId,
        },
    ],
  };
}

Map<String, dynamic> sessionJson({bool confirmed = true}) {
  String encodePart(Map<String, dynamic> value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  final expiry =
      DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
      1000;
  final access =
      '${encodePart({'alg': 'HS256', 'typ': 'JWT'})}.${encodePart({'sub': testUserId, 'aud': 'authenticated', 'exp': expiry})}.test-signature';
  return {
    'access_token': access,
    'refresh_token': 'test-refresh-credential',
    'token_type': 'bearer',
    'expires_in': 3600,
    'user': userJson(confirmed: confirmed),
  };
}

http.Response response(Object value, [int status = 200]) => http.Response(
  jsonEncode(value),
  status,
  headers: {'content-type': 'application/json'},
);

class MemoryPkceStorage extends GotrueAsyncStorage {
  final values = <String, String>{};
  @override
  Future<String?> getItem({required String key}) async => values[key];
  @override
  Future<void> setItem({required String key, required String value}) async {
    values[key] = value;
  }

  @override
  Future<void> removeItem({required String key}) async {
    values.remove(key);
  }
}

class AuthFixture {
  AuthFixture({
    SupabaseNicknameApi? nicknameApi,
    String? confirmationRedirectUrl,
    SupabasePasswordLoginApi? passwordLoginApi,
    Future<void> Function(String, String)? registerSpringPassword,
  }) {
    httpClient = MockClient((request) => route(request));
    client = SupabaseClient(
      'https://project.supabase.co',
      'sb_publishable_test',
      httpClient: httpClient,
      authOptions: AuthClientOptions(
        autoRefreshToken: false,
        pkceAsyncStorage: MemoryPkceStorage(),
      ),
    );
    storage = SecureSessionStorage(storageKey: storageKey);
    repository = SupabaseEmailAuthRepository(
      client: client,
      storage: storage,
      nicknameApi: nicknameApi,
      confirmationRedirectUrl: confirmationRedirectUrl,
      passwordLoginApi: passwordLoginApi,
      registerSpringPassword: registerSpringPassword,
    );
  }

  late final MockClient httpClient;
  late final SupabaseClient client;
  late final SecureSessionStorage storage;
  late final SupabaseEmailAuthRepository repository;
  Future<http.Response> Function(http.Request) route = (request) async {
    if (request.url.path.endsWith('/token')) return response(sessionJson());
    if (request.url.path.endsWith('/user')) return response(userJson());
    if (request.url.path.endsWith('/logout')) return response({});
    throw StateError(
      'Unexpected test request: ${request.method} ${request.url.path}',
    );
  };

  Future<AppSession> signIn() =>
      repository.signInWithEmail(email: testEmail, password: testPassword);

  Future<void> dispose() async {
    await client.dispose();
    httpClient.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('Kakao linking sends the session and excludes email consent', () async {
    final auth = AuthFixture();
    addTearDown(auth.dispose);
    await auth.signIn();
    auth.route = (request) async {
      expect(request.url.path, '/auth/v1/user/identities/authorize');
      expect(request.headers['authorization'], startsWith('Bearer '));
      expect(request.url.queryParameters['provider'], 'kakao');
      expect(
        request.url.queryParameters['scope'],
        'profile_nickname,profile_image',
      );
      return response({
        'error_code': 'manual_linking_disabled',
        'msg': 'Manual linking is disabled',
      }, 422);
    };

    await expectLater(
      auth.repository.openSocial('kakao', link: true),
      throwsA(
        isA<SocialAuthFailure>().having(
          (failure) => failure.message,
          'message',
          '현재 소셜 계정을 연결할 수 없어요. 관리자에게 문의해 주세요.',
        ),
      ),
    );
  });

  for (final (description, message) in [
    ('Identity is already linked', '선택한 소셜 계정은 현재 아멘모아 계정에 이미 연결되어 있어요.'),
    (
      'Identity is already linked to another user',
      '선택한 소셜 계정은 다른 아멘모아 계정에 연결되어 있어요.',
    ),
    ('Linking was rejected', '이미 연결된 소셜 계정이에요. 설정에서 현재 계정의 연결 상태를 확인해 주세요.'),
  ]) {
    test('Kakao link conflict distinguishes: $description', () async {
      final auth = AuthFixture();
      addTearDown(auth.dispose);
      await auth.signIn();
      auth.route = (_) async => response({
        'error_code': 'identity_already_exists',
        'msg': description,
      }, 422);

      await expectLater(
        auth.repository.openSocial('kakao', link: true),
        throwsA(
          isA<SocialAuthFailure>().having(
            (failure) => failure.message,
            'message',
            message,
          ),
        ),
      );
    });
  }

  for (final provider in ['google', 'custom:line', 'apple']) {
    test(
      '$provider linking sends the provider without Kakao scope override',
      () async {
        final auth = AuthFixture();
        addTearDown(auth.dispose);
        await auth.signIn();
        auth.route = (request) async {
          expect(request.url.path, '/auth/v1/user/identities/authorize');
          expect(request.headers['authorization'], startsWith('Bearer '));
          expect(request.url.queryParameters['provider'], provider);
          expect(request.url.queryParameters.containsKey('scope'), isFalse);
          return response({
            'error_code': 'manual_linking_disabled',
            'msg': 'Manual linking is disabled',
          }, 422);
        };

        await expectLater(
          auth.repository.openSocial(provider, link: true),
          throwsA(
            isA<SocialAuthFailure>().having(
              (failure) => failure.message,
              'message',
              '현재 소셜 계정을 연결할 수 없어요. 관리자에게 문의해 주세요.',
            ),
          ),
        );
      },
    );
  }

  for (final link in [false, true]) {
    testWidgets('All OAuth providers are enabled (link: $link)', (
      tester,
    ) async {
      final auth = (await tester.runAsync(() async => AuthFixture()))!;
      addTearDown(auth.dispose);
      if (link) await tester.runAsync(auth.signIn);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SocialButtons(repository: auth.repository, link: link),
          ),
        ),
      );
      await tester.pumpAndSettle();

      FilledButton button(String label) => tester.widget<FilledButton>(
        find.ancestor(
          of: find.text(label),
          matching: find.byWidgetPredicate((widget) => widget is FilledButton),
        ),
      );

      final expectedEnabled = link
          ? ['Google 계정 연결', '카카오톡 계정 연결', 'LINE 계정 연결', 'Apple 계정 연결']
          : ['Google로 계속하기', '카카오톡으로 계속하기', 'LINE으로 계속하기', 'Apple로 계속하기'];

      for (final label in expectedEnabled) {
        expect(button(label).onPressed, isNotNull);
      }
    });
  }

  testWidgets(
    'LoginScreen shows all providers before email without an empty expansion tile',
    (tester) async {
      final auth = (await tester.runAsync(() async => AuthFixture()))!;
      addTearDown(auth.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: LoginScreen(
            onRetry: () {},
            socialRepository: auth.repository,
            onEmailLogin: () {},
            onEmailSignUp: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final googleY = tester.getTopLeft(find.text('Google로 계속하기')).dy;
      final kakaoY = tester.getTopLeft(find.text('카카오톡으로 계속하기')).dy;
      final lineY = tester.getTopLeft(find.text('LINE으로 계속하기')).dy;
      final emailY = tester.getTopLeft(find.text('이메일로 로그인')).dy;

      expect(googleY, lessThan(kakaoY));
      expect(kakaoY, lessThan(lineY));
      final appleY = tester.getTopLeft(find.text('Apple로 계속하기')).dy;
      expect(lineY, lessThan(appleY));
      expect(appleY, lessThan(emailY));
      expect(find.text('다른 로그인 방법'), findsNothing);
      expect(find.text('Google로 계속하기'), findsOneWidget);
      expect(find.text('카카오톡으로 계속하기'), findsOneWidget);
      expect(find.text('LINE으로 계속하기'), findsOneWidget);
    },
  );

  testWidgets('Kakao status refreshes after an auth event and shows unlink', (
    tester,
  ) async {
    final auth = (await tester.runAsync(() async => AuthFixture()))!;
    addTearDown(auth.dispose);
    await tester.runAsync(auth.signIn);
    var linked = false;
    auth.route = (request) async {
      if (request.method == 'DELETE') {
        expect(request.url.path, '/auth/v1/user/identities/kakao-id');
        linked = false;
        return response({});
      }
      return response(userJson(linked: linked, staleMetadata: true));
    };
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SocialButtons(repository: auth.repository, link: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('카카오톡 계정 연결'), findsOneWidget);
    linked = true;
    await tester.runAsync(
      () => auth.client.auth.updateUser(UserAttributes(data: {})),
    );
    await tester.pumpAndSettle();
    expect(find.text('카카오톡 연결됨'), findsOneWidget);
    await tester.tap(find.text('연결 해제'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '연결 해제'));
    await tester.pumpAndSettle();
    expect(find.text('카카오톡 연결됨'), findsNothing);
    expect(find.text('카카오톡 계정 연결'), findsOneWidget);
  });

  test(
    'Apple relay survives onboarding and respects a separate contact email',
    () async {
      const relay = 'member@privaterelay.appleid.com';
      String? nickname;
      String? contact;
      final server = MockClient((request) async {
        if (request.method == 'PUT') {
          final data = jsonDecode(request.body) as Map;
          expect(data.keys, ['nickname']);
          nickname = data['nickname'] as String;
        }
        return response({
          'supabaseUserId': testUserId,
          'nickname': nickname ?? '아멘모아 회원',
          'nicknameRegistered': nickname != null,
          'contactEmail': contact,
        });
      });
      addTearDown(server.close);
      final fixture = AuthFixture(
        nicknameApi: SupabaseNicknameApi(
          Uri.parse('https://app.example'),
          client: server,
        ),
      );
      addTearDown(fixture.dispose);
      final user = userJson(confirmed: false)
        ..['email'] = relay
        ..['app_metadata'] = {
          'provider': 'apple',
          'providers': ['apple'],
        }
        ..['identities'] = [
          {
            'provider': 'apple',
            'id': 'apple',
            'identity_id': 'apple-id',
            'user_id': testUserId,
          },
        ]
        ..['user_metadata'] = {'email': relay, 'full_name': 'Apple user'};
      fixture.route = (request) async => response(user);
      await fixture.client.auth.recoverSession(
        jsonEncode(sessionJson()..['user'] = user),
      );
      final auth = fixture.repository;
      expect((await auth.restoreSession())!.hasNickname, isFalse);
      expect(auth.contactEmail(testUserId), relay);
      expect(auth.needsContactEmail(testUserId), isFalse);
      await auth.saveNickname('평안한서윤');
      expect((await auth.restoreSession())!.hasNickname, isTrue);
      expect(auth.contactEmail(testUserId), relay);
      user['user_metadata'] = {'contact_email': 'legacy@example.org'};
      await fixture.client.auth.recoverSession(
        jsonEncode(sessionJson()..['user'] = user),
      );
      await auth.restoreSession();
      expect(auth.contactEmail(testUserId), 'legacy@example.org');
      contact = 'member@example.org';
      await auth.restoreSession();
      expect(auth.contactEmail(testUserId), contact);
      expect(auth.contactEmail('other'), isNull);
    },
  );

  test('the authenticated nickname API checks, saves, and restores the canonical nickname', () async {
    String? savedNickname;
    var profileUnavailable = false;
    var availabilityChecks = 0;
    final server = MockClient((request) async {
      expect(request.headers['authorization'], startsWith('Bearer '));
      expect(request.followRedirects, isFalse);
      switch (request.url.path) {
        case '/api/v1/me':
          expect(request.method, 'GET');
          if (profileUnavailable) return response({}, 503);
        case '/api/v1/me/nickname':
          expect(request.method, 'PUT');
          final nickname = (jsonDecode(request.body) as Map)['nickname'];
          if (nickname == '이미있어요') {
            return response({'code': 'NICKNAME_TAKEN'}, 409);
          }
          expect(nickname, '평안한서윤');
          savedNickname = nickname as String;
        case '/api/v1/users/nickname-availability':
          expect(request.method, 'POST');
          availabilityChecks++;
          final nickname = (jsonDecode(request.body) as Map)['nickname'];
          return response({'available': nickname == '평안한서윤'});
        default:
          throw StateError('Unexpected API request ${request.url.path}');
      }
      return response({
        'supabaseUserId': testUserId,
        'nickname': savedNickname ?? '아멘모아 회원',
        'nicknameRegistered': savedNickname != null,
      });
    });
    addTearDown(server.close);
    final api = SupabaseNicknameApi(
      Uri.parse('https://app.example'),
      client: server,
    );
    final fixture = AuthFixture(nicknameApi: api);
    addTearDown(fixture.dispose);
    final staleUser = userJson()..['user_metadata'] = {'nickname': '옛닉네임'};
    fixture.route = (request) async => request.url.path.endsWith('/token')
        ? response(sessionJson()..['user'] = staleUser)
        : response(staleUser);

    expect((await fixture.signIn()).hasNickname, isFalse);
    expect(await fixture.repository.check('이미있어요'), NicknameAvailability.taken);
    expect(
      await fixture.repository.check(' 평안한서윤 '),
      NicknameAvailability.available,
    );
    expect(availabilityChecks, 2);
    await expectLater(
      fixture.repository.saveNickname('이미있어요'),
      throwsA(
        isA<AuthFailure>().having(
          (error) => error.message,
          'message',
          contains('이미'),
        ),
      ),
    );
    expect(
      (await fixture.repository.saveNickname(' 평안한서윤 ')).nickname,
      '평안한서윤',
    );

    profileUnavailable = true;
    expect((await fixture.repository.restoreSession())?.nickname, '평안한서윤');
    final restarted = AuthFixture(nicknameApi: api);
    addTearDown(restarted.dispose);
    restarted.route = (request) async => response(staleUser);
    await restarted.client.auth.recoverSession(
      (await fixture.storage.accessToken())!,
    );
    await expectLater(
      restarted.repository.restoreSession(),
      throwsA(isA<AuthFailure>()),
    );
    profileUnavailable = false;
    expect((await restarted.repository.restoreSession())?.nickname, '평안한서윤');
  });

  test(
    'Spring-backed password sign-in restores the Supabase session',
    () async {
      final server = MockClient((request) async {
        expect(request.method, 'POST');
        expect(
          request.url.toString(),
          'https://app.example/api/v1/auth/supabase/login',
        );
        expect(request.followRedirects, isFalse);
        expect(jsonDecode(request.body), {
          'email': testEmail,
          'password': testPassword,
        });
        return response({
          ...sessionJson(),
          'spring_credential_status': 'email_conflict',
        });
      });
      addTearDown(server.close);
      final fixture = AuthFixture(
        passwordLoginApi: SupabasePasswordLoginApi(
          Uri.parse('https://app.example'),
          client: server,
        ),
      );
      addTearDown(fixture.dispose);
      fixture.route = (request) async {
        if (request.url.path.endsWith('/user')) return response(userJson());
        throw StateError('A second sign-in should never be sent to Supabase');
      };

      final signedIn = await fixture.signIn();
      expect(signedIn.userId, testUserId);
      expect(signedIn.signInNotice, contains('관리자에게 문의해 주세요'));
      final saved = (await fixture.storage.accessToken())!;
      expect(saved, isNot(contains(testPassword)));
      expect(saved, isNot(contains('spring_credential_status')));

      final restored = await fixture.repository.restoreSession();
      expect(restored?.userId, testUserId);
      expect(restored?.signInNotice, isNull);
    },
  );

  test(
    'both email login routes identify accounts awaiting verification',
    () async {
      final hosted = AuthFixture();
      addTearDown(hosted.dispose);
      hosted.route = (_) async => response({
        'error_code': 'email_not_confirmed',
        'msg': 'Email not confirmed',
      }, 400);
      await expectLater(
        hosted.signIn(),
        throwsA(isA<EmailVerificationRequiredFailure>()),
      );

      final server = MockClient(
        (_) async => response({'code': 'EMAIL_NOT_CONFIRMED'}, 403),
      );
      addTearDown(server.close);
      final spring = AuthFixture(
        passwordLoginApi: SupabasePasswordLoginApi(
          Uri.parse('https://app.example'),
          client: server,
        ),
      );
      addTearDown(spring.dispose);
      await expectLater(
        spring.signIn(),
        throwsA(isA<EmailVerificationRequiredFailure>()),
      );
    },
  );

  test('Spring login errors do not install a session or fall back', () async {
    final server = MockClient((request) async => response({}, 503));
    addTearDown(server.close);
    final fixture = AuthFixture(
      passwordLoginApi: SupabasePasswordLoginApi(
        Uri.parse('https://app.example'),
        client: server,
      ),
    );
    addTearDown(fixture.dispose);
    fixture.route = (_) async => fail('The server error must be surfaced');

    await expectLater(fixture.signIn(), throwsA(isA<AuthFailure>()));
    expect(fixture.client.auth.currentSession, isNull);
    expect(await fixture.storage.accessToken(), isNull);
  });

  test('password changes require an email identity even after linking social login', () async {
    final fixture = AuthFixture(registerSpringPassword: (_, _) async {});
    addTearDown(fixture.dispose);
    var providers = ['google'];
    fixture.route = (_) async {
      final session = sessionJson();
      final user = session['user'] as Map<String, dynamic>;
      user['app_metadata'] = {'provider': 'google', 'providers': providers};
      user['identities'] = [
        for (final id in providers)
          {'provider': id, 'id': id, 'identity_id': id, 'user_id': testUserId},
      ];
      return response(session);
    };
    await fixture.signIn();
    expect(fixture.repository.supportsSpringPassword, isFalse);

    providers = ['google', 'email'];
    await fixture.signIn();
    expect(fixture.repository.supportsSpringPassword, isTrue);
  });

  test('a restore already verifying the user cannot undo logout', () async {
    final fixture = AuthFixture();
    addTearDown(fixture.dispose);
    await fixture.signIn();
    final lookupStarted = Completer<void>();
    final lookup = Completer<http.Response>();
    fixture.route = (request) async {
      if (request.url.path.endsWith('/user')) {
        lookupStarted.complete();
        return lookup.future;
      }
      if (request.url.path.endsWith('/logout')) return response({});
      throw StateError('Unexpected test request: ${request.url.path}');
    };

    final restore = fixture.repository.restoreSession();
    await lookupStarted.future;
    await fixture.repository.signOut();
    lookup.complete(response(userJson()));
    expect(await restore, isNull);
    expect(fixture.client.auth.currentSession, isNull);
    expect(await fixture.storage.accessToken(), isNull);
  });

  test(
    'signup and resend direct confirmation to the configured page',
    () async {
      const landing = 'https://dev.example.com/auth/email-confirmed/';
      final fixture = AuthFixture(confirmationRedirectUrl: landing);
      addTearDown(fixture.dispose);
      final paths = <String>[];
      fixture.route = (request) async {
        paths.add(request.url.path);
        expect(request.url.queryParameters['redirect_to'], landing);
        return request.url.path.endsWith('/signup')
            ? response(userJson(confirmed: false))
            : response({});
      };

      await fixture.repository.signUpWithEmail(
        email: testEmail,
        password: testPassword,
      );
      await fixture.repository.resendVerificationEmail(email: testEmail);

      expect(paths, ['/auth/v1/signup', '/auth/v1/resend']);
      expect(fixture.client.auth.currentSession, isNull);
    },
  );

  test('signup stays signed out until verified email session is securely persisted', () async {
    final fixture = AuthFixture();
    addTearDown(fixture.dispose);
    fixture.route = (request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      if (request.url.path.endsWith('/signup')) {
        expect(body['email'], testEmail);
        return response(userJson(confirmed: false));
      }
      if (request.url.path.endsWith('/verify')) {
        expect(body['email'], testEmail);
        expect(body['token'], '654321');
        expect(body['type'], 'email');
        return response(sessionJson());
      }
      throw StateError('Unexpected test request: ${request.url.path}');
    };

    await fixture.repository.signUpWithEmail(
      email: testEmail,
      password: testPassword,
    );
    expect(fixture.client.auth.currentSession, isNull);
    expect(await fixture.storage.accessToken(), isNull);

    final session = await fixture.repository.verifyEmail(
      email: testEmail,
      token: '654321',
    );
    expect(session.userId, testUserId);
    expect(session.email, testEmail);
    expect(session.isValid, isTrue);
    final saved = (await fixture.storage.accessToken())!;
    final persisted = jsonDecode(saved) as Map<String, dynamic>;
    expect(persisted['refresh_token'], 'test-refresh-credential');
    expect((persisted['user'] as Map)['email_confirmed_at'], isNotNull);
    expect(saved, isNot(contains(testPassword)));
    expect(saved, isNot(contains('654321')));
  });

  test(
    'unverified login and auto-confirm signup cannot bypass email verification',
    () async {
      final fixture = AuthFixture();
      addTearDown(fixture.dispose);
      fixture.route = (request) async {
        if (request.url.path.endsWith('/token')) {
          return response(sessionJson(confirmed: false));
        }
        if (request.url.path.endsWith('/signup')) {
          return response(sessionJson());
        }
        if (request.url.path.endsWith('/logout')) return response({});
        throw StateError('Unexpected test request: ${request.url.path}');
      };

      await expectLater(fixture.signIn(), throwsA(isA<AuthFailure>()));
      expect(fixture.client.auth.currentSession, isNull);
      expect(await fixture.storage.accessToken(), isNull);
      await expectLater(
        fixture.repository.signUpWithEmail(
          email: testEmail,
          password: testPassword,
        ),
        throwsA(isA<AuthFailure>()),
      );
      expect(fixture.client.auth.currentSession, isNull);
      expect(await fixture.storage.accessToken(), isNull);
    },
  );

  test(
    'restore preserves credentials offline but removes a rejected session',
    () async {
      final fixture = AuthFixture();
      addTearDown(fixture.dispose);
      await fixture.signIn();
      final saved = await fixture.storage.accessToken();
      bool offline = true;
      fixture.route = (request) async {
        if (request.url.path.endsWith('/user')) {
          if (offline) throw http.ClientException('test network unavailable');
          return response({'code': 'bad_jwt', 'msg': 'Invalid token'}, 401);
        }
        if (request.url.path.endsWith('/logout')) return response({});
        throw StateError('Unexpected test request: ${request.url.path}');
      };

      await expectLater(
        fixture.repository.restoreSession(),
        throwsA(isA<AuthFailure>()),
      );
      expect(await fixture.storage.accessToken(), saved);
      expect(fixture.client.auth.currentSession, isNotNull);

      offline = false;
      expect(await fixture.repository.restoreSession(), isNull);
      expect(await fixture.storage.accessToken(), isNull);
      expect(fixture.client.auth.currentSession, isNull);
    },
  );

  test(
    'saved credentials restore only after the server verifies the user',
    () async {
      final first = AuthFixture();
      await first.signIn();
      final saved = (await first.storage.accessToken())!;
      await first.dispose();

      final restarted = AuthFixture();
      addTearDown(restarted.dispose);
      int userChecks = 0;
      restarted.route = (request) async {
        if (request.url.path.endsWith('/user')) {
          userChecks++;
          return response(userJson());
        }
        throw StateError('Unexpected test request: ${request.url.path}');
      };
      await restarted.client.auth.recoverSession(saved);
      final session = await restarted.repository.restoreSession();
      expect(userChecks, 1);
      expect(session?.userId, testUserId);
      expect(session?.isValid, isTrue);
      expect(await restarted.storage.accessToken(), isNotNull);
    },
  );

  test(
    'offline logout clears memory and storage and ignores queued late writes',
    () async {
      final fixture = AuthFixture();
      addTearDown(fixture.dispose);
      await fixture.signIn();
      final saved = (await fixture.storage.accessToken())!;
      fixture.route = (request) async {
        expect(request.url.path.endsWith('/logout'), isTrue);
        throw http.ClientException('test network unavailable');
      };

      final queuedWrite = fixture.storage.persistSession(saved);
      final logout = fixture.repository.signOut();
      await Future.wait([queuedWrite, logout]);
      await fixture.storage.persistSession(saved);
      expect(fixture.client.auth.currentSession, isNull);
      expect(await fixture.storage.accessToken(), isNull);
      expect(await fixture.repository.restoreSession(), isNull);
    },
  );

  test('nickname validation counts visible characters and never accepts social names', () async {
    expect(validateNickname('  서윤  '), isNull);
    expect(validateNickname('🙏🏽🙏🏽'), isNull);
    expect(validateNickname('👨‍👩‍👧‍👦👨‍👩‍👧‍👦'), isNull);
    expect(validateNickname('가' * 20), isNull);
    expect(validateNickname('가' * 21), isNotNull);
    expect(validateNickname('가'), isNotNull);
    expect(validateNickname('  '), isNotNull);
    expect(validateNickname('서\n윤'), isNotNull);
    final fixture = AuthFixture();
    addTearDown(fixture.dispose);
    fixture.route = (request) async {
      final value = sessionJson();
      (value['user'] as Map<String, dynamic>)['user_metadata'] = {
        'full_name': '기존 소셜 이름',
        'name': '이름',
      };
      return response(value);
    };
    final session = await fixture.signIn();
    expect(session.nickname, isNull);
    expect(session.hasNickname, isFalse);
  });

  test('saving a nickname persists server metadata and survives session restoration', () async {
    final fixture = AuthFixture();
    await fixture.signIn();
    final updated = userJson();
    updated['user_metadata'] = {'nickname': '평안한서윤', 'full_name': '소셜 이름'};
    var updateRequests = 0;
    fixture.route = (request) async {
      if (request.method == 'GET' && request.url.path.endsWith('/user')) {
        return response(userJson());
      }
      if (request.method == 'PUT' && request.url.path.endsWith('/user')) {
        updateRequests++;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['data'], {'nickname': '평안한서윤'});
        return response(updated);
      }
      throw StateError(
        'Unexpected test request: ${request.method} ${request.url.path}',
      );
    };
    final session = await fixture.repository.saveNickname('  평안한서윤  ');
    expect(updateRequests, 1);
    expect(session.nickname, '평안한서윤');
    expect(session.hasNickname, isTrue);
    expect(fixture.client.auth.currentUser?.userMetadata?['nickname'], '평안한서윤');
    final saved = (await fixture.storage.accessToken())!;
    final persisted = jsonDecode(saved) as Map<String, dynamic>;
    expect(persisted['user']['user_metadata']['nickname'], '평안한서윤');
    await fixture.dispose();

    final restarted = AuthFixture();
    addTearDown(restarted.dispose);
    restarted.route = (request) async => response(updated);
    await restarted.client.auth.recoverSession(saved);
    final restored = await restarted.repository.restoreSession();
    expect(restored?.nickname, '평안한서윤');
    expect(restored?.hasNickname, isTrue);
  });

  test(
    'nickname validation and update failures do not finish onboarding',
    () async {
      final fixture = AuthFixture();
      addTearDown(fixture.dispose);
      final signedIn = await fixture.signIn();
      expect(signedIn.hasNickname, isFalse);
      final savedBefore = await fixture.storage.accessToken();
      var updateRequests = 0;
      fixture.route = (request) async {
        if (request.method == 'GET' && request.url.path.endsWith('/user')) {
          return response(userJson());
        }
        if (request.method == 'PUT' && request.url.path.endsWith('/user')) {
          updateRequests++;
          return response({
            'code': 'unexpected_failure',
            'msg': 'internal',
          }, 500);
        }
        throw StateError(
          'Unexpected test request: ${request.method} ${request.url.path}',
        );
      };
      await expectLater(
        fixture.repository.saveNickname('가'),
        throwsA(isA<AuthFailure>()),
      );
      expect(updateRequests, 0);
      await expectLater(
        fixture.repository.saveNickname('평안한서윤'),
        throwsA(isA<AuthFailure>()),
      );
      expect(updateRequests, 1);
      expect(
        fixture.client.auth.currentUser?.userMetadata?['nickname'],
        isNull,
      );
      expect(await fixture.storage.accessToken(), savedBefore);
      final restored = await fixture.repository.restoreSession();
      expect(restored?.hasNickname, isFalse);
    },
  );
}
