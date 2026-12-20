import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../web_app_features.dart';
import 'english_copy.dart';
import 'japanese_copy.dart';

class AppLanguage extends ValueNotifier<Locale> {
  AppLanguage({List<Locale>? systemLocales})
    : _systemLocales = systemLocales,
      super(resolveSystemLocale(systemLocales));

  static const supported = [Locale('ko'), Locale('en'), Locale('ja')];
  static const _storageKey = 'appLanguage';
  static String _accountStorageKey(String userId) =>
      '$_storageKey.account.$userId';

  final List<Locale>? _systemLocales;
  bool _changed = false;
  bool _disposed = false;
  String? _accountId;
  Future<void> Function(String languageCode)? _saveAccountLanguage;

  static AppLanguage? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppLanguageScope>()?.notifier;

  static AppLanguage? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppLanguageScope>()?.notifier;

  static Locale? _supportedLocaleForCode(String? code) {
    if (code == null || code.isEmpty) return null;
    final normalized = code.trim().toLowerCase();
    for (final locale in supported) {
      if (locale.languageCode == normalized) return locale;
    }
    return null;
  }

  /// Resolves the initial app locale from the device/browser's configured
  /// languages and region (mobile OS & web PC).
  static Locale resolveSystemLocale([List<Locale>? locales]) {
    final candidates =
        locales ?? WidgetsBinding.instance.platformDispatcher.locales;
    if (candidates.isEmpty) return const Locale('ko');
    for (final candidate in candidates) {
      final byLanguage = _supportedLocaleForCode(candidate.languageCode);
      if (byLanguage != null) return byLanguage;
    }
    for (final candidate in candidates) {
      final country = candidate.countryCode?.toUpperCase();
      if (country == 'KR') return const Locale('ko');
      if (country == 'JP') return const Locale('ja');
    }
    return const Locale('en');
  }

  Future<void> restore() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final stored = preferences.getString(_storageKey);
      if (!_disposed && !_changed && _accountId == null) {
        value =
            _supportedLocaleForCode(stored) ??
            resolveSystemLocale(_systemLocales);
      }
    } on Object {
      // Keep the detected system language if device preferences are unavailable.
    } finally {
      if (!_disposed) setBrowserAppLanguage(value.languageCode);
    }
  }

  /// Binds a signed-in account so its saved language takes precedence and
  /// subsequent changes in Settings are persisted for that account.
  Future<void> bindAccount({
    required String userId,
    String? preferredLanguage,
    Future<void> Function(String languageCode)? onSave,
  }) async {
    if (_disposed) return;
    _accountId = userId;
    _saveAccountLanguage = onSave;
    final fromServer = _supportedLocaleForCode(preferredLanguage);
    if (fromServer != null) {
      value = fromServer;
      setBrowserAppLanguage(fromServer.languageCode);
      try {
        final preferences = await SharedPreferences.getInstance();
        await preferences.setString(
          _accountStorageKey(userId),
          fromServer.languageCode,
        );
      } on Object {
        // Server value still applies during this visit.
      }
      return;
    }
    try {
      final preferences = await SharedPreferences.getInstance();
      final storedForAccount = _supportedLocaleForCode(
        preferences.getString(_accountStorageKey(userId)),
      );
      if (!_disposed && _accountId == userId && storedForAccount != null) {
        value = storedForAccount;
        setBrowserAppLanguage(storedForAccount.languageCode);
      }
    } on Object {
      // Keep the current language if local preferences are unavailable.
    }
  }

  /// Detaches the signed-in account on sign-out and restores the device/system
  /// language.
  Future<void> unbindAccount() async {
    if (_disposed) return;
    _accountId = null;
    _saveAccountLanguage = null;
    _changed = false;
    await restore();
  }

  Future<void> choose(Locale locale) async {
    if (!supported.contains(locale)) return;
    final accountId = _accountId;
    final saveRemote = _saveAccountLanguage;
    final changed = locale != value;
    if (changed) {
      _changed = true;
      value = locale;
      setBrowserAppLanguage(locale.languageCode);
    }
    try {
      final preferences = await SharedPreferences.getInstance();
      if (accountId != null) {
        await preferences.setString(
          _accountStorageKey(accountId),
          locale.languageCode,
        );
      } else {
        await preferences.setString(_storageKey, locale.languageCode);
      }
    } on Object {
      // The selection still applies during this visit.
    }
    if (accountId != null && saveRemote != null) {
      try {
        await saveRemote(locale.languageCode);
      } on Object {
        // Local per-account cache still keeps the selection on transient errors.
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class AppLanguageScope extends InheritedNotifier<AppLanguage> {
  const AppLanguageScope({
    super.key,
    required super.notifier,
    required super.child,
  });
}

class _LanguageLabel extends StatelessWidget {
  const _LanguageLabel(this.flag, this.name);

  final String flag;
  final String name;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: AlignmentDirectional.centerStart,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [
        ExcludeSemantics(child: Text(flag)),
        Text(name),
      ],
    ),
  );
}

class AppLanguagePicker extends StatelessWidget {
  const AppLanguagePicker({super.key, this.compact = false});
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final language = AppLanguage.of(context);
    if (language == null) return const SizedBox.shrink();
    Widget picker({bool isExpanded = false}) => DropdownButton<Locale>(
      value: language.value,
      isExpanded: isExpanded,
      underline: const SizedBox.shrink(),
      items: const [
        DropdownMenuItem(
          value: Locale('ko'),
          child: _LanguageLabel('🇰🇷', '한국어'),
        ),
        DropdownMenuItem(
          value: Locale('en'),
          child: _LanguageLabel('🇺🇸', 'English'),
        ),
        DropdownMenuItem(
          value: Locale('ja'),
          child: _LanguageLabel('🇯🇵', '日本語'),
        ),
      ],
      onChanged: (locale) {
        if (locale != null) language.choose(locale);
      },
    );
    if (compact) {
      return Semantics(label: AppCopy.text(context, '언어'), child: picker());
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final textHeight = MediaQuery.textScalerOf(context).scale(16);
        if (constraints.maxWidth >= 300 && textHeight <= 20) {
          return ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.language),
            title: const UiText('언어'),
            trailing: picker(),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.language),
              title: UiText('언어'),
            ),
            picker(isExpanded: true),
          ],
        );
      },
    );
  }
}

