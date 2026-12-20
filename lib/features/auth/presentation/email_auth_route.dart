import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

Route<void> emailAuthRoute({required WidgetBuilder builder}) {
  if (!kIsWeb) return MaterialPageRoute<void>(builder: builder);
  // Safari already animates its history gesture. A second Flutter transition
  // can draw the outgoing form again after Safari has shown the previous page.
  return PageRouteBuilder<void>(
    pageBuilder: (context, _, _) => builder(context),
    transitionDuration: Duration.zero,
    reverseTransitionDuration: Duration.zero,
  );
}
