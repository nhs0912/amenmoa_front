import 'package:flutter/widgets.dart';

import 'app/app.dart';
import 'app/native_links.dart';
import 'app/theme/app_theme.dart';
import 'app/browser_history.dart';
import 'features/auth/data/auth_bootstrap.dart';

Future<void> main() async {
  configureBrowserHistory();
  WidgetsFlutterBinding.ensureInitialized();
  final theme = AppTheme.restore();
  final repository = await createSessionRepository();
  await startNativeLinks();
  await theme;
  runApp(
    AmenMoaApp(
      sessionRepository: repository,
      emailAvailabilityChecker: createEmailAvailabilityChecker(),
      nicknameAvailabilityChecker: createNicknameAvailabilityChecker(
        repository,
      ),
    ),
  );
}
