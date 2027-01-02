import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../prayer_feed/world_prayers.dart';
import '../../../app/localization/app_language.dart';
import '../../../app/app_shell.dart';
import '../../../app/discovery.dart';
import '../../../app/native_links.dart';
import '../../prayer_feed/guest_prayer_page.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/theme/theme_toggle_button.dart';
import '../../../app/web_app_features.dart';
import '../../prayer_topics/data/prayer_topic_repository.dart';
import '../data/auth_bootstrap.dart';
import '../data/supabase_email_auth_repository.dart';
import 'social_buttons.dart';
import 'withdrawal.dart';
import '../../prayer_feed/profile_photo.dart';
import 'email_auth_route.dart';
import 'social_contact_email.dart';
import '../domain/email_availability.dart';
import '../domain/nickname_availability.dart';
import '../domain/session_repository.dart';
import 'brand_logo.dart';
import 'email_auth_pages.dart';
import 'nickname_page.dart';
import 'spring_password_dialog.dart';

class StartupGate extends StatefulWidget {
  const StartupGate({
    super.key,
    this.sessionRepository = const UnconfiguredSessionRepository(),
    this.emailAvailabilityChecker =
        const UnconfiguredEmailAvailabilityChecker(),
    this.nicknameAvailabilityChecker =
        const UnconfiguredNicknameAvailabilityChecker(),
    this.showGuestBrowsing = false,
    this.textScale,
    this.minimumSplashDuration = const Duration(milliseconds: 1600),
  });

  final SessionRepository sessionRepository;
  final EmailAvailabilityChecker emailAvailabilityChecker;
  final NicknameAvailabilityChecker nicknameAvailabilityChecker;
  final Duration minimumSplashDuration;
  final bool showGuestBrowsing;
  final ValueNotifier<double>? textScale;

  @override
  State<StartupGate> createState() => _StartupGateState();
}

class _StartupGateState extends State<StartupGate> with WidgetsBindingObserver {
  bool _loading = true;
  bool _guest = false;
  bool _signingOut = false;
  bool _refreshing = false;
  bool _savingNickname = false;
  int _sessionVersion = 0;
  String? _boundPreferenceUserId;
  AppSession? _session;
  ApiPrayerTopicRepository? _feedRepository;
  String? _error;
  String? _pendingUser;
  SocialAuthFailure? _startupSocialFailure;
  Timer? _expiryTimer;
  StreamSubscription<AppSession?>? _sessionSubscription;

