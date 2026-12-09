import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../domain/session_repository.dart';
import 'secure_session_storage.dart';

bool isSpringApiOrigin(Uri uri) =>
    uri.hasAuthority &&
    uri.host.isNotEmpty &&
    uri.userInfo.isEmpty &&
    !uri.hasQuery &&
    !uri.hasFragment &&
    (uri.path.isEmpty || uri.path == '/') &&
    (uri.scheme == 'https' ||
        (uri.scheme == 'http' &&
            const {'localhost', '127.0.0.1', '::1'}.contains(uri.host)));

/// Uses the Spring API for previously provisioned accounts.
class SpringEmailAuthRepository implements SignInOnlyAuthRepository {
  SpringEmailAuthRepository({
    required this.apiOrigin,
    http.Client? client,
    this._storage = authSecureStorage,
  }) : _client = client ?? http.Client() {
    if (!isSpringApiOrigin(apiOrigin)) {
      throw ArgumentError(
        'Spring API requires an HTTPS origin or a loopback address.',
      );
    }
  }

  final Uri apiOrigin;
  final http.Client _client;
  final FlutterSecureStorage _storage;
  Future<void> _pending = Future<void>.value();

  static const _requestTimeout = Duration(seconds: 8);
  static final _supabaseId = RegExp(
    r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$',
  );
  static const _invalidResponse = AuthFailure('인증 서버의 응답을 확인하지 못했어요.');
  static const _signInOnly = AuthFailure('등록된 계정으로 로그인해 주세요.');

  String get _storageKey => 'amenmoa.auth.spring.${apiOrigin.origin}';

  @override
  bool get isConfigured => true;

  @override
  Stream<AppSession?> get sessionChanges => const Stream.empty();

  // Serialize requests that read or rotate the same refresh token.
  Future<T> _serialize<T>(Future<T> Function() action) {
    final operation = _pending.then((_) => action());
    _pending = operation.then<void>((_) {}, onError: (Object _) {});
    return operation;
  }

  @override
  Future<AppSession> signInWithEmail({
    required String email,
    required String password,
  }) => _serialize(() async {
    final response = await _request(
      'POST',
      '/auth/login',
      body: {'email': email.trim(), 'password': password},
    );
    if (response.statusCode == 401) {
      throw const AuthFailure('이메일 또는 비밀번호를 확인해 주세요.');
    }
    final tokens = _SpringTokens.fromResponse(_readJson(response));
    final session = await _profile(tokens);
    if (session == null) throw _invalidResponse;
    await _saveTokens(tokens);
    return session;
  });

  @override
  Future<AppSession?> restoreSession() => _serialize(() async {
    final stored = await _loadTokens();
    if (stored == null) return null;
    if (!stored.isExpired) {
      final session = await _profile(stored);
      if (session != null) return session;
    }
    final renewed = await _refresh(stored);
    if (renewed == null) return null;
    final session = await _profile(renewed);
    if (session == null) await _clearTokens();
    return session;
  });

  Future<String?> readAccessToken() => _serialize(() async {
    final stored = await _loadTokens();
    if (stored == null) return null;
    return stored.isExpired
        ? (await _refresh(stored))?.accessToken
        : stored.accessToken;
  });

  @override
  Future<void> signOut() => _serialize(() async {
    final stored = await _loadTokens();
    if (stored == null) return;
    try {
      if (!stored.isExpired) {
        final response = await _request('POST', '/auth/logout', tokens: stored);
        if (response.statusCode != 401) return;
      }
      final renewed = await _refresh(stored, persist: false);
      if (renewed != null) {
        await _request('POST', '/auth/logout', tokens: renewed);
      }
    } on TimeoutException {
      // Keep logout usable when the server cannot be reached.
    } on http.ClientException {
      // The device can still end its local session offline.
    } on AuthFailure {
      // The server could not renew the session for revocation.
    } on FormatException {
      // The server did not provide usable credentials for revocation.
    } finally {
      await _clearTokens();
    }
  });

  @override
  Future<void> signUpWithEmail({
    required String email,
    required String password,
  }) async => throw _signInOnly;

  @override
  Future<AppSession> verifyEmail({
    required String email,
    required String token,
  }) async => throw _signInOnly;

