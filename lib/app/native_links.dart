import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';

enum LinkKind { invite, prayer }

typedef NativeLink = ({LinkKind kind, String token});

NativeLink? parseNativeLink(Uri uri) {
  if (uri.scheme != 'https' || uri.userInfo.isNotEmpty || uri.port != 443) {
    return null;
  }
  final www = uri.host == 'www.amenmoa.com';
  if (!www && uri.host != 'app.amenmoa.com') return null;
  final invite = RegExp(r'^/invite/([A-Za-z0-9_-]{43})$').firstMatch(uri.path);
  if (invite != null) return (kind: LinkKind.invite, token: invite[1]!);
  final prayer = RegExp(r'^/pray/([A-F0-9]{32})$').firstMatch(uri.path);
  if (www && prayer != null) return (kind: LinkKind.prayer, token: prayer[1]!);
  return null;
}

// Retain only the latest destination in memory while sign-in or onboarding runs.
final pendingLink = ValueNotifier<NativeLink?>(null);

Future<void> startNativeLinks() async {
  if (kIsWeb ||
      !{
        TargetPlatform.android,
        TargetPlatform.iOS,
      }.contains(defaultTargetPlatform)) {
    return;
  }
  final links = AppLinks();
  // Supabase may already have received the initial event on the shared stream.
  // Subscribe before reading it so a newer link cannot be overwritten.
  void receive(Uri uri) {
    final link = parseNativeLink(uri);
    if (link != null) pendingLink.value = link;
  }

  links.uriLinkStream.listen(receive, onError: (Object _) {});
  try {
    final initial = await links.getInitialLink();
    if (initial != null && pendingLink.value == null) receive(initial);
  } on Exception {
    // A platform channel failure must not prevent the app from starting.
  }
}
