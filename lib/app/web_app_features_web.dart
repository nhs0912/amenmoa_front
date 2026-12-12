import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('amenmoaInstallAvailable')
external JSBoolean _canInstall();
@JS('amenmoaInstallApp')
external void _install();
@JS('amenmoaPushStatus')
external JSString _status();
@JS('amenmoaCurrentPush')
external JSPromise<JSString> _current();
@JS('amenmoaSubscribePush')
external JSPromise<JSString> _subscribe(JSString key);
@JS('amenmoaDisablePush')
external JSPromise<JSAny?> _stop();

bool canInstallWebApp() =>
    globalContext.has('amenmoaInstallAvailable') && _canInstall().toDart;
void installWebApp() => _install();
String browserPushStatus() =>
    globalContext.has('amenmoaPushStatus') ? _status().toDart : 'unsupported';
Future<String> currentBrowserPush() async => (await _current().toDart).toDart;
Future<String> subscribeBrowserPush(String key) async =>
    (await _subscribe(key.toJS).toDart).toDart;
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
