import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/session_repository.dart';

class SupabasePasswordLoginApi {
  SupabasePasswordLoginApi(this.origin, {http.Client? client})
    : _client = client ?? http.Client();

  final Uri origin;
  final http.Client _client;

  Future<({Session session, String? notice})> signIn({
    required String email,
    required String password,
  }) async {
    final request =
        http.Request('POST', origin.resolve('/api/v1/auth/supabase/login'))
          ..followRedirects = false
          ..headers['Content-Type'] = 'application/json'
          ..headers['Accept'] = 'application/json'
          ..body = jsonEncode({'email': email, 'password': password});
    final response = await _client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 12));
    final body = _readJson(response.bodyBytes);
    if (response.statusCode == 410 &&
        body?['code'] == 'ACCOUNT_WITHDRAWAL_PENDING') {
      throw const WithdrawalPendingFailure();
    }
    if (response.statusCode != 200) {
      if (body?['code'] == 'EMAIL_NOT_CONFIRMED') {
        throw const EmailVerificationRequiredFailure();
      }
      throw AuthFailure(switch ((response.statusCode, body?['code'])) {
        (401, _) => '이메일 또는 비밀번호가 올바르지 않아요.',
        (_, 'EMAIL_TAKEN') => '같은 이메일을 사용하는 다른 계정이 있어요. 관리자에게 문의해 주세요.',
        (429, _) => '요청이 많아요. 잠시 기다린 뒤 다시 시도해 주세요.',
        (400, _) => '이메일 주소와 입력 내용을 확인해 주세요.',
        _ => '로그인 서버가 응답하지 않아요. 잠시 후 다시 시도해 주세요.',
      });
    }

    final session = _readSession(body);
    final notice = switch (body?['spring_credential_status']) {
      'ready' || 'withdrawal_pending' => null,
      'email_conflict' =>
        '같은 이메일을 사용하는 다른 계정이 있어 Spring 로그인을 준비하지 못했어요. 관리자에게 문의해 주세요.',
      'mfa_enabled' => '다단계 인증이 설정되어 있어 이 계정은 Supabase로 로그인해야 해요.',
      _ => throw _invalidResponse,
    };
    if (session == null ||
        session.expiresAt == null ||
        session.isExpired ||
        session.refreshToken?.isNotEmpty != true ||
        session.user.email?.toLowerCase() != email.toLowerCase() ||
        session.user.emailConfirmedAt == null) {
      throw _invalidResponse;
    }
    return (session: session, notice: notice);
  }

  static const _invalidResponse = AuthFailure('로그인 서버의 응답을 확인하지 못했어요.');

  static Map<String, dynamic>? _readJson(List<int> bytes) {
    try {
      final data = jsonDecode(utf8.decode(bytes));
      return data is Map<String, dynamic> ? data : null;
    } on FormatException {
      return null;
    }
  }

  static Session? _readSession(Map<String, dynamic>? body) {
    if (body == null) return null;
    try {
      return Session.fromJson(body);
    } on FormatException {
      throw _invalidResponse;
    } on TypeError {
      throw _invalidResponse;
    }
  }
}
