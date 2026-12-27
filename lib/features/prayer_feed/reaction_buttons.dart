import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/localization/app_language.dart';

const reactionIcons = {'HEART': '❤️', 'PRAY': '🙏', 'PRAISE': '🙌'};

class ReactionPeople extends StatelessWidget {
  const ReactionPeople({
    super.key,
    required this.counts,
    required this.onPeople,
  });
  final Map<String, int> counts;
  final VoidCallback onPeople;
  @override
  Widget build(BuildContext context) => TextButton(
    style: TextButton.styleFrom(
      minimumSize: const Size(44, 48),
      padding: const EdgeInsets.symmetric(horizontal: 4),
    ),
    onPressed: onPeople,
    child: Tooltip(
      message: AppCopy.text(context, '반응한 사람'),
      child: Text(
        reactionIcons.entries
            .where((e) => (counts[e.key] ?? 0) > 0)
            .map((e) => e.value)
            .join(),
        style: const TextStyle(fontSize: 16),
      ),
    ),
  );
}

class ReactionSummary extends StatefulWidget {
  const ReactionSummary({
    super.key,
    required this.selected,
    required this.counts,
    required this.onReact,
    this.hidden = false,
  });
  final String? selected;
  final Map<String, int> counts;
  final ValueChanged<String>? onReact;
  final bool hidden;

  @override
  State<ReactionSummary> createState() => _ReactionSummaryState();
}

class _ReactionSummaryState extends State<ReactionSummary> {
  final _anchor = LayerLink();
  final _keys = List.generate(reactionIcons.length, (_) => GlobalKey());
  OverlayEntry? _entry;
  Timer? _delay;
  int? _focus;

  void _highlight(int? index) {
    if (index == _focus) return;
    _focus = index;
    _entry?.markNeedsBuild();
  }

  void _move(Offset point) {
    for (var i = 0; i < _keys.length; i++) {
      final box = _keys[i].currentContext?.findRenderObject() as RenderBox?;
      if (box != null &&
          box.hasSize &&
          box.size.contains(box.globalToLocal(point))) {
        _highlight(i);
        return;
      }
    }
    _highlight(null);
  }

  void _choose(int index) {
    _hide();
    widget.onReact?.call(reactionIcons.keys.elementAt(index));
  }

  void _show({bool touch = false}) {
    _hide();
    if (widget.onReact == null) return;
    final box = context.findRenderObject() as RenderBox;
    final origin = box.localToGlobal(Offset.zero);
    final size = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    final left = (origin.dx - 6).clamp(
      8.0,
      (size.width - 176).clamp(8.0, double.infinity),
    );
    final above = origin.dy > pad.top + 80;
    _entry = OverlayEntry(
      builder: (ctx) => Stack(
        children: [
          if (touch)
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _hide,
                onPanStart: (_) => _hide,
              ),
            ),
          Positioned(
            left: 0,
            top: 0,
            child: CompositedTransformFollower(
              link: _anchor,
              showWhenUnlinked: false,
              targetAnchor: above ? Alignment.topLeft : Alignment.bottomLeft,
              followerAnchor: above ? Alignment.bottomLeft : Alignment.topLeft,
              offset: Offset(left - origin.dx, above ? -6 : 6),
              child: MouseRegion(
                onEnter: (_) => _delay?.cancel(),
                onExit: (_) => _hide(),
                child: Material(
                  elevation: 9,
                  color: Theme.of(ctx).colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(36),
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final (index, e) in reactionIcons.entries.indexed)
                          MouseRegion(
                            key: _keys[index],
                            onEnter: (_) => _highlight(index),
                            child: IconButton(
                              style: IconButton.styleFrom(
                                fixedSize: const Size.square(52),
                                backgroundColor: widget.selected == e.key
                                    ? Theme.of(ctx).colorScheme.primaryContainer
                                    : null,
                              ),
                              onPressed: () => _choose(index),
                              icon: AnimatedScale(
                                scale: _focus == index ? 1.55 : 1,
                                duration: const Duration(milliseconds: 120),
                                child: Text(
                                  e.value,
                                  textScaler: TextScaler.noScaling,
                                  style: const TextStyle(
                                    fontSize: 26,
                                    height: 1.2,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    Overlay.of(context).insert(_entry!);
  }

  void _hide() {
    _delay?.cancel();
    _entry?.remove();
    _entry?.dispose();
    _entry = null;
    _focus = null;
  }

  @override
  void dispose() {
    _hide();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final emoji = reactionIcons[widget.selected];
    final liked = widget.selected == 'HEART';
    final enabled = widget.onReact != null;
    final total = widget.counts.values.fold<int>(0, (sum, n) => sum + n);
    void tap() {
      _hide();
      widget.onReact?.call('HEART');
    }

    return CompositedTransformTarget(
      link: _anchor,
      child: MouseRegion(
        onEnter: (_) =>
            _delay = Timer(const Duration(milliseconds: 350), _show),
        onExit: (_) {
          _delay?.cancel();
          _delay = Timer(const Duration(milliseconds: 220), _hide);
        },
        child: Tooltip(
          message: AppCopy.text(context, '반응 선택'),
          triggerMode: TooltipTriggerMode.manual,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onLongPressStart: enabled ? (_) => _show(touch: true) : null,
            onLongPressMoveUpdate: (d) => _move(d.globalPosition),
            onLongPressEnd: (d) {
              _move(d.globalPosition);
              final i = _focus;
              if (i != null) _choose(i);
            },
            onLongPressCancel: _hide,
            child: TextButton(
              onPressed: enabled ? tap : null,
              style: TextButton.styleFrom(
                minimumSize: const Size(44, 48),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                foregroundColor: liked
                    ? Colors.red
                    : Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (emoji != null && !liked)
                    Text(
                      emoji,
                      style: const TextStyle(fontSize: 20, height: 1.1),
                    )
                  else
                    Icon(
                      liked ? Icons.favorite : Icons.favorite_border,
                      size: 22,
                    ),
                  if (!widget.hidden) ...[
                    const SizedBox(width: 4),
                    Text(
                      '$total',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
