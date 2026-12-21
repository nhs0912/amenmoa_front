import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../features/auth/domain/email_availability.dart';
import '../features/auth/domain/nickname_availability.dart';
import '../features/auth/domain/session_repository.dart';
import '../features/auth/presentation/startup_gate.dart';
import 'theme/app_theme.dart';
import '../shared/widgets/prayer_text_scale.dart';
import 'localization/app_language.dart';
import 'web_safe_area.dart';
import 'browser_history.dart';

class AmenMoaApp extends StatefulWidget {
  const AmenMoaApp({
    super.key,
    this.sessionRepository = const UnconfiguredSessionRepository(),
    this.emailAvailabilityChecker =
        const UnconfiguredEmailAvailabilityChecker(),
    this.nicknameAvailabilityChecker =
        const UnconfiguredNicknameAvailabilityChecker(),
    this.showGuestBrowsing = false,
    this.minimumSplashDuration = const Duration(milliseconds: 1600),
  });

  final SessionRepository sessionRepository;
  final EmailAvailabilityChecker emailAvailabilityChecker;
  final NicknameAvailabilityChecker nicknameAvailabilityChecker;
  final Duration minimumSplashDuration;
  final bool showGuestBrowsing;

  @override
  State<AmenMoaApp> createState() => _AmenMoaAppState();
}

class _AmenMoaAppState extends State<AmenMoaApp> {
  late final AppLanguage _language;
  final _textScale = ValueNotifier<double>(1);
  late final BrowserHistory _browserHistory;

  @override
  void initState() {
    super.initState();
    _language = AppLanguage();
    unawaited(AppTheme.restore());
    _browserHistory = BrowserHistory();
    unawaited(_language.restore());
  }

  @override
  void dispose() {
    _language.dispose();
    _textScale.dispose();
    _browserHistory.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppLanguageScope(
    notifier: _language,
    child: ValueListenableBuilder<Locale>(
      valueListenable: _language,
      builder: (context, locale, _) => ValueListenableBuilder<ThemeMode>(
        valueListenable: AppTheme.mode,
        builder: (context, mode, _) => MaterialApp(
          themeMode: mode,
          darkTheme: AppTheme.dark,
          title: 'AmenMoa',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light,
          navigatorObservers: [_browserHistory],
          locale: locale,
          supportedLocales: AppLanguage.supported,
          localizationsDelegates: const [
            AppCopy.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          builder: (context, child) => WebSafeArea(
            child: ValueListenableBuilder<double>(
              valueListenable: _textScale,
              child: child,
              builder: (context, factor, child) =>
                  PrayerTextScale(factor: factor, child: child!),
            ),
          ),
          home: StartupGate(
            textScale: _textScale,
            sessionRepository: widget.sessionRepository,
            emailAvailabilityChecker: widget.emailAvailabilityChecker,
            nicknameAvailabilityChecker: widget.nicknameAvailabilityChecker,
            showGuestBrowsing: widget.showGuestBrowsing,
            minimumSplashDuration: widget.minimumSplashDuration,
          ),
        ),
      ),
    ),
  );
}
