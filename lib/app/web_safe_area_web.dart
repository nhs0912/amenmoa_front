import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

@JS('amenmoaObserveSafeArea')
external JSFunction _observeSafeArea(JSFunction onChange);

class WebSafeArea extends StatefulWidget {
  const WebSafeArea({super.key, required this.child});
  final Widget child;

  @override
  State<WebSafeArea> createState() => _WebSafeAreaState();
}

class _WebSafeAreaState extends State<WebSafeArea> {
  EdgeInsets _insets = EdgeInsets.zero;
  JSFunction? _unsubscribe;

  @override
  void initState() {
    super.initState();
    if (!globalContext.has('amenmoaObserveSafeArea')) return;
    _unsubscribe = _observeSafeArea(
      (JSNumber top, JSNumber right, JSNumber bottom, JSNumber left) {
        final insets = EdgeInsets.fromLTRB(
          left.toDartDouble,
          top.toDartDouble,
          right.toDartDouble,
          bottom.toDartDouble,
        );
        if (mounted && insets != _insets) setState(() => _insets = insets);
      }.toJS,
    );
  }

  @override
  void dispose() {
    _unsubscribe?.callAsFunction();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    if (_insets == EdgeInsets.zero) return widget.child;
    final padding = EdgeInsets.fromLTRB(
      math.max(media.viewPadding.left, _insets.left),
      math.max(media.viewPadding.top, _insets.top),
      math.max(media.viewPadding.right, _insets.right),
      math.max(media.viewPadding.bottom, _insets.bottom),
    );
    return MediaQuery(
      data: media.copyWith(
        viewPadding: padding,
        padding: EdgeInsets.fromLTRB(
          math.max(0, padding.left - media.viewInsets.left),
          math.max(0, padding.top - media.viewInsets.top),
          math.max(0, padding.right - media.viewInsets.right),
          math.max(0, padding.bottom - media.viewInsets.bottom),
        ),
      ),
      child: widget.child,
    );
  }
}
