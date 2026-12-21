import 'package:amenmoa_front/app/theme/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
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
