import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('amenmoaSetPageColor')
external void _setPageColor(bool active);

void setPrayerPageColor({required bool active}) {
  if (globalContext.has('amenmoaSetPageColor')) _setPageColor(active);
}
