import 'package:amenmoa_front/app/theme/app_theme.dart';
import 'package:amenmoa_front/features/auth/presentation/startup_gate.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Login toggles and remembers the device theme', (tester) async {
    SharedPreferences.setMockInitialValues({});
    AppTheme.unbind();
    AppTheme.mode.value = ThemeMode.light;
    addTearDown(() => AppTheme.mode.value = ThemeMode.system);
    await tester.pumpWidget(
      ValueListenableBuilder<ThemeMode>(
        valueListenable: AppTheme.mode,
        builder: (_, mode, child) => MaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: mode,
          home: LoginScreen(
            onRetry: () {},
            onEmailLogin: () {},
            onEmailSignUp: () {},
          ),
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.dark_mode));
    await tester.pumpAndSettle();
    expect(AppTheme.mode.value, ThemeMode.dark);
    expect(
      (await SharedPreferences.getInstance()).getString('appearance.themeMode'),
      'dark',
    );
    await tester.tap(find.byIcon(Icons.light_mode));
    await tester.pumpAndSettle();
    expect(AppTheme.mode.value, ThemeMode.light);
  });

  test(
    'Account theme survives failed sync and retries at next login',
    () async {
      SharedPreferences.setMockInitialValues({});
      addTearDown(AppTheme.unbind);
      await AppTheme.bind(
        'one',
        'dark',
        (value) async => throw StateError('offline'),
      );
      expect(AppTheme.mode.value, ThemeMode.dark);
      await AppTheme.select(ThemeMode.light);
      AppTheme.unbind();
      await AppTheme.restore();
      expect(AppTheme.mode.value, ThemeMode.light);
      final saved = <String>[];
      await AppTheme.bind('one', 'dark', (value) async {
        saved.add(value);
      });
      expect(saved, ['light']);
      await AppTheme.bind('two', 'system', null);
      expect(AppTheme.mode.value, ThemeMode.system);
      await AppTheme.bind('one', 'dark', null);
      expect(AppTheme.mode.value, ThemeMode.dark);
    },
  );

  testWidgets(
    'Theme follows the OS by default and remembers manual overrides',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await AppTheme.restore();
      expect(AppTheme.mode.value, ThemeMode.system);
      final platform = tester.platformDispatcher;
      addTearDown(platform.clearPlatformBrightnessTestValue);
      platform.platformBrightnessTestValue = Brightness.dark;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: AppTheme.mode.value,
          home: const Scaffold(),
        ),
      );
      Brightness current() =>
          Theme.of(tester.element(find.byType(Scaffold))).brightness;
      expect(current(), Brightness.dark);
      platform.platformBrightnessTestValue = Brightness.light;
      await tester.pumpAndSettle();
      expect(current(), Brightness.light);
      await AppTheme.select(ThemeMode.dark);
      AppTheme.mode.value = ThemeMode.system;
      await AppTheme.restore();
      expect(AppTheme.mode.value, ThemeMode.dark);
    },
  );
}
