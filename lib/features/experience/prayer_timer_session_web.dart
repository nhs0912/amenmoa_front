import 'package:web/web.dart' as web;

const _key = 'amenmoa.active-prayer';
const _installedKey = 'amenmoa.installed-prayer';

bool get _installed =>
    web.window.matchMedia('(display-mode: standalone)').matches;

String? get browserPrayerTimerId {
  try {
    // An installed web app can be relaunched with a new browser session.
    return _installed
        ? web.window.localStorage.getItem(_installedKey)
        : web.window.sessionStorage.getItem(_key);
  } on Object {
    return null;
  }
}

set browserPrayerTimerId(String? id) {
  try {
    final installed = _installed;
    final storage = installed
        ? web.window.localStorage
        : web.window.sessionStorage;
    final key = installed ? _installedKey : _key;
    if (id == null) {
      storage.removeItem(key);
    } else {
      storage.setItem(key, id);
    }
  } on Object {
    // The timer still works if browser storage is unavailable.
  }
}
