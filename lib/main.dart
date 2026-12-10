import 'package:flutter/widgets.dart';

import 'app/app.dart';
import 'app/browser_history.dart';
import 'features/auth/data/auth_bootstrap.dart';

Future<void> main() async {
  configureBrowserHistory();
  WidgetsFlutterBinding.ensureInitialized();
  final repository = await createSessionRepository();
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
