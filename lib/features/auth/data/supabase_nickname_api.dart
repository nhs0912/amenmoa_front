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

  Future<
    ({
      String? nickname,
      String? name,
      String? contactEmail,
      String? preferredLanguage,
      String? preferredTheme,
    })
  >
  readProfile(String token, String userId) async {
    final response = await _request('GET', '/api/v1/me', token);
    _checkWithdrawal(response);
    if (response.statusCode != 200) throw _profileUnavailable;
    final body = _readBody(response);
    return (
      nickname: _profileNickname(response, userId),
      name: body?['name'] as String?,
      contactEmail: body?['contactEmail'] as String?,
      preferredTheme: body?['preferredTheme'] as String?,
      preferredLanguage: body?['preferredLanguage'] as String?,
    );
  }

  Future<void> savePreferredTheme(String token, String theme) async {
    final response = await _request(
      'PUT',
      '/api/v1/me/theme',
      token,
      body: {'theme': theme},
    );
    _checkWithdrawal(response);
    if (response.statusCode != 200) throw _profileUnavailable;
  }

  Future<void> savePreferredLanguage(String token, String languageCode) async {
    final response = await _request(
      'PUT',
      '/api/v1/me/language',
      token,
      body: {'language': languageCode},
    );
    _checkWithdrawal(response);
    if (response.statusCode != 200) {
      throw const AuthFailure('언어 설정을 저장하지 못했어요. 다시 시도해 주세요.');
    }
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

  Future<void> requestContactEmail(String token, String email) =>
      _changeContactEmail('/api/v1/me/contact-email/request', token, {
        'email': email,
      });

  Future<void> verifyContactEmail(String token, String email, String code) =>
      _changeContactEmail('/api/v1/me/contact-email/verify', token, {
        'email': email,
        'code': code,
      });

  Future<void> verifyContactEmailLink(String token, String linkToken) =>
      _changeContactEmail('/api/v1/me/contact-email/verify', token, {
        'linkToken': linkToken,
      }, timeout: const Duration(seconds: 5));

  Future<void> _changeContactEmail(
    String path,
    String token,
    Map<String, String> body, {
    Duration timeout = const Duration(seconds: 18),
  }) async {
    final response = await _request(
      'POST',
      path,
      token,
      body: body,
      timeout: timeout,
    );
    _checkWithdrawal(response);
    if (response.statusCode == 204) return;
    if (response.statusCode == 409 &&
        _readBody(response)?['code'] == 'EMAIL_TAKEN') {
      throw const AuthFailure('기존 이메일 계정이 있습니다. 다른 이메일 주소를 입력해 주세요.');
    }
    if (_readBody(response)?['code'] == 'INVALID_CONTACT_EMAIL_CODE') {
      throw const AuthFailure('인증번호가 올바르지 않거나 만료됐어요. 필요하면 다시 보내 주세요.');
    }
    if (response.statusCode == 429) {
      throw const AuthFailure('1분 후에 인증 메일을 다시 요청해 주세요.');
    }
    if (response.statusCode == 400) {
      throw const AuthFailure('이메일 주소를 확인해 주세요.');
    }
    throw const AuthFailure('이메일을 확인하거나 저장하지 못했어요. 다시 시도해 주세요.');
  }

  Future<({int deadline, int now, bool pending})> withdrawalStatus(
    String token,
  ) async {
    final response = await _request('GET', '/api/v1/me/withdrawal', token);
    final data = _readBody(response);
    if (response.statusCode != 200 || data == null) throw _profileUnavailable;
    return (
      deadline: data['deadline'] as int,
      now: data['now'] as int,
      pending: data['pending'] as bool,
    );
  }

  Future<void> restoreAccount(String token) async {
    final response = await _request(
      'POST',
      '/api/v1/me/withdrawal/restore',
      token,
    );
    if (response.statusCode != 204) {
      throw const AuthFailure('다시 로그인한 뒤 시도해 주세요.');
    }
  }

  Future<void> requestWithdrawal(String token, int deadlineMinute) async {
    final response = await _request(
      'POST',
      '/api/v1/me/withdrawal?deadlineMinute=$deadlineMinute',
      token,
    );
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
    Duration timeout = const Duration(seconds: 5),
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
        .timeout(timeout);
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
