import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../app/web_app_features.dart';
import '../../experience/api_prayer_record_repository.dart';
import '../../experience/prayer_record.dart';
import '../../prayer_topics/data/prayer_topic_repository.dart';
import '../domain/email_availability.dart';
import '../domain/nickname_availability.dart';
import '../domain/session_repository.dart';
import 'api_email_availability_checker.dart';
import 'secure_session_storage.dart';
import 'spring_email_auth_repository.dart';
import 'supabase_email_auth_repository.dart';
import 'supabase_nickname_api.dart';
import 'supabase_password_login_api.dart';
import 'supabase_password_reset.dart';
import 'supabase_spring_password_api.dart';

/// Public, app-side configuration only. Never pass a Supabase secret/service key.
Future<SessionRepository> createSessionRepository() async {
  const mode = String.fromEnvironment('AUTH_MODE', defaultValue: 'supabase');
  final apiOrigin = configuredApiOrigin();
  if (const String.fromEnvironment('API_BASE_URL').isNotEmpty &&
      apiOrigin == null) {
    return const _UnavailableAuthRepository('인증 서버의 주소를 확인해 주세요.');
  }
  if (mode == 'spring') {
    if (apiOrigin == null) {
      return const _UnavailableAuthRepository('Spring 인증 서버의 주소를 확인해 주세요.');
    }
    return SpringEmailAuthRepository(apiOrigin: apiOrigin);
  }
  if (mode != 'supabase') {
    return const _UnavailableAuthRepository('인증 서비스 모드 설정을 확인해 주세요.');
  }
  const url = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://ekbrttaugdjbbwowtigp.supabase.co',
  );
  const publishableKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  const verificationMethod = String.fromEnvironment(
    'EMAIL_VERIFICATION_METHOD',
    defaultValue: 'link',
  );
  const confirmationRedirect = String.fromEnvironment(
    'EMAIL_CONFIRMATION_REDIRECT_URL',
  );
  const legacyAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  // This is a public frontend key, not a Supabase secret/service-role key.
  const defaultPublishableKey =
      'sb_publishable_sQZ3tB4vwGUB4IPHfiV_Mw_jEvesXYa';
  final key = publishableKey.isNotEmpty
      ? publishableKey
      : legacyAnonKey.isNotEmpty
      ? legacyAnonKey
      : defaultPublishableKey;
  if (url.isEmpty || key.isEmpty) return const UnconfiguredSessionRepository();
  final uri = Uri.tryParse(url);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      !_isPublicKey(key)) {
    return const _UnavailableAuthRepository('이메일 인증 서비스의 공개 연결 설정을 확인해 주세요.');
  }
  try {
    final storage = SecureSessionStorage(
      storageKey: 'amenmoa.auth.${uri.host}',
    );
    final resetCallback = takePasswordResetUrl();
    final resetRedirect = kIsWeb && Uri.base.host != 'amenmoa.com'
        ? Uri.base.resolve('/?password_reset=1').toString()
        : 'https://www.amenmoa.com/?password_reset=1';
    var oauthCallbackPending = false;
    final supabase = await Supabase.initialize(
      url: url,
      publishableKey: key,
      debug: false,
      authOptions: FlutterAuthClientOptions(
        autoRefreshToken: true,
        persistSession: true,
        detectSessionInUriPredicate: (uri) {
          if (resetCallback != null) return false;
          final matchesDestination = kIsWeb
              ? uri.hasAuthority &&
                    uri.origin == Uri.base.origin &&
                    uri.path == '/'
              : uri.scheme == 'com.amenmoa.app' &&
                    uri.host == 'auth' &&
                    uri.path == '/callback';
          if (!matchesDestination) return false;
          final fragment = Uri.tryParse('?${uri.fragment}');
          const parameters = {
            'code',
            'error',
            'error_code',
            'error_description',
          };
          if (!parameters.any(
            (key) =>
                uri.queryParameters.containsKey(key) ||
                fragment?.queryParameters.containsKey(key) == true,
          )) {
            return false;
          }
          oauthCallbackPending = true;
          return true;
        },
        localStorage: storage,
      ),
    );
    return SupabaseEmailAuthRepository(
      client: supabase.client,
      passwordReset: SupabasePasswordReset(
        url: uri.toString().replaceFirst(RegExp(r'/$'), ''),
        key: key,
        redirect: resetRedirect,
      ),
      passwordResetCallback: resetCallback,
      consumeOAuthCallback: () {
        final pending = oauthCallbackPending;
        oauthCallbackPending = false;
        return pending;
      },
      storage: storage,
      confirmationRedirectUrl: verificationMethod == 'code'
          ? null
          : confirmationRedirect.isNotEmpty
          ? confirmationRedirect
          : _defaultSignupConfirmationRedirect(),
      nicknameApi: apiOrigin == null ? null : SupabaseNicknameApi(apiOrigin),
      passwordLoginApi: apiOrigin == null
          ? null
          : SupabasePasswordLoginApi(apiOrigin),
      registerSpringPassword: apiOrigin == null
          ? null
          : SupabaseSpringPasswordApi(apiOrigin).save,
      emailVerificationMethod: verificationMethod == 'code'
          ? EmailVerificationMethod.code
          : EmailVerificationMethod.link,
    );
  } catch (_) {
    return const _UnavailableAuthRepository(
      '안전한 로그인 저장소를 열지 못했어요. 앱을 다시 실행해 주세요.',
    );
  }
}

