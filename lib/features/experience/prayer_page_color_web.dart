import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('amenmoaSetPageColor')
external void _setPageColor(bool active);

@JS('amenmoaSetPrayerTabTitle')
external void _setTabTitle(String? label);

void setPrayerPageColor({required bool active}) {
  if (globalContext.has('amenmoaSetPageColor')) _setPageColor(active);
}

void setPrayerTabTitle(String? label) {
  if (globalContext.has('amenmoaSetPrayerTabTitle')) _setTabTitle(label);
}