  EmailAuthRepository get _emailAuth =>
      widget.sessionRepository is EmailAuthRepository
      ? widget.sessionRepository as EmailAuthRepository
      : const UnconfiguredSessionRepository();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.sessionRepository case final SupabaseEmailAuthRepository repo) {
      repo.onWithdrawalPending = (id) {
        if (!mounted || _signingOut) return;
        _showSignedOut(null);
        setState(() {
          _pendingUser = id;
          _loading = false;
        });
      };
    }
    _feedRepository = createPrayerFeedRepository(
      widget.sessionRepository,
      isSignedIn: () => _session != null && !_signingOut,
    );
    _sessionSubscription = _emailAuth.sessionChanges.listen(
      (session) {
        // Signing in and verifying email open the home only after their request
        // completes successfully. Later events renew or invalidate that session.
        if (!mounted || _signingOut) return;
        if (_session == null) {
          if (session != null && session.isValid) _completeSignIn(session);
          return;
        }
        if (_loading) return;
        if (session == null) {
          _showSignedOut('로그인이 해제됐어요. 다시 로그인해 주세요.');
        } else if (session.isValid && !_savingNickname) {
          setState(() => _session = session);
          _scheduleSessionCheck();
        }
      },
      onError: (Object error) {
        if (!mounted ||
            _signingOut ||
            error is! AuthFailure ||
            (error is! WithdrawalPendingFailure &&
                error is! SocialAuthFailure)) {
          return;
        }
        if (_loading && error is SocialAuthFailure) {
          _startupSocialFailure = error;
        } else if (_session == null) {
          setState(() => _error = error.message);
        } else {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: UiErrorText(error.message)));
        }
      },
    );
    unawaited(_restore());
    pendingLink.addListener(_openGuestPrayer);
    WidgetsBinding.instance.addPostFrameCallback((_) => _openGuestPrayer());
  }

  void _openGuestPrayer() {
    final link = pendingLink.value;
    if (!mounted || link == null || link.kind != LinkKind.prayer) return;
    pendingLink.value = null;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => GuestPrayerPage(token: link.token),
      ),
    );
  }

  @override
  void dispose() {
    pendingLink.removeListener(_openGuestPrayer);
    if (widget.sessionRepository case final SupabaseEmailAuthRepository repo) {
      repo.onWithdrawalPending = null;
    }
    WidgetsBinding.instance.removeObserver(this);
    _expiryTimer?.cancel();
    _feedRepository?.dispose();
    unawaited(_sessionSubscription?.cancel());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_loading && _session != null) {
      unawaited(_refreshSession());
    }
  }

  Future<void> _restore() async {
    _expiryTimer?.cancel();
    if (!_loading) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    final version = _sessionVersion;
    final minimumDisplay = isWebStartupPending()
        ? null
        : Future<void>.delayed(widget.minimumSplashDuration);
    AppSession? session;
    String? error;
    try {
      session = await widget.sessionRepository.restoreSession().timeout(
        const Duration(seconds: 10),
      );
    } on WithdrawalPendingFailure catch (failure) {
      error = failure.message;
    } catch (_) {
      error = '로그인 상태를 확인하지 못했어요. 다시 시도해 주세요.';
    }
    if (minimumDisplay != null) await minimumDisplay;
    if (!mounted || version != _sessionVersion) return;
    final socialError = _startupSocialFailure?.message;
    _startupSocialFailure = null;
    setState(() {
      _session = session != null && session.isValid ? session : null;
      _guest = false;
      _loading = false;
      _error = error ?? socialError ?? _error;
    });
    if (_session == null &&
        error == null &&
        const bool.fromEnvironment('DISCOVERY_ENABLED')) {
      unawaited(recordGuestVisit());
    }
    _scheduleSessionCheck();
    _syncAccountPreferences(_session);
    if (_session case final restored?) {
      _showSessionNotice(
        restored,
        socialError ?? restored.emailVerificationNotice,
      );
    }
  }

  void _syncAccountPreferences(AppSession? session) {
    final language = AppLanguage.maybeOf(context);
    if (language == null) return;
    if (session == null) {
      if (_boundPreferenceUserId != null) {
        _boundPreferenceUserId = null;
        AppTheme.unbind();
        unawaited(language.unbindAccount());
      }
      return;
    }
    if (_boundPreferenceUserId == session.userId) return;
    _boundPreferenceUserId = session.userId;
    final repo = widget.sessionRepository;
    final themeRepo = repo is ThemePreferenceRepository
        ? repo as ThemePreferenceRepository
        : null;
    unawaited(
      AppTheme.bind(
        session.userId,
        session.preferredTheme,
        themeRepo == null
            ? null
            : (value) => themeRepo.savePreferredTheme(session.userId, value),
      ),
    );
    final languageRepo = repo is LanguagePreferenceRepository
        ? repo as LanguagePreferenceRepository
        : null;
    unawaited(
      language.bindAccount(
        userId: session.userId,
        preferredLanguage: session.preferredLanguage,
        onSave: languageRepo == null
            ? null
            : (code) =>
                  languageRepo.savePreferredLanguage(session.userId, code),
      ),
    );
  }

  bool _watching = false;
  Future<void> _watchDevices() async {
    final api = _feedRepository;
    if (_watching || api == null || _session == null) return;
    _watching = true;
    try {
      while (mounted && _session != null && !_signingOut) {
        final version = _sessionVersion;
        try {
          final valid = await api.watchDevice();
          if (!mounted || _session == null || _signingOut) return;
          if (!valid && version == _sessionVersion) {
            await _exitToLogin(remote: true);
            return;
          }
        } on Object {
          await Future<void>.delayed(const Duration(seconds: 5));
        }
      }
    } finally {
      _watching = false;
    }
  }

  void _scheduleSessionCheck() {
    unawaited(_watchDevices());
    _expiryTimer?.cancel();
    if (_session == null) return;
    final remaining = _session!.expiresAt.difference(DateTime.now());
    _expiryTimer = Timer(
      remaining.isNegative ? Duration.zero : remaining,
      () => unawaited(_refreshSession()),
    );
  }

  Future<void> _refreshSession() async {
    if (_refreshing || _signingOut || _savingNickname || _session == null) {
      return;
    }
    _refreshing = true;
    final version = _sessionVersion;
    try {
      final session = await widget.sessionRepository.restoreSession().timeout(
        const Duration(seconds: 10),
      );
      if (!mounted || version != _sessionVersion || _signingOut) return;
      if (session == null || !session.isValid) {
        _showSignedOut('로그인 시간이 만료됐어요. 다시 로그인해 주세요.');
      } else {
        setState(() => _session = session);
        _scheduleSessionCheck();
      }
    } catch (_) {
      if (mounted && version == _sessionVersion && _session != null) {
        // Let the service retry its refresh after reconnecting. No password is
        // needed and the stored refresh credential is kept on network errors.
        _expiryTimer?.cancel();
        _expiryTimer = Timer(
          const Duration(seconds: 30),
          () => unawaited(_refreshSession()),
        );
      }
    } finally {
      _refreshing = false;
    }
  }

  void _showSignedOut(String? error) {
    _sessionVersion++;
    _expiryTimer?.cancel();
    _syncAccountPreferences(null);
    Navigator.of(context).popUntil((route) => route.isFirst);
    setState(() {
      _session = null;
      _guest = false;
      _error = error;
    });
  }

  void _completeSignIn(AppSession session) {
    if (!mounted || !session.isValid) return;
    _sessionVersion++;
    Navigator.of(context).popUntil((route) => route.isFirst);
    setState(() {
      _session = session;
      _loading = false;
      _guest = false;
      _error = null;
    });
    _scheduleSessionCheck();
    _syncAccountPreferences(session);
    _showSessionNotice(
      session,
      session.emailVerificationNotice ?? session.signInNotice,
    );
  }

  void _showSessionNotice(AppSession session, String? notice) {
    if (notice != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _session?.userId == session.userId && !_signingOut) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: UiText(notice)));
        }
      });
    }
  }

  Future<AppSession> _saveNickname(String nickname, [String? name]) async {
    final current = _session;
    final version = _sessionVersion;
    final repository = widget.sessionRepository;
    if (current == null || _signingOut) {
      throw const AuthFailure('다시 로그인한 뒤 닉네임을 설정해 주세요.');
    }
    if (name == null && repository is! NicknameRepository) {
      throw const AuthFailure('닉네임 저장에 연결할 수 없어요. 잠시 후 다시 시도해 주세요.');
    }
    final validation = validateNickname(nickname);
    if (validation != null) throw AuthFailure(validation);
    if (_savingNickname) throw const AuthFailure('닉네임을 저장하는 중이에요.');
    _savingNickname = true;
    try {
      final AppSession? updated;
      if (name == null) {
        updated = await (repository as NicknameRepository).saveNickname(
          nickname.trim(),
        );
      } else {
        try {
          await _feedRepository!.updateIdentity(nickname.trim(), name);
        } on PrayerTopicFailure catch (error) {
          throw AuthFailure(error.message.replaceAll('닉네임', 'userName'));
        }
        updated = await repository.restoreSession();
      }
      if (!mounted ||
          _signingOut ||
          version != _sessionVersion ||
          _session?.userId != current.userId) {
        throw const AuthFailure('로그인 상태가 바뀌었어요. 다시 로그인해 주세요.');
      }
      if (updated == null ||
          !updated.isValid ||
          updated.userId != current.userId ||
          !updated.hasNickname) {
        throw const AuthFailure('닉네임 저장을 확인하지 못했어요. 다시 시도해 주세요.');
      }
      return updated;
    } finally {
      _savingNickname = false;
      if (mounted && version == _sessionVersion && !_signingOut) {
        _scheduleSessionCheck();
      }
    }
  }

  NicknameAvailabilityChecker get _identityChecker {
    final feed = _feedRepository;
    return widget.nicknameAvailabilityChecker.isConfigured || feed == null
        ? widget.nicknameAvailabilityChecker
        : _FeedUserNameChecker(feed);
  }

  void _completeNickname(AppSession session) {
    if (!mounted ||
        _signingOut ||
        _session?.userId != session.userId ||
        !session.isValid ||
        !session.hasNickname) {
      return;
    }
    _sessionVersion++;
    setState(() => _session = session);
    _scheduleSessionCheck();
  }

  Future<void> _openNicknameEditor() async {
    final current = _session;
    if (current == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (pageContext) => NicknamePage(
          editing: true,
          profilePhoto: switch (_feedRepository) {
            final feed? => ProfilePhotoButton(repository: feed, size: 84),
            null => null,
          },
          initialNickname: current.nickname,
          initialName: current.name,
          availabilityChecker: _identityChecker,
          onSave: _saveNickname,
          onSaveIdentity: _feedRepository == null ? null : _saveNickname,
          onCompleted: (updated) {
            _completeNickname(updated);
            if (pageContext.mounted) Navigator.of(pageContext).pop();
          },
          onSignOut: _exitToLogin,
          signingOut: _signingOut,
        ),
      ),
    );
  }

  Future<void> _exitToLogin({bool remote = false, bool all = false}) async {
    if (_signingOut) return;
    if (!remote && _session != null) {
      try {
        await _feedRepository?.unregisterMobilePush().timeout(
          const Duration(seconds: 2),
        );
      } on TimeoutException {
        // The session revocation below also removes this device's tokens.
      }
      if (!mounted || _signingOut) return;
    }
    final revoke = remote
        ? null
        : _feedRepository?.revokeDevice(all ? null : 'current');
    setState(() => _signingOut = true);
    _sessionVersion++;
    try {
      if (_session != null) {
        try {
          await revoke?.timeout(const Duration(seconds: 6));
        } on Object {
          if (all) rethrow;
        }
        // A shared browser should stop showing this account’s notifications on logout.
        try {
          await stopBrowserPush().timeout(const Duration(seconds: 2));
        } on Object {
          // The server removes subscriptions the push service reports as expired.
        }
        final repo = widget.sessionRepository;
        if (all && repo is SupabaseEmailAuthRepository) {
          await repo.signOutEverywhere();
        } else {
          await repo.signOut();
        }
      }
      if (!mounted) return;
      _showSignedOut(null);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: UiText('로그아웃하지 못했어요. 다시 시도해 주세요.')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _signingOut = false);
        _scheduleSessionCheck();
      }
    }
  }

  Future<void> _requestWithdrawal(
    SupabaseEmailAuthRepository repository,
  ) async {
    final session = _session;
    if (_signingOut || session == null) {
      throw const AuthFailure('로그인 상태가 바뀌었어요. 다시 로그인해 주세요.');
    }
    setState(() => _signingOut = true);
    _sessionVersion++;
    try {
      final status = await repository.withdrawalStatus(session.userId);
      if (!mounted || status.pending) return;
      final deadline = await confirmWithdrawal(context, status.now);
      if (deadline == null || !mounted) return;
      await repository.requestWithdrawal(session.userId, deadline);
      try {
        await repository.signOutEverywhere();
      } finally {
        if (mounted) {
          _showSignedOut('탈퇴를 요청했어요. 요청 후 7일이 지나면 계정과 데이터가 삭제됩니다.');
        }
      }
    } finally {
      if (mounted) {
        setState(() => _signingOut = false);
        _scheduleSessionCheck();
      }
    }
  }

  void _openEmailPage({required bool signUp}) {
    Navigator.of(context).push(
      emailAuthRoute(
        builder: (_) => signUp
            ? EmailSignUpPage(
                repository: _emailAuth,
                availabilityChecker: widget.emailAvailabilityChecker,
                onAuthenticated: _completeSignIn,
              )
            : EmailLoginPage(
                repository: _emailAuth,
                emailAvailabilityChecker: widget.emailAvailabilityChecker,
                onAuthenticated: _completeSignIn,
              ),
      ),
    );
  }

  Future<void> _openSpringPasswordEditor() async {
    final session = _session;
    final repository = widget.sessionRepository;
    if (session == null || repository is! SpringPasswordRepository) return;
    final passwords = repository as SpringPasswordRepository;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => SpringPasswordDialog(
        email: session.email,
        onSave: (password) {
          if (!mounted || _signingOut || _session?.userId != session.userId) {
            throw const AuthFailure('다시 로그인한 뒤 이메일 로그인 비밀번호를 설정해 주세요.');
          }
          return passwords.saveSpringPassword(
            userId: session.userId,
            password: password,
          );
        },
      ),
    );
    if (saved == true && mounted && _session?.userId == session.userId) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: UiText('이메일 로그인 비밀번호를 저장했어요.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final webStartup = isWebStartupPending();
    if (_loading) {
      return webStartup ? const Scaffold() : const StartupSplash();
    }
    if (webStartup) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_loading) finishWebStartup();
      });
    }
    final pending = _pendingUser;
    if (pending != null &&
        widget.sessionRepository is SupabaseEmailAuthRepository) {
      final repo = widget.sessionRepository as SupabaseEmailAuthRepository;
      return WithdrawalRecovery(
        key: ValueKey(pending),
        repository: repo,
        userId: pending,
        onRestored: () async {
          if (!mounted) return;
          setState(() => _pendingUser = null);
          await _restore();
        },
        onExit: () async {
          try {
            await repo.signOut();
          } finally {
            if (mounted) {
              setState(() {
                _pendingUser = null;
                _error = null;
              });
            }
          }
        },
      );
    }
    if (widget.sessionRepository case final PasswordResetRepository reset
        when reset.hasPasswordResetLink) {
      return PasswordResetLinkPage(
        repository: reset,
        onContinue: ({bool requestNewLink = false}) {
          unawaited(reset.closePasswordReset());
          setState(() {});
          if (_session != null) {
            if (!requestNewLink) return;
          } else {
            _openEmailPage(signUp: false);
          }
          if (requestNewLink) {
            Navigator.of(context).push(
              emailAuthRoute(
                builder: (_) => PasswordResetRequestPage(repository: reset),
              ),
            );
          }
        },
      );
    }
    if (_session != null && !_session!.hasNickname) {
      return NicknamePage(
        key: ValueKey('nickname-${_session!.userId}'),
        initialNickname: _session!.nickname,
        initialName: _session!.name,
        availabilityChecker: _identityChecker,
        onSave: _saveNickname,
        onSaveIdentity: _feedRepository == null ? null : _saveNickname,
        onCompleted: _completeNickname,
        onSignOut: _exitToLogin,
        signingOut: _signingOut,
      );
    }
    if (_session != null || _guest) {
      final repository = widget.sessionRepository;
      final userId = _session?.userId;
      final shell = AppShell(
        textScale: widget.textScale,
        key: ValueKey(userId ?? 'guest'),
        userId: userId,
        recordRepository: userId == null
            ? null
            : createPrayerRecordRepository(
                repository,
                userId: userId,
                isCurrentAccount: () =>
                    mounted && !_signingOut && _session?.userId == userId,
              ),
        feedRepository: _session == null ? null : _feedRepository,
        accountEmail: _session?.email,
        accountNickname: _session?.nickname,
        accountName: _session?.name,
        onEditNickname:
            _session != null &&
                (_feedRepository != null ||
                    widget.sessionRepository is NicknameRepository)
            ? _openNicknameEditor
            : null,
        socialButtons:
            _session != null &&
                repository is SupabaseEmailAuthRepository &&
                repository.isLinked('email')
            ? AccountConnections(repository: repository)
            : null,
        onRequestWithdrawal:
            _session != null &&
                repository is SupabaseEmailAuthRepository &&
                repository.supportsWithdrawal
            ? () => _requestWithdrawal(repository)
            : null,
        contactEmailSetting:
            _session != null && repository is SupabaseEmailAuthRepository
            ? SocialContactEmailTile(
                loginEmail: repository.isLinked('email'),
                key: ValueKey(_session!.userId),
                repository: repository,
                userId: _session!.userId,
              )
            : null,
        onEditSpringPassword:
            _session != null &&
                repository is SpringPasswordRepository &&
                (repository as SpringPasswordRepository).supportsSpringPassword
            ? _openSpringPasswordEditor
            : null,
        signingOut: _signingOut,
        onExitToLogin: _exitToLogin,
        onAllDevices: () => _exitToLogin(all: true),
      );
      if (userId != null && repository is SupabaseEmailAuthRepository) {
        return ContactEmailReminder(
          key: ValueKey(userId),
          repository: repository,
          userId: userId,
          child: shell,
        );
      }
      return shell;
    }
    return LoginScreen(
      error: _error,
      onRetry: _restore,
      onBrowse: widget.showGuestBrowsing
          ? () => setState(() => _guest = true)
          : null,
      socialRepository: widget.sessionRepository is SupabaseEmailAuthRepository
          ? widget.sessionRepository as SupabaseEmailAuthRepository
          : null,
      onEmailLogin: () => _openEmailPage(signUp: false),
      onEmailSignUp: _emailAuth.supportsSignup
          ? () => _openEmailPage(signUp: true)
          : null,
    );
  }
}

