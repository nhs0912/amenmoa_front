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
    if (channel == 'line') {
      browser.open(
        'https://line.me/R/share?text=${Uri.encodeComponent(url)}',
        '_blank',
        'noopener,noreferrer',
      );
    } else if (channel == 'whatsapp') {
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
  if (!url.startsWith('https://www.amenmoa.com/invite/')) return true;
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

const _visitor = 'amenmoa.growth.visitor';
const _pending = 'amenmoa.growth.pending';

Future<void> recordGuestVisit() async {
  try {
    final browser = web.window;
    final storage = browser.localStorage;
    final id = storage.getItem(_visitor) ?? browser.crypto.randomUUID();
    storage.setItem(_visitor, id);
    storage.setItem(_pending, id);
    await browser
        .fetch(
          '/api/v1/discovery/event'.toJS,
          web.RequestInit(
            method: 'POST',
            credentials: 'omit',
            body: 'visit:$id'.toJS,
            referrerPolicy: 'no-referrer',
            keepalive: true,
          ),
        )
        .toDart;
  } on Object {
    // Storage and analytics must never block signing in.
  }
}

String? pendingGrowthVisit() {
  try {
    return web.window.localStorage.getItem(_pending);
  } on Object {
    return null;
  }
}

void clearGrowthVisit() {
  try {
    web.window.localStorage.removeItem(_pending);
  } on Object {
    return;
  }
}
