import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../web_app_features.dart';
import 'english_copy.dart';

class AppLanguage extends ValueNotifier<Locale> {
  AppLanguage() : super(const Locale('ko'));
  static const supported = [Locale('ko'), Locale('en')];
  static const _storageKey = 'appLanguage';
  bool _changed = false;
  bool _disposed = false;

  static AppLanguage? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppLanguageScope>()?.notifier;

  Future<void> restore() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      if (!_disposed &&
          !_changed &&
          preferences.getString(_storageKey) == 'en') {
        value = const Locale('en');
      }
    } on Object {
      // Keep the default language if device preferences are unavailable.
    } finally {
      if (!_disposed) setBrowserAppLanguage(value.languageCode);
    }
  }

  Future<void> choose(Locale locale) async {
    if (!supported.contains(locale) || locale == value) return;
    _changed = true;
    value = locale;
    setBrowserAppLanguage(locale.languageCode);
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(_storageKey, locale.languageCode);
    } on Object {
      // The selection still applies during this visit.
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

class AppLanguagePicker extends StatelessWidget {
  const AppLanguagePicker({super.key, this.compact = false});
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final language = AppLanguage.of(context);
    if (language == null) return const SizedBox.shrink();
    final picker = DropdownButton<Locale>(
      value: language.value,
      underline: const SizedBox.shrink(),
      items: const [
        DropdownMenuItem(value: Locale('ko'), child: Text('한국어')),
        DropdownMenuItem(value: Locale('en'), child: Text('English')),
      ],
      onChanged: (locale) {
        if (locale != null) language.choose(locale);
      },
    );
    if (compact) {
      return Semantics(label: AppCopy.text(context, '언어'), child: picker);
    }
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.language),
      title: const UiText('언어'),
      trailing: picker,
    );
  }
}

class AppCopy {
  const AppCopy(this.english);
  final bool english;

  static const delegate = _AppCopyDelegate();

  static bool isEnglish(BuildContext context) =>
      Localizations.of<AppCopy>(context, AppCopy)?.english == true;

  static String error(BuildContext context, String message) {
    if (!isEnglish(context)) return message;
    return englishCopy[message] ??
        (RegExp(r'[가-힣]').hasMatch(message)
            ? englishCopy['문제가 발생했어요. 잠시 후 다시 시도해 주세요.']!
            : message);
  }

  static String text(
    BuildContext context,
    String korean, [
    Map<String, Object> values = const {},
  ]) {
    final template = isEnglish(context)
        ? englishCopy[korean] ?? korean
        : korean;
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
      SynchronousFuture(AppCopy(locale.languageCode == 'en'));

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
