import 'dart:convert';

import 'package:amenmoa_front/features/auth/data/supabase_password_reset.dart';
import 'package:amenmoa_front/features/auth/domain/session_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _redirect = 'https://www.amenmoa.com/?password_reset=1';

void main() {
  test(
    'recovery request allows a different device and avoids account disclosure',
    () async {
      final reset = SupabasePasswordReset(
        url: 'https://auth.example',
        key: 'test-public-key',
        redirect: _redirect,
        httpClient: MockClient((request) async {
          expect(request.method, 'POST');
          expect(request.url.path, '/auth/v1/recover');
          expect(request.url.queryParameters['redirect_to'], _redirect);
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['email'], 'person@example.org');
          expect(body['code_challenge'], isNull);
          return http.Response(
            '{"code":"user_not_found","msg":"User not found"}',
            404,
            headers: {'x-supabase-api-version': '2024-01-01'},
          );
        }),
      );
      await reset.request(' person@example.org ');
    },
  );

  test('only a verified recovery callback can change a password', () async {
    final user = jsonEncode({
      'id': 'account-id',
      'aud': 'authenticated',
      'email': 'person@example.org',
      'email_confirmed_at': '2025-01-01T00:00:00Z',
      'app_metadata': {'provider': 'email'},
      'user_metadata': <String, Object>{},
      'created_at': '2025-01-01T00:00:00Z',
    });
    final expiry =
        DateTime.now()
            .add(const Duration(minutes: 15))
            .millisecondsSinceEpoch ~/
        1000;
    final claims = base64Url.encode(utf8.encode(jsonEncode({'exp': expiry})));
    final token = 'e30.$claims.ZA';
    final actions = <String>[];
    final reset = SupabasePasswordReset(
      url: 'https://auth.example',
      key: 'test-public-key',
      redirect: _redirect,
      httpClient: MockClient((request) async {
        actions.add('${request.method} ${request.url.path}');
        expect(request.headers['Authorization'], 'Bearer $token');
        if (request.method == 'PUT') {
          expect(jsonDecode(request.body)['password'], 'new-test-password');
        }
        if (request.url.path.endsWith('/logout')) return http.Response('', 204);
        return http.Response(user, 200);
      }),
    );
    await expectLater(
      reset.complete('new-test-password'),
      throwsA(isA<AuthFailure>()),
    );
    await expectLater(
      reset.prepare(Uri.parse('$_redirect#error_code=otp_expired')),
      throwsA(isA<AuthFailure>()),
    );
    expect(actions, isEmpty);

    await reset.prepare(
      Uri.parse(
        '$_redirect#type=recovery&access_token=$token&refresh_token=sample&expires_in=900&token_type=bearer',
      ),
    );
    await reset.complete('new-test-password');
    await reset.close();
    expect(actions, [
      'GET /auth/v1/user',
      'PUT /auth/v1/user',
      'POST /auth/v1/logout',
    ]);
    await expectLater(
      reset.complete('another-password'),
      throwsA(isA<AuthFailure>()),
    );
  });
}