class AppCopy {
  const AppCopy(this.language);
  final String language;

  static const delegate = _AppCopyDelegate();

  static String languageOf(BuildContext context) =>
      Localizations.of<AppCopy>(context, AppCopy)?.language ?? 'ko';

  static bool isKorean(BuildContext context) => languageOf(context) == 'ko';
  static bool isEnglish(BuildContext context) => languageOf(context) == 'en';

  static String? _translation(BuildContext context, String korean) =>
      switch (languageOf(context)) {
        'ja' => japaneseCopy[korean] ?? englishCopy[korean],
        'en' => englishCopy[korean],
        _ => null,
      };

  static String error(BuildContext context, String message) {
    if (isKorean(context)) return message;
    return _translation(context, message) ??
        (RegExp(r'[가-힣]').hasMatch(message)
            ? text(context, '문제가 발생했어요. 잠시 후 다시 시도해 주세요.')
            : message);
  }

  static String text(
    BuildContext context,
    String korean, [
    Map<String, Object> values = const {},
  ]) {
    final template = _translation(context, korean) ?? korean;
    if (values.isEmpty) return template;
    return template.replaceAllMapped(
      RegExp(r'\{(\w+)\}'),
      (match) => values[match[1]]?.toString() ?? match[0]!,
    );
  }
}

class _AppCopyDelegate extends LocalizationsDelegate<AppCopy> {
  const _AppCopyDelegate();

  @override
  bool isSupported(Locale locale) => AppLanguage.supported.contains(locale);

  @override
  Future<AppCopy> load(Locale locale) =>
      SynchronousFuture(AppCopy(locale.languageCode));

  @override
  bool shouldReload(_AppCopyDelegate old) => false;
}

class UiText extends StatelessWidget {
  const UiText(
    this.copy, {
    super.key,
    this.values = const {},
    this.style,
    this.textAlign,
    this.maxLines,
    this.overflow,
    this.softWrap,
    this.semanticsLabel,
    this.isError = false,
  });

  final String copy;
  final bool isError;
  final Map<String, Object> values;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;
  final bool? softWrap;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) => Text(
    isError
        ? AppCopy.error(context, copy)
        : AppCopy.text(context, copy, values),
    style: style,
    textAlign: textAlign,
    maxLines: maxLines,
    overflow: overflow,
    softWrap: softWrap,
    semanticsLabel: semanticsLabel == null
        ? null
        : AppCopy.text(context, semanticsLabel!),
  );
}

class UiErrorText extends UiText {
  const UiErrorText(super.copy, {super.key, super.style, super.textAlign})
    : super(isError: true);
}