String _defaultSignupConfirmationRedirect() {
  if (!kIsWeb || Uri.base.host == 'amenmoa.com') {
    return 'https://www.amenmoa.com/auth/email-confirmed/';
  }
  final origin = Uri.base;
  const loopback = {'localhost', '127.0.0.1', '::1'};
  return origin
      .resolve(loopback.contains(origin.host) ? '/' : '/auth/email-confirmed/')
      .toString();
}

Uri? configuredApiOrigin() {
  const baseUrl = String.fromEnvironment('API_BASE_URL');
  Uri? origin;
  if (baseUrl.isNotEmpty) {
    origin = Uri.tryParse(baseUrl);
  } else if (kIsWeb && Uri.base.hasAuthority) {
    final webOrigin = Uri.base;
    final isLocalDevelopment =
        webOrigin.scheme == 'http' &&
        webOrigin.port == 3000 &&
        const {'localhost', '127.0.0.1'}.contains(webOrigin.host);
    origin = isLocalDevelopment
        ? Uri(scheme: 'http', host: webOrigin.host, port: 8080)
        : Uri.parse(webOrigin.origin);
  } else if (!kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS)) {
    origin = Uri.parse('https://www.amenmoa.com');
  }
  return origin != null && isSpringApiOrigin(origin) ? origin : null;
}

ApiPrayerTopicRepository? createPrayerFeedRepository(
  SessionRepository repository, {
  required bool Function() isSignedIn,
}) {
  final origin = configuredApiOrigin();
  if (origin == null) return null;
  final Future<String?> Function() readToken;
  switch (repository) {
    case SupabaseEmailAuthRepository():
      readToken = () async =>
          repository.client.auth.currentSession?.accessToken;
    case SpringEmailAuthRepository():
      readToken = repository.readAccessToken;
    default:
      return null;
  }
  return ApiPrayerTopicRepository(
    baseUri: origin,
    accessToken: readToken,
    isSignedIn: isSignedIn,
  );
}

PrayerRecordRepository createPrayerRecordRepository(
  SessionRepository repository, {
  required String userId,
  required bool Function() isCurrentAccount,
}) {
  final origin = configuredApiOrigin();
  if (origin == null) return const UnavailablePrayerRecordRepository();
  final Future<String?> Function() readToken;
  switch (repository) {
    case SupabaseEmailAuthRepository():
      readToken = () async {
        final session = repository.client.auth.currentSession;
        return session?.user.id == userId ? session?.accessToken : null;
      };
    case SpringEmailAuthRepository():
      readToken = repository.readAccessToken;
    default:
      return const UnavailablePrayerRecordRepository();
  }
  return ApiPrayerRecordRepository(
    origin: origin,
    accessToken: () async {
      if (!isCurrentAccount()) return null;
      final token = await readToken();
      return isCurrentAccount() ? token : null;
    },
  );
}

EmailAvailabilityChecker createEmailAvailabilityChecker() {
  final origin = configuredApiOrigin();
  return origin == null
      ? const UnconfiguredEmailAvailabilityChecker()
      : ApiEmailAvailabilityChecker(origin: origin);
}

NicknameAvailabilityChecker createNicknameAvailabilityChecker(
  SessionRepository repository,
) => repository is SupabaseEmailAuthRepository && repository.nicknameApi != null
    ? repository
    : const UnconfiguredNicknameAvailabilityChecker();

bool _isPublicKey(String key) {
  if (key.startsWith('sb_publishable_')) return true;
  if (key.startsWith('sb_secret_')) return false;
  // Legacy anon keys are JWTs. Reject service-role JWTs before initialization.
  try {
    final parts = key.split('.');
    if (parts.length != 3) return false;
    final claims = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
    ) as Map<String, dynamic>;
    return claims['role'] == 'anon';
  } catch (_) {
    return false;
  }
}

class _UnavailableAuthRepository extends UnconfiguredSessionRepository {
  const _UnavailableAuthRepository(this.message);
  final String message;
  @override
  Future<AppSession?> restoreSession() async => throw AuthFailure(message);
  @override
  Future<AppSession> signInWithEmail({
    required String email,
    required String password,
  }) async => throw AuthFailure(message);
  @override
  Future<void> signUpWithEmail({
    required String email,
    required String password,
  }) async => throw AuthFailure(message);
  @override
  Future<AppSession> verifyEmail({
    required String email,
    required String token,
  }) async => throw AuthFailure(message);
  @override
  Future<void> resendVerificationEmail({required String email}) async =>
      throw AuthFailure(message);
}
