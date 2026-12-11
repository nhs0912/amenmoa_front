import 'package:web/web.dart' as web;

const _key = 'amenmoa.active-prayer';

String? get browserPrayerTimerId {
  try {
    return web.window.sessionStorage.getItem(_key);
  } on Object {
    return null;
  }
}

set browserPrayerTimerId(String? id) {
  try {
    if (id == null) {
      web.window.sessionStorage.removeItem(_key);
    } else {
      web.window.sessionStorage.setItem(_key, id);
    }
  } on Object {
    // The timer still works if browser session storage is unavailable.
  }
}
