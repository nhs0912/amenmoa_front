Uri? takePasswordResetUrl() => null;

void setBrowserAppLanguage(String language) {}

bool canInstallWebApp() => false;
void installWebApp() {}
String browserPushStatus() => 'unsupported';
Future<String> currentBrowserPush(String key) async => '';
Future<({String endpoint, String? error})> subscribeBrowserPush(
  String key,
) async => (endpoint: '', error: 'worker');
Future<Map<String, String>> browserPushDetails() async => const {};
Future<void> stopBrowserPush() async {}

String webAppRelease() => '';

String webAppVersion() => '';

Future<String> checkWebAppRelease() async => '';

bool webAppReleaseRequired() => false;

bool applyLatestWebAppRelease() => false;

bool isWebStartupPending() => false;
void finishWebStartup() {}

String takeContactEmailToken() => '';

String trackSignupConfirmationRedirect(String url) => url;

void setWebUpdateGuard(bool Function(bool urgent)? guard) {}

void offerSignupPassword(String email, String password) {}