  @override
  Future<void> resendVerificationEmail({required String email}) async =>
      throw _signInOnly;

  Future<AppSession?> _profile(_SpringTokens tokens) async {
    final response = await _request('GET', '/me', tokens: tokens);
    if (response.statusCode == 401) return null;
    final profile = _readJson(response);
    final id = profile['id'];
    final email = profile['email'];
    final nickname = profile['nickname'];
    final supabaseUserId = profile['supabaseUserId'];
    if (id is! int || email is! String || nickname is! String) {
      throw _invalidResponse;
    }
    return AppSession(
      userId: supabaseUserId is String && _supabaseId.hasMatch(supabaseUserId)
          ? supabaseUserId
          : 'spring:${apiOrigin.origin}:$id',
      email: email,
      nickname: nickname,
      name: profile['name'] as String?,
      expiresAt: tokens.expiresAt,
    );
  }

  Future<_SpringTokens?> _refresh(
    _SpringTokens tokens, {
    bool persist = true,
  }) async {
    final response = await _request(
      'POST',
      '/auth/refresh',
      body: {'refreshToken': tokens.refreshToken},
    );
    if (response.statusCode == 401) {
      if (persist) await _clearTokens();
      return null;
    }
    final renewed = _SpringTokens.fromResponse(_readJson(response));
    // The server has invalidated the previous refresh token at this point.
    if (persist) await _saveTokens(renewed);
    return renewed;
  }

  Future<http.Response> _request(
    String method,
    String path, {
    Map<String, String>? body,
    _SpringTokens? tokens,
  }) async {
    final request = http.Request(method, apiOrigin.resolve('/api/v1$path'))
      ..followRedirects = false
      ..headers['Accept'] = 'application/json';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    if (tokens != null) {
      request.headers['Authorization'] = 'Bearer ${tokens.accessToken}';
    }
    return _client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(_requestTimeout);
  }

  Map<String, dynamic> _readJson(http.Response response) {
    if (response.statusCode != 200) throw _invalidResponse;
    try {
      final value = jsonDecode(utf8.decode(response.bodyBytes));
      if (value is Map<String, dynamic>) return value;
    } on FormatException {
      throw _invalidResponse;
    }
    throw _invalidResponse;
  }

  Future<_SpringTokens?> _loadTokens() async {
    final stored = await _storage.read(key: _storageKey);
    if (stored == null) return null;
    try {
      return _SpringTokens.fromStorage(jsonDecode(stored));
    } on FormatException {
      await _clearTokens();
      return null;
    }
  }

  Future<void> _saveTokens(_SpringTokens tokens) =>
      _storage.write(key: _storageKey, value: jsonEncode(tokens.toJson()));

  Future<void> _clearTokens() => _storage.delete(key: _storageKey);
}

class _SpringTokens {
  const _SpringTokens(this.accessToken, this.refreshToken, this.expiresAt);

  factory _SpringTokens.fromResponse(Map<String, dynamic> body) {
    final expiresIn = body['expiresIn'];
    if (expiresIn is! int || expiresIn <= 0) {
      throw SpringEmailAuthRepository._invalidResponse;
    }
    return _SpringTokens.decode(
      body,
      DateTime.now().add(Duration(seconds: expiresIn)),
    );
  }

  factory _SpringTokens.fromStorage(Object? body) {
    if (body is! Map<String, dynamic> || body['expiresAt'] is! String) {
      throw const FormatException();
    }
    return _SpringTokens.decode(
      body,
      DateTime.parse(body['expiresAt'] as String),
    );
  }

  factory _SpringTokens.decode(Map<String, dynamic> body, DateTime expiresAt) {
    final access = body['accessToken'];
    final refresh = body['refreshToken'];
    if (access is! String ||
        access.isEmpty ||
        refresh is! String ||
        refresh.isEmpty) {
      throw const FormatException();
    }
    return _SpringTokens(access, refresh, expiresAt);
  }

  final String accessToken;
  final String refreshToken;
  final DateTime expiresAt;

  bool get isExpired => !expiresAt.isAfter(DateTime.now());

  Map<String, String> toJson() => {
    'accessToken': accessToken,
    'refreshToken': refreshToken,
    'expiresAt': expiresAt.toIso8601String(),
  };
}
