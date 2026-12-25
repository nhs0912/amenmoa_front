import 'package:material_ui/material_ui.dart';

import '../../app/localization/app_language.dart';

List<Widget> reactionButtons(
  BuildContext context, {
  required String? selected,
  required Map<String, int> counts,
  required ValueChanged<String>? onReact,
  bool includeHeart = false,
  bool hideCounts = false,
  bool hoverPicker = true,
}) {
  final colors = Theme.of(context).colorScheme;
  return [
    for (final (code, emoji, label) in const [
      ('HEART', '❤️', '하트'),
      ('PRAY', '🙏', '기도'),
      ('PRAISE', '🙌', '감사'),
    ])
      if (includeHeart || code != 'HEART')
        Builder(
          builder: (context) {
            final base = TextButton(
              onPressed: onReact == null ? null : () => onReact(code),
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
              child: Text(
                hideCounts ? emoji : '$emoji  ${counts[code] ?? 0}',
                semanticsLabel: hideCounts
                    ? AppCopy.text(context, label)
                    : '${AppCopy.text(context, label)} ${counts[code] ?? 0}',
              ),
            );
            final accessible = Semantics(
              selected: selected == code,
              child: base,
            );
            if (!hoverPicker || onReact == null) return accessible;
            final isHeart = code == 'HEART';
            return _ReactionHoverPicker(
              onReact: onReact,
              visible: isHeart,
              child: accessible,
            );
          },
        ),
  ];
}

class _ReactionHoverPicker extends StatefulWidget {
  const _ReactionHoverPicker({
    required this.child,
    required this.onReact,
    required this.visible,
  });
  final Widget child;
  final ValueChanged<String> onReact;
  final bool visible;

  @override
  State<_ReactionHoverPicker> createState() => _ReactionHoverPickerState();
}

class _ReactionHoverPickerState extends State<_ReactionHoverPicker> {
  OverlayEntry? _entry;

  void _show() {
    if (!widget.visible || _entry != null) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final origin = box.localToGlobal(Offset.zero);
    _entry = OverlayEntry(
      builder: (overlayContext) => Positioned(
        left: origin.dx - 10,
        top: origin.dy - 62,
        child: MouseRegion(
          onExit: (_) => _hide(),
          child: Material(
            elevation: 8,
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(36),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (code, emoji) in const [
                    ('HEART', '❤️'),
                    ('PRAY', '🙏'),
                    ('PRAISE', '🙌'),
                  ])
                    IconButton(
                      tooltip: emoji,
                      onPressed: () {
                        widget.onReact(code);
                        _hide();
                      },
                      icon: Text(emoji, style: const TextStyle(fontSize: 25)),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    Overlay.of(context).insert(_entry!);
  }

  void _hide() {
    _entry?.remove();
    _entry = null;
  }

  @override
  void dispose() {
    _hide();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      MouseRegion(onEnter: (_) => _show(), child: widget.child);
}
