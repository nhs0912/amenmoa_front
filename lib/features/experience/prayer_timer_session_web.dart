import 'package:web/web.dart' as web;

const _key = 'amenmoa.active-prayer';
const _installedKey = 'amenmoa.installed-prayer';

bool get _installed =>
    web.window.matchMedia('(display-mode: standalone)').matches;

String? get browserPrayerTimerId {
  try {
    // Mobile browsers can discard a tab while the screen is locked and wipe sessionStorage.
    if (_installed) {
      return web.window.localStorage.getItem(_installedKey) ??
          web.window.sessionStorage.getItem(_key);
    }
    return web.window.sessionStorage.getItem(_key) ??
        web.window.localStorage.getItem(_installedKey);
  } on Object {
    return null;
  }
}

set browserPrayerTimerId(String? id) {
  try {
    if (id == null) {
      web.window.sessionStorage.removeItem(_key);
      web.window.localStorage.removeItem(_installedKey);
    } else {
      web.window.sessionStorage.setItem(_key, id);
      web.window.localStorage.setItem(_installedKey, id);
    }
  } on Object {
    // The timer still works if browser storage is unavailable.
  }
}
