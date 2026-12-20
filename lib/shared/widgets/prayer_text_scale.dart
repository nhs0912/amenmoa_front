import 'package:material_ui/material_ui.dart';

class PrayerTextScale extends StatelessWidget {
  const PrayerTextScale({super.key, required this.factor, required this.child});

  final double factor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (context.dependOnInheritedWidgetOfExactType<_ScaleApplied>() != null) {
      return child;
    }
    final media = MediaQuery.of(context);
    return _ScaleApplied(
      child: MediaQuery(
        data: media.copyWith(textScaler: _ScaledText(media.textScaler, factor)),
        child: child,
      ),
    );
  }
}

class _ScaleApplied extends InheritedWidget {
  const _ScaleApplied({required super.child});

  @override
  bool updateShouldNotify(_ScaleApplied oldWidget) => false;
}

class _ScaledText extends TextScaler {
  const _ScaledText(this.platform, this.factor);

  final TextScaler platform;
  final double factor;

  @override
  double scale(double fontSize) => platform.scale(fontSize) * factor;

  @override
  double get textScaleFactor => scale(14) / 14;

  @override
  bool operator ==(Object other) =>
      other is _ScaledText &&
      other.platform == platform &&
      other.factor == factor;

  @override
  int get hashCode => Object.hash(platform, factor);
}

class ResponsiveSegments<T> extends StatelessWidget {
  const ResponsiveSegments({
    super.key,
    required this.segments,
    required this.selected,
    required this.onSelectionChanged,
    this.style,
    this.showSelectedIcon = true,
    this.expandedInsets,
  });

  final List<ButtonSegment<T>> segments;
  final Set<T> selected;
  final ValueChanged<Set<T>>? onSelectionChanged;
  final ButtonStyle? style;
  final bool showSelectedIcon;
  final EdgeInsets? expandedInsets;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scaledWidth = MediaQuery.textScalerOf(context).scale(14) / 14;
      final stack = constraints.maxWidth < segments.length * 68 * scaledWidth;
      return SegmentedButton<T>(
        direction: stack ? Axis.vertical : Axis.horizontal,
        expandedInsets: stack ? null : expandedInsets,
        style: style,
        showSelectedIcon: showSelectedIcon,
        segments: segments,
        selected: selected,
        onSelectionChanged: onSelectionChanged,
      );
    },
  );
}
