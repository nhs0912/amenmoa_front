import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/session_repository.dart';

class SupabaseSpringPasswordApi {
  SupabaseSpringPasswordApi(this.origin, {http.Client? client})
    : _client = client ?? http.Client();

  final Uri origin;
  final http.Client _client;

  Future<void> save(String accessToken, String password) async {
    final request =
        http.Request('PUT', origin.resolve('/api/v1/me/spring-password'))
          ..followRedirects = false
          ..headers['Authorization'] = 'Bearer $accessToken'
          ..headers['Content-Type'] = 'application/json'
          ..body = jsonEncode({'password': password});
    final response = await _client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 12));
    if (response.statusCode == 204) return;
    if (response.statusCode == 401) {
      throw const AuthFailure('다시 로그인한 뒤 이메일 로그인 비밀번호를 설정해 주세요.');
    }
    final code = _errorCode(response.body);
    throw AuthFailure(switch (code) {
      'SUPABASE_REAUTHENTICATION_REQUIRED' =>
        '로그아웃한 뒤 다시 로그인하고 10분 안에 설정해 주세요.',
      'SUPABASE_VERIFIED_EMAIL_REQUIRED' => '인증된 이메일이 있어야 설정할 수 있어요.',
      'USE_EMAIL_PASSWORD_SIGN_IN' => '이메일과 비밀번호로 다시 로그인해 주세요.',
      'SUPABASE_MFA_ENABLED' => '다단계 인증을 사용하는 계정은 Supabase로 로그인해 주세요.',
      'EMAIL_TAKEN' => '이 이메일은 이미 다른 아멘모아 계정에서 사용 중이에요.',
      'INVALID_PASSWORD' => '비밀번호는 12자 이상, UTF-8 기준 72바이트 이하여야 해요.',
      _ => '이메일 로그인 비밀번호를 저장하지 못했어요. 잠시 후 다시 시도해 주세요.',
    });
  }

  static String? _errorCode(String body) {
    try {
      final data = jsonDecode(body);
      final code = data is Map<String, dynamic> ? data['code'] : null;
      return code is String ? code : null;
    } on FormatException {
      return null;
    }
  }
}
