import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/localization/app_language.dart';

class ReactionSummary extends StatelessWidget {
  const ReactionSummary({
    super.key,
    required this.selected,
    required this.counts,
    required this.onReact,
    required this.onPeople,
    this.hidden = false,
  });
  final String? selected;
  final Map<String, int> counts;
  final ValueChanged<String>? onReact;
  final VoidCallback onPeople;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    const icons = {'HEART': '❤️', 'PRAY': '🙏', 'PRAISE': '🙌'};
    final active = icons.entries.where(
      (e) => hidden ? selected == e.key : (counts[e.key] ?? 0) > 0,
    );
    final total = active.fold<int>(0, (n, e) => n + (counts[e.key] ?? 0));
    void choose() {
      showModalBottomSheet<void>(
        context: context,
        builder: (sheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              children: [
                for (final e in icons.entries)
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(64, 52),
                      backgroundColor: selected == e.key
                          ? Theme.of(sheet).colorScheme.secondaryContainer
                          : null,
                    ),
                    onPressed: () {
                      Navigator.pop(sheet);
                      onReact!(e.key);
                    },
                    child: Text(
                      hidden ? e.value : '${e.value}  ${counts[e.key] ?? 0}',
                      style: const TextStyle(fontSize: 18),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    final button = TextButton(
      style: TextButton.styleFrom(
        minimumSize: const Size(44, 48),
        padding: const EdgeInsets.symmetric(horizontal: 5),
        foregroundColor: selected == null
            ? Theme.of(context).colorScheme.onSurfaceVariant
            : Theme.of(context).colorScheme.primary,
      ),
      onLongPress: onReact == null ? null : choose,
      onPressed: !hidden && total > 0
          ? onPeople
          : onReact == null
          ? null
          : () => onReact!(selected ?? 'HEART'),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (active.isEmpty)
            const Icon(Icons.favorite_border, size: 21)
          else
            Text(
              active.map((e) => e.value).join(),
              style: const TextStyle(fontSize: 16),
            ),
          if (!hidden) ...[
            const SizedBox(width: 5),
            Text('$total', style: const TextStyle(fontWeight: FontWeight.w600)),
          ],
        ],
      ),
    );
    return Tooltip(
      message: AppCopy.text(context, '반응 선택'),
      excludeFromSemantics: true,
      triggerMode: TooltipTriggerMode.manual,
      child: onReact == null
          ? button
          : _ReactionHoverPicker(onReact: onReact!, child: button),
    );
  }
}

class _ReactionHoverPicker extends StatefulWidget {
  const _ReactionHoverPicker({required this.child, required this.onReact});
  final Widget child;
  final ValueChanged<String> onReact;

  @override
  State<_ReactionHoverPicker> createState() => _ReactionHoverPickerState();
}

class _ReactionHoverPickerState extends State<_ReactionHoverPicker> {
  OverlayEntry? _entry;
  Timer? _delay;

  void _show() {
    _delay?.cancel();
    if (_entry != null) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final origin = box.localToGlobal(Offset.zero);
    _entry = OverlayEntry(
      builder: (overlayContext) => Positioned(
        left: (origin.dx - 10)
            .clamp(
              0.0,
              (MediaQuery.sizeOf(context).width - 165).clamp(
                0.0,
                double.infinity,
              ),
            )
            .toDouble(),
        top: origin.dy < 74 ? origin.dy + box.size.height : origin.dy - 58,
        child: MouseRegion(
          onEnter: (_) => _delay?.cancel(),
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
    _delay?.cancel();
    _entry?.remove();
    _entry = null;
  }

  @override
  void dispose() {
    _hide();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => _show(),
    onExit: (_) => _delay = Timer(const Duration(milliseconds: 220), _hide),
    child: Listener(onPointerDown: (_) => _hide(), child: widget.child),
  );
}
