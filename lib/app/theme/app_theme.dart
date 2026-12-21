import 'package:shared_preferences/shared_preferences.dart';
import 'package:material_ui/material_ui.dart';

abstract final class AppTheme {
  static const seedColor = Color(0xFF163F34);

  static final mode = ValueNotifier(ThemeMode.system);
  static const _key = 'appearance.themeMode';

  static String? _user;
  static Future<void> Function(String)? _save;
  static Future<void> _writes = Future.value();
  static int _revision = 0;

  static ThemeMode? _parse(String? name) {
    for (final value in ThemeMode.values) {
      if (value.name == name) return value;
    }
    return null;
  }

  static Future<void> restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      mode.value = _parse(prefs.getString(_key)) ?? ThemeMode.system;
    } on Object {
      // Private browsing can restrict local storage.
      mode.value = ThemeMode.system;
    }
  }

  static void unbind() {
    _revision++;
    _user = null;
    _save = null;
  }

  static Future<void> bind(
    String user,
    String? server,
    Future<void> Function(String)? save,
  ) async {
    final revision = ++_revision;
    _user = user;
    _save = save;
    final remote = _parse(server);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (revision != _revision) return;
      final pending = _parse(prefs.getString('$_key.$user.pending'));
      if (pending != null) {
        await select(pending);
        return;
      }
      mode.value =
          remote ?? _parse(prefs.getString('$_key.$user')) ?? mode.value;
      await prefs.setString(_key, mode.value.name);
      await prefs.setString('$_key.$user', mode.value.name);
    } on Object {
      if (revision == _revision && remote != null) mode.value = remote;
    }
  }

  static Future<void> select(ThemeMode? next) async {
    if (next == null) return;
    _revision++;
    mode.value = next;
    final user = _user;
    final save = _save;
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, next.name);
      if (user != null) {
        await prefs.setString('$_key.$user', next.name);
        await prefs.setString('$_key.$user.pending', next.name);
      }
    } on Object {
      // Still sync the account when device storage is unavailable.
    }
    if (user == null || save == null) return;
    _writes = _writes.then((_) async {
      try {
        await save(next.name);
        final pending = '$_key.$user.pending';
        if (prefs?.getString(pending) == next.name) {
          await prefs?.remove(pending);
        }
      } on Object {
        // Keep the local selection and retry at the next sign-in.
      }
    });
    await _writes;
  }

  static ThemeData get light => _build(Brightness.light);
  static ThemeData get dark => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final background = dark ? const Color(0xFF101714) : const Color(0xFFFAF7F0);
    final colorScheme = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: brightness,
    );

    return ThemeData(
      useMaterial3: true,
      fontFamilyFallback: const ['AmenMoaHangul', 'AmenMoaJapanese'],
      colorScheme: colorScheme,
      scaffoldBackgroundColor: background,
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: colorScheme.onSurface,
        centerTitle: false,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: seedColor,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: dark ? colorScheme.surfaceContainerHigh : Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: colorScheme.surface,
        indicatorColor: dark
            ? colorScheme.secondaryContainer
            : const Color(0xFFE5EDD9),
        elevation: 0,
      ),
    );
  }
}
