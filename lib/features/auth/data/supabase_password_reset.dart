import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/email_availability.dart';
import '../domain/session_repository.dart';

class SupabasePasswordReset {
  SupabasePasswordReset({
    required String url,
    required String key,
    required this.redirect,
    http.Client? httpClient,
  }) : _client = GoTrueClient(
         url: '$url/auth/v1',
         headers: {'apikey': key, 'Authorization': 'Bearer $key'},
         // The email can be opened on a device other than the requester.
         flowType: AuthFlowType.implicit,
         autoRefreshToken: false,
         httpClient: httpClient,
       );

  final GoTrueClient _client;
  final String redirect;
  static const _timeout = Duration(seconds: 12);
  static const invalidLink = AuthFailure(
    '재설정 링크가 만료되었거나 이미 사용됐어요. 새 메일을 요청해 주세요.',
  );

  Future<void> request(String email) async {
    final validation = validateEmail(email);
    if (validation != null) throw AuthFailure(validation);
    try {
      await _client
          .resetPasswordForEmail(email.trim(), redirectTo: redirect)
          .timeout(_timeout);
    } on AuthException catch (error) {
      if (error.code == 'user_not_found' ||
          error.code == 'user_sso_managed' ||
          (error.code == null &&
              error.statusCode == '404' &&
              error.message.toLowerCase() == 'user not found')) {
        return;
      }
      if (error.statusCode == '429') {
        throw const AuthFailure('요청이 많아요. 잠시 기다린 뒤 다시 시도해 주세요.');
      }
      rethrow;
    }
  }

  Future<void> prepare(Uri callback) async {
    try {
      final fragment = Uri.splitQueryString(callback.fragment);
      if (fragment['type'] != 'recovery' ||
          fragment['access_token']?.isNotEmpty != true ||
          callback.queryParameters.containsKey('code')) {
        throw invalidLink;
      }
      final result = await _client
          .getSessionFromUrl(callback, storeSession: false)
          .timeout(_timeout);
      final user = result.session.user;
      final emailIdentity =
          user.identities?.any((identity) => identity.provider == 'email') ??
          (user.appMetadata['provider'] == 'email');
      if (!emailIdentity ||
          user.emailConfirmedAt == null ||
          result.session.isExpired) {
        throw invalidLink;
      }
      await _client
          .recoverSession(jsonEncode(result.session.toJson()))
          .timeout(_timeout);
    } on AuthException {
      throw invalidLink;
    } on FormatException {
      throw invalidLink;
    }
  }

  Future<void> complete(String password) async {
    if (password.trim().isEmpty ||
        password.length < 8 ||
        utf8.encode(password).length > 72) {
      throw const AuthFailure('비밀번호는 8자 이상, UTF-8 기준 72바이트 이하여야 해요.');
    }
    if (_client.currentSession?.isExpired != false) throw invalidLink;
    try {
      await _client
          .updateUser(UserAttributes(password: password))
          .timeout(_timeout);
    } on AuthException catch (error) {
      if (error is AuthWeakPasswordException) {
        throw const AuthFailure('더 안전한 새 비밀번호를 입력해 주세요.');
      }
      throw switch (error.code) {
        'same_password' => const AuthFailure('기존 비밀번호와 다른 비밀번호를 입력해 주세요.'),
        'weak_password' => const AuthFailure('더 안전한 새 비밀번호를 입력해 주세요.'),
        'session_expired' || 'session_not_found' || 'bad_jwt' => invalidLink,
        _ when error.statusCode == '401' || error.statusCode == '403' =>
          invalidLink,
        _ => error,
      };
    }
  }

  Future<void> close() async {
    if (_client.currentSession == null) return;
    try {
      await _client.signOut().timeout(_timeout);
    } on Exception {
      // The isolated client clears its in-memory session before revoking it.
    }
  }
}
