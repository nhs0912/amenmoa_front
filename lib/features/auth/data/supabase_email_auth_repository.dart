import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../app/web_app_features.dart';
import '../domain/email_availability.dart';
import '../domain/nickname_availability.dart';
import '../domain/session_repository.dart';
import 'secure_session_storage.dart';
import 'supabase_nickname_api.dart';
import 'supabase_password_login_api.dart';
import 'supabase_password_reset.dart';

class SupabaseEmailAuthRepository
    implements
        EmailAuthRepository,
        EmailVerificationPolicy,
        NicknameAvailabilityChecker,
        NicknameRepository,
        LanguagePreferenceRepository,
        ThemePreferenceRepository,
        SpringPasswordRepository,
        PasswordResetRepository {
  SupabaseEmailAuthRepository({
    required this.client,
    required this.storage,
    this.emailVerificationMethod = EmailVerificationMethod.code,
    this.consumeOAuthCallback,
    this.nicknameApi,
    this.confirmationRedirectUrl,
    this.passwordLoginApi,
    this.registerSpringPassword,
    this.passwordReset,
    this.passwordResetCallback,
  });

  final SupabasePasswordReset? passwordReset;
  Uri? passwordResetCallback;

  @override
  bool get supportsPasswordReset => passwordReset != null;

  @override
  bool get hasPasswordResetLink => passwordResetCallback != null;

  @override
  Future<void> requestPasswordReset(String email) =>
      passwordReset!.request(email);

  @override
  Future<void> preparePasswordReset() =>
      passwordReset!.prepare(passwordResetCallback!);

  @override
  Future<void> completePasswordReset(String password) async {
    await passwordReset!.complete(password);
    final recoveryClose = passwordReset!.close();
    await signOut();
    await recoveryClose;
  }

  @override
  Future<void> closePasswordReset() async {
    passwordResetCallback = null;
    await passwordReset?.close();
  }

  final String? confirmationRedirectUrl;
  final SupabaseClient client;
  final SecureSessionStorage storage;
  final SupabaseNicknameApi? nicknameApi;
  final SupabasePasswordLoginApi? passwordLoginApi;
  final Future<void> Function(String accessToken, String password)?
  registerSpringPassword;
  @override
  final EmailVerificationMethod emailVerificationMethod;
  bool _allowSessionEvents = false;
  final bool Function()? consumeOAuthCallback;
  ({String userId, Set<String> providers})? _linkedIdentityCache;

  Future<void> openSocial(String provider, {required bool link}) async {
    if (link && !isLinked('email')) {
      throw const AuthFailure('이메일 계정으로 로그인한 뒤 소셜 계정을 연결해 주세요.');
    }
    final redirect = kIsWeb
        ? '${Uri.base.origin}/'
        : 'com.amenmoa.app://auth/callback';
    final auth = client.auth;
    final oauth = provider == 'apple'
        ? OAuthProvider.apple
        : OAuthProvider(provider);
    final launchMode = !kIsWeb && oauth == OAuthProvider.apple
        ? LaunchMode.externalApplication
        : LaunchMode.platformDefault;
    // Supabase appends 'scopes' to Kakao defaults. The OAuth 'scope'
    // parameter replaces them, excluding the unconfigured email consent.
    final queryParams = provider == 'kakao'
        ? const {'scope': 'profile_nickname,profile_image'}
        : null;

    try {
      final opened = link
          ? await auth.linkIdentity(
              oauth,
              authScreenLaunchMode: launchMode,
              redirectTo: redirect,
              queryParams: queryParams,
            )
          : await auth.signInWithOAuth(
              oauth,
              authScreenLaunchMode: launchMode,
              redirectTo: redirect,
              queryParams: queryParams,
            );
      if (!opened) throw const AuthFailure('로그인 화면을 열지 못했어요. 다시 시도해 주세요.');
    } on AuthException catch (error) {
      throw _socialFailure(error);
    }
  }

  Stream<void> get linkedIdentityChanges => client.auth.onAuthStateChange
      .where(
        (state) =>
            state.event == AuthChangeEvent.signedIn ||
            state.event == AuthChangeEvent.userUpdated ||
            state.event == AuthChangeEvent.tokenRefreshed,
      )
      .map<void>((_) {})
      .transform(
        StreamTransformer<void, void>.fromHandlers(
          handleError: (error, _, sink) {
            if (_isIdentityConflict(error)) sink.add(null);
          },
        ),
      );

  static Set<String> _providersFor(User user) => {
    // Identity records are authoritative. Provider metadata can outlive a link.
    if (user.identities case final identities?)
      ...identities.map((identity) => identity.provider)
    else ...[
      if (user.appMetadata['provider'] case final String provider) provider,
      if (user.appMetadata['providers'] case final List providers)
        ...providers.whereType<String>(),
    ],
  };

  bool isLinked(String provider) {
    final user = client.auth.currentUser;
    if (user == null) return false;
    final cached = _linkedIdentityCache;
    return (cached?.userId == user.id ? cached!.providers : _providersFor(user))
        .contains(provider);
  }

  Future<Set<String>> refreshLinkedIdentities() async {
    final generation = _logoutGeneration;
    final user = (await client.auth.getUser().timeout(_requestTimeout)).user;
    _requireCurrentGeneration(generation);
    if (user == null || user.id != client.auth.currentUser?.id) {
      throw const AuthFailure('로그인 상태를 확인할 수 없어요.');
    }
    final providers = _providersFor(user);
    _linkedIdentityCache = (userId: user.id, providers: providers);
    return Set.unmodifiable(providers);
  }

  Future<Set<String>> unlinkSocial(String provider) async {
    if (provider == 'email') {
      throw const AuthFailure('해제할 소셜 계정이 연결되어 있지 않아요.');
    }
    final user = (await client.auth.getUser()).user;
    UserIdentity? identity;
    for (final candidate in user?.identities ?? const <UserIdentity>[]) {
      if (candidate.provider == provider) {
        identity = candidate;
        break;
      }
    }
    if (user == null || identity == null) {
      await refreshLinkedIdentities();
      throw const AuthFailure('연결 상태가 바뀌었어요. 다시 확인해 주세요.');
    }
    try {
      await client.auth.unlinkIdentity(identity);
    } catch (error) {
      throw _failureFor(error);
    }
    return refreshLinkedIdentities();
  }

  void Function(String userId)? onWithdrawalPending;

  Future<({int deadline, int now, bool pending})> withdrawalStatus(
    String userId,
  ) async {
    try {
      final session = await _nicknameSession(_logoutGeneration);
      if (session.user.id != userId) {
        throw const AuthFailure('다시 로그인한 뒤 시도해 주세요.');
      }
      return await nicknameApi!.withdrawalStatus(session.accessToken);
    } catch (_) {
      throw const AuthFailure('탈퇴 일정을 확인하지 못했어요. 다시 시도해 주세요.');
    }
  }

  Future<void> restoreAccount(String userId) async {
    final session = await _nicknameSession(_logoutGeneration);
    if (session.user.id != userId) {
      throw const AuthFailure('다시 로그인한 뒤 시도해 주세요.');
    }
    await nicknameApi!.restoreAccount(session.accessToken);
  }

  bool get supportsWithdrawal => nicknameApi != null;

  ({String userId, String? email})? _serverContactEmail;

  bool needsContactEmail(String userId) {
    final user = client.auth.currentUser;
    final profile = _serverContactEmail;
    return nicknameApi != null &&
        user != null &&
        user.id == userId &&
        profile != null &&
        profile.userId == userId &&
        (profile.email?.trim().isEmpty ?? true) &&
        (user.email?.trim().isEmpty ?? true) &&
        !isLinked('email');
  }

  String? contactEmail(String userId) {
    final user = client.auth.currentUser;
    if (user == null || user.id != userId) return null;
    if (_serverContactEmail?.userId == userId &&
        _serverContactEmail?.email != null) {
      return _serverContactEmail!.email;
    }
    // Old app versions saved contact information here. Validate it on the next save.
    final saved = user.userMetadata?['contact_email'];
    if (saved is String && saved.isNotEmpty) return saved;
    return user.email?.isNotEmpty == true ? user.email : null;
  }

  Future<void> requestLoginEmailChange(String userId, String email) async {
    final normalized = email.trim().toLowerCase();
    final validation = validateEmail(normalized);
    if (validation != null) throw AuthFailure(validation);
    final generation = _logoutGeneration;
    try {
      final session = await _nicknameSession(generation);
      if (session.user.id != userId || !isLinked('email')) {
        throw const AuthFailure('로그인 상태가 바뀌었어요. 다시 로그인해 주세요.');
      }
      if (session.user.email?.toLowerCase() == normalized) {
        throw const AuthFailure('현재 로그인 이메일과 다른 주소를 입력해 주세요.');
      }
      await client.auth
          .updateUser(
            UserAttributes(email: normalized),
            emailRedirectTo: kIsWeb
                ? '${Uri.base.origin}/'
                : 'com.amenmoa.app://auth/callback',
          )
          .timeout(_requestTimeout);
      _requireCurrentGeneration(generation);
    } catch (error) {
      throw _failureFor(error);
    }
  }

  Future<void> requestContactEmail(String userId, String email) =>
      _changeContactEmail(userId, email);

  Future<void> verifyContactEmail(String userId, String email, String code) =>
      _changeContactEmail(userId, email, code: code);

  Future<void> _changeContactEmail(
    String userId,
    String email, {
    String? code,
  }) async {
    final normalized = email.trim().toLowerCase();
    final validation = validateEmail(normalized);
    if (validation != null) throw AuthFailure(validation);
    final generation = _logoutGeneration;
    final api = nicknameApi;
    if (api == null) {
      throw const AuthFailure('이메일을 확인하거나 저장하지 못했어요. 다시 시도해 주세요.');
    }
    try {
      final session = await _nicknameSession(generation);
      if (session.user.id != userId || isLinked('email')) {
        throw const AuthFailure('로그인 상태가 바뀌었어요. 다시 로그인해 주세요.');
      }
      if (code == null) {
        await api.requestContactEmail(session.accessToken, normalized);
        return;
      }
      await api.verifyContactEmail(session.accessToken, normalized, code);
      _requireCurrentGeneration(generation);
      _nicknameRevision++;
      _serverContactEmail = (userId: userId, email: normalized);
    } catch (error) {
      throw _failureFor(error);
    }
  }

  Future<void> requestWithdrawal(String userId, int deadlineMinute) async {
    final generation = _logoutGeneration;
    final api = nicknameApi;
    if (api == null) {
      throw const AuthFailure('탈퇴 요청을 완료하지 못했어요. 다시 시도해 주세요.');
    }
    try {
      final session = await _nicknameSession(generation);
      if (session.user.id != userId) {
        throw const AuthFailure('로그인 상태가 바뀌었어요. 다시 로그인해 주세요.');
      }
      await api.requestWithdrawal(session.accessToken, deadlineMinute);
      _requireCurrentGeneration(generation);
    } catch (error) {
      throw _failureFor(error);
    }
  }

  int _logoutGeneration = 0;
  int _nicknameRevision = 0;
  ({String userId, String? nickname, String? name})? _serverNickname;
  ({String userId, String? language})? _serverPreferredLanguage;
  ({String userId, String? theme})? _serverTheme;

  @override
  Future<void> savePreferredTheme(String userId, String theme) async {
    final generation = _logoutGeneration;
    final api = nicknameApi;
    if (api == null) return;
    final session = await _nicknameSession(generation);
    if (session.user.id != userId) return;
    await api.savePreferredTheme(session.accessToken, theme);
    _requireCurrentGeneration(generation);
    _serverTheme = (userId: userId, theme: theme);
  }

  static const _requestTimeout = Duration(seconds: 10);

  @override
  Future<void> savePreferredLanguage(String userId, String languageCode) async {
    final generation = _logoutGeneration;
    final api = nicknameApi;
    if (api == null) return;
    final session = await _nicknameSession(generation);
    if (session.user.id != userId) return;
    await api.savePreferredLanguage(session.accessToken, languageCode);
    _requireCurrentGeneration(generation);
    _serverPreferredLanguage = (userId: userId, language: languageCode);
  }

  @override
  bool get isConfigured => true;

  @override
  Stream<AppSession?> get sessionChanges => client.auth.onAuthStateChange
      .where(
        (state) =>
            state.event == AuthChangeEvent.signedOut ||
            ((state.event == AuthChangeEvent.signedIn || _allowSessionEvents) &&
                state.session != null &&
                _isVerified(state.session!.user)),
      )
      .asyncMap((state) async {
        if (state.event == AuthChangeEvent.signedOut) {
          _allowSessionEvents = false;
          _logoutGeneration++;
          _serverNickname = null;
          _serverContactEmail = null;
          _serverPreferredLanguage = null;
          _serverTheme = null;
          _linkedIdentityCache = null;
          return null;
        }
        final session = state.session;
        if (session == null || !_isVerified(session.user)) return null;
        if (state.event == AuthChangeEvent.signedIn &&
            consumeOAuthCallback?.call() == true) {
          return restoreSession();
        }
        if (!_allowSessionEvents) return null;
        await storage.persistSession(jsonEncode(session.toJson()));
        return _toAppSession(session, session.user);
      })
      .where((session) => session != null || client.auth.currentSession == null)
      .transform(
        StreamTransformer<AppSession?, AppSession?>.fromHandlers(
          handleError: (error, stack, sink) {
            if (consumeOAuthCallback?.call() == true) {
              sink.addError(_socialFailure(error), stack);
            } else {
              sink.addError(_failureFor(error), stack);
            }
          },
        ),
      );

  @override
  Future<AppSession?> restoreSession() async {
    final generation = _logoutGeneration;
    try {
      var session = client.auth.currentSession;
      if (session == null) return null;
      if (session.isExpired) {
        session = (await client.auth.refreshSession().timeout(_requestTimeout))
            .session;
      }
      if (session == null || generation != _logoutGeneration) return null;
      final linkToken = takeContactEmailToken();
      Future<WithdrawalPendingFailure?>? prefetchedProfile;
      if (linkToken.isEmpty && nicknameApi != null) {
        prefetchedProfile = _readServerNickname(session, generation)
            .then<WithdrawalPendingFailure?>((_) => null)
            .catchError(
              (Object error) =>
                  error is WithdrawalPendingFailure ? error : null,
            );
      }
      // A local JWT alone cannot establish a trusted authenticated user.
      final response = await client.auth.getUser().timeout(_requestTimeout);
      final user = response.user;
      if (generation != _logoutGeneration) return null;
      if (user == null || !_isVerified(user) || user.id != session.user.id) {
        await _clearLocalSession();
        return null;
      }
      return await _acceptSession(
        session,
        user,
        linkToken: linkToken,
        prefetchedProfile: prefetchedProfile,
      );
    } on WithdrawalPendingFailure {
      rethrow;
    } on AuthException catch (error) {
      if (generation != _logoutGeneration) return null;
      if (_isInvalidSession(error)) {
        await _clearLocalSession();
        return null;
      }
      // Keep the refresh token on transient failures so Retry can restore it.
      throw _failureFor(error);
    } catch (error) {
      if (generation != _logoutGeneration) return null;
      if (error is AuthFailure) rethrow;
      throw _failureFor(error);
    }
  }

  @override
  Future<AppSession> signInWithEmail({
    required String email,
    required String password,
  }) async {
    try {
      final loginApi = passwordLoginApi;
      if (loginApi != null) {
        final generation = _logoutGeneration;
        final login = await loginApi.signIn(
          email: email.trim(),
          password: password,
        );
        _requireCurrentGeneration(generation);
        _allowSessionEvents = false;
        storage.suspendWrites();
        final response = await client.auth
            .recoverSession(jsonEncode(login.session.toJson()))
            .timeout(_requestTimeout);
        _requireCurrentGeneration(generation);
        return await _validateAndAccept(response, signInNotice: login.notice);
      }
      final response = await client.auth
          .signInWithPassword(email: email.trim(), password: password)
          .timeout(_requestTimeout);
      return await _validateAndAccept(response);
    } catch (error) {
      if (error is AuthFailure) rethrow;
      throw _failureFor(error);
    }
  }

  @override
  Future<void> signUpWithEmail({
    required String email,
    required String password,
  }) async {
    _allowSessionEvents = false;
    storage.suspendWrites();
    try {
      final response = await client.auth
          .signUp(
            email: email.trim(),
            password: password,
            emailRedirectTo: _signupConfirmationRedirect(),
          )
          .timeout(_requestTimeout);
      if (response.session != null) {
        // The app's signup contract requires email confirmation on the server.
        // A misconfigured auto-confirm project must not skip verification.
        await _clearLocalSession();
        throw const AuthFailure('이메일 인증을 필수로 하는 서비스 설정이 필요해요. 관리자에게 문의해 주세요.');
      }
    } catch (error) {
      if (error is AuthFailure) rethrow;
      throw _failureFor(error);
    }
  }

  @override
  Future<AppSession> verifyEmail({
    required String email,
    required String token,
  }) async {
    try {
      final response = await client.auth
          .verifyOTP(
            email: email.trim(),
            token: token.trim(),
            type: OtpType.email,
          )
          .timeout(_requestTimeout);
      return await _validateAndAccept(response);
    } catch (error) {
      if (error is AuthFailure) rethrow;
      throw _failureFor(error);
    }
  }

  @override
  Future<void> resendVerificationEmail({required String email}) async {
    try {
      await client.auth
          .resend(
            type: OtpType.signup,
            email: email.trim(),
            emailRedirectTo: _signupConfirmationRedirect(),
          )
          .timeout(_requestTimeout);
    } catch (error) {
      throw _failureFor(error);
    }
  }

  String? _signupConfirmationRedirect() {
    final url = confirmationRedirectUrl;
    return url == null ? null : trackSignupConfirmationRedirect(url);
  }

  Future<AppSession> _validateAndAccept(
    AuthResponse response, {
    String? signInNotice,
  }) async {
    final session = response.session;
    final user = response.user;
    if (session == null || user == null || !_isVerified(user)) {
      await _clearLocalSession();
      throw const AuthFailure('이메일 인증을 마친 뒤 로그인해 주세요.');
    }
    return _acceptSession(session, user, signInNotice: signInNotice);
  }

  Future<AppSession> _acceptSession(
    Session session,
    User user, {
    String? signInNotice,
    String? linkToken,
    Future<WithdrawalPendingFailure?>? prefetchedProfile,
  }) async {
    final generation = _logoutGeneration;
    final sessionWithUser = session.copyWith(user: user);
    String? emailVerificationNotice;
    final resolvedLinkToken = linkToken ?? takeContactEmailToken();
    final api = nicknameApi;
    if (resolvedLinkToken.isNotEmpty && api != null) {
      try {
        await api.verifyContactEmailLink(
          session.accessToken,
          resolvedLinkToken,
        );
        emailVerificationNotice = '연락처 이메일을 인증하고 변경했어요.';
      } on AuthFailure catch (error) {
        emailVerificationNotice = error.message;
      } catch (_) {
        emailVerificationNotice = '인증 링크를 처리하지 못했어요. 이메일에서 다시 열어 주세요.';
      }
    }
    try {
      if (prefetchedProfile != null) {
        final withdrawal = await prefetchedProfile;
        if (withdrawal != null) throw withdrawal;
        if (resolvedLinkToken.isNotEmpty) {
          await _readServerNickname(sessionWithUser, generation);
        }
      } else {
        await _readServerNickname(sessionWithUser, generation);
      }
    } on WithdrawalPendingFailure {
      _requireCurrentGeneration(generation);
      _allowSessionEvents = false;
      final pending = onWithdrawalPending;
      if (pending != null) {
        pending(user.id);
      } else {
        await _clearLocalSession();
      }
      rethrow;
    }
    _requireCurrentGeneration(generation);
    if (nicknameApi != null && _serverNickname?.userId != user.id) {
      throw const AuthFailure('닉네임을 확인하지 못했어요. 다시 시도해 주세요.');
    }
    final result = _toAppSession(
      sessionWithUser,
      user,
      signInNotice: signInNotice,
      emailVerificationNotice: emailVerificationNotice,
    );
    if (!result.isValid) {
      throw const AuthFailure('로그인 시간이 만료됐어요. 다시 로그인해 주세요.');
    }
    storage.resumeWrites();
    try {
      // Explicitly await persistence: the SDK's auth-event persistence is async.
      await storage.persistSession(jsonEncode(sessionWithUser.toJson()));
    } catch (_) {
      _requireCurrentGeneration(generation);
      await _clearLocalSession();
      throw const AuthFailure('로그인 정보를 안전하게 저장하지 못했어요. 다시 시도해 주세요.');
    }
    _requireCurrentGeneration(generation);
    _linkedIdentityCache = (userId: user.id, providers: _providersFor(user));
    _allowSessionEvents = true;
    return result;
  }

  Future<void> _readServerNickname(Session session, int generation) async {
    final api = nicknameApi;
    if (api == null) return;
    final revision = _nicknameRevision;
    final userId = session.user.id;
    try {
      final profile = await api.readProfile(session.accessToken, userId);
      if (generation != _logoutGeneration ||
          revision != _nicknameRevision ||
          client.auth.currentSession?.user.id != userId) {
        return;
      }
      _serverNickname = (
        userId: userId,
        nickname: profile.nickname,
        name: profile.name,
      );
      _serverContactEmail = (userId: userId, email: profile.contactEmail);
      _serverTheme = (userId: userId, theme: profile.preferredTheme);
      _serverPreferredLanguage = (
        userId: userId,
        language: profile.preferredLanguage,
      );
    } on WithdrawalPendingFailure {
      rethrow;
    } catch (_) {
      // A temporary profile failure keeps the Supabase session and the last
      // nickname this API confirmed for the same user.
    }
  }

  Future<Session> _nicknameSession(int generation) async {
    final original = client.auth.currentSession;
    if (original == null || !_isVerified(original.user)) {
      throw const AuthFailure('다시 로그인한 뒤 닉네임을 설정해 주세요.');
    }
    final session = original.isExpired
        ? (await client.auth.refreshSession().timeout(_requestTimeout)).session
        : original;
    _requireCurrentGeneration(generation);
    if (session == null ||
        session.user.id != original.user.id ||
        client.auth.currentSession?.user.id != session.user.id ||
        session.isExpired ||
        !_isVerified(session.user)) {
      throw const AuthFailure('로그인 상태가 바뀌었어요. 다시 로그인해 주세요.');
    }
    return session;
  }

  @override
  Future<NicknameAvailability> check(String nickname) async {
    final api = nicknameApi;
    if (api == null) return NicknameAvailability.unavailable;
    final generation = _logoutGeneration;
    try {
      final session = await _nicknameSession(generation);
      final result = await api.check(session.accessToken, nickname.trim());
      _requireCurrentGeneration(generation);
      return result;
    } catch (_) {
      return NicknameAvailability.unavailable;
    }
  }

  @override
  Future<AppSession> saveNickname(String nickname) async {
    final validation = validateNickname(nickname);
    if (validation != null) throw AuthFailure(validation);
    final normalized = nickname.trim();
    final api = nicknameApi;
    if (api != null) {
      final generation = _logoutGeneration;
      try {
        final session = await _nicknameSession(generation);
        final saved = await api.save(
          session.accessToken,
          session.user.id,
          normalized,
        );
        final current = await _nicknameSession(generation);
        if (current.user.id != session.user.id) {
          throw const AuthFailure('로그인 상태가 바뀌었어요. 다시 로그인해 주세요.');
        }
        _nicknameRevision++;
        _serverNickname = (
          userId: current.user.id,
          nickname: saved,
          name: _serverNickname?.name,
        );
        return _toAppSession(current, current.user);
      } catch (error) {
        throw _failureFor(error);
      }
    }
    final originalSession = client.auth.currentSession;
    if (originalSession == null || !_isVerified(originalSession.user)) {
      throw const AuthFailure('로그인 후 닉네임을 설정해 주세요.');
    }
    final userId = originalSession.user.id;
    final previouslyAllowed = _allowSessionEvents;
    // updateUser emits userUpdated before the secure write completes. Suppress
    // that event so a failed persistence cannot prematurely finish onboarding.
    _allowSessionEvents = false;
    try {
      var current = client.auth.currentSession;
      if (current!.isExpired) {
        current = (await client.auth.refreshSession().timeout(_requestTimeout))
            .session;
      }
      if (current == null || current.user.id != userId) {
        throw const AuthFailure('로그인 상태가 바뀌었어요. 다시 로그인해 주세요.');
      }
      final verifiedUser = (await client.auth.getUser().timeout(
        _requestTimeout,
      )).user;
      if (verifiedUser == null ||
          !_isVerified(verifiedUser) ||
          verifiedUser.id != userId) {
        throw const AuthFailure('로그인 상태를 확인할 수 없어요. 다시 로그인해 주세요.');
      }
      if (client.auth.currentSession?.user.id != userId) {
        throw const AuthFailure('로그인 상태가 바뀌었어요. 다시 로그인해 주세요.');
      }
      final response = await client.auth
          .updateUser(UserAttributes(data: {'nickname': normalized}))
          .timeout(_requestTimeout);
      final updatedUser = response.user;
      final updatedSession = client.auth.currentSession;
      if (updatedUser == null ||
          !_isVerified(updatedUser) ||
          updatedUser.id != userId ||
          updatedSession == null ||
          updatedSession.user.id != userId ||
          updatedUser.userMetadata?['nickname'] != normalized) {
        throw const AuthFailure('닉네임을 저장했는지 확인하지 못했어요. 다시 시도해 주세요.');
      }
      // Use the server's returned metadata even if an SDK session were stale.
      return await _acceptSession(
        updatedSession.copyWith(user: updatedUser),
        updatedUser,
      );
    } catch (error) {
      if (error is AuthFailure) rethrow;
      throw _failureFor(error);
    } finally {
      final remaining = client.auth.currentSession;
      _allowSessionEvents =
          (_allowSessionEvents || previouslyAllowed) &&
          remaining != null &&
          _isVerified(remaining.user) &&
          remaining.user.id == userId;
    }
  }

  @override
  bool get supportsSpringPassword {
    return isLinked('email');
  }

  @override
  Future<void> saveSpringPassword({
    required String userId,
    required String password,
  }) async {
    if (!supportsSpringPassword || client.auth.currentUser?.id != userId) {
      throw const AuthFailure('이메일 계정으로 다시 로그인해 주세요.');
    }
    try {
      await client.auth.updateUser(UserAttributes(password: password));
    } catch (error) {
      throw _failureFor(error);
    }
  }

  @override
  Future<void> signOut() => _clearLocalSession();

  void _requireCurrentGeneration(int generation) {
    if (generation != _logoutGeneration) {
      throw const AuthFailure('로그인 상태가 바뀌었어요. 다시 로그인해 주세요.');
    }
  }

  Future<void> signOutEverywhere() => _clearLocalSession(global: true);

  Future<void> _clearLocalSession({bool global = false}) async {
    _logoutGeneration++;
    _allowSessionEvents = false;
    _serverNickname = null;
    _serverContactEmail = null;
    _serverPreferredLanguage = null;
    _serverTheme = null;
    storage.suspendWrites();
    try {
      // GoTrue removes the in-memory session before requesting revocation.
      await client.auth
          .signOut(scope: global ? SignOutScope.global : SignOutScope.local)
          .timeout(_requestTimeout);
    } catch (_) {
      // Logging out of this device must also work while the network is offline.
      // The SDK clears memory before the request; durable storage is cleared below.
    }
    try {
      await storage.removePersistedSession();
    } catch (_) {
      throw const AuthFailure('기기의 로그인 정보를 지우지 못했어요. 다시 시도해 주세요.');
    }
  }

  static bool _isVerified(User user) =>
      (user.email?.isNotEmpty == true && user.emailConfirmedAt != null) ||
      hasSocialIdentity(user.appMetadata);

  AppSession _toAppSession(
    Session session,
    User user, {
    String? signInNotice,
    String? emailVerificationNotice,
  }) => AppSession(
    signInNotice: signInNotice,
    emailVerificationNotice: emailVerificationNotice,
    userId: user.id,
    expiresAt: DateTime.fromMillisecondsSinceEpoch(
      (session.expiresAt ?? 0) * 1000,
    ),
    email: user.email,
    name: _serverNickname?.userId == user.id ? _serverNickname?.name : null,
    preferredTheme: _serverTheme?.userId == user.id
        ? _serverTheme?.theme
        : null,
    preferredLanguage: _serverPreferredLanguage?.userId == user.id
        ? _serverPreferredLanguage?.language
        : null,
    nickname: nicknameApi != null
        ? _serverNickname?.userId == user.id
              ? _serverNickname?.nickname
              : null
        : user.userMetadata?['nickname'] is String
        ? (user.userMetadata!['nickname'] as String).trim()
        : null,
  );

  static bool _isInvalidSession(AuthException error) =>
      error is AuthSessionMissingException ||
      error is AuthInvalidJwtException ||
      error.statusCode == '401' ||
      error.statusCode == '403' ||
      const {
        'refresh_token_not_found',
        'refresh_token_already_used',
        'session_not_found',
        'session_expired',
        'user_not_found',
        'user_banned',
        'invalid_jwt',
        'bad_jwt',
      }.contains(error.code);

  // HTTP responses use code. OAuth redirects use statusCode in this SDK.
  static bool _isIdentityConflict(Object error) =>
      error is AuthException &&
      (error.code == 'identity_already_exists' ||
          error.statusCode == 'identity_already_exists');

  static SocialAuthFailure _socialFailure(Object error) {
    if (error is AuthException) {
      // HTTP requests expose the Supabase code in code. OAuth redirects
      // expose the error_code parameter in statusCode in this SDK.
      final codes = {error.code, error.statusCode};
      if (error.message ==
              'Code verifier could not be found in local storage.' ||
          codes.contains('bad_code_verifier')) {
        return const SocialAuthFailure(
          '인증을 시작한 기기에서 계속하거나, 이 기기에서 다시 로그인해 주세요.',
        );
      }
      if (codes.contains('otp_expired')) {
        return const SocialAuthFailure(
          '이메일 링크가 올바르지 않거나 만료됐어요. 이메일 로그인에서 인증 메일을 다시 보내 주세요.',
        );
      }
      if (codes.contains('manual_linking_disabled')) {
        return const SocialAuthFailure('현재 소셜 계정을 연결할 수 없어요. 관리자에게 문의해 주세요.');
      }
      if (_isIdentityConflict(error)) {
        final description = error.message.trim().toLowerCase();
        if (description.contains('already linked to another user')) {
          return const SocialAuthFailure('선택한 소셜 계정은 다른 아멘모아 계정에 연결되어 있어요.');
        }
        if (description == 'identity is already linked' ||
            description == 'identity is already linked.') {
          return const SocialAuthFailure('선택한 소셜 계정은 현재 아멘모아 계정에 이미 연결되어 있어요.');
        }
        return const SocialAuthFailure(
          '이미 연결된 소셜 계정이에요. 설정에서 현재 계정의 연결 상태를 확인해 주세요.',
        );
      }
      if (error.message.contains('KOE205')) {
        return const SocialAuthFailure(
          '카카오 동의 항목 설정 오류(KOE205)예요. 관리자에게 문의해 주세요.',
        );
      }
    }
    return const SocialAuthFailure('소셜 로그인을 완료하지 못했어요. 다시 시도해 주세요.');
  }

  static AuthFailure _failureFor(Object error) {
    if (error is AuthFailure) return error;
    if (error is TimeoutException || error is AuthRetryableFetchException) {
      return const AuthFailure('연결이 원활하지 않아요. 네트워크를 확인한 뒤 다시 시도해 주세요.');
    }
    if (error is AuthException) {
      switch (error.code) {
        case 'invalid_credentials':
          return const AuthFailure('이메일 또는 비밀번호가 올바르지 않아요.');
        case 'email_not_confirmed':
          return const EmailVerificationRequiredFailure();
        case 'email_exists':
        case 'user_already_exists':
          return const AuthFailure(
            '이미 가입했거나 사용할 수 없는 이메일이에요. 로그인하거나 다른 주소를 사용해 주세요.',
          );
        case 'otp_expired':
        case 'otp_disabled':
        case 'otp_not_found':
          return const AuthFailure('인증코드가 올바르지 않거나 만료됐어요. 새 코드를 받아 주세요.');
        case 'weak_password':
          return const AuthFailure('비밀번호가 보안 기준에 맞지 않아요. 더 긴 비밀번호를 사용해 주세요.');
        case 'email_address_invalid':
        case 'validation_failed':
          return const AuthFailure('이메일 주소와 입력 내용을 확인해 주세요.');
        case 'over_email_send_rate_limit':
        case 'over_request_rate_limit':
        case 'over_request_retry_limit':
          return const AuthFailure('요청이 많아요. 잠시 기다린 뒤 다시 시도해 주세요.');
        case 'email_address_not_authorized':
          return const AuthFailure(
            '이 주소로 인증 메일을 보낼 수 없어요. 서비스의 이메일 발송 설정을 확인해 주세요.',
          );
        case 'signup_disabled':
          return const AuthFailure('현재 가입을 받을 수 없어요. 잠시 후 다시 시도해 주세요.');
        case 'captcha_failed':
          return const AuthFailure('보안 확인 설정을 확인해야 해요. 관리자에게 문의해 주세요.');
      }
      if (error.statusCode == '429') {
        return const AuthFailure('요청이 많아요. 잠시 기다린 뒤 다시 시도해 주세요.');
      }
      if (int.tryParse(error.statusCode ?? '') case final status?
          when status >= 500) {
        return const AuthFailure('인증 서비스에 잠시 연결할 수 없어요. 다시 시도해 주세요.');
      }
    }
    return const AuthFailure('요청을 완료하지 못했어요. 연결을 확인하고 다시 시도해 주세요.');
  }
}
