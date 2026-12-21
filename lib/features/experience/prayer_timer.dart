import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum PrayerTimerMode { countUp, countDown }

const prayerTimerGoals = [5, 10, 15, 20, 30, 45, 60];
const defaultPrayerTimerGoal = 10;
const prayerTimerTextScales = [0.85, 1.0, 1.15, 1.3, 1.5, 1.75];
const defaultPrayerTimerTextScale = 1.0;

double normalizePrayerTimerTextScale(double? value) {
  if (value == null || value.isNaN || value.isInfinite) {
    return defaultPrayerTimerTextScale;
  }
  var closest = prayerTimerTextScales.first;
  var bestDiff = (value - closest).abs();
  for (final step in prayerTimerTextScales.skip(1)) {
    final diff = (value - step).abs();
    if (diff < bestDiff) {
      closest = step;
      bestDiff = diff;
    }
  }
  return closest;
}

/// Calculates elapsed time even when the browser or app stops delivering ticks.
class PrayerTimerClock {
  PrayerTimerClock({
    this._goal,
    this._idleLimit,
    DateTime Function()? now,
    Duration? accumulated,
    DateTime? runningSince,
  }) : _now = now ?? DateTime.now,
       _accumulated = accumulated ?? Duration.zero,
       _startedAt = runningSince;

  Duration? _goal;
  Duration? _idleLimit;
  Duration? get goal => _goal;
  Duration? get idleLimit => _idleLimit;
  final DateTime Function() _now;
  DateTime? _startedAt;
  Duration _accumulated;

  DateTime? get runningSince => _startedAt;
  Duration get accumulated => _accumulated;

  DateTime get now => _now();
  bool get running => _startedAt != null && !goalReached && !needsConfirmation;
  bool get goalReached => goal != null && elapsedAt(now) >= goal!;
  bool get needsConfirmation {
    final start = _startedAt;
    final limit = idleLimit;
    return start != null && limit != null && now.difference(start) >= limit;
  }

  Duration get elapsed => elapsedAt(now);

  DateTime? get goalDeadline {
    final target = goal;
    final start = _startedAt;
    return target == null || start == null
        ? null
        : start.add(target - _accumulated);
  }

  Duration elapsedAt(DateTime time) {
    final start = _startedAt;
    final interval = start == null ? Duration.zero : time.difference(start);
    final active = idleLimit != null && interval > idleLimit!
        ? idleLimit!
        : interval;
    final total = _accumulated + (active.isNegative ? Duration.zero : active);
    final limit = goal;
    return limit != null && total > limit ? limit : total;
  }

  int get displaySeconds {
    final time = elapsed;
    final limit = goal;
    if (limit == null) return time.inSeconds;
    // Round up the remaining fraction so a full minute starts at 01:00.
    return ((limit - time).inMilliseconds + 999) ~/ 1000;
  }

  /// Changes the countdown without adding to or resetting actual prayer time.
  void changeGoal(Duration? goal, {required Duration? idleLimit}) {
    final sampledAt = now;
    final elapsed = elapsedAt(sampledAt);
    final wasRunning = _startedAt != null && !goalReached && !needsConfirmation;
    _accumulated = elapsed;
    _goal = goal == null || goal >= elapsed ? goal : elapsed;
    _idleLimit = idleLimit;
    _startedAt = wasRunning ? sampledAt : null;
  }

  void resume() {
    if (needsConfirmation) pause();
    if (!goalReached) _startedAt ??= now;
  }

  void pause() {
    _accumulated = elapsed;
    _startedAt = null;
  }
}

/// Lifecycle updates only. ActivityKit renders the running clock itself.
class PrayerLiveActivity {
  PrayerLiveActivity(this.id, {this.topicTitle, this.liveUpdates = true});

  final bool liveUpdates;

  final String Function()? topicTitle;

  final String id;
  Future<void> _pending = Future<void>.value();
  bool _ended = false;
  Timer? _retry;
  static const _channel = MethodChannel('com.amenmoa/prayer_activity');

  static bool get supportsPlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);

  static bool get enabledByDefault => supportsPlatform;

  static bool get supportsActions =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  void openSettings() {
    if (!_ended && supportsActions) _send('openSettings', {}, null);
  }

  void listen(void Function(String action) callback) {
    if (!supportsActions) return;
    _channel.setMethodCallHandler((call) async {
      if (call.arguments == id) callback(call.method);
    });
  }

  void update(PrayerTimerClock clock, {bool retry = true}) {
    if (_ended || !supportsPlatform) return;
    _retry?.cancel();
    final sampledAt = clock.now;
    final elapsed = clock.elapsedAt(sampledAt);
    final goal = clock.goal;
    final arguments = <String, Object>{
      'sessionId': id,
      if (supportsActions) 'liveUpdates': liveUpdates,
      'title': supportsActions ? topicTitle?.call() ?? '기도 타이머' : '기도 타이머',
      'elapsedSeconds': elapsed.inSeconds,
      'durationSeconds': goal?.inSeconds ?? 0,
      'running': clock.running,
      'countDown': goal != null,
      'sampledAtMillis': sampledAt.millisecondsSinceEpoch,
      if (supportsActions && clock.running && clock.idleLimit != null)
        'idleSeconds': clock.idleLimit!.inSeconds,
    };
    _send('update', arguments, retry ? clock : null);
  }

  void end() {
    if (_ended || !supportsPlatform) return;
    _ended = true;
    _retry?.cancel();
    if (supportsActions) _channel.setMethodCallHandler(null);
    _send('end', {'sessionId': id}, null);
  }

  void _send(
    String method,
    Map<String, Object> arguments,
    PrayerTimerClock? retryClock,
  ) {
    _pending = _pending.then((_) async {
      try {
        final shown = await _channel.invokeMethod<bool>(method, arguments);
        _retry?.cancel();
        if (shown == false && retryClock != null && !_ended) {
          _retry = Timer(const Duration(seconds: 1), () {
            update(retryClock, retry: false);
          });
        }
      } on MissingPluginException {
        // The timer is still usable on a build without the iOS extension.
      } on PlatformException {
        // A disabled or unavailable Live Activity must not interrupt prayer.
      }
    });
  }
}
