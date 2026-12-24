import 'package:material_ui/material_ui.dart';

import '../../app/localization/app_language.dart';

List<Widget> reactionButtons(
  BuildContext context, {
  required String? selected,
  required Map<String, int> counts,
  required ValueChanged<String>? onReact,
  bool includeHeart = false,
  bool hideCounts = false,
}) {
  final colors = Theme.of(context).colorScheme;
  return [
    for (final (code, emoji, label) in const [
      ('HEART', '❤️', '하트'),
      ('PRAY', '🙏', '기도'),
      ('PRAISE', '🙌', '감사'),
    ])
      if (includeHeart || code != 'HEART')
        Semantics(
          selected: selected == code,
          child: TextButton(
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 48),
              padding: const EdgeInsets.symmetric(horizontal: 9),
              backgroundColor: selected == code
                  ? colors.secondaryContainer
                  : null,
              foregroundColor: selected == code
                  ? colors.onSecondaryContainer
                  : colors.onSurface,
            ),
            onPressed: onReact == null ? null : () => onReact(code),
            child: Text(
              hideCounts ? emoji : '$emoji  ${counts[code] ?? 0}',
              semanticsLabel: hideCounts
                  ? AppCopy.text(context, label)
                  : '${AppCopy.text(context, label)} ${counts[code] ?? 0}',
            ),
          ),
        ),
  ];
}
