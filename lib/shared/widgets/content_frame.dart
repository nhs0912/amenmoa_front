import 'package:material_ui/material_ui.dart';

/// Gives phone pages their available width and keeps wider pages readable.
class ContentFrame extends StatelessWidget {
  const ContentFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 680),
      child: SizedBox(width: double.infinity, child: child),
    ),
  );
}

double pageGutter(double width, {double wide = 22}) {
  if (width < 360) return 12;
  if (width < 600) return 16;
  return wide;
}
