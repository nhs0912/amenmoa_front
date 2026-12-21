import 'package:characters/characters.dart';

/// A session returned only after the authentication service verifies the user.
class AppSession {
  const AppSession({
    required this.userId,
    required this.expiresAt,
    this.email,
    this.nickname,
    this.name,
    this.preferredLanguage,
    this.preferredTheme,
    this.signInNotice,
    this.emailVerificationNotice,
  });

  final String userId;
  final DateTime expiresAt;
  final String? email;
  final String? nickname;
  final String? name;
  final String? preferredLanguage;
  final String? preferredTheme;

  /// Displayed after an interactive sign-in and kept out of session storage.
  final String? signInNotice;
  final String? emailVerificationNotice;

  bool get hasNickname => validateNickname(nickname) == null;

  bool get isValid =>
      userId.trim().isNotEmpty && expiresAt.isAfter(DateTime.now());
}

/// Nicknames are display data only, never an authorization or identity claim.
/// Count user-visible grapheme clusters so Korean and joined emoji behave alike.
String? validateNickname(String? value) {
  if (value == null || value.trim().isEmpty) return 'userName을 입력해 주세요.';
  if (RegExp(
    r'[\u0000-\u001F\u007F-\u009F\u200B\u200E\u200F\u202A-\u202E\u2060-\u206F\uFEFF]',
  ).hasMatch(value)) {
    return 'userName에 줄바꿈이나 숨겨진 제어 문자를 넣을 수 없어요.';
  }
  final length = value.trim().characters.length;
  if (length < 2 || length > 20) return 'userName은 2자 이상 20자 이하로 입력해 주세요.';
  return null;
}

abstract interface class NicknameRepository {
  Future<AppSession> saveNickname(String nickname);
}

abstract interface class ThemePreferenceRepository {
  Future<void> savePreferredTheme(String userId, String theme);
}

abstract interface class LanguagePreferenceRepository {
  Future<void> savePreferredLanguage(String userId, String languageCode);
}

abstract interface class SessionRepository {
  Future<AppSession?> restoreSession();
  Future<void> signOut();
}

abstract interface class EmailAuthRepository implements SessionRepository {
  bool get isConfigured;
  Stream<AppSession?> get sessionChanges;
  Future<AppSession> signInWithEmail({
    required String email,
    required String password,
  });
  Future<void> signUpWithEmail({
    required String email,
    required String password,
  });
  Future<AppSession> verifyEmail({
    required String email,
    required String token,
  });
  Future<void> resendVerificationEmail({required String email});
}

abstract interface class PasswordResetRepository {
  bool get supportsPasswordReset;
  bool get hasPasswordResetLink;
  Future<void> requestPasswordReset(String email);
  Future<void> preparePasswordReset();
  Future<void> completePasswordReset(String password);
  Future<void> closePasswordReset();
}

/// A provider that supports signing in with an existing account only.
abstract interface class SignInOnlyAuthRepository
    implements EmailAuthRepository {}

class AuthFailure implements Exception {
  const AuthFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

class EmailVerificationRequiredFailure extends AuthFailure {
  const EmailVerificationRequiredFailure() : super('이메일 인증을 먼저 완료해 주세요.');
}

class SocialAuthFailure extends AuthFailure {
  const SocialAuthFailure(super.message);
}

/// Lets a Supabase user set a separate password for Spring sign-in.
abstract interface class SpringPasswordRepository {
  bool get supportsSpringPassword;
  Future<void> saveSpringPassword({
    required String userId,
    required String password,
  });
}

/// Keeps email forms available without pretending that mail has been sent.
class UnconfiguredSessionRepository implements EmailAuthRepository {
  const UnconfiguredSessionRepository();

  static const _missing = AuthFailure(
    '이메일 인증 서비스가 연결되지 않았어요. 서비스 설정 후 다시 시도해 주세요.',
  );

  @override
  bool get isConfigured => false;
  @override
  Stream<AppSession?> get sessionChanges => const Stream.empty();
  @override
  Future<AppSession?> restoreSession() async => null;
  @override
  Future<void> signOut() async {}
  @override
  Future<AppSession> signInWithEmail({
    required String email,
    required String password,
  }) async => throw _missing;
  @override
  Future<void> signUpWithEmail({
    required String email,
    required String password,
  }) async => throw _missing;
  @override
  Future<AppSession> verifyEmail({
    required String email,
    required String token,
  }) async => throw _missing;
  @override
  Future<void> resendVerificationEmail({required String email}) async =>
      throw _missing;
}

/// Some projects send a confirmation link; custom SMTP can instead send a code.
enum EmailVerificationMethod { code, link }

abstract interface class EmailVerificationPolicy {
  EmailVerificationMethod get emailVerificationMethod;
}

extension EmailAuthVerificationPolicy on EmailAuthRepository {
  bool get supportsSignup => this is! SignInOnlyAuthRepository;

  EmailVerificationMethod get verificationMethod =>
      this is EmailVerificationPolicy
      ? (this as EmailVerificationPolicy).emailVerificationMethod
      : EmailVerificationMethod.code;
}

class WithdrawalPendingFailure extends AuthFailure {
  const WithdrawalPendingFailure()
    : super('탈퇴를 요청한 계정이에요. 요청 후 7일이 지나면 계정과 데이터가 삭제됩니다.');
}
