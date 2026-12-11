import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/nickname_availability.dart';
import '../domain/session_repository.dart';

class SupabaseNicknameApi {
  SupabaseNicknameApi(this.origin, {http.Client? client})
    : _client = client ?? http.Client();

  final Uri origin;
  final http.Client _client;
  static const _profileUnavailable = AuthFailure('닉네임을 확인하지 못했어요. 다시 시도해 주세요.');

  Future<NicknameAvailability> check(String token, String nickname) async {
    final response = await _request(
      'POST',
      '/api/v1/users/nickname-availability',
      token,
      body: {'nickname': nickname},
    );
    if (response.statusCode != 200) return NicknameAvailability.unavailable;
    return switch (_readBody(response)?['available']) {
      true => NicknameAvailability.available,
      false => NicknameAvailability.taken,
      _ => NicknameAvailability.unavailable,
    };
  }

  Future<({String? nickname, String? name, String? contactEmail})> readProfile(
    String token,
    String userId,
  ) async {
    final response = await _request('GET', '/api/v1/me', token);
    _checkWithdrawal(response);
    if (response.statusCode != 200) throw _profileUnavailable;
    return (
      nickname: _profileNickname(response, userId),
      name: _readBody(response)?['name'] as String?,
      contactEmail: _readBody(response)?['contactEmail'] as String?,
    );
  }

  Future<String> save(String token, String userId, String nickname) async {
    final response = await _request(
      'PUT',
      '/api/v1/me/nickname',
      token,
      body: {'nickname': nickname},
    );
    if (response.statusCode == 409 &&
        _readBody(response)?['code'] == 'NICKNAME_TAKEN') {
      throw const AuthFailure('다른 사용자가 이미 이 닉네임을 사용 중이에요.');
    }
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const AuthFailure('다시 로그인한 뒤 닉네임을 설정해 주세요.');
    }
    if (response.statusCode != 200) {
      throw const AuthFailure('닉네임을 저장하지 못했어요. 다시 시도해 주세요.');
    }
    return _profileNickname(response, userId) ?? (throw _profileUnavailable);
  }

  Future<void> saveContactEmail(String token, String email) async {
    final response = await _request(
      'PUT',
      '/api/v1/me/contact-email',
      token,
      body: {'email': email},
    );
    _checkWithdrawal(response);
    if (response.statusCode == 204) return;
    if (response.statusCode == 409 &&
        _readBody(response)?['code'] == 'EMAIL_TAKEN') {
      throw const AuthFailure('기존 이메일 계정이 있습니다. 다른 이메일 주소를 입력해 주세요.');
    }
    if (response.statusCode == 400) {
      throw const AuthFailure('이메일 주소를 확인해 주세요.');
    }
    throw const AuthFailure('이메일을 확인하거나 저장하지 못했어요. 다시 시도해 주세요.');
  }

  Future<void> requestWithdrawal(String token) async {
    final response = await _request('POST', '/api/v1/me/withdrawal', token);
    if (response.statusCode != 204) {
      throw const AuthFailure('탈퇴 요청을 완료하지 못했어요. 다시 시도해 주세요.');
    }
  }

  static void _checkWithdrawal(http.Response response) {
    if (response.statusCode == 410 &&
        _readBody(response)?['code'] == 'ACCOUNT_WITHDRAWAL_PENDING') {
      throw const WithdrawalPendingFailure();
    }
  }

  Future<http.Response> _request(
    String method,
    String path,
    String token, {
    Map<String, String>? body,
  }) async {
    final request = http.Request(method, origin.resolve(path))
      ..followRedirects = false
      ..headers['Authorization'] = 'Bearer $token'
      ..headers['Accept'] = 'application/json';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    return _client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 5));
  }

  static String? _profileNickname(http.Response response, String userId) {
    final body = _readBody(response);
    if (body == null || body['supabaseUserId'] != userId) {
      throw _profileUnavailable;
    }
    if (body['nicknameRegistered'] == false) return null;
    final nickname = body['nickname'];
    if (body['nicknameRegistered'] != true ||
        nickname is! String ||
        validateNickname(nickname) != null) {
      throw _profileUnavailable;
    }
    return nickname;
  }

  static Map<String, dynamic>? _readBody(http.Response response) {
    try {
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      return body is Map<String, dynamic> ? body : null;
    } on FormatException {
      return null;
    }
  }
}
