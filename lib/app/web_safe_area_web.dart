import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

@JS('amenmoaSetDarkTheme')
external void _setDarkTheme(bool dark);

@JS('amenmoaObserveSafeArea')
external JSFunction _observeSafeArea(JSFunction onChange);

@JS('amenmoaObserveKeyboardInset')
external JSFunction _observeKeyboardInset(JSFunction onChange);

class WebSafeArea extends StatefulWidget {
  const WebSafeArea({super.key, required this.child});
  final Widget child;

  @override
  State<WebSafeArea> createState() => _WebSafeAreaState();
}

class _WebSafeAreaState extends State<WebSafeArea> {
  EdgeInsets _insets = EdgeInsets.zero;
  double _keyboardInset = 0;
  JSFunction? _unsubscribe;
  JSFunction? _unsubscribeKeyboard;

  @override
  void initState() {
    super.initState();
    if (globalContext.has('amenmoaObserveSafeArea')) {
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
    if (globalContext.has('amenmoaObserveKeyboardInset')) {
      _unsubscribeKeyboard = _observeKeyboardInset(
        (JSNumber bottom) {
          final next = bottom.toDartDouble;
          if (mounted && (next - _keyboardInset).abs() >= 1) {
            setState(() => _keyboardInset = next);
          }
        }.toJS,
      );
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (globalContext.has('amenmoaSetDarkTheme')) {
      _setDarkTheme(Theme.of(context).brightness == Brightness.dark);
    }
  }

  @override
  void dispose() {
    _unsubscribe?.callAsFunction();
    _unsubscribeKeyboard?.callAsFunction();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    // Keep the same widget tree when the keyboard opens and closes.
    final padding = EdgeInsets.fromLTRB(
      math.max(media.viewPadding.left, _insets.left),
      math.max(media.viewPadding.top, _insets.top),
      math.max(media.viewPadding.right, _insets.right),
      math.max(media.viewPadding.bottom, _insets.bottom),
    );
    final viewInsets = media.viewInsets.copyWith(
      bottom: math.max(media.viewInsets.bottom, _keyboardInset),
    );
    return MediaQuery(
      data: media.copyWith(
        viewPadding: padding,
        viewInsets: viewInsets,
        padding: EdgeInsets.fromLTRB(
          math.max(0, padding.left - viewInsets.left),
          math.max(0, padding.top - viewInsets.top),
          math.max(0, padding.right - viewInsets.right),
          math.max(0, padding.bottom - viewInsets.bottom),
        ),
      ),
      child: widget.child,
    );
  }
}
