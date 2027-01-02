import 'dart:async';

import 'package:flutter/services.dart';

/// FCM registration tokens on both platforms. APNs credentials stay in Firebase.
/// Native adapters publish events only after the user grants notification access.
abstract interface class MobilePushSource {
  Future<String?> currentToken();
  Stream<MobilePushEvent> get events;
}

enum MobilePushEvent { received, tokenChanged, disabled }

class PlatformMobilePush implements MobilePushSource {
  PlatformMobilePush._() {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'message':
          _events.add(MobilePushEvent.received);
        case 'tokenChanged':
          _events.add(MobilePushEvent.tokenChanged);
        case 'disabled':
          _events.add(MobilePushEvent.disabled);
      }
    });
  }

  static final instance = PlatformMobilePush._();
  static const _channel = MethodChannel('com.amenmoa/mobile-push');
  final _events = StreamController<MobilePushEvent>.broadcast();

  @override
  Stream<MobilePushEvent> get events => _events.stream;

  @override
  Future<String?> currentToken() async {
    try {
      return await _channel.invokeMethod<String>('currentToken');
    } on MissingPluginException {
      // Builds without Firebase still refresh on foreground entry.
      return null;
    }
  }
}
