import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum PrayerTimerMode { countUp, countDown }

const prayerTimerGoals = [5, 10, 15, 20, 30, 45, 60];
const defaultPrayerTimerGoal = 10;

/// Calculates elapsed time even when the browser or app stops delivering ticks.
class PrayerTimerClock {
  PrayerTimerClock({this.goal, DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final Duration? goal;
  final DateTime Function() _now;
  DateTime? _startedAt;
  Duration _accumulated = Duration.zero;

  DateTime get now => _now();
  bool get running => _startedAt != null && !goalReached;
  bool get goalReached => goal != null && elapsedAt(now) >= goal!;
  Duration get elapsed => elapsedAt(now);

  Duration elapsedAt(DateTime time) {
    final start = _startedAt;
    final active = start == null ? Duration.zero : time.difference(start);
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

  void resume() {
    if (!goalReached) _startedAt ??= now;
  }

  void pause() {
    _accumulated = elapsed;
    _startedAt = null;
  }
}

/// Lifecycle updates only. ActivityKit renders the running clock itself.
class PrayerLiveActivity {
  PrayerLiveActivity(this.id);

  final String id;
  Future<void> _pending = Future<void>.value();
  bool _ended = false;
  static const _channel = MethodChannel('com.amenmoa/prayer_activity');

  static bool get supportsPlatform =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  void update(PrayerTimerClock clock) {
    if (_ended || !supportsPlatform) return;
    final sampledAt = clock.now;
    final elapsed = clock.elapsedAt(sampledAt);
    final goal = clock.goal;
    _send('update', {
      'sessionId': id,
      'title': '기도 타이머',
      'elapsedSeconds': elapsed.inSeconds,
      'durationSeconds': goal?.inSeconds ?? 0,
      'running': clock.running,
      'countDown': goal != null,
      'sampledAtMillis': sampledAt.millisecondsSinceEpoch,
    });
  }

  void end() {
    if (_ended || !supportsPlatform) return;
    _ended = true;
    _send('end', {'sessionId': id});
  }

  void _send(String method, Map<String, Object> arguments) {
    _pending = _pending.then((_) async {
      try {
        await _channel.invokeMethod<bool>(method, arguments);
      } on MissingPluginException {
        // The timer is still usable on a build without the iOS extension.
      } on PlatformException {
        // A disabled or unavailable Live Activity must not interrupt prayer.
      }
    });
  }
}
