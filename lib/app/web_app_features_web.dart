import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('amenmoaTakePasswordResetUrl')
external JSString _takePasswordResetUrl();

Uri? takePasswordResetUrl() {
  if (!globalContext.has('amenmoaTakePasswordResetUrl')) return null;
  final value = _takePasswordResetUrl().toDart;
  return value.isEmpty ? null : Uri.tryParse(value);
}

@JS('amenmoaSetLanguage')
external void _setLanguage(JSString language);

void setBrowserAppLanguage(String language) {
  if (globalContext.has('amenmoaSetLanguage')) _setLanguage(language.toJS);
}

@JS('amenmoaInstallAvailable')
external JSBoolean _canInstall();
@JS('amenmoaInstallApp')
external void _install();
@JS('amenmoaPushStatus')
external JSString _status();
@JS('amenmoaCurrentPush')
external JSPromise<JSString> _current(JSString key);
@JS('amenmoaSubscribePush')
external JSPromise<JSString> _subscribe(JSString key);
@JS('amenmoaPushDetails')
external JSPromise<JSString> _pushDetails();
@JS('amenmoaDisablePush')
external JSPromise<JSAny?> _stop();

bool canInstallWebApp() =>
    globalContext.has('amenmoaInstallAvailable') && _canInstall().toDart;
void installWebApp() => _install();
String browserPushStatus() =>
    globalContext.has('amenmoaPushStatus') ? _status().toDart : 'unsupported';
Future<String> currentBrowserPush(String key) async =>
    (await _current(key.toJS).toDart).toDart;
Future<({String endpoint, String? error})> subscribeBrowserPush(
  String key,
) async {
  final data = jsonDecode(
    (await _subscribe(key.toJS).toDart).toDart,
  ) as Map<String, dynamic>;
  return (
    endpoint: data['endpoint'] as String? ?? '',
    error: data['error'] as String?,
  );
}

Future<Map<String, String>> browserPushDetails() async {
  if (!globalContext.has('amenmoaPushDetails')) return const {};
  final json = jsonDecode((await _pushDetails().toDart).toDart) as Map;
  return Map<String, String>.from(json);
}

Future<void> stopBrowserPush() async {
  if (globalContext.has('amenmoaDisablePush')) await _stop().toDart;
}

@JS('amenmoaRelease')
external JSString _release();

@JS('amenmoaVersion')
external JSString _version();

@JS('amenmoaCheckRelease')
external JSPromise<JSString> _checkRelease();

@JS('amenmoaReleaseRequired')
external JSBoolean _releaseRequired();

@JS('amenmoaApplyLatestRelease')
external JSBoolean _applyLatestRelease();

String webAppRelease() =>
    globalContext.has('amenmoaRelease') ? _release().toDart : '';

String webAppVersion() =>
    globalContext.has('amenmoaVersion') ? _version().toDart : '';

Future<String> checkWebAppRelease() async =>
    globalContext.has('amenmoaCheckRelease')
    ? (await _checkRelease().toDart).toDart
    : '';

bool webAppReleaseRequired() =>
    globalContext.has('amenmoaReleaseRequired') && _releaseRequired().toDart;

bool applyLatestWebAppRelease() =>
    globalContext.has('amenmoaApplyLatestRelease') &&
    _applyLatestRelease().toDart;

@JS('amenmoaStartupPending')
external JSBoolean _startupPending();
@JS('amenmoaFinishStartup')
external void _finishStartup();

bool isWebStartupPending() =>
    globalContext.has('amenmoaStartupPending') && _startupPending().toDart;

void finishWebStartup() {
  if (globalContext.has('amenmoaFinishStartup')) _finishStartup();
}

@JS('amenmoaTakeContactEmailToken')
external JSString _takeContactEmailToken();

String takeContactEmailToken() =>
    globalContext.has('amenmoaTakeContactEmailToken')
    ? _takeContactEmailToken().toDart
    : '';

@JS('amenmoaTrackSignupConfirmationRedirect')
external JSString _trackSignupConfirmationRedirect(JSString url);

String trackSignupConfirmationRedirect(String url) =>
    globalContext.has('amenmoaTrackSignupConfirmationRedirect')
    ? _trackSignupConfirmationRedirect(url.toJS).toDart
    : url;

void setWebUpdateGuard(bool Function(bool urgent)? guard) {
  globalContext['amenmoaCanUpdate'] = guard?.toJS;
}

@JS('amenmoaOfferSignupPassword')
external void _offerSignupPassword(JSString email, JSString password);

void offerSignupPassword(String email, String password) {
  if (globalContext.has('amenmoaOfferSignupPassword')) {
    _offerSignupPassword(email.toJS, password.toJS);
  }
}
