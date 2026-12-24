import 'dart:js_interop';

import 'package:web/web.dart' as web;

String? discoveryIntent() {
  try {
    return web.window.sessionStorage.getItem('amenmoa.discovery');
  } on Object {
    return null;
  }
}

void clearDiscovery() {
  try {
    web.window.sessionStorage.removeItem('amenmoa.discovery');
  } on Object {
    return;
  }
}

Future<bool> shareLink(String url, String channel) async {
  final browser = web.window;
  try {
    if (channel == 'whatsapp') {
      browser.open(
        'https://wa.me/?text=${Uri.encodeComponent(url)}',
        '_blank',
        'noopener,noreferrer',
      );
    } else if (channel == 'copy') {
      await browser.navigator.clipboard.writeText(url).toDart;
    } else {
      await browser.navigator.share(web.ShareData(url: url)).toDart;
    }
  } on Object {
    return false;
  }
  try {
    await browser
        .fetch(
          '/api/v1/discovery/event'.toJS,
          web.RequestInit(
            method: 'POST',
            body: 'invite_shared'.toJS,
            referrerPolicy: 'no-referrer',
            keepalive: true,
          ),
        )
        .toDart;
  } on Object {
    /* Sharing succeeds even when metrics are unavailable. */
  }
  return true;
}
