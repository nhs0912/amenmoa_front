import 'package:material_ui/material_ui.dart';

import '../localization/app_language.dart';
import 'app_theme.dart';

class ThemeToggleButton extends StatelessWidget {
  const ThemeToggleButton({super.key});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return IconButton(
      tooltip: AppCopy.text(context, dark ? '라이트 모드로 전환' : '다크 모드로 전환'),
      icon: Icon(dark ? Icons.light_mode : Icons.dark_mode),
      onPressed: () => AppTheme.select(dark ? ThemeMode.light : ThemeMode.dark),
    );
  }
}
