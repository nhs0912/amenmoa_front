import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'prayer_record.dart';

class PrayerTimerDraft {
  const PrayerTimerDraft({
    required this.entry,
    this.goalAt,
    this.goalSeconds,
    this.finished = false,
    this.roomId,
    this.session,
    this.accumulatedMilliseconds,
    this.runningSince,
    this.body = '',
  });

  factory PrayerTimerDraft.fromJson(Map<String, dynamic> json) =>
      PrayerTimerDraft(
        entry: PrayerEntry.fromJson(json['entry'] as Map<String, dynamic>),
        goalAt: DateTime.tryParse(json['goalAt'] as String? ?? ''),
        goalSeconds: json['goalSeconds'] as int?,
        roomId: json["roomId"] as String?,
        session: json["session"] as String?,
        finished: json['finished'] as bool? ?? false,
        accumulatedMilliseconds: json['accumulatedMilliseconds'] as int?,
        runningSince: DateTime.tryParse(json['runningSince'] as String? ?? ''),
        body: json['body'] as String? ?? '',
      );

  final PrayerEntry entry;
  final DateTime? goalAt;
  final int? goalSeconds;
  final bool finished;
  final String? roomId, session;
  final int? accumulatedMilliseconds;
  final DateTime? runningSince;
  final String body;

  bool canResumeAt(DateTime now) =>
      !finished &&
      accumulatedMilliseconds != null &&
      now.isBefore(readyAt) &&
      (goalAt == null || now.isBefore(goalAt!));

  // Keep resumable web drafts alive for long prayers even if the screen locks.
  DateTime get readyAt => finished
      ? entry.date
      : goalAt?.add(const Duration(seconds: 5)) ??
            entry.date.add(
              accumulatedMilliseconds == null
                  ? const Duration(seconds: 25)
                  : const Duration(hours: 12),
            );

  PrayerEntry get recoveredEntry {
    final end = goalAt;
    final seconds = goalSeconds;
    if (end == null || seconds == null) return entry;
    return PrayerEntry(
      entry.id,
      entry.title,
      seconds,
      end,
      entry.note,
      entry.kind,
      topicId: entry.topicId,
      topicAuthor: entry.topicAuthor,
      startedAt: entry.startedAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'entry': entry.toJson(),
    if (goalAt case final end?) 'goalAt': end.toUtc().toIso8601String(),
    'goalSeconds': ?goalSeconds,
    'finished': finished,
    'roomId': ?roomId,
    'session': ?session,
    'accumulatedMilliseconds': ?accumulatedMilliseconds,
    if (runningSince case final start?)
      'runningSince': start.toUtc().toIso8601String(),
    if (body.isNotEmpty) 'body': body,
  };
}

class PrayerTimerJournal {
  PrayerTimerJournal(String accountPrefix)
    : _prefix = '${accountPrefix}prayerTimer:';
  final String _prefix;
  Future<void> _writes = Future.value();

  Future<bool> write(PrayerTimerDraft draft) => _change(
    (preferences) => preferences.setString(
      '$_prefix${draft.entry.id}',
      jsonEncode(draft.toJson()),
    ),
  );

  Future<bool> remove(String id) =>
      _change((preferences) => preferences.remove('$_prefix$id'));

  Future<bool> _change(Future<bool> Function(SharedPreferences) change) {
    final next = _writes.then((_) async {
      try {
        return await change(await SharedPreferences.getInstance());
      } on Object {
        return false;
      }
    });
    _writes = next.then<void>((_) {});
    return next;
  }

  Future<List<PrayerTimerDraft>> load() async {
    await _writes;
    final preferences = await SharedPreferences.getInstance();
    await preferences.reload();
    final drafts = <PrayerTimerDraft>[];
    for (final key in preferences.getKeys().where(
      (key) => key.startsWith(_prefix),
    )) {
      try {
        final json =
            jsonDecode(preferences.getString(key)!) as Map<String, dynamic>;
        final draft = PrayerTimerDraft.fromJson(json);
        if (key == '$_prefix${draft.entry.id}') drafts.add(draft);
      } on Object {
        // A damaged draft should not prevent other records from recovering.
      }
    }
    return drafts;
  }
}