class _FeedUserNameChecker implements NicknameAvailabilityChecker {
  const _FeedUserNameChecker(this.repository);
  final ApiPrayerTopicRepository repository;

  @override
  bool get isConfigured => true;

  @override
  Future<NicknameAvailability> check(String nickname) async =>
      switch (await repository.checkUserName(nickname)) {
        true => NicknameAvailability.available,
        false => NicknameAvailability.taken,
        null => NicknameAvailability.unavailable,
      };

  @override
  bool operator ==(Object other) =>
      other is _FeedUserNameChecker && identical(other.repository, repository);

  @override
  int get hashCode => identityHashCode(repository);
}

class StartupSplash extends StatelessWidget {
  const StartupSplash({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    key: const ValueKey('startup-splash'),
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const BrandLogo(size: 112),
                  SizedBox(height: 24),
                  UiText(
                    '아멘모아',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                      fontSize: 34,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  SizedBox(height: 12),
                  UiText(
                    '각자의 자리에서,\n같은 마음으로.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Color(0xFF6C7E74),
                      fontSize: 17,
                      height: 1.7,
                    ),
                  ),
                  const WorldPrayers(),
                  SizedBox(height: 40),
                  Semantics(
                    label: AppCopy.text(context, '아멘모아 시작 중'),
                    child: const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class LoginScreen extends StatelessWidget {
  const LoginScreen({
    super.key,
    this.onBrowse,
    required this.onRetry,
    this.socialRepository,
    required this.onEmailLogin,
    required this.onEmailSignUp,
    this.error,
  });

  final VoidCallback? onBrowse;
  final VoidCallback onRetry;
  final SupabaseEmailAuthRepository? socialRepository;
  final VoidCallback onEmailLogin;
  final VoidCallback? onEmailSignUp;
  final String? error;

  @override
  Widget build(BuildContext context) => Scaffold(
    key: const ValueKey('login-screen'),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Wrap(
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  children: [
                    AppLanguagePicker(compact: true),
                    ThemeToggleButton(),
                  ],
                ),
                const SizedBox(height: 14),
                DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(28),
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFF103F35), Color(0xFF28604D)],
                    ),
                  ),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 20, vertical: 30),
                    child: Column(
                      children: [
                        BrandLogo(size: 68),
                        SizedBox(height: 18),
                        UiText(
                          '아멘모아 시작하기',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                        SizedBox(height: 8),
                        UiText(
                          '각자의 자리에서, 같은 마음으로.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Color(0xFFDCF2E5),
                            height: 1.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                if (error != null) ...[
                  Semantics(
                    liveRegion: true,
                    child: UiText(
                      error!,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                  TextButton(onPressed: onRetry, child: const UiText('다시 확인')),
                ],
                if (socialRepository case final repository?)
                  SocialButtons(repository: repository, link: false),
                _LoginOption(
                  label: '이메일로 로그인',
                  icon: Icons.mail_outlined,
                  onPressed: onEmailLogin,
                ),
                if (onEmailSignUp != null)
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 52),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: onEmailSignUp,
                    child: const UiText('이메일로 가입'),
                  ),
                if (onBrowse case final browse?) ...[
                  const SizedBox(height: 6),
                  TextButton(
                    onPressed: browse,
                    child: const UiText('기기 저장 모드로 둘러보기'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _LoginOption extends StatelessWidget {
  const _LoginOption({required this.label, required this.icon, this.onPressed});

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: onPressed,
    icon: Icon(icon, size: 20),
    label: UiText(label),
    style: OutlinedButton.styleFrom(
      minimumSize: const Size(double.infinity, 52),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
  );
}
