import 'package:flutter/services.dart';

String? discoveryIntent() => null;
void clearDiscovery() {}
Future<bool> shareLink(String url, String channel) async {
  try {
    return await const MethodChannel('com.amenmoa/share')
            .invokeMethod<bool>('shareLink', url) ??
        false;
  } on MissingPluginException {
    return false;
  } on PlatformException {
    return false;
  }
}

Future<void> recordGuestVisit() async {}
String? pendingGrowthVisit() => null;
void clearGrowthVisit() {}
