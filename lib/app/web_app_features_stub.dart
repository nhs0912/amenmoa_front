bool canInstallWebApp() => false;
void installWebApp() {}
String browserPushStatus() => 'unsupported';
Future<String> currentBrowserPush() async => '';
Future<String> subscribeBrowserPush(String key) async => '';
Future<void> stopBrowserPush() async {}

String webAppRelease() => '';

String webAppVersion() => '';

Future<String> checkWebAppRelease() async => '';

bool applyLatestWebAppRelease() => false;

bool isWebStartupPending() => false;
void finishWebStartup() {}

String takeContactEmailToken() => '';
