import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart' show kIsWeb, mapEquals;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'feedback_button.dart';
import '../prayer_feed/world_prayers.dart';
import '../auth/domain/session_repository.dart';
import '../auth/presentation/device_page.dart';
import '../prayer_feed/member_safety.dart';
import '../../app/localization/app_language.dart';
import '../../app/app_version_setting.dart';
import '../../app/theme/app_theme.dart';
import '../../app/web_app_features.dart';
import '../../shared/widgets/content_frame.dart';
import '../../shared/widgets/prayer_text_scale.dart';
import '../prayer_feed/feed_member_page.dart';
import '../prayer_feed/notification_preferences_setting.dart';
import '../prayer_feed/prayer_feed.dart';
import '../prayer_feed/prayer_activity_page.dart';
import '../prayer_feed/topic_composer_page.dart';
import '../prayer_feed/prayer_rooms.dart';
import '../prayer_feed/profile_search_privacy.dart';
import '../prayer_feed/web_push_setting.dart';
import '../prayer_topics/data/prayer_topic_repository.dart';

import 'prayer_page_color.dart';
import 'prayer_record.dart';
import 'prayer_timer.dart';
import 'prayer_timer_journal.dart';
import 'prayer_timer_session.dart';
import 'prayer_timer_topic.dart';

export 'prayer_record.dart';

const forest = Color(0xFF163F34);
const sage = Color(0xFFE8EEDC);

void openPage(BuildContext context, Widget child) {
  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => child));
}

void openTopicPrayer(
  BuildContext context,
  PrayerStore store,
  FeedTopic topic, {
  VoidCallback? onSaved,
  PrayerFeedRepository? repository,
  FeedGroup? group,
  ValueChanged<FeedTopic>? onPublished,
}) => openPage(
  context,
  SetupPage(
    store: store,
    initialTitle: topic.title,
    body: topic.body,
    kind: topic.groupName == null ? '개인 기도' : '모임 기도',
    topicId: topic.id,
    topicAuthor: topic.author,
    onSaved: onSaved,
    repository: repository,
    group: group,
    onPublished: onPublished,
  ),
);

typedef BasketTopic = ({String id, String title, String body, String author});

const _localBasketPrefix = 'local:';

String? _feedTopicId(BasketTopic topic) =>
    topic.id.startsWith(_localBasketPrefix) ? null : topic.id;

const dailyPrayerGoals = [0, 5, 10, 15, 20, 30, 45, 60, 90];

enum PrayerDayBasis {
  device('기기 현지 시간'),
  korea('한국 시간 (서울)');

  const PrayerDayBasis(this.label);
  final String label;

  DateTime dateTime(DateTime value) => switch (this) {
    device => value.toLocal(),
    korea => value.toUtc().add(const Duration(hours: 9)),
  };
}

class PrayerStore extends ChangeNotifier {
  PrayerStore({
    String? userId,
    PrayerRecordRepository? recordRepository,
    this.onDailyGoalChanged,
    this.readGoal,
    this.onOffsetChanged,
    this.onGoalHistoryLoaded,
  }) : assert(recordRepository == null || userId != null),
       _recordRepository = recordRepository,
       _prefix = userId == null ? '' : 'account:$userId:',
       name = userId == null ? '서윤' : '나';
  final String _prefix;
  final Future<void> Function(int minutes, int offsetMinutes)?
  onDailyGoalChanged;
  final Future<void> Function(Map<String, int> history)? onGoalHistoryLoaded;
  final Future<({int minutes, Map<String, int> history})> Function()? readGoal;
  final Future<void> Function(int, int)? onOffsetChanged;
  int _goalRevision = 0;
  bool _unsavedGoal = false;

  Future<void> refreshGoal() async {
    final read = readGoal;
    if (read == null || !loaded || _disposed) return;
    if (_unsavedGoal) {
      await _activityGoalWrites;
      if (_disposed) return;
      if (_unsavedGoal) return syncActivityGoal();
    }
    final revision = ++_goalRevision;
    try {
      final remote = await read();
      if (_disposed ||
          revision != _goalRevision ||
          !dailyPrayerGoals.contains(remote.minutes)) {
        return;
      }
      final history = {
        for (final e in remote.history.entries)
          _goalDayKey(DateTime.parse(e.key)): e.value,
      };
      if (dailyPrayerGoalMinutes == remote.minutes &&
          mapEquals(history, _dailyGoalHistory)) {
        return;
      }
      dailyPrayerGoalMinutes = remote.minutes;
      _dailyGoalHistory
        ..clear()
        ..addAll(history);
      await save();
    } on Exception {
      // Keep the account's cached goal while offline.
    }
  }

  Future<void> _activityGoalWrites = Future<void>.value();

  int get activityOffsetMinutes => prayerDayBasis == PrayerDayBasis.korea
      ? 540
      : DateTime.now().timeZoneOffset.inMinutes;

  Future<void> syncActivityGoal({bool offsetOnly = false}) {
    final write = offsetOnly ? onOffsetChanged : onDailyGoalChanged;
    if (write == null) return Future<void>.value();
    if (!offsetOnly) {
      _goalRevision++;
      _unsavedGoal = true;
    }
    final revision = _goalRevision;
    final minutes = dailyPrayerGoalMinutes;
    final offset = activityOffsetMinutes;
    return _activityGoalWrites = _activityGoalWrites.then((_) async {
      try {
        if (_disposed) return;
        await write(minutes, offset);
        if (!offsetOnly && revision == _goalRevision) _unsavedGoal = false;
      } on Exception {
        if (_disposed) return;
        error = '기도 목표 알림 설정을 동기화하지 못했어요. 설정에서 다시 저장해 주세요.';
        _notify();
      }
    });
  }

  final PrayerRecordRepository? _recordRepository;
  bool _disposed = false;
  late final _timerJournal = PrayerTimerJournal(_prefix);
  final _activeTimers = <String>{};
  Timer? _timerRecovery;
  bool _recoveringTimers = false;

  void beginTimer(String id) => _activeTimers.add(id);

  Future<bool> checkpointTimer(PrayerTimerDraft draft) =>
      _timerJournal.write(draft);

  Future<void> clearTimer(String id) async {
    await _timerJournal.remove(id);
    _activeTimers.remove(id);
  }

  void releaseTimer(String id) {
    _activeTimers.remove(id);
    if (loaded) unawaited(recoverTimers());
  }

  Future<void> recoverTimers() async {
    if (_disposed || _recoveringTimers) return;
    _recoveringTimers = true;
    _timerRecovery?.cancel();
    Duration? retryIn;
    void retryAfter(Duration delay) {
      final current = retryIn;
      if (current == null || delay < current) retryIn = delay;
    }

    try {
      final drafts = await _timerJournal.load();
      for (final draft in drafts) {
        if (_disposed) return;
        if (_activeTimers.contains(draft.entry.id)) continue;
        final wait = draft.readyAt.difference(DateTime.now());
        if (wait > Duration.zero) {
          retryAfter(wait);
          continue;
        }
        final entry = draft.recoveredEntry;
        if (entry.seconds == 0 && !draft.finished) {
          await _timerJournal.remove(entry.id);
          continue;
        }
        if (await add(entry)) {
          await _timerJournal.remove(entry.id);
        } else {
          retryAfter(const Duration(seconds: 30));
        }
      }
    } on Object {
      // The next visit can retry a temporarily unavailable device store.
    } finally {
      _recoveringTimers = false;
      if (!_disposed && retryIn != null) {
        _timerRecovery = Timer(retryIn!, () => unawaited(recoverTimers()));
      }
    }
  }

  String _key(String name) => '$_prefix$name';
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timerRecovery?.cancel();
    super.dispose();
  }

  List<PrayerEntry> entries = [];
  List<String> groups = ['새봄 셀', '가족 기도방', '우리 교회'];
  final prayerBasket = <String, BasketTopic>{};
  List<String> topics = ['하루를 시작하는 감사', '가족의 평안', '이웃의 회복을 위해'];
  List<String> schedules = [];
  String name;
  double textScale = 1;
  bool reminders = true;
  Set<String>? _collapsedMemberIds;
  bool _loadedCollapse = false;

  Future<Set<String>?> collapsedMemberIds() async {
    if (!_loadedCollapse) {
      try {
        final prefs = await SharedPreferences.getInstance();
        if (!_loadedCollapse) {
          _collapsedMemberIds = prefs
              .getStringList(_key('collapsedMemberIds'))
              ?.toSet();
          _loadedCollapse = true;
        }
      } on Object {
        // The feed also works without device storage.
      }
    }
    return _collapsedMemberIds;
  }

  Future<void> rememberCollapsedMembers(Set<String>? ids) async {
    _loadedCollapse = true;
    _collapsedMemberIds = ids;
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = _key('collapsedMemberIds');
      if (ids == null) {
        await prefs.remove(key);
      } else {
        await prefs.setStringList(key, ids.toList());
      }
    } on Object {
      // Keep the in-memory preference for this session.
    }
  }

  FeedNameDisplay feedNameDisplay = FeedNameDisplay.userName;
  PrayerTimerMode prayerTimerMode = PrayerTimerMode.countUp;
  int prayerTimerGoalMinutes = defaultPrayerTimerGoal;
  bool prayerTimerUsesCustomGoal = false;
  double prayerTimerTitleScale = defaultPrayerTimerTextScale;
  double prayerTimerBodyScale = defaultPrayerTimerTextScale;
  bool androidLiveUpdates = true;
  bool prayerLiveActivity = PrayerLiveActivity.enabledByDefault;
  PrayerDayBasis prayerDayBasis = PrayerDayBasis.device;
  String currentRegion = '';
  int dailyPrayerGoalMinutes = 0;
  final _dailyGoalHistory = <String, int>{};

  static String _goalDayKey(DateTime day) =>
      DateTime.utc(day.year, day.month, day.day).toIso8601String();

  int dailyGoalForDate(DateTime day) {
    final key = _goalDayKey(day);
    String? latest;
    for (final start in _dailyGoalHistory.keys) {
      if (start.compareTo(key) <= 0 &&
          (latest == null || start.compareTo(latest) > 0)) {
        latest = start;
      }
    }
    return _dailyGoalHistory[latest] ?? 0;
  }

  Future<void> setDailyPrayerGoal(int minutes) {
    dailyPrayerGoalMinutes = minutes;
    _dailyGoalHistory[_goalDayKey(prayerDate(DateTime.now()))] = minutes;
    return Future.wait([save(), syncActivityGoal()]);
  }

  bool loaded = false;
  String? error;
  String? recordError;
  bool _refreshingRecords = false;
  bool get recordsLoading =>
      _recordRepository != null && (!loaded || _refreshingRecords);
  final _pendingRecords = <String, PrayerEntry>{};
  Future<void> _writes = Future<void>.value();
  Future<void> _recordOperations = Future<void>.value();

  List<PrayerEntry> _readDeviceEntries(SharedPreferences preferences) =>
      (jsonDecode(preferences.getString(_key('entries')) ?? '[]') as List)
          .map((row) => PrayerEntry.fromJson(row as Map<String, dynamic>))
          .toList();

  Future<void> load({void Function(PrayerTimerDraft)? onResumeTimer}) async {
    try {
      final p = await SharedPreferences.getInstance();
      if (_recordRepository == null) entries = _readDeviceEntries(p);
      groups = p.getStringList(_key('groups')) ?? groups;
      topics = p.getStringList(_key('topics')) ?? topics;
      for (final raw in p.getStringList(_key('prayerBasket')) ?? <String>[]) {
        final row = jsonDecode(raw) as Map<String, dynamic>;
        final id = row['id'] as String;
        prayerBasket[id] = (
          id: id,
          title: row['title'] as String,
          body: row['body'] as String,
          author: row['author'] as String,
        );
      }
      schedules = p.getStringList(_key('schedules')) ?? schedules;
      name = p.getString(_key('name')) ?? name;
      textScale = p.getDouble(_key('textScale')) ?? 1;
      reminders = p.getBool(_key('reminders')) ?? true;
      feedNameDisplay = switch (p.getString(_key('feedNameDisplay'))) {
        'name' => FeedNameDisplay.name,
        'both' => FeedNameDisplay.both,
        _ => FeedNameDisplay.userName,
      };
      prayerTimerMode = p.getBool(_key('prayerTimerCountDown')) == true
          ? PrayerTimerMode.countDown
          : PrayerTimerMode.countUp;
      final goal = p.getInt(_key('prayerTimerGoalMinutes'));
      prayerTimerGoalMinutes = goal != null && goal >= 1 && goal <= 180
          ? goal
          : defaultPrayerTimerGoal;
      prayerTimerUsesCustomGoal =
          (p.getBool(_key('prayerTimerUsesCustomGoal')) ?? false) ||
          !prayerTimerGoals.contains(prayerTimerGoalMinutes);
      prayerTimerTitleScale = normalizePrayerTimerTextScale(
        p.getDouble(_key('prayerTimerTitleScale')),
      );
      prayerTimerBodyScale = normalizePrayerTimerTextScale(
        p.getDouble(_key('prayerTimerBodyScale')),
      );
      androidLiveUpdates = p.getBool(_key('androidLiveUpdates')) ?? true;
      prayerLiveActivity =
          p.getBool(_key('prayerLiveActivity')) ??
          PrayerLiveActivity.enabledByDefault;
      prayerDayBasis =
          p.getString(_key('prayerDayBasis')) == PrayerDayBasis.korea.name
          ? PrayerDayBasis.korea
          : PrayerDayBasis.device;
      currentRegion = p.getString(_key('currentRegion')) ?? '';
      final dailyGoal = p.getInt(_key('dailyPrayerGoalMinutes'));
      dailyPrayerGoalMinutes = dailyPrayerGoals.contains(dailyGoal)
          ? dailyGoal!
          : 0;
      final historyKey = _key('dailyPrayerGoalHistory');
      final rawHistory = p.getString(historyKey);
      if (rawHistory != null) {
        final history = jsonDecode(rawHistory) as Map<String, dynamic>;
        for (final entry in history.entries) {
          if (entry.value is int && dailyPrayerGoals.contains(entry.value)) {
            _dailyGoalHistory[entry.key] = entry.value as int;
          }
        }
      } else if (dailyPrayerGoalMinutes > 0) {
        _dailyGoalHistory[_goalDayKey(prayerDate(DateTime.now()))] =
            dailyPrayerGoalMinutes;
        await p.setString(historyKey, jsonEncode(_dailyGoalHistory));
      }
    } catch (_) {
      error = '저장한 정보를 불러오지 못했어요. 다시 실행해 주세요.';
    }
    if (onResumeTimer != null && (browserPrayerTimerId != null || kIsWeb)) {
      try {
        final drafts = await _timerJournal.load();
        final now = DateTime.now();
        final id = browserPrayerTimerId;
        final resumable = drafts.where((draft) => draft.canResumeAt(now));
        PrayerTimerDraft? draft = id == null
            ? null
            : resumable.where((item) => item.entry.id == id).firstOrNull;
        if (draft == null && kIsWeb && resumable.isNotEmpty) {
          draft = resumable.reduce(
            (a, b) => a.entry.date.isAfter(b.entry.date) ? a : b,
          );
        }
        if (!_disposed && draft != null) {
          browserPrayerTimerId = draft.entry.id;
          onResumeTimer(draft);
        } else if (!_disposed && id != null) {
          browserPrayerTimerId = null;
        }
      } on Object {
        // The next launch can retry a temporarily unavailable device store.
      }
    }
    loaded = true;
    _notify();
    unawaited(_loadGoals());
    await refreshRecords();
    await recoverTimers();
  }

  Future<void> _loadGoals() async {
    if (_dailyGoalHistory.isNotEmpty && onGoalHistoryLoaded != null) {
      try {
        await onGoalHistoryLoaded!({
          for (final entry in _dailyGoalHistory.entries)
            entry.key.split('T').first: entry.value,
        });
      } on Exception {
        // The current account goal can still be read if history import fails.
      }
    }
    await refreshGoal();
  }

  Future<void> save() {
    final snapshot = _recordRepository == null
        ? jsonEncode(entries.map((v) => v.toJson()).toList())
        : null;
    final savedGroups = List<String>.of(groups);
    final savedTopics = List<String>.of(topics);
    final savedBasket = [
      for (final topic in prayerBasket.values)
        jsonEncode({
          'id': topic.id,
          'title': topic.title,
          'body': topic.body,
          'author': topic.author,
        }),
    ];
    final savedSchedules = List<String>.of(schedules);
    final savedName = name;
    final savedScale = textScale;
    final savedReminders = reminders;
    final savedFeedNameDisplay = feedNameDisplay;
    final savedTimerMode = prayerTimerMode;
    final savedTimerGoal = prayerTimerGoalMinutes;
    final savedCustomGoal = prayerTimerUsesCustomGoal;
    final savedTimerTitleScale = normalizePrayerTimerTextScale(
      prayerTimerTitleScale,
    );
    final savedTimerBodyScale = normalizePrayerTimerTextScale(
      prayerTimerBodyScale,
    );
    final savedLiveUpdates = androidLiveUpdates;
    final savedLiveActivity = prayerLiveActivity;
    final savedDayBasis = prayerDayBasis;
    final savedRegion = currentRegion;
    final savedDailyGoal = dailyPrayerGoalMinutes;
    final savedGoalHistory = jsonEncode(_dailyGoalHistory);
    _writes = _writes.then((_) async {
      try {
        final p = await SharedPreferences.getInstance();
        final results = await Future.wait([
          if (snapshot != null) p.setString(_key('entries'), snapshot),
          p.setStringList(_key('groups'), savedGroups),
          p.setStringList(_key('topics'), savedTopics),
          p.setStringList(_key('prayerBasket'), savedBasket),
          p.setStringList(_key('schedules'), savedSchedules),
          p.setString(_key('name'), savedName),
          p.setDouble(_key('textScale'), savedScale),
          p.setBool(_key('reminders'), savedReminders),
          p.setString(_key('feedNameDisplay'), savedFeedNameDisplay.name),
          p.setBool(
            _key('prayerTimerCountDown'),
            savedTimerMode == PrayerTimerMode.countDown,
          ),
          p.setInt(_key('prayerTimerGoalMinutes'), savedTimerGoal),
          p.setBool(_key('prayerTimerUsesCustomGoal'), savedCustomGoal),
          p.setDouble(_key('prayerTimerTitleScale'), savedTimerTitleScale),
          p.setDouble(_key('prayerTimerBodyScale'), savedTimerBodyScale),
          p.setBool(_key('androidLiveUpdates'), savedLiveUpdates),
          p.setBool(_key('prayerLiveActivity'), savedLiveActivity),
          p.setString(_key('prayerDayBasis'), savedDayBasis.name),
          p.setString(_key('currentRegion'), savedRegion),
          p.setInt(_key('dailyPrayerGoalMinutes'), savedDailyGoal),
          p.setString(_key('dailyPrayerGoalHistory'), savedGoalHistory),
        ]);
        error = results.every((v) => v)
            ? null
            : '기기에 저장하지 못했어요. 저장 공간을 확인해 주세요.';
      } catch (_) {
        error = '기기에 저장하지 못했어요. 저장 공간을 확인해 주세요.';
      }
      _notify();
    });
    _notify();
    return _writes;
  }

  DateTime prayerDate(DateTime value) => prayerDayBasis.dateTime(value);
  int get todaySeconds => secondsOn(DateTime.now());

  int secondsOn(DateTime instant) {
    final day = prayerDate(instant);
    return entries
        .where((entry) => sameDay(prayerDate(entry.date), day))
        .fold(0, (total, entry) => total + entry.seconds);
  }

  int get totalSeconds => entries.fold(0, (a, e) => a + e.seconds);

  Future<void> refreshRecords() async {
    if (_recordRepository == null || _refreshingRecords || _disposed) return;
    _refreshingRecords = true;
    _notify();
    await _updateRecords((repository) async {
      entries = await repository.load();
      final p = await SharedPreferences.getInstance();
      final legacy = _readDeviceEntries(p);
      final pending = _pendingRecords.values.toList();
      for (final entry in pending) {
        await _uploadRecord(repository, entry);
        _pendingRecords.remove(entry.id);
      }
      if (legacy.isNotEmpty) {
        await repository.importEntries(legacy);
        await p.remove(_key('entries'));
      }
      if (legacy.isNotEmpty || pending.isNotEmpty) {
        entries = await repository.load();
      }
    });
    _refreshingRecords = false;
    _notify();
  }

  Future<bool> _updateRecords(
    Future<void> Function(PrayerRecordRepository) update,
  ) {
    final next = _recordOperations.then((_) async {
      if (_disposed) return false;
      try {
        await update(_recordRepository!);
        recordError = null;
        return true;
      } on PrayerRecordFailure catch (failure) {
        recordError = failure.message;
      } catch (_) {
        recordError = '기도 기록을 동기화하지 못했어요. 다시 시도해 주세요.';
      } finally {
        _notify();
      }
      return false;
    });
    _recordOperations = next.then<void>((_) {});
    return next;
  }

  Future<void> _uploadRecord(
    PrayerRecordRepository repository,
    PrayerEntry entry,
  ) async {
    try {
      await repository.create(entry);
    } on PrayerRecordFailure catch (error) {
      if (entry.topicId == null || error.statusCode != 404) rethrow;
      await repository.create(
        PrayerEntry(
          entry.id,
          entry.title,
          entry.seconds,
          entry.date,
          entry.note,
          entry.kind,
          startedAt: entry.startedAt,
        ),
      );
    }
  }

  Future<bool> add(PrayerEntry entry) async {
    if (_recordRepository != null) {
      return _updateRecords((repository) async {
        _pendingRecords[entry.id] = entry;
        await _uploadRecord(repository, entry);
        _pendingRecords.remove(entry.id);
        if (entries.every((record) => record.id != entry.id)) {
          entries.add(entry);
          entries.sort((a, b) => b.date.compareTo(a.date));
        }
      });
    }
    if (entries.every((record) => record.id != entry.id)) {
      entries.insert(0, entry);
    }
    await save();
    return error == null;
  }

  Future<bool> remove(String id) async {
    if (_recordRepository != null) {
      return _updateRecords((repository) async {
        await repository.delete(id);
        _pendingRecords.remove(id);
        entries.removeWhere((record) => record.id == id);
      });
    }
    entries.removeWhere((record) => record.id == id);
    await save();
    return error == null;
  }
}

String _newRecordId(DateTime time) =>
    '${time.microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 30)}';

bool sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;
String durationLabel(int seconds) => '${seconds ~/ 60}분 ${seconds % 60}초';
String prayerDurationText(BuildContext context, int seconds) => AppCopy.text(
  context,
  '{minutes}분 {seconds}초',
  {'minutes': seconds ~/ 60, 'seconds': seconds % 60},
);
String clockLabel(int seconds) =>
    '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';

class PageBody extends StatelessWidget {
  const PageBody({
    super.key,
    required this.title,
    this.subtitle,
    this.titleAction,
    this.translateTitle = true,
    required this.children,
  });
  final String title;
  final String? subtitle;
  final Widget? titleAction;
  final bool translateTitle;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final gutter = pageGutter(constraints.maxWidth);
      return ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(gutter, 16, gutter, 28),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  translateTitle ? AppCopy.text(context, title) : title,
                  style: const TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    height: 1.3,
                  ),
                ),
              ),
              ?titleAction,
            ],
          ),
          if (subtitle != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                AppCopy.text(context, subtitle!),
                style: const TextStyle(color: Color(0xFF6C7E74), height: 1.5),
              ),
            ),
          const SizedBox(height: 24),
          ...children.expand((w) => [w, const SizedBox(height: 16)]),
        ],
      );
    },
  );
}

class Paper extends StatelessWidget {
  const Paper({
    super.key,
    required this.child,
    this.color = Colors.white,
    this.onTap,
    this.feedRow = false,
  });
  final Widget child;
  final Color color;
  final VoidCallback? onTap;
  final bool feedRow;
  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).brightness == Brightness.dark && color != forest
        ? Theme.of(context).colorScheme.surfaceContainer
        : color,
    shape: feedRow
        ? const Border(bottom: BorderSide(color: Color(0xFFE1DBCF)))
        : RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: BorderSide(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: LayoutBuilder(
        builder: (context, constraints) => Padding(
          padding: EdgeInsets.all(constraints.maxWidth < 380 ? 16 : 20),
          child: child,
        ),
      ),
    ),
  );
}

Widget heading(String text) => Text(
  text,
  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
);
Widget primary(String label, VoidCallback action) => FilledButton(
  onPressed: action,
  style: FilledButton.styleFrom(minimumSize: const Size(double.infinity, 50)),
  child: UiText(label),
);
Widget note(String text) =>
    Text(text, style: const TextStyle(color: Color(0xFF6C7E74), height: 1.6));
Widget uiHeading(String copy) =>
    Builder(builder: (context) => heading(AppCopy.text(context, copy)));
Widget uiNote(String copy) =>
    Builder(builder: (context) => note(AppCopy.text(context, copy)));
Widget metric(String value, String label) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    Text(
      value,
      style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800),
    ),
    uiNote(label),
  ],
);

class GroupsScreen extends StatelessWidget {
  const GroupsScreen({super.key, required this.store});
  final PrayerStore store;
  @override
  Widget build(BuildContext context) => PageBody(
    title: '내 그룹',
    subtitle: '함께 기도하는 나의 공동체',
    children: [
      ...store.groups.indexed.map(
        (v) => Paper(
          color: [
            sage,
            const Color(0xFFF3EBDD),
            const Color(0xFFE7EDF2),
          ][v.$1 % 3],
          onTap: () => openPage(context, GroupPage(store: store, name: v.$2)),
          child: Row(
            children: [
              const Icon(Icons.groups_outlined, size: 32),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    heading(v.$2),
                    note('기도제목 ${store.topics.length} · 기기 저장 그룹'),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
      primary('+ 새 그룹 만들기', () async {
        final value = await textDialog(context, '새 그룹 만들기', '그룹 이름');
        if (value != null && !store.groups.contains(value)) {
          store.groups.add(value);
          await store.save();
        }
      }),
    ],
  );
}

class GroupPage extends StatelessWidget {
  const GroupPage({super.key, required this.store, required this.name});
  final PrayerStore store;
  final String name;
  @override
  Widget build(BuildContext context) => DetailScaffold(
    title: name,
    child: ListenableBuilder(
      listenable: store,
      builder: (context, _) => PageBody(
        title: '함께 기도하는 공동체',
        subtitle: '$name · 기기 저장 그룹',
        children: [
          Paper(
            color: sage,
            onTap: () => openPage(
              context,
              GoalPage(store: store, title: '이번 주 600분 기도', target: 600),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                uiHeading('이번 주 600분 기도'),
                const SizedBox(height: 12),
                uiNote('나의 이번 주 기록으로 확인하는 목표'),
                const SizedBox(height: 8),
                const UiText('목표 보기  ›'),
              ],
            ),
          ),
          uiHeading('기도제목'),
          ...store.topics.map(
            (t) => Paper(
              onTap: () => openPage(context, TopicPage(store: store, title: t)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  heading(t),
                  const SizedBox(height: 8),
                  uiNote('마음을 모아 함께 기도해 주세요.'),
                  const SizedBox(height: 12),
                  const UiText('기도제목 보기  ›'),
                ],
              ),
            ),
          ),
          primary('기도제목 나누기', () => addTopic(context, store)),
          OutlinedButton(
            onPressed: () => openPage(context, SchedulePage(store: store)),
            child: const UiText('기도모임 예약'),
          ),
          uiNote('멤버 초대·QR 가입·공동 집계는 서버 연결 후 사용할 수 있어요.'),
        ],
      ),
    ),
  );
}

Future<String?> textDialog(
  BuildContext context,
  String title,
  String hint,
) async {
  final controller = TextEditingController();
  final result = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: UiText(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        maxLength: 100,
        decoration: InputDecoration(labelText: AppCopy.text(context, hint)),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const UiText('취소'),
        ),
        FilledButton(
          onPressed: () {
            if (controller.text.trim().isNotEmpty) {
              Navigator.pop(context, controller.text.trim());
            }
          },
          child: const UiText('저장'),
        ),
      ],
    ),
  );
  // Dispose after the closing route finishes using its text field.
  await Future<void>.delayed(const Duration(milliseconds: 300));
  controller.dispose();
  return result;
}

Future<void> addTopic(BuildContext context, PrayerStore store) async {
  final title = await textDialog(context, '기도제목 나누기', '함께 기도할 제목');
  if (title != null) {
    store.topics.add(title);
    await store.save();
  }
}

class TopicPage extends StatelessWidget {
  const TopicPage({super.key, required this.store, required this.title});
  final PrayerStore store;
  final String title;
  @override
  Widget build(BuildContext context) => DetailScaffold(
    title: '기도제목',
    child: PageBody(
      title: title,
      subtitle: '나의 기도제목',
      children: [
        const Paper(
          color: sage,
          child: UiText('작은 마음도 편하게 나눠도 괜찮아요.\n오늘의 기도에 이 제목을 담아 보세요.'),
        ),
        primary(
          '이 제목으로 기도하기',
          () => openPage(context, SetupPage(store: store, initialTitle: title)),
        ),
      ],
    ),
  );
}

class PrayerScreen extends StatelessWidget {
  const PrayerScreen({
    super.key,
    required this.store,
    this.onShareTopic,
    this.repository,
  });
  final PrayerStore store;
  final VoidCallback? onShareTopic;
  final PrayerFeedRepository? repository;
  @override
  Widget build(BuildContext context) => PageBody(
    title: '마음을 모으는 기도',
    subtitle: '오늘도 각자의 자리에서 함께해요',
    children: [
      const WorldPrayers(),
      Paper(
        color: forest,
        onTap: () =>
            openPage(context, SetupPage(store: store, repository: repository)),
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.volunteer_activism_outlined,
              color: Color(0xFFD9E8AF),
              size: 36,
            ),
            SizedBox(height: 24),
            UiText(
              '오늘 기도 시작',
              style: TextStyle(
                fontSize: 23,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            SizedBox(height: 8),
            UiText(
              '미리 담은 기도제목으로 마음을 모아요.',
              style: TextStyle(color: Colors.white70),
            ),
          ],
        ),
      ),
      if (repository case final feed?)
        PrayerRoomDirectory(repository: feed, store: store)
      else
        Paper(child: uiNote('로그인하면 기도방을 만들고 함께 기도할 수 있어요.')),
      OutlinedButton(
        onPressed: onShareTopic ?? () => addTopic(context, store),
        child: const UiText('기도제목 나누기'),
      ),
      if (store.entries.isNotEmpty) ...[
        uiHeading('최근 기도 기록'),
        for (final entry in store.entries.take(5))
          _PrayerRecordCard(store: store, entry: entry),
      ],
      OwnPrayerCalendar(store: store),
    ],
  );
}

Widget actionTile(
  BuildContext context,
  IconData icon,
  String title,
  String subtitle,
  Widget page,
) => Paper(
  onTap: () => openPage(context, page),
  child: Row(
    children: [
      Icon(icon, size: 28),
      const SizedBox(width: 16),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [heading(title), const SizedBox(height: 5), note(subtitle)],
        ),
      ),
      const Icon(Icons.chevron_right),
    ],
  ),
);

class SetupPage extends StatefulWidget {
  const SetupPage({
    super.key,
    required this.store,
    this.initialTitle,
    this.body = '',
    this.kind = '개인 기도',
    this.topicId,
    this.topicAuthor,
    this.onSaved,
    this.onViewRecords,
    this.repository,
    this.group,
    this.onPublished,
  });

  final PrayerStore store;
  final String? initialTitle, topicId, topicAuthor;
  final String body, kind;
  final VoidCallback? onSaved, onViewRecords;
  final PrayerFeedRepository? repository;
  final FeedGroup? group;
  final ValueChanged<FeedTopic>? onPublished;

  @override
  State<SetupPage> createState() => _SetupPageState();
}

class _SetupPageState extends State<SetupPage> {
  final _form = GlobalKey<FormState>();
  late String _selected = widget.initialTitle ?? '오늘의 감사';
  late PrayerTimerMode _mode = widget.store.prayerTimerMode;
  late final _minutes = TextEditingController(
    text: '${widget.store.prayerTimerGoalMinutes}',
  );
  final _basketOrder = <BasketTopic>[];
  late final _basketOptions = {...widget.store.prayerBasket};

  @override
  void dispose() {
    _minutes.dispose();
    super.dispose();
  }

  Future<void> _addLocalTitle() async {
    final title = await textDialog(context, '기도제목 나누기', '함께 기도할 제목');
    if (!mounted || title == null) return;
    if (!widget.store.topics.contains(title)) {
      widget.store.topics.add(title);
      unawaited(widget.store.save());
    }
    setState(() => _selected = title);
  }

  BasketTopic _option(String title) {
    final topicId = title == widget.initialTitle ? widget.topicId : null;
    return (
      id: topicId ?? '$_localBasketPrefix$title',
      title: title,
      body: topicId == null ? '' : widget.body,
      author: topicId == null ? '' : widget.topicAuthor ?? '',
    );
  }

  void _removeBasketTopic(BasketTopic topic) {
    widget.store.prayerBasket.remove(topic.id);
    _basketOrder.removeWhere((entry) => entry.id == topic.id);
  }

  void _toggleBasketTopic(BasketTopic? topic) {
    if (topic == null) return;
    setState(() {
      if (widget.store.prayerBasket.containsKey(topic.id)) {
        _removeBasketTopic(topic);
      } else {
        widget.store.prayerBasket[topic.id] = topic;
        _basketOrder.add(topic);
      }
    });
    unawaited(widget.store.save());
  }

  Widget _topicPicker(BuildContext context) {
    final basket = widget.store.prayerBasket;
    final titles = {?widget.initialTitle, '오늘의 감사', ...widget.store.topics};
    final options = {
      for (final topic in titles.map(_option)) topic.id: topic,
      ..._basketOptions,
      ...basket,
    };
    String displayTitle(String title) => title == '오늘의 감사' || title == '첫 기도'
        ? AppCopy.text(context, title)
        : title;
    return InputDecorator(
      decoration: InputDecoration(
        labelText: AppCopy.text(context, '기도제목'),
        prefixIcon: const Icon(Icons.subject),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<BasketTopic>(
          key: const ValueKey('setup-prayer-topic'),
          isExpanded: true,
          isDense: true,
          hint: Text(
            displayTitle(_selected),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          items: [
            for (final topic in options.values)
              DropdownMenuItem(
                value: topic,
                child: Row(
                  children: [
                    Icon(
                      basket.containsKey(topic.id)
                          ? Icons.check_circle_outline
                          : Icons.add_circle_outline,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        topic.author.isEmpty
                            ? displayTitle(topic.title)
                            : '${topic.title} · ${topic.author}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
          ],
          onChanged: _toggleBasketTopic,
        ),
      ),
    );
  }

  Future<void> _addBasketTopic() async {
    final repository = widget.repository;
    if (repository == null) return;
    FeedTopic? published;
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => TopicComposerPage(
          repository: repository,
          group: widget.group,
          onPublished: (topic) => published = topic,
        ),
      ),
    );
    final topic = published;
    if (!mounted || topic == null) return;
    final item = (
      id: topic.id,
      title: topic.title,
      body: topic.body,
      author: topic.author,
    );
    setState(() {
      _basketOptions[item.id] = item;
      widget.store.prayerBasket[item.id] = item;
      _basketOrder.removeWhere((entry) => entry.id == item.id);
      _basketOrder.add(item);
    });
    unawaited(widget.store.save());
    widget.onPublished?.call(topic);
  }

  Widget _basketPicker() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          const Icon(Icons.shopping_basket_outlined, color: forest, size: 20),
          const SizedBox(width: 8),
          Expanded(child: uiHeading('기도바구니')),
          if (widget.repository != null)
            TextButton.icon(
              onPressed: _addBasketTopic,
              icon: const Icon(Icons.add, size: 18),
              label: const UiText('기도제목 추가'),
            ),
        ],
      ),
      uiNote(
        widget.store.prayerBasket.isEmpty
            ? '기도제목을 누르면 담기고, 다시 누르면 빠져요.'
            : '기도제목을 누르면 담기고, 다시 누르면 빠져요. 체크한 순서대로 기도해요.',
      ),
      for (final topic in widget.store.prayerBasket.values)
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(topic.title),
          subtitle: _basketOrder.contains(topic)
              ? UiText(
                  '기도 순서 {number}',
                  values: {'number': _basketOrder.indexOf(topic) + 1},
                )
              : null,
          value: _basketOrder.contains(topic),
          secondary: IconButton(
            tooltip: AppCopy.text(context, '기도바구니에서 빼기'),
            icon: const Icon(Icons.remove_circle_outline),
            onPressed: () {
              setState(() => _removeBasketTopic(topic));
              unawaited(widget.store.save());
            },
          ),
          onChanged: (checked) => setState(() {
            if (checked == true) {
              _basketOrder.add(topic);
            } else {
              _basketOrder.remove(topic);
            }
          }),
        ),
    ],
  );

  void _start({bool basket = false}) {
    if (!_form.currentState!.validate()) return;
    final original = !basket && _selected == widget.initialTitle;
    final options = (
      mode: _mode,
      minutes: int.tryParse(_minutes.text) ?? defaultPrayerTimerGoal,
    );
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => TimerPage(
          store: widget.store,
          title: basket ? _basketOrder.first.title : _selected,
          body: original ? widget.body : '',
          kind: basket ? '기도바구니' : (original ? widget.kind : '개인 기도'),
          topicId: original ? widget.topicId : null,
          topicAuthor: original ? widget.topicAuthor : null,
          onSaved: original ? widget.onSaved : null,
          onViewRecords: widget.onViewRecords,
          timerOptions: options,
          repository: widget.repository,
          basket: basket ? List.of(_basketOrder) : const [],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => DetailScaffold(
    title: '기도 타이머 설정',
    child: Form(
      key: _form,
      child: PageBody(
        title: '어떻게 기도할까요?',
        children: [
          Paper(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                _topicPicker(context),
                if (widget.repository == null)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      onPressed: _addLocalTitle,
                      icon: const Icon(Icons.add),
                      label: const UiText('기도제목 추가'),
                    ),
                  ),
                _basketPicker(),
                const Divider(height: 1),
                uiHeading('시간 재는 방법'),
                ResponsiveSegments<PrayerTimerMode>(
                  segments: const [
                    ButtonSegment(
                      value: PrayerTimerMode.countUp,
                      label: UiText('경과 시간'),
                    ),
                    ButtonSegment(
                      value: PrayerTimerMode.countDown,
                      label: UiText('남은 시간'),
                    ),
                  ],
                  selected: {_mode},
                  onSelectionChanged: (value) =>
                      setState(() => _mode = value.single),
                ),
                if (_mode == PrayerTimerMode.countDown)
                  TextFormField(
                    controller: _minutes,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(3),
                    ],
                    decoration: InputDecoration(
                      labelText: AppCopy.text(context, '목표 시간 (분)'),
                      helperText: AppCopy.text(
                        context,
                        '1분부터 180분까지 입력할 수 있어요.',
                      ),
                    ),
                    validator: (text) {
                      final value = int.tryParse(text ?? '');
                      return value == null || value < 1 || value > 180
                          ? AppCopy.text(context, '1분부터 180분까지 입력해 주세요.')
                          : null;
                    },
                  ),
              ],
            ),
          ),
          primary(
            _basketOrder.isEmpty ? '기도 시작' : '바구니 기도 시작',
            () => _start(basket: _basketOrder.isNotEmpty),
          ),
        ],
      ),
    ),
  );
}

class TimerPage extends StatefulWidget {
  const TimerPage({
    super.key,
    required this.store,
    required this.title,
    required this.kind,
    this.body = '',
    this.now,
    this.topicId,
    this.topicAuthor,
    this.onSaved,
    this.onViewRecords,
    this.roomActions,
    this.roomGoalMinutes,
    this.roomId,
    this.roomSession,
    this.isLiveRoom = false,
    this.liveRoomStartedAt,
    this.timerOptions,
    this.restoredTimer,
    this.repository,
    this.basket = const [],
  });
  final PrayerStore store;
  final String title, kind, body;
  final DateTime Function()? now;
  final String? topicId;
  final String? topicAuthor;
  final VoidCallback? onSaved, onViewRecords;
  final List<Widget>? roomActions;
  final int? roomGoalMinutes;
  final String? roomId, roomSession;
  final bool isLiveRoom;
  final DateTime? liveRoomStartedAt;
  final ({PrayerTimerMode mode, int minutes})? timerOptions;
  final PrayerTimerDraft? restoredTimer;
  final PrayerFeedRepository? repository;
  final List<BasketTopic> basket;
  @override
  State<TimerPage> createState() => _TimerPageState();
}

class _TimerPageState extends State<TimerPage>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  static const _autoFinishDelay = Duration(seconds: 5);
  late final _autoFinishProgress = AnimationController(
    vsync: this,
    duration: _autoFinishDelay,
  );
  late final PrayerTimerClock clock;
  late final Timer ticker;
  late final String id;
  late final DateTime _startedAt;
  PrayerLiveActivity? liveActivity;
  bool _notificationBlocked = false;
  PrayerEntry? completed;
  bool finishing = false;
  bool awaitingConfirmation = false;
  bool _keepScreenOn = false;
  bool _dimScreen = false;
  bool _readingTopic = false;
  bool _changingScreenOption = false;
  bool _backupFailed = false;
  DateTime? _lastCheckpoint;
  DateTime? _goalCompletedAt;
  Timer? _autoFinish;

  int _basketIndex = 0;
  Duration _basketSwitchedAt = Duration.zero;
  late final _basketElapsed = List.filled(widget.basket.length, Duration.zero);
  final _savedBasketTopics = <String>{};
  final _notifiedTopics = <String>{};
  late final _timerSession = newFeedRequestId();
  double _basketDrag = 0;
  bool get _inBasket => widget.basket.isNotEmpty;
  bool get _isSyncedLiveRoom =>
      widget.isLiveRoom && widget.roomGoalMinutes == null;

  Duration get _topicElapsed =>
      _basketElapsed[_basketIndex] + (clock.elapsed - _basketSwitchedAt);

  int get _displaySeconds {
    if (_inBasket) return _topicElapsed.inSeconds;
    if (_isSyncedLiveRoom) {
      final liveStart = widget.liveRoomStartedAt;
      if (liveStart != null) {
        final elapsed = clock.now.difference(liveStart);
        return elapsed.isNegative ? 0 : elapsed.inSeconds;
      }
    }
    return clock.displaySeconds;
  }

  void _moveBasket(int direction) {
    final next = _basketIndex + direction;
    if (finishing ||
        completed != null ||
        next < 0 ||
        next >= widget.basket.length) {
      return;
    }
    final elapsed = clock.elapsed;
    setState(() {
      _basketElapsed[_basketIndex] += elapsed - _basketSwitchedAt;
      _basketSwitchedAt = elapsed;
      _basketIndex = next;
      _readingTopic = false;
    });
    liveActivity?.update(clock);
    unawaited(_notifyTopicStart());
  }

  Future<void> _notifyTopicStart() async {
    final repository = widget.repository;
    final topic = _inBasket
        ? _feedTopicId(widget.basket[_basketIndex])
        : widget.topicId;
    if (repository == null ||
        topic == null ||
        !clock.running ||
        widget.restoredTimer != null ||
        !_notifiedTopics.add(topic)) {
      return;
    }
    try {
      await repository.startTopicTimer(topic, _timerSession);
    } on Object {
      // The timer and its record still work when notifications are unreachable.
      _notifiedTopics.remove(topic);
    }
  }

  bool get _canResumeInBrowser =>
      !_inBasket &&
      kIsWeb &&
      (widget.roomActions == null || widget.roomId != null);

  PrayerEntry _entry(DateTime date) => PrayerEntry(
    id,
    widget.title,
    clock.elapsed.inSeconds,
    date,
    '',
    widget.kind,
    topicId: widget.topicId,
    topicAuthor: widget.topicAuthor,
    startedAt: _startedAt.isAfter(date) ? null : _startedAt,
  );

  Future<void> _checkpoint({bool force = false}) async {
    if (_inBasket || finishing || completed != null) return;
    final now = clock.now;
    if (!force &&
        _lastCheckpoint != null &&
        now.difference(_lastCheckpoint!) < const Duration(seconds: 5)) {
      return;
    }
    _lastCheckpoint = now;
    final end = _goalCompletedAt ?? clock.goalDeadline;
    final stored = await widget.store.checkpointTimer(
      PrayerTimerDraft(
        entry: _entry(now),
        roomId: widget.roomId,
        session: widget.roomSession,
        goalAt: end,
        goalSeconds: clock.goal?.inSeconds,
        accumulatedMilliseconds: _canResumeInBrowser
            ? clock.accumulated.inMilliseconds
            : null,
        runningSince: _canResumeInBrowser ? clock.runningSince : null,
        body: _canResumeInBrowser ? widget.body : '',
      ),
    );
    final backupFailed = !stored;
    if (mounted && _backupFailed != backupFailed) {
      setState(() => _backupFailed = backupFailed);
    }
  }

  Future<void> _setKeepScreenOn(bool enable) async {
    if (_changingScreenOption) return;
    setState(() => _changingScreenOption = true);
    var active = false;
    try {
      await WakelockPlus.toggle(enable: enable);
      active = enable && await WakelockPlus.enabled;
    } on Object {
      // The browser can refuse Screen Wake Lock, for example in a hidden tab.
    } finally {
      if (mounted) {
        setState(() {
          _changingScreenOption = false;
          _keepScreenOn = active;
        });
        if (enable && !active) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: UiText('이 환경에서는 화면을 유지할 수 없어요.')),
          );
        }
      } else if (enable) {
        unawaited(_releaseScreen());
      }
    }
  }

  static Future<void> _releaseScreen() async {
    try {
      await WakelockPlus.disable();
    } on Object {
      // The operating system may already have released the lock.
    }
  }

  @override
  void initState() {
    super.initState();
    setPrayerPageColor(active: true);
    final store = widget.store;
    final restored = widget.restoredTimer;
    final options =
        widget.timerOptions ??
        (mode: store.prayerTimerMode, minutes: store.prayerTimerGoalMinutes);
    final goal = switch ((restored, widget.roomGoalMinutes)) {
      (PrayerTimerDraft(:final goalSeconds?), _) => Duration(
        seconds: goalSeconds,
      ),
      (PrayerTimerDraft(), _) => null,
      (null, final minutes?) => Duration(minutes: minutes),
      (null, null)
          when !_isSyncedLiveRoom &&
              options.mode == PrayerTimerMode.countDown =>
        Duration(minutes: options.minutes),
      _ => null,
    };
    clock = PrayerTimerClock(
      goal: goal,
      idleLimit: goal == null ? _countUpIdleLimit : null,
      now: widget.now,
      accumulated: Duration(
        milliseconds: restored?.accumulatedMilliseconds ?? 0,
      ),
      runningSince: restored?.runningSince,
    );
    _startedAt = restored?.entry.startedAt ?? clock.now;
    id = restored?.entry.id ?? _newRecordId(_startedAt);
    if (restored == null) {
      clock.resume();
      unawaited(_notifyTopicStart());
    }
    if (_canResumeInBrowser) browserPrayerTimerId = id;
    store.beginTimer(id);
    unawaited(_checkpoint(force: true));
    if (store.prayerLiveActivity && PrayerLiveActivity.supportsPlatform) {
      _startLockScreen();
    }
    _updateTabTitle();
    ticker = Timer.periodic(const Duration(seconds: 1), (_) => _refresh());
    WidgetsBinding.instance.addObserver(this);
  }

  void _refresh() {
    if (!mounted || finishing || completed != null) return;
    if (clock.goalReached && _goalCompletedAt == null) {
      _goalCompletedAt = clock.goalDeadline ?? clock.now;
      clock.pause();
      unawaited(_checkpoint(force: true));
      _autoFinish = Timer(_autoFinishDelay, () => unawaited(finish()));
      _autoFinishProgress.forward();
      liveActivity?.update(clock);
    } else {
      unawaited(_checkpoint());
    }
    if (clock.needsConfirmation) {
      clock.pause();
      awaitingConfirmation = true;
      unawaited(_checkpoint(force: true));
      liveActivity?.update(clock);
    }
    _updateTabTitle();
    setState(() {});
  }

  void _updateTabTitle() => setPrayerTabTitle(
    clock.goalReached
        ? '목표 시간 완료'
        : '${clockLabel(_displaySeconds)} ${clock.running ? '기도 중' : '일시정지'}',
  );

  void _startLockScreen() {
    liveActivity = PrayerLiveActivity(
      id,
      liveUpdates: widget.store.androidLiveUpdates,
      topicTitle: () =>
          _inBasket ? widget.basket[_basketIndex].title : widget.title,
    )..listen(_handleNotification);
    liveActivity?.update(clock);
  }

  void _enableLockScreen() {
    if (_notificationBlocked) {
      liveActivity?.openSettings();
      return;
    }
    setState(() => widget.store.prayerLiveActivity = true);
    _startLockScreen();
    unawaited(widget.store.save());
  }

  void _handleNotification(String action) {
    if (!mounted || finishing || completed != null) return;
    switch (action) {
      case 'detail':
        setState(() {
          _dimScreen = false;
          _readingTopic = true;
        });
        setPrayerPageColor(active: true);
      case 'blocked':
        setState(() => _notificationBlocked = true);
      case 'pause' when clock.running:
      case 'resume' when !clock.running && !clock.goalReached:
        _togglePause();
      case 'finish':
        unawaited(finish());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refresh();
      if (!finishing && completed == null) {
        _notificationBlocked = false;
        liveActivity?.update(clock);
      }
      if (_keepScreenOn && !finishing) unawaited(_setKeepScreenOn(true));
    } else {
      unawaited(_checkpoint(force: true));
    }
  }

  Duration? get _countUpIdleLimit =>
      widget.roomGoalMinutes == null &&
          (kIsWeb || PrayerLiveActivity.supportsActions)
      ? const Duration(hours: 3)
      : null;

  void _setTimerGoal(Duration? goal) {
    if (finishing || completed != null) return;
    final keepRunning =
        clock.running ||
        (clock.goalReached &&
            (clock.runningSince != null || _goalCompletedAt != null));
    _autoFinish?.cancel();
    _autoFinishProgress.reset();
    _goalCompletedAt = null;
    clock.changeGoal(goal, idleLimit: goal == null ? _countUpIdleLimit : null);
    if (keepRunning) clock.resume();
    _refresh();
    liveActivity?.update(clock);
    unawaited(_checkpoint(force: true));
  }

  void _changeRemainingMinutes(int minutes) {
    final goal = clock.goal;
    if (goal == null || finishing || completed != null) return;
    final elapsed = clock.elapsed;
    final maximum = elapsed + const Duration(minutes: 180);
    final proposed = goal + Duration(minutes: minutes);
    _setTimerGoal(proposed > maximum ? maximum : proposed);
  }

  void _togglePause() {
    if (clock.running) {
      clock.pause();
    } else {
      clock.resume();
      awaitingConfirmation = false;
      unawaited(_notifyTopicStart());
    }
    _updateTabTitle();
    liveActivity?.update(clock);
    unawaited(_checkpoint(force: true));
    setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ticker.cancel();
    _autoFinish?.cancel();
    _autoFinishProgress.dispose();
    if (_keepScreenOn) unawaited(_releaseScreen());
    widget.store.releaseTimer(id);
    setPrayerPageColor(active: false);
    setPrayerTabTitle(null);
    liveActivity?.end();
    super.dispose();
  }

  Future<void> finish() async {
    if (finishing) return;
    setState(() => finishing = true);
    _autoFinish?.cancel();
    _autoFinishProgress.stop();
    final end =
        _goalCompletedAt ?? (clock.goalReached ? clock.goalDeadline : null);
    clock.pause();
    liveActivity?.end();
    final entry = completed ??= _entry(end ?? clock.now);
    final store = widget.store;
    var backedUp = true;
    var saved = true;
    if (_inBasket) {
      final activeElapsed = _topicElapsed;
      for (final (index, topic) in widget.basket.indexed) {
        final seconds =
            (index == _basketIndex ? activeElapsed : _basketElapsed[index])
                .inSeconds;
        if (seconds == 0 || _savedBasketTopics.contains(topic.id)) continue;
        final record = PrayerEntry(
          '$id-$index',
          topic.title,
          seconds,
          entry.date,
          '',
          widget.kind,
          topicId: _feedTopicId(topic),
          topicAuthor: topic.author.isEmpty ? null : topic.author,
          startedAt: _startedAt,
        );
        final checkpointed = await store.checkpointTimer(
          PrayerTimerDraft(entry: record, finished: true),
        );
        if (await store.add(record)) {
          _savedBasketTopics.add(topic.id);
          await store.clearTimer(record.id);
        } else {
          saved = false;
          backedUp = backedUp && checkpointed;
        }
      }
    } else {
      backedUp = await store.checkpointTimer(
        PrayerTimerDraft(entry: entry, finished: true),
      );
      saved = await store.add(entry);
    }
    if (saved) {
      if (_canResumeInBrowser && browserPrayerTimerId == id) {
        browserPrayerTimerId = null;
      }
      await store.clearTimer(id);
    }
    if (!mounted) return;
    if (!saved) {
      setState(() {
        finishing = false;
        _backupFailed = !backedUp;
      });
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final viewRecords = widget.onViewRecords;
    Navigator.pop(context);
    widget.onSaved?.call();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          viewRecords == null
              ? AppCopy.text(context, '{time}의 기도를 기록했어요.', {
                  'time': prayerDurationText(context, entry.seconds),
                })
              : AppCopy.text(context, '오늘 기록에 저장됐어요.'),
        ),
        action: viewRecords == null
            ? null
            : SnackBarAction(
                label: AppCopy.text(context, '기록 보기'),
                onPressed: viewRecords,
              ),
      ),
    );
  }

  void _setTopicTextScale({double? titleScale, double? bodyScale}) {
    final store = widget.store;
    if (titleScale != null) {
      store.prayerTimerTitleScale = normalizePrayerTimerTextScale(titleScale);
    }
    if (bodyScale != null) {
      store.prayerTimerBodyScale = normalizePrayerTimerTextScale(bodyScale);
    }
    unawaited(store.save());
    if (mounted) setState(() {});
  }

  Future<void> _showTextSizeSheet() => showModalBottomSheet<void>(
    context: context,
    backgroundColor: const Color(0xFF1A4337),
    barrierColor: Colors.black26,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetContext) => ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) => PrayerTimerTextSizeSheet(
        titleScale: widget.store.prayerTimerTitleScale,
        bodyScale: widget.store.prayerTimerBodyScale,
        onTitleScaleChanged: (scale) => _setTopicTextScale(titleScale: scale),
        onBodyScaleChanged: (scale) => _setTopicTextScale(bodyScale: scale),
        onReset: () => _setTopicTextScale(
          titleScale: defaultPrayerTimerTextScale,
          bodyScale: defaultPrayerTimerTextScale,
        ),
        onClose: () => Navigator.of(sheetContext).pop(),
      ),
    ),
  );

  void _back() {
    if (_readingTopic) {
      setState(() => _readingTopic = false);
    } else {
      unawaited(finish());
    }
  }

  @override
  Widget build(BuildContext context) {
    final background = _dimScreen ? Colors.black : forest;
    final foreground = _dimScreen ? const Color(0xFF91A99A) : Colors.white;
    final accent = _dimScreen
        ? const Color(0xFF789483)
        : const Color(0xFFD9E8AF);
    final title = _inBasket ? widget.basket[_basketIndex].title : widget.title;
    final body = (_inBasket ? widget.basket[_basketIndex].body : widget.body)
        .trim();
    final size = MediaQuery.sizeOf(context);
    // A Flip cover is nearly square. Keep landscape phones on the normal layout.
    if (PrayerLiveActivity.supportsActions &&
        size.longestSide <= 450 &&
        size.shortestSide / size.longestSide >= 0.7) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _back();
        },
        child: Scaffold(
          backgroundColor: background,
          body: SafeArea(
            minimum: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Column(
              children: [
                Expanded(
                  flex: 2,
                  child: Center(
                    child: Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: foreground,
                        fontWeight: FontWeight.w600,
                        fontSize: 17,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: FittedBox(
                    child: Text(
                      clockLabel(_displaySeconds),
                      style: TextStyle(
                        color: accent,
                        fontSize: 62,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    IconButton.filledTonal(
                      tooltip: AppCopy.text(
                        context,
                        clock.running ? '일시정지' : '기도 이어가기',
                      ),
                      onPressed:
                          finishing || completed != null || clock.goalReached
                          ? null
                          : _togglePause,
                      icon: Icon(
                        clock.running ? Icons.pause : Icons.play_arrow,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: background,
                        ),
                        onPressed: finishing ? null : finish,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: UiText(
                            finishing
                                ? '기록하는 중'
                                : completed == null
                                ? '기도 마치기'
                                : '기록 저장 다시 시도',
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }
    final titleScale = widget.store.prayerTimerTitleScale;
    final bodyScale = widget.store.prayerTimerBodyScale;
    final hasCustomTopicScale =
        titleScale != defaultPrayerTimerTextScale ||
        bodyScale != defaultPrayerTimerTextScale;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        backgroundColor: background,
        appBar: AppBar(
          backgroundColor: background,
          foregroundColor: foreground,
          automaticallyImplyLeading: false,
          leading: IconButton(
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            icon: const BackButtonIcon(),
            onPressed: finishing ? null : _back,
          ),
          surfaceTintColor: Colors.transparent,
          title: UiText(
            _readingTopic ? '기도 상세' : widget.kind,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            ...?widget.roomActions,
            if (PrayerLiveActivity.supportsActions &&
                (liveActivity == null || _notificationBlocked))
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: foreground),
                icon: const Icon(Icons.notifications_off_outlined),
                label: UiText(_notificationBlocked ? '알림 설정' : '잠금 화면 켜기'),
                onPressed: finishing ? null : _enableLockScreen,
              ),
            if (!_dimScreen)
              IconButton(
                tooltip: AppCopy.text(context, '글씨 크기'),
                color: hasCustomTopicScale ? accent : foreground,
                onPressed: finishing ? null : _showTextSizeSheet,
                icon: Text(
                  '가A',
                  style: TextStyle(
                    color: hasCustomTopicScale ? accent : foreground,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                  ),
                ),
              ),
            if (_readingTopic)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 16),
                child: Tooltip(
                  message: AppCopy.text(context, '기도 타이머'),
                  child: OutlinedButton.icon(
                    onPressed: finishing
                        ? null
                        : () => setState(() => _readingTopic = false),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: foreground,
                      backgroundColor: _dimScreen
                          ? Colors.black
                          : const Color(0xFF214D40),
                      side: const BorderSide(color: Color(0xFF527763)),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      minimumSize: const Size(48, 36),
                    ),
                    icon: const Icon(Icons.timer_outlined, size: 17),
                    label: Text(
                      clockLabel(_displaySeconds),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final content = Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: _buildTimerToggle(
                                label: '화면 유지',
                                icon: Icons.wb_sunny_outlined,
                                selected: _keepScreenOn,
                                changing: _changingScreenOption,
                                foreground: foreground,
                                accent: accent,
                                onSelected: (enabled) =>
                                    unawaited(_setKeepScreenOn(enabled)),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _buildTimerToggle(
                                label: '어두운 모드',
                                icon: Icons.dark_mode_outlined,
                                selected: _dimScreen,
                                foreground: foreground,
                                accent: accent,
                                onSelected: (enabled) {
                                  setState(() {
                                    _dimScreen = enabled;
                                    _readingTopic = false;
                                  });
                                  setPrayerPageColor(
                                    active: true,
                                    dimmed: enabled,
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        if (_inBasket)
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              IconButton(
                                tooltip: AppCopy.text(context, '이전 기도제목'),
                                color: foreground,
                                onPressed: _basketIndex == 0
                                    ? null
                                    : () => _moveBasket(-1),
                                icon: const Icon(Icons.chevron_left),
                              ),
                              Expanded(
                                child: Text(
                                  AppCopy.text(
                                    context,
                                    '{index} / {count} · 총 {time}',
                                    {
                                      'index': _basketIndex + 1,
                                      'count': widget.basket.length,
                                      'time': clockLabel(clock.displaySeconds),
                                    },
                                  ),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: foreground),
                                ),
                              ),
                              IconButton(
                                tooltip: AppCopy.text(context, '다음 기도제목'),
                                color: foreground,
                                onPressed:
                                    _basketIndex + 1 == widget.basket.length
                                    ? null
                                    : () => _moveBasket(1),
                                icon: const Icon(Icons.chevron_right),
                              ),
                            ],
                          ),
                        Expanded(
                          child: GestureDetector(
                            behavior: _inBasket
                                ? HitTestBehavior.opaque
                                : HitTestBehavior.deferToChild,
                            onHorizontalDragStart: _inBasket
                                ? (_) => _basketDrag = 0
                                : null,
                            onHorizontalDragUpdate: _inBasket
                                ? (details) => _basketDrag += details.delta.dx
                                : null,
                            onHorizontalDragEnd: _inBasket
                                ? (_) {
                                    if (_basketDrag.abs() >= 42) {
                                      _moveBasket(_basketDrag < 0 ? 1 : -1);
                                    }
                                  }
                                : null,
                            child: _readingTopic
                                ? PrayerTimerTopicReader(
                                    title: title,
                                    body: body,
                                    titleScale: titleScale,
                                    bodyScale: bodyScale,
                                  )
                                : LayoutBuilder(
                                    builder: (context, constraints) {
                                      final sideBySide =
                                          !_dimScreen &&
                                          constraints.maxWidth >= 500 &&
                                          constraints.maxHeight < 425;
                                      final topic = PrayerTimerTopic(
                                        title: title,
                                        body: body,
                                        titleScale: titleScale,
                                        bodyScale: bodyScale,
                                        onRead: () => setState(
                                          () => _readingTopic = true,
                                        ),
                                      );
                                      final dial = _buildDial(
                                        foreground,
                                        accent,
                                      );
                                      if (sideBySide) {
                                        return Row(
                                          children: [
                                            Expanded(
                                              child: Center(child: topic),
                                            ),
                                            const SizedBox(width: 20),
                                            Expanded(child: dial),
                                          ],
                                        );
                                      }
                                      if (_dimScreen) return dial;
                                      return Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          ConstrainedBox(
                                            constraints: BoxConstraints(
                                              maxHeight: min(
                                                235,
                                                constraints.maxHeight * .57,
                                              ),
                                            ),
                                            child: topic,
                                          ),
                                          const SizedBox(height: 6),
                                          Expanded(child: dial),
                                        ],
                                      );
                                    },
                                  ),
                          ),
                        ),
                        if (widget.roomGoalMinutes == null &&
                            !_isSyncedLiveRoom)
                          _timerAdjustments(foreground),
                        _buildControls(foreground, accent),
                      ],
                    ),
                  );
                  final scaledBody = MediaQuery.textScalerOf(context).scale(14);
                  final minHeight = scaledBody <= 16
                      ? 0.0
                      : 320.0 + (scaledBody - 16) * 10;
                  if (constraints.maxHeight >= minHeight) return content;
                  return SingleChildScrollView(
                    child: SizedBox(height: minHeight, child: content),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _timerAdjustments(Color foreground) {
    final editingEnabled = !finishing && completed == null;
    final goal = clock.goal;
    final remainingSeconds = clock.displaySeconds;
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        TextButton.icon(
          style: TextButton.styleFrom(foregroundColor: foreground),
          onPressed: editingEnabled
              ? () => _setTimerGoal(
                  goal == null
                      ? clock.elapsed +
                            Duration(
                              minutes:
                                  widget.timerOptions?.minutes ??
                                  widget.store.prayerTimerGoalMinutes,
                            )
                      : null,
                )
              : null,
          icon: const Icon(Icons.swap_horiz_rounded),
          label: UiText(goal == null ? '남은 시간으로 전환' : '경과 시간으로 전환'),
        ),
        if (goal != null)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextButton(
                style: TextButton.styleFrom(foregroundColor: foreground),
                onPressed: editingEnabled && remainingSeconds > 0
                    ? () => _changeRemainingMinutes(-1)
                    : null,
                child: const UiText('−1분'),
              ),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: foreground),
                onPressed: editingEnabled && remainingSeconds < 180 * 60
                    ? () => _changeRemainingMinutes(1)
                    : null,
                child: const UiText('+1분'),
              ),
            ],
          ),
      ],
    );
  }

  Widget _buildTimerToggle({
    required String label,
    required IconData icon,
    required bool selected,
    required Color foreground,
    required Color accent,
    required ValueChanged<bool> onSelected,
    bool changing = false,
  }) {
    final labelColor = selected
        ? (_dimScreen ? Colors.black : forest)
        : foreground;
    final surface = _dimScreen
        ? const Color(0xFF121C17)
        : const Color(0xFF214D40);
    return Semantics(
      toggled: selected,
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          foregroundColor: labelColor,
          backgroundColor: selected ? accent : surface,
          disabledBackgroundColor: surface,
          side: BorderSide(color: selected ? accent : const Color(0xFF527763)),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        ),
        onPressed: changing ? null : () => onSelected(!selected),
        child: Row(
          children: [
            ExcludeSemantics(child: Icon(icon, size: 20)),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  UiText(
                    label,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  UiText(
                    changing
                        ? '변경 중'
                        : selected
                        ? '켜짐'
                        : '꺼짐',
                    style: const TextStyle(fontSize: 11),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDial(Color foreground, Color accent) => Center(
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: SizedBox.square(
        dimension: 248,
        child: Stack(
          fit: StackFit.expand,
          alignment: Alignment.center,
          children: [
            CircularProgressIndicator(
              value: clock.goal != null
                  ? (clock.elapsed.inMilliseconds / clock.goal!.inMilliseconds)
                        .clamp(0.0, 1.0)
                  : 0.0,
              backgroundColor: _dimScreen
                  ? const Color(0xFF26382E)
                  : const Color(0xFF517660),
              color: accent,
              strokeWidth: 5,
              strokeCap: StrokeCap.round,
              semanticsLabel: AppCopy.text(context, '목표 기도 진행률'),
            ),
            Center(
              child: SizedBox(
                width: 194,
                height: 172,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      UiText(
                        _isSyncedLiveRoom
                            ? '라이브 기도 시간'
                            : _inBasket || clock.goal == null
                            ? '나의 기도 시간'
                            : '남은 기도 시간',
                        style: TextStyle(color: foreground),
                      ),
                      Text(
                        clockLabel(_displaySeconds),
                        style: TextStyle(
                          fontFeatures: const [FontFeature.tabularFigures()],
                          fontSize: 54,
                          fontWeight: FontWeight.w700,
                          color: foreground,
                        ),
                      ),
                      UiText(
                        finishing
                            ? '기도 기록 중'
                            : completed != null
                            ? '기록 저장 실패'
                            : clock.goalReached
                            ? '목표 시간 완료'
                            : clock.running
                            ? '기도 중'
                            : widget.roomId != null
                            ? '일시정지'
                            : '잠시 쉬는 중',
                        style: TextStyle(
                          color: !clock.running && !clock.goalReached
                              ? const Color(0xffffcc80)
                              : accent,
                          fontSize: !clock.running ? 22 : 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (_isSyncedLiveRoom ||
                          widget.roomGoalMinutes != null) ...[
                        const SizedBox(height: 6),
                        UiText(
                          '내 참여 시간 {time}',
                          values: {'time': clockLabel(clock.elapsed.inSeconds)},
                          style: TextStyle(
                            color: foreground,
                            fontSize: 21,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _buildControls(Color foreground, Color accent) => AnimatedBuilder(
    animation: _autoFinishProgress,
    builder: (context, _) {
      final countingDown = _autoFinish?.isActive == true;
      final remaining = 1 - _autoFinishProgress.value;
      final milliseconds = (remaining * _autoFinishDelay.inMilliseconds)
          .round();
      final seconds = (milliseconds + 999) ~/ 1000;
      final width = MediaQuery.disableAnimationsOf(context)
          ? seconds / _autoFinishDelay.inSeconds
          : remaining;
      final saveFailed = completed != null && !finishing;
      final statusStyle = TextStyle(color: foreground, fontSize: 13);
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_backupFailed)
            UiText(
              '이 기기에 임시 저장하지 못했어요.',
              textAlign: TextAlign.center,
              style: statusStyle,
            ),
          if (awaitingConfirmation && !saveFailed)
            UiText(
              '아직 기도 중인가요?\n3시간이 지나 타이머를 잠시 멈췄어요.',
              textAlign: TextAlign.center,
              style: statusStyle,
            ),
          if (countingDown)
            UiText(
              '목표에 도달했어요.\n{seconds}초 뒤 자동으로 저장합니다.',
              values: {'seconds': seconds},
              textAlign: TextAlign.center,
              style: statusStyle,
            ),
          if (saveFailed)
            Text(
              widget.store.recordError ??
                  widget.store.error ??
                  AppCopy.text(context, '기도 기록을 저장하지 못했어요.'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: statusStyle,
            ),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: foreground,
                    minimumSize: const Size(0, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: completed != null || clock.goalReached
                      ? null
                      : _togglePause,
                  child: UiText(
                    clock.running ? '일시정지' : '기도 이어가기',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: FilledButton(
                  clipBehavior: Clip.antiAlias,
                  style: FilledButton.styleFrom(
                    backgroundColor: _dimScreen
                        ? const Color(0xFF1C2D23)
                        : countingDown
                        ? const Color(0xFFF0F3E8)
                        : accent,
                    foregroundColor: _dimScreen ? foreground : forest,
                    minimumSize: const Size(0, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    backgroundBuilder: countingDown
                        ? (context, states, child) => Stack(
                            alignment: Alignment.center,
                            children: [
                              Positioned.fill(
                                child: FractionallySizedBox(
                                  alignment: Alignment.centerLeft,
                                  widthFactor: width,
                                  child: ColoredBox(
                                    color: _dimScreen
                                        ? const Color(0xFF354A3D)
                                        : accent,
                                  ),
                                ),
                              ),
                              ?child,
                            ],
                          )
                        : null,
                  ),
                  onPressed: finishing ? null : finish,
                  child: UiText(
                    finishing
                        ? '기록하는 중'
                        : completed == null
                        ? '기도 마치기'
                        : '기록 저장 다시 시도',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ],
          ),
          if (saveFailed && widget.store.recordError != null)
            TextButton(
              style: TextButton.styleFrom(foregroundColor: foreground),
              onPressed: () => Navigator.pop(context),
              child: const UiText('나중에 기록 탭에서 다시 시도'),
            ),
        ],
      );
    },
  );
}

class RoomsPage extends StatelessWidget {
  const RoomsPage({super.key, required this.store});
  final PrayerStore store;
  @override
  Widget build(BuildContext context) => DetailScaffold(
    title: '라이브 기도방',
    child: PageBody(
      title: '같은 마음으로, 함께',
      subtitle: '기도방 미리보기 · 실시간 서버 연결 전',
      children: [
        ...['오늘의 감사', '가정의 평안', '이웃의 회복'].map(
          (t) => Paper(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Chip(label: UiText('예시 기도방')),
                heading(t),
                const SizedBox(height: 8),
                uiNote('이 제목을 담아 개인 기도를 시작할 수 있어요.'),
                const SizedBox(height: 12),
                primary(
                  '이 제목으로 혼자 기도',
                  () => openPage(
                    context,
                    SetupPage(store: store, initialTitle: t),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class GoalPage extends StatelessWidget {
  const GoalPage({
    super.key,
    required this.store,
    required this.title,
    required this.target,
  });
  final PrayerStore store;
  final String title;
  final int target;
  @override
  Widget build(BuildContext context) => DetailScaffold(
    title: '기도 목표',
    child: ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final now = store.prayerDate(DateTime.now());
        final start = DateTime.utc(
          now.year,
          now.month,
          now.day - now.weekday + 1,
        );
        final end = start.add(const Duration(days: 7));
        final seconds = store.entries
            .where((entry) {
              final date = store.prayerDate(entry.date);
              final day = DateTime.utc(date.year, date.month, date.day);
              return !day.isBefore(start) && day.isBefore(end);
            })
            .fold<int>(0, (sum, e) => sum + e.seconds);
        return PageBody(
          title: title,
          subtitle: '이번 주 나의 기록 · 월요일부터 일요일까지',
          children: [
            Paper(
              color: sage,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  metric(
                    '${seconds ~/ 60} / $target분',
                    seconds >= target * 60
                        ? '목표를 채웠어요!'
                        : '${((target * 60 - seconds) / 60).ceil()}분 남음',
                  ),
                  const SizedBox(height: 20),
                  LinearProgressIndicator(
                    value: (seconds / (target * 60)).clamp(0, 1),
                    minHeight: 8,
                  ),
                  const SizedBox(height: 16),
                  uiNote('개인 기도와 직접 저장한 기록을 한 번씩 합산해요.'),
                ],
              ),
            ),
            primary(
              '기도 시작',
              () => openPage(
                context,
                SetupPage(store: store, initialTitle: title),
              ),
            ),
            uiNote('그룹 멤버의 시간 합산과 목표기도방 참여는 서버 연결이 필요해요.'),
          ],
        );
      },
    ),
  );
}

class PromisePage extends StatelessWidget {
  const PromisePage({super.key, required this.store});
  final PrayerStore store;
  @override
  Widget build(BuildContext context) => DetailScaffold(
    title: '매일 기도 약속',
    child: ListenableBuilder(
      listenable: store,
      builder: (context, _) => PageBody(
        title: '우리의 매일 한 시간',
        subtitle: '각자의 자리에서, 같은 마음으로',
        children: [
          Paper(
            color: sage,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                uiHeading('오늘 · 하루 60분'),
                const SizedBox(height: 24),
                metric(
                  '${store.todaySeconds ~/ 60} / 60분',
                  store.todaySeconds >= 3600
                      ? '오늘의 목표를 채웠어요.'
                      : '조금 더 마음을 모아볼까요?',
                ),
                const SizedBox(height: 16),
                LinearProgressIndicator(
                  value: (store.todaySeconds / 3600).clamp(0, 1),
                ),
              ],
            ),
          ),
          primary('기도 이어가기', () => openPage(context, SetupPage(store: store))),
          uiNote('친구 초대·완료 알림·톡톡은 계정과 서버 연결 후 사용할 수 있어요.'),
        ],
      ),
    ),
  );
}

class SchedulePage extends StatefulWidget {
  const SchedulePage({super.key, required this.store});
  final PrayerStore store;
  @override
  State<SchedulePage> createState() => _SchedulePageState();
}

class _SchedulePageState extends State<SchedulePage> {
  final title = TextEditingController();
  DateTime date = DateTime.now().add(const Duration(hours: 1));
  String? error;
  @override
  void dispose() {
    title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => DetailScaffold(
    title: '내 기도 예약',
    child: PageBody(
      title: '기도할 시간을 정해요',
      subtitle: '이 기기에 일정을 저장해요.',
      children: [
        TextField(
          controller: title,
          maxLength: 100,
          decoration: const InputDecoration(label: UiText('모임명 또는 기도제목')),
        ),
        ListTile(
          title: const UiText('날짜와 시작 시간'),
          subtitle: Text(
            '${date.year}.${date.month}.${date.day}  ${clockLabel(date.hour * 60 + date.minute)}',
          ),
          trailing: const Icon(Icons.edit_calendar_outlined),
          onTap: () async {
            final day = await showDatePicker(
              context: context,
              initialDate: date,
              firstDate: DateTime.now().subtract(const Duration(days: 1)),
              lastDate: DateTime.now().add(const Duration(days: 730)),
            );
            if (day == null || !context.mounted) return;
            final time = await showTimePicker(
              context: context,
              initialTime: TimeOfDay.fromDateTime(date),
            );
            if (time != null && mounted) {
              setState(
                () => date = DateTime(
                  day.year,
                  day.month,
                  day.day,
                  time.hour,
                  time.minute,
                ),
              );
            }
          },
        ),
        if (error != null)
          Text(error!, style: const TextStyle(color: Colors.red)),
        primary('예약 저장', () async {
          if (title.text.trim().isEmpty || !date.isAfter(DateTime.now())) {
            setState(() => error = '기도제목과 미래의 시작 시간을 입력해 주세요.');
            return;
          }
          widget.store.schedules.add(
            '${title.text.trim()} · ${date.month}/${date.day} ${TimeOfDay.fromDateTime(date).format(context)}',
          );
          await widget.store.save();
          if (context.mounted) Navigator.pop(context);
        }),
        uiNote('푸시 알림과 그룹 초대 전송은 서버 연결 전이에요. 예약은 앱 안에서 확인할 수 있어요.'),
        ...widget.store.schedules.map((s) => ListTile(title: Text(s))),
      ],
    ),
  );
}

enum _PrayerSummaryPeriod {
  all('누적'),
  year('연간'),
  month('월간'),
  week('주간');

  const _PrayerSummaryPeriod(this.label);
  final String label;

  ({DateTime start, DateTime end})? range(DateTime day) => switch (this) {
    all => null,
    year => (start: DateTime(day.year), end: DateTime(day.year + 1)),
    month => (
      start: DateTime(day.year, day.month),
      end: DateTime(day.year, day.month + 1),
    ),
    week => (
      start: DateTime(day.year, day.month, day.day - day.weekday % 7),
      end: DateTime(day.year, day.month, day.day + (7 - day.weekday % 7)),
    ),
  };
}

class RecordsScreen extends StatefulWidget {
  const RecordsScreen({super.key, required this.store});
  final PrayerStore store;
  @override
  State<RecordsScreen> createState() => _RecordsScreenState();
}

class _RecordsScreenState extends State<RecordsScreen> {
  _PrayerSummaryPeriod _period = _PrayerSummaryPeriod.all;
  DateTime? _month;
  DateTime? _selectedDay;

  void _showToday() => setState(() {
    _month = null;
    _selectedDay = null;
  });

  void _showDay(DateTime day) => setState(() {
    _month = DateTime(day.year, day.month);
    _selectedDay = day;
  });

  static String _totalDuration(BuildContext context, int seconds) {
    final hours = seconds ~/ 3600;
    return hours == 0
        ? prayerDurationText(context, seconds)
        : AppCopy.text(context, '{hours}시간 {duration}', {
            'hours': hours,
            'duration': prayerDurationText(context, seconds % 3600),
          });
  }

  String _periodLabel(
    BuildContext context,
    ({DateTime start, DateTime end})? range,
  ) {
    if (range == null) return AppCopy.text(context, '지금까지 쌓인 나의 기도');
    final start = range.start;
    if (_period == _PrayerSummaryPeriod.year) {
      return AppCopy.text(context, '{year}년', {'year': start.year});
    }
    if (_period == _PrayerSummaryPeriod.month) {
      return !AppCopy.isKorean(context)
          ? MaterialLocalizations.of(context).formatMonthYear(start)
          : '${start.year}년 ${start.month}월';
    }
    final end = DateTime(range.end.year, range.end.month, range.end.day - 1);
    final endYear = end.year == start.year ? '' : '${end.year}. ';
    return '${start.year}. ${start.month}. ${start.day}. – $endYear${end.month}. ${end.day}.';
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final today = DateUtils.dateOnly(store.prayerDate(DateTime.now()));
    final todayMonth = DateTime(today.year, today.month);
    final month = _month ?? todayMonth;
    final selectedDay = _month == null ? today : _selectedDay;
    final canRecordSelectedDay =
        selectedDay == null ||
        (!selectedDay.isBefore(_firstManualPrayerDay) &&
            !selectedDay.isAfter(today));
    final count = DateUtils.getDaysInMonth(month.year, month.month);
    final offset = month.weekday % 7;
    final range = _period.range(
      selectedDay ?? (month == todayMonth ? today : month),
    );
    final periodDays = <DateTime>{};
    final secondsByDay = <int, int>{};
    final entries = <PrayerEntry>[];
    var seconds = 0;
    var recordCount = 0;
    for (final entry in store.entries) {
      final day = DateUtils.dateOnly(store.prayerDate(entry.date));
      if (range == null ||
          (!day.isBefore(range.start) && day.isBefore(range.end))) {
        seconds += entry.seconds;
        recordCount++;
        periodDays.add(day);
      }
      if (day.year == month.year && day.month == month.month) {
        secondsByDay.update(
          day.day,
          (total) => total + entry.seconds,
          ifAbsent: () => entry.seconds,
        );
        if (selectedDay == null || sameDay(selectedDay, day)) {
          entries.add(entry);
        }
      }
    }

    return PageBody(
      title: '기도의 발자취',
      children: [
        Paper(
          color: sage,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ResponsiveSegments<_PrayerSummaryPeriod>(
                expandedInsets: EdgeInsets.zero,
                showSelectedIcon: false,
                style: SegmentedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  selectedBackgroundColor: forest,
                  selectedForegroundColor: Colors.white,
                  side: const BorderSide(color: Color(0xFFA6B9A5)),
                ),
                segments: [
                  for (final period in _PrayerSummaryPeriod.values)
                    ButtonSegment(value: period, label: UiText(period.label)),
                ],
                selected: {_period},
                onSelectionChanged: (periods) =>
                    setState(() => _period = periods.single),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  if (range != null)
                    IconButton(
                      tooltip: AppCopy.text(context, '이전 기간'),
                      icon: const Icon(Icons.chevron_left),
                      onPressed: () {
                        final day = DateTime(
                          range.start.year,
                          range.start.month,
                          range.start.day - 1,
                        );
                        _showDay(_period.range(day)!.start);
                      },
                    ),
                  Expanded(
                    child: Text(
                      _periodLabel(context, range),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ),
                  if (range != null)
                    IconButton(
                      tooltip: AppCopy.text(context, '다음 기간'),
                      icon: const Icon(Icons.chevron_right),
                      onPressed: range.end.isAfter(today)
                          ? null
                          : () => _showDay(
                              _period.range(today)!.start == range.end
                                  ? today
                                  : range.end,
                            ),
                    ),
                ],
              ),
              Text(
                _totalDuration(context, seconds),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                AppCopy.text(context, '{count}회 기록 · {days}일 기도', {
                  'count': recordCount,
                  'days': periodDays.length,
                }),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: Theme.of(context).colorScheme.primary),
              ),
            ],
          ),
        ),
        if (widget.store.recordsLoading) const LinearProgressIndicator(),
        if (widget.store.recordError case final message?)
          Paper(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                UiErrorText(message),
                TextButton(
                  onPressed: widget.store.recordsLoading
                      ? null
                      : widget.store.refreshRecords,
                  child: const UiText('기도 기록 동기화 다시 시도'),
                ),
              ],
            ),
          ),
        Row(
          children: [
            IconButton(
              tooltip: AppCopy.text(context, '이전 달'),
              onPressed: () => setState(() {
                _month = DateTime(month.year, month.month - 1);
                _selectedDay = null;
              }),
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: heading(
                  !AppCopy.isKorean(context)
                      ? MaterialLocalizations.of(context).formatMonthYear(month)
                      : '${month.year}년 ${month.month}월',
                ),
              ),
            ),
            IconButton(
              tooltip: AppCopy.text(context, '다음 달'),
              onPressed: () => setState(() {
                _month = DateTime(month.year, month.month + 1);
                _selectedDay = null;
              }),
              icon: const Icon(Icons.chevron_right),
            ),
            TextButton(onPressed: _showToday, child: const UiText('오늘')),
          ],
        ),
        Row(
          children: [
            for (final d in switch (AppCopy.languageOf(context)) {
              'en' when MediaQuery.textScalerOf(context).scale(14) <= 17 => [
                'Sun',
                'Mon',
                'Tue',
                'Wed',
                'Thu',
                'Fri',
                'Sat',
              ],
              'ko' => ['일', '월', '화', '수', '목', '금', '토'],
              _ => MaterialLocalizations.of(context).narrowWeekdays,
            })
              Expanded(child: Center(child: Text(d))),
          ],
        ),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: count + offset,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            mainAxisExtent: max(
              48.0,
              MediaQuery.textScalerOf(context).scale(16) + 30,
            ),
          ),
          itemBuilder: (context, i) {
            if (i < offset) return const SizedBox.shrink();
            final day = DateTime(month.year, month.month, i - offset + 1);
            final hasEntry = secondsByDay.containsKey(day.day);
            final goal = store.dailyGoalForDate(day);
            final reached =
                goal > 0 && (secondsByDay[day.day] ?? 0) >= goal * 60;
            final isToday = sameDay(today, day);
            final isSelected = selectedDay != null && sameDay(selectedDay, day);
            final darkFill = hasEntry && !isToday;
            void selectDay() => setState(() {
              _month = month;
              _selectedDay = isSelected ? null : day;
            });

            return Semantics(
              label: [
                if (isToday) AppCopy.text(context, '오늘'),
                !AppCopy.isKorean(context)
                    ? MaterialLocalizations.of(context).formatMediumDate(day)
                    : '${day.month}월 ${day.day}일',
                AppCopy.text(
                  context,
                  reached
                      ? '기도 목표 달성'
                      : hasEntry
                      ? '기도 기록 있음'
                      : '기도 기록 없음',
                ),
              ].join(', '),
              selected: isSelected,
              button: true,
              excludeSemantics: true,
              onTap: selectDay,
              child: InkWell(
                onTap: selectDay,
                borderRadius: BorderRadius.circular(24),
                child: Center(
                  child: Container(
                    width: 40,
                    height: 40,
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: isSelected
                          ? Border.all(
                              color: Theme.of(context).colorScheme.primary,
                              width: 2,
                            )
                          : null,
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: reached
                            ? const Color(0xFFFFE19A)
                            : isToday
                            ? const Color(0xFFE1EFDB)
                            : (hasEntry ? forest : null),
                        border: reached
                            ? Border.all(color: const Color(0xFFC69122))
                            : null,
                      ),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Text(
                            '${day.day}',
                            style: TextStyle(
                              color: reached
                                  ? const Color(0xFF583A12)
                                  : day.weekday == DateTime.sunday
                                  ? (darkFill
                                        ? const Color(0xFFFFAEAF)
                                        : const Color(0xFFB3261E))
                                  : (darkFill
                                        ? Colors.white
                                        : (isToday
                                              ? forest
                                              : Theme.of(context)
                                                    .colorScheme
                                                    .onSurface)),
                              fontWeight: hasEntry || isToday
                                  ? FontWeight.bold
                                  : null,
                            ),
                          ),
                          if (reached)
                            const Positioned(
                              right: 1,
                              top: 1,
                              child: Icon(
                                Icons.star_rounded,
                                size: 12,
                                color: Color(0xFF79500C),
                              ),
                            )
                          else if (isToday && hasEntry)
                            const Positioned(
                              bottom: 3,
                              child: Icon(Icons.circle, size: 4, color: forest),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        const Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Icon(Icons.star_rounded, size: 17, color: Color(0xFF79500C)),
            SizedBox(width: 4),
            UiText('기도 목표 달성'),
          ],
        ),
        OutlinedButton.icon(
          onPressed: canRecordSelectedDay
              ? () => openPage(
                  context,
                  ManualEntryPage(
                    store: widget.store,
                    initialDate: selectedDay,
                  ),
                )
              : null,
          icon: const Icon(Icons.edit_outlined),
          label: const UiText('직접 기도 기록'),
        ),
        if (!canRecordSelectedDay) uiNote('2020년부터 오늘까지의 날짜에 기록할 수 있어요.'),
        heading(
          !AppCopy.isKorean(context)
              ? AppCopy.text(context, '{date}의 기도', {
                  'date': selectedDay == null
                      ? MaterialLocalizations.of(context).formatMonthYear(month)
                      : MaterialLocalizations.of(context)
                            .formatMediumDate(selectedDay),
                })
              : (selectedDay == null
                    ? '${month.month}월의 기도'
                    : '${selectedDay.month}월 ${selectedDay.day}일의 기도'),
        ),
        if (selectedDay != null && !selectedDay.isAfter(today))
          _daySummary(
            context,
            secondsByDay[selectedDay.day] ?? 0,
            store.dailyGoalForDate(selectedDay),
          ),
        if (entries.isEmpty &&
            !widget.store.recordsLoading &&
            widget.store.recordError == null)
          const Paper(child: UiText('선택한 날짜에 기도 기록이 없어요.')),
        for (final entry in entries)
          _PrayerRecordCard(store: widget.store, entry: entry),
      ],
    );
  }

  Widget _daySummary(BuildContext context, int seconds, int goal) {
    final theme = Theme.of(context);
    final reached = goal > 0 && seconds >= goal * 60;
    final percent = goal > 0 ? seconds * 100 ~/ (goal * 60) : 0;
    return Paper(
      color: reached ? const Color(0xFFFFF1CC) : sage,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Wrap(
            spacing: 20,
            runSpacing: 8,
            children: [
              _dayMetric(context, '총 기도 시간', _totalDuration(context, seconds)),
              _dayMetric(
                context,
                '하루 기도 목표',
                goal == 0
                    ? AppCopy.text(context, '설정 안 함')
                    : AppCopy.text(context, '{minutes}분', {'minutes': goal}),
              ),
            ],
          ),
          if (goal > 0 &&
              !widget.store.recordsLoading &&
              widget.store.recordError == null) ...[
            LinearProgressIndicator(
              value: (seconds / (goal * 60)).clamp(0.0, 1.0),
              minHeight: 7,
              borderRadius: BorderRadius.circular(8),
              color: Theme.of(context).colorScheme.primary,
              semanticsLabel: AppCopy.text(context, '목표 기도 진행률'),
            ),
            UiText(
              reached ? '목표 달성 · {percent}%' : '목표 진행률 {percent}%',
              values: {'percent': percent},
              style: theme.textTheme.labelLarge,
            ),
          ],
        ],
      ),
    );
  }

  Widget _dayMetric(BuildContext context, String label, String value) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        UiText(label, style: text.labelMedium),
        Text(
          value,
          style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}

class _PrayerRecordCard extends StatelessWidget {
  const _PrayerRecordCard({required this.store, required this.entry});

  final PrayerStore store;
  final PrayerEntry entry;

  @override
  Widget build(BuildContext context) => Paper(
    onTap: () =>
        openPage(context, _PrayerRecordDetails(store: store, entry: entry)),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              heading(entry.title),
              if (entry.topicAuthor case final author?)
                UiText('작성자 {author}', values: {'author': '@$author'}),
              note(
                '${AppCopy.text(context, entry.kind)} · ${prayerDurationText(context, entry.seconds)}',
              ),
              const SizedBox(height: 4),
              if (entry.startedAt case final start?)
                note(
                  AppCopy.text(context, '시작 {time}', {
                    'time': _prayerStartLabel(context, store.prayerDate(start)),
                  }),
                )
              else
                note(
                  AppCopy.text(context, '기록 날짜 {date}', {
                    'date': MaterialLocalizations.of(context)
                        .formatCompactDate(store.prayerDate(entry.date)),
                  }),
                ),
            ],
          ),
        ),
        const Icon(Icons.chevron_right, size: 20),
      ],
    ),
  );
}

String _prayerStartLabel(BuildContext context, DateTime start) =>
    '${MaterialLocalizations.of(context).formatCompactDate(start)} · ${TimeOfDay.fromDateTime(start).format(context)}';

class _PrayerRecordDetails extends StatefulWidget {
  const _PrayerRecordDetails({required this.store, required this.entry});

  final PrayerStore store;
  final PrayerEntry entry;

  @override
  State<_PrayerRecordDetails> createState() => _PrayerRecordDetailsState();
}

class _PrayerRecordDetailsState extends State<_PrayerRecordDetails> {
  bool _deleting = false;

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const UiText('이 기록을 삭제할까요?'),
        content: const UiText('삭제하면 누적 기도 시간에도 반영돼요.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const UiText('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const UiText('삭제'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() => _deleting = true);
    final store = widget.store;
    final deleted = await store.remove(widget.entry.id);
    if (!mounted) return;
    if (deleted) {
      if (ModalRoute.of(context)?.isCurrent == true) Navigator.pop(context);
    } else {
      setState(() => _deleting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            store.recordError ?? store.error ?? '기도 기록을 삭제하지 못했어요.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final day = widget.store.prayerDate(entry.date);
    final time = TimeOfDay(hour: day.hour, minute: day.minute).format(context);
    return DetailScaffold(
      title: '기도 기록 상세',
      child: PageBody(
        title: entry.title,
        translateTitle: false,
        children: [
          Paper(
            color: sage,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                uiNote('기도 시간'),
                heading(prayerDurationText(context, entry.seconds)),
                const Divider(),
                if (entry.topicAuthor case final author?)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.person_outline),
                    title: const UiText('기도제목 작성자'),
                    subtitle: Text('@$author'),
                  ),
                if (entry.startedAt case final start?)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.play_circle_outline),
                    title: const UiText('기도 시작 시간'),
                    subtitle: Text(
                      _prayerStartLabel(
                        context,
                        widget.store.prayerDate(start),
                      ),
                    ),
                  ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.calendar_today_outlined),
                  title: const UiText('기도한 날짜'),
                  subtitle: Text(
                    !AppCopy.isKorean(context)
                        ? '${MaterialLocalizations.of(context).formatFullDate(day)} · $time'
                        : '${day.year}년 ${day.month}월 ${day.day}일 · $time',
                  ),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.volunteer_activism_outlined),
                  title: const UiText('기도 방식'),
                  subtitle: UiText(entry.kind),
                ),
              ],
            ),
          ),
          if (entry.note.isNotEmpty)
            Paper(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [uiHeading('기도 메모'), SelectableText(entry.note)],
              ),
            ),
          TextButton.icon(
            onPressed: _deleting ? null : _delete,
            icon: const Icon(Icons.delete_outline),
            label: const UiText('기록 삭제'),
          ),
        ],
      ),
    );
  }
}

final _firstManualPrayerDay = DateTime(2020);

class ManualEntryPage extends StatefulWidget {
  const ManualEntryPage({super.key, required this.store, this.initialDate});
  final PrayerStore store;
  final DateTime? initialDate;
  @override
  State<ManualEntryPage> createState() => _ManualEntryPageState();
}

class _ManualEntryPageState extends State<ManualEntryPage> {
  final form = GlobalKey<FormState>();
  final title = TextEditingController(),
      minutes = TextEditingController(),
      memo = TextEditingController();
  late DateTime date = widget.initialDate ?? _today;
  DateTime get _today =>
      DateUtils.dateOnly(widget.store.prayerDate(DateTime.now()));
  late final String id = _newRecordId(DateTime.now());
  bool saving = false;
  String? saveError;
  @override
  void dispose() {
    title.dispose();
    minutes.dispose();
    memo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => DetailScaffold(
    title: '직접 기도 기록',
    child: Form(
      key: form,
      child: PageBody(
        title: '오늘의 기도를 남겨요',
        children: [
          TextFormField(
            controller: title,
            decoration: InputDecoration(
              labelText: AppCopy.text(context, '기도제목'),
            ),
            validator: (v) {
              final value = v?.trim() ?? '';
              if (value.isEmpty) return AppCopy.text(context, '기도제목을 입력해 주세요.');
              return value.length > 10000
                  ? AppCopy.text(context, '기도제목은 10,000자 이내로 입력해 주세요.')
                  : null;
            },
          ),
          TextFormField(
            controller: minutes,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: AppCopy.text(context, '기도 시간 (분)'),
            ),
            validator: (v) {
              final n = int.tryParse(v ?? '');
              return n == null || n < 1 || n > 1440
                  ? AppCopy.text(context, '1~1440분 사이로 입력해 주세요.')
                  : null;
            },
          ),
          ListTile(
            title: const UiText('기도한 날짜'),
            subtitle: Text('${date.year}.${date.month}.${date.day}'),
            trailing: const Icon(Icons.calendar_month_outlined),
            onTap: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: date,
                firstDate: _firstManualPrayerDay,
                lastDate: _today,
              );
              if (d != null && mounted) setState(() => date = d);
            },
          ),
          TextFormField(
            controller: memo,
            minLines: 3,
            maxLines: 6,
            decoration: InputDecoration(
              labelText: AppCopy.text(context, '기도 메모 (선택)'),
            ),
            validator: (v) => (v?.trim().length ?? 0) > 50000
                ? AppCopy.text(context, '기도 메모는 50,000자 이내로 입력해 주세요.')
                : null,
          ),
          if (saveError case final message?) UiErrorText(message),
          FilledButton(
            onPressed: saving
                ? null
                : () async {
                    if (!form.currentState!.validate()) return;
                    setState(() {
                      saveError = null;
                      saving = true;
                    });
                    final store = widget.store;
                    final saved = await store.add(
                      PrayerEntry(
                        id,
                        title.text.trim(),
                        int.parse(minutes.text) * 60,
                        store.prayerDayBasis == PrayerDayBasis.korea
                            ? DateTime.utc(
                                date.year,
                                date.month,
                                date.day,
                              ).subtract(const Duration(hours: 9))
                            : date,
                        memo.text.trim(),
                        '개인 기도',
                      ),
                    );
                    if (!context.mounted) return;
                    if (saved) {
                      Navigator.pop(context);
                    } else {
                      setState(() {
                        saving = false;
                        saveError =
                            store.recordError ??
                            store.error ??
                            '기도 기록을 저장하지 못했어요.';
                      });
                    }
                  },
            child: UiText(saving ? '저장 중' : '기록 저장'),
          ),
        ],
      ),
    ),
  );
}

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.store,
    this.onExitToLogin,
    this.onAllDevices,
    this.accountEmail,
    this.accountName,
    this.nickname,
    this.feedRepository,
    this.onEditNickname,
    this.socialButtons,
    this.contactEmailSetting,
    this.onRequestWithdrawal,
    this.onEditSpringPassword,
    this.authenticated = false,
    this.signingOut = false,
  });
  final PrayerStore store;
  final Future<void> Function()? onExitToLogin, onAllDevices;
  final String? accountEmail;
  final String? accountName;
  final String? nickname;
  final PrayerFeedRepository? feedRepository;
  final Future<void> Function()? onEditNickname;
  final Widget? socialButtons;
  final Widget? contactEmailSetting;
  final Future<void> Function()? onRequestWithdrawal;
  final VoidCallback? onEditSpringPassword;
  final bool authenticated;
  final bool signingOut;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  int _profileRevision = 0;

  Future<void> _openSettings() async {
    final repository = widget.feedRepository;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _SettingsPage(
          store: widget.store,
          notificationRepository: repository is ApiPrayerTopicRepository
              ? repository
              : null,
          onAllDevices: widget.onAllDevices,
          onSignOut: widget.authenticated ? widget.onExitToLogin : null,
          contactEmailSetting: widget.contactEmailSetting,
          socialButtons: widget.socialButtons,
          onEditSpringPassword: widget.signingOut
              ? null
              : widget.onEditSpringPassword,
          onRequestWithdrawal: widget.onRequestWithdrawal,
          privacySetting: repository is ApiPrayerTopicRepository
              ? ProfileSearchPrivacy(repository: repository)
              : null,
        ),
      ),
    );
    if (mounted) setState(() => _profileRevision++);
  }

  Future<void> _editProfile() async {
    await widget.onEditNickname?.call();
    if (mounted) setState(() => _profileRevision++);
  }

  @override
  Widget build(BuildContext context) {
    final ProfileScreen(
      :store,
      :onExitToLogin,
      :accountEmail,
      :accountName,
      :nickname,
      :feedRepository,
      :onEditNickname,
      :authenticated,
    ) = widget;
    final displayName = accountName ?? nickname ?? store.name;
    return PageBody(
      title: '내 프로필',
      titleAction: TextButton.icon(
        icon: const Icon(Icons.settings_outlined),
        label: const UiText('설정'),
        onPressed: _openSettings,
      ),
      children: [
        const FeedbackButton(),
        if (feedRepository == null)
          Paper(
            child: Row(
              children: [
                CircleAvatar(
                  radius: 28,
                  backgroundColor: sage,
                  child: Text(
                    displayName.isEmpty ? '나' : displayName.characters.first,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      heading(displayName),
                      if (authenticated && nickname != null) note('@$nickname'),
                      note(
                        authenticated ? (accountEmail ?? '소셜 계정') : '기기 저장 프로필',
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: AppCopy.text(
                    context,
                    authenticated ? '프로필 수정' : '프로필 편집',
                  ),
                  onPressed: authenticated
                      ? (onEditNickname == null ? null : _editProfile)
                      : () async {
                          final value = await textDialog(
                            context,
                            '프로필 편집',
                            '이름',
                          );
                          if (value != null) {
                            store.name = value;
                            await store.save();
                          }
                        },
                  icon: const Icon(Icons.edit_outlined),
                ),
              ],
            ),
          ),
        if (feedRepository case final repository?)
          OwnFeedProfile(
            key: ValueKey(_profileRevision),
            onEdit: onEditNickname == null ? null : _editProfile,
            repository: repository,
            store: store,
            nameDisplay: store.feedNameDisplay,
          )
        else ...[
          uiHeading('내 기도제목'),
          uiNote('로그인하면 내가 올린 기도제목을 볼 수 있어요.'),
        ],
        if (!authenticated && onExitToLogin != null)
          OutlinedButton.icon(
            onPressed: onExitToLogin,
            icon: const Icon(Icons.login),
            label: const UiText('로그인 화면으로'),
          ),
        Paper(
          color: sage,
          child: UiText(
            authenticated ? '기도 기록은 계정에 저장돼요. 같은 계정으로 로그인하면 다른 기기에서도 볼 수 있어요.' : '아멘모아 · 기기 저장 모드\n\n둘러보기 중에 작성한 기록은 이 기기에 저장돼요. 계정으로 저장하려면 로그인해 주세요.',
          ),
        ),
      ],
    );
  }
}

class _SettingsPage extends StatefulWidget {
  const _SettingsPage({
    required this.store,
    this.onSignOut,
    this.onAllDevices,
    this.notificationRepository,
    this.privacySetting,
    this.contactEmailSetting,
    this.socialButtons,
    this.onEditSpringPassword,
    this.onRequestWithdrawal,
  });

  final PrayerStore store;
  final ApiPrayerTopicRepository? notificationRepository;
  final Future<void> Function()? onSignOut, onAllDevices;
  final Widget? privacySetting;
  final Widget? contactEmailSetting;
  final Widget? socialButtons;
  final VoidCallback? onEditSpringPassword;
  final Future<void> Function()? onRequestWithdrawal;

  @override
  State<_SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<_SettingsPage> {
  bool _signingOut = false;
  bool _requestingWithdrawal = false;

  static const _customGoal = 0;
  late bool _customGoalSelected =
      widget.store.prayerTimerUsesCustomGoal ||
      !prayerTimerGoals.contains(widget.store.prayerTimerGoalMinutes);
  late final _goalInput = TextEditingController(
    text: '${widget.store.prayerTimerGoalMinutes}',
  );

  @override
  void dispose() {
    _goalInput.dispose();
    super.dispose();
  }

  Future<void> _savePrayerTimerGoal() async {
    final minutes = int.tryParse(_goalInput.text);
    if (minutes == null || minutes < 1 || minutes > 180) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: UiText('1분부터 180분까지 입력해 주세요.')));
      return;
    }
    FocusScope.of(context).unfocus();
    widget.store.prayerTimerGoalMinutes = minutes;
    widget.store.prayerTimerUsesCustomGoal = true;
    await widget.store.save();
    if (!mounted) return;
    final error = widget.store.error;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: UiText(
          error ?? '기도 타이머 목표를 {minutes}분으로 설정했어요.',
          values: {'minutes': minutes},
        ),
      ),
    );
  }

  bool _regionBusy = false;
  String? _sharedRegion;

  Future<void> _shareRegion(ApiPrayerTopicRepository repository) async {
    setState(() => _regionBusy = true);
    try {
      final previous = await repository.adminRegion();
      if (!mounted) return;
      setState(() => _sharedRegion = previous);
      var value = previous.isEmpty ? widget.store.currentRegion : previous;
      final choice = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: const UiText('관리자에게 지역 공유'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const UiText(
                '공유를 누르면 입력한 지역이 계정에 저장되고 관리자에게 표시됩니다. 상세 주소는 입력하지 마세요.',
              ),
              TextFormField(
                initialValue: value,
                maxLength: 40,
                decoration: const InputDecoration(
                  hint: UiText('예: 서울, 부산, 도쿄'),
                ),
                onChanged: (text) => value = text,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const UiText('취소'),
            ),
            if (previous.isNotEmpty)
              TextButton(
                onPressed: () => Navigator.pop(context, ''),
                child: const UiText('지역 공유 해제'),
              ),
            FilledButton(
              onPressed: () {
                if (value.trim().isNotEmpty) {
                  Navigator.pop(context, value.trim());
                }
              },
              child: const UiText('지역 공유'),
            ),
          ],
        ),
      );
      if (choice == null || !mounted) return;
      final result = await repository.adminRegion(save: choice);
      if (mounted) setState(() => _sharedRegion = result);
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: UiText('지역 설정을 확인하지 못했어요. 다시 시도해 주세요.')),
        );
      }
    } finally {
      if (mounted) setState(() => _regionBusy = false);
    }
  }

  Future<void> _editRegion() async {
    var region = widget.store.currentRegion;
    final saved = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const UiText('현재 지역'),
        content: TextFormField(
          initialValue: region,
          maxLength: 40,
          autofocus: true,
          decoration: const InputDecoration(hint: UiText('예: 서울, 부산, 도쿄')),
          onChanged: (value) => region = value,
          onFieldSubmitted: (value) => Navigator.pop(context, value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const UiText('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, region.trim()),
            child: const UiText('저장'),
          ),
        ],
      ),
    );
    if (!mounted || saved == null) return;
    widget.store.currentRegion = saved;
    await widget.store.save();
  }

  Future<void> _signOut() async {
    final signOut = widget.onSignOut;
    if (_signingOut || signOut == null) return;
    setState(() => _signingOut = true);
    try {
      await signOut();
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  Future<void> _confirmWithdrawal() async {
    final withdraw = widget.onRequestWithdrawal;
    if (_signingOut || _requestingWithdrawal || withdraw == null) return;
    setState(() => _requestingWithdrawal = true);
    try {
      await withdraw();
    } on AuthFailure catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: UiErrorText(error.message)));
      }
    } finally {
      if (mounted) setState(() => _requestingWithdrawal = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.store,
    builder: (context, _) => PrayerTextScale(
      factor: widget.store.textScale,
      child: DetailScaffold(
        title: '설정',
        child: _SettingsScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: pageGutter(MediaQuery.sizeOf(context).width),
            vertical: 16,
          ),
          children: [
            if (canInstallWebApp())
              _SettingsSection(
                title: '홈 화면에 추가',
                children: [
                  OutlinedButton.icon(
                    onPressed: installWebApp,
                    icon: const Icon(Icons.add_to_home_screen),
                    label: const UiText('아멘모아 앱 설치'),
                  ),
                ],
              ),
            if (widget.notificationRepository != null ||
                widget.socialButtons != null ||
                widget.onEditSpringPassword != null)
              _SettingsSection(
                title: '로그인 및 보안',
                children: [
                  if (widget.notificationRepository case final safetyApi?)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.block),
                      title: const UiText('차단 및 숨기기'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) => MemberSafetyPage(api: safetyApi),
                        ),
                      ),
                    ),
                  if (widget.notificationRepository case final api?
                      when widget.onSignOut != null &&
                          widget.onAllDevices != null)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.devices),
                      title: const UiText('로그인 기기 및 이력'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) => DevicePage(
                            api: api,
                            onExit: widget.onSignOut!,
                            onAll: widget.onAllDevices!,
                          ),
                        ),
                      ),
                    ),
                  ?widget.socialButtons,
                  if (widget.onEditSpringPassword case final editPassword?)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.lock_outline),
                      title: const UiText('이메일 로그인 비밀번호'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _signingOut || _requestingWithdrawal
                          ? null
                          : editPassword,
                    ),
                ],
              ),
            if (widget.privacySetting != null ||
                widget.contactEmailSetting != null)
              _SettingsSection(
                title: '계정과 공개 범위',
                children: [?widget.privacySetting, ?widget.contactEmailSetting],
              ),
            _SettingsSection(
              title: '화면과 언어',
              children: [
                const AppLanguagePicker(),
                DropdownButtonFormField<FeedNameDisplay>(
                  isExpanded: true,
                  initialValue: widget.store.feedNameDisplay,
                  decoration: InputDecoration(
                    labelText: AppCopy.text(context, '피드에 표시할 이름'),
                  ),
                  items: [
                    for (final display in FeedNameDisplay.values)
                      DropdownMenuItem(
                        value: display,
                        child: UiText(
                          display.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (display) {
                    if (display == null) return;
                    widget.store.feedNameDisplay = display;
                    unawaited(widget.store.save());
                  },
                ),
                uiHeading('글씨 크기'),
                ResponsiveSegments<double>(
                  segments: const [
                    ButtonSegment(value: 1, label: UiText('기본')),
                    ButtonSegment(value: 1.2, label: UiText('크게')),
                    ButtonSegment(value: 1.4, label: UiText('더 크게')),
                  ],
                  selected: {widget.store.textScale},
                  onSelectionChanged: (v) {
                    widget.store.textScale = v.first;
                    unawaited(widget.store.save());
                  },
                ),
                DropdownButtonFormField<ThemeMode>(
                  initialValue: AppTheme.mode.value,
                  isExpanded: true,
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.brightness_6_outlined),
                    labelText: AppCopy.text(context, '화면 테마'),
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: ThemeMode.system,
                      child: UiText('기기 설정 따르기'),
                    ),
                    DropdownMenuItem(
                      value: ThemeMode.light,
                      child: UiText('라이트 모드'),
                    ),
                    DropdownMenuItem(
                      value: ThemeMode.dark,
                      child: UiText('다크 모드'),
                    ),
                  ],
                  onChanged: AppTheme.select,
                ),
              ],
            ),
            if (webAppRelease().isEmpty &&
                const String.fromEnvironment('AMENMOA_VERSION').isNotEmpty)
              const ListTile(
                title: UiText('앱 버전'),
                trailing: Text(String.fromEnvironment('AMENMOA_VERSION')),
              ),
            const FeedbackButton(),
            if (webAppRelease().isNotEmpty)
              _SettingsSection(
                title: '앱 버전',
                children: const [AppVersionSetting()],
              ),
            if (widget.notificationRepository case final repository?)
              _SettingsSection(
                title: '알림',
                children: [
                  if (kIsWeb) WebPushSetting(repository: repository),
                  NotificationPreferencesSetting(repository: repository),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.flag_outlined),
                    title: const UiText('기도 목표 알림과 캘린더 공유'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => openPage(
                      context,
                      PrayerActivitySettingsPage(
                        repository: repository,
                        store: widget.store,
                      ),
                    ),
                  ),
                ],
              ),
            _SettingsSection(
              title: '지역과 하루 집계',
              children: [
                DropdownButtonFormField<PrayerDayBasis>(
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: AppCopy.text(context, '지역 기준'),
                  ),
                  initialValue: widget.store.prayerDayBasis,
                  items: [
                    for (final basis in PrayerDayBasis.values)
                      DropdownMenuItem(
                        value: basis,
                        child: UiText(basis.label),
                      ),
                  ],
                  onChanged: (basis) {
                    if (basis == null) return;
                    widget.store.prayerDayBasis = basis;
                    unawaited(widget.store.save());
                    unawaited(widget.store.syncActivityGoal(offsetOnly: true));
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const UiText('현재 지역'),
                  subtitle: Text(
                    widget.store.currentRegion.isEmpty
                        ? '직접 입력 · 이 기기에만 저장'
                        : widget.store.currentRegion,
                  ),
                  trailing: const Icon(Icons.edit_location_alt_outlined),
                  onTap: _editRegion,
                ),
                if (widget.notificationRepository case final repository?)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const UiText('관리자에게 지역 공유'),
                    subtitle: _sharedRegion == null
                        ? const UiText('선택 사항 · 공유 상태 확인 및 변경')
                        : _sharedRegion!.isEmpty
                        ? const UiText('지역 미공유')
                        : Text(_sharedRegion!),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _regionBusy ? null : () => _shareRegion(repository),
                  ),
                DropdownButtonFormField<int>(
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: AppCopy.text(context, '하루 기도 목표'),
                  ),
                  key: ValueKey(widget.store.dailyPrayerGoalMinutes),
                  initialValue: widget.store.dailyPrayerGoalMinutes,
                  items: [
                    for (final minutes in dailyPrayerGoals)
                      DropdownMenuItem(
                        value: minutes,
                        child: UiText(
                          minutes == 0 ? '설정 안 함' : '{minutes}분',
                          values: {'minutes': minutes},
                        ),
                      ),
                  ],
                  onChanged: (minutes) {
                    if (minutes == null) return;
                    unawaited(widget.store.setDailyPrayerGoal(minutes));
                  },
                ),
              ],
            ),
            _SettingsSection(
              title: '기도 타이머',
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: ResponsiveSegments<PrayerTimerMode>(
                    segments: const [
                      ButtonSegment(
                        value: PrayerTimerMode.countUp,
                        label: UiText('경과 시간'),
                      ),
                      ButtonSegment(
                        value: PrayerTimerMode.countDown,
                        label: UiText('남은 시간'),
                      ),
                    ],
                    selected: {widget.store.prayerTimerMode},
                    onSelectionChanged: (value) {
                      widget.store.prayerTimerMode = value.first;
                      unawaited(widget.store.save());
                    },
                  ),
                ),
                if (widget.store.prayerTimerMode ==
                    PrayerTimerMode.countDown) ...[
                  DropdownButtonFormField<int>(
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: AppCopy.text(context, '목표 시간'),
                    ),
                    initialValue: _customGoalSelected
                        ? _customGoal
                        : widget.store.prayerTimerGoalMinutes,
                    items: [
                      for (final minutes in prayerTimerGoals)
                        DropdownMenuItem(
                          value: minutes,
                          child: UiText(
                            '{minutes}분',
                            values: {'minutes': minutes},
                          ),
                        ),
                      const DropdownMenuItem(
                        value: _customGoal,
                        child: UiText('직접 입력'),
                      ),
                    ],
                    onChanged: (minutes) {
                      if (minutes == null) return;
                      setState(
                        () => _customGoalSelected = minutes == _customGoal,
                      );
                      if (_customGoalSelected) return;
                      _goalInput.text = '$minutes';
                      widget.store.prayerTimerGoalMinutes = minutes;
                      widget.store.prayerTimerUsesCustomGoal = false;
                      unawaited(widget.store.save());
                    },
                  ),
                  if (_customGoalSelected) ...[
                    TextFormField(
                      controller: _goalInput,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.done,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(
                        labelText: AppCopy.text(context, '직접 목표 시간 입력'),
                        suffixText: AppCopy.text(context, '분'),
                        helperText: AppCopy.text(
                          context,
                          '1분부터 180분까지 입력할 수 있어요.',
                        ),
                      ),
                      onFieldSubmitted: (_) => _savePrayerTimerGoal(),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton(
                        onPressed: _savePrayerTimerGoal,
                        child: const UiText('목표 시간 저장'),
                      ),
                    ),
                  ],
                ],
                if (PrayerLiveActivity.supportsPlatform)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const UiText('잠금 화면에 기도 타이머 표시'),
                    subtitle: UiText(
                      PrayerLiveActivity.supportsActions
                          ? '알림을 허용하면 잠금 화면과 알림창에서 사용할 수 있어요.'
                          : 'iOS 16.2 이상에서 사용할 수 있어요.',
                    ),
                    value: widget.store.prayerLiveActivity,
                    onChanged: (enabled) {
                      setState(() => widget.store.prayerLiveActivity = enabled);
                      unawaited(widget.store.save());
                    },
                  ),
                if (PrayerLiveActivity.supportsActions &&
                    widget.store.prayerLiveActivity)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const UiText('Android 실시간 알림'),
                    subtitle: const UiText(
                      'Android 16 이상에서 지원해요. 끄면 큰 타이머 카드로 표시돼요.',
                    ),
                    value: widget.store.androidLiveUpdates,
                    onChanged: (enabled) {
                      setState(() => widget.store.androidLiveUpdates = enabled);
                      unawaited(widget.store.save());
                    },
                  ),
              ],
            ),
            if (widget.onSignOut != null)
              _SettingsSection(
                title: '계정 관리',
                children: [
                  OutlinedButton.icon(
                    onPressed: _signingOut || _requestingWithdrawal
                        ? null
                        : _signOut,
                    icon: const Icon(Icons.logout),
                    label: UiText(_signingOut ? '로그아웃 중' : '로그아웃'),
                  ),
                  if (widget.onRequestWithdrawal != null)
                    TextButton(
                      onPressed: _signingOut || _requestingWithdrawal
                          ? null
                          : _confirmWithdrawal,
                      style: TextButton.styleFrom(
                        foregroundColor: Theme.of(context).colorScheme.error,
                      ),
                      child: UiText(_requestingWithdrawal ? '처리 중' : '회원 탈퇴'),
                    ),
                ],
              ),
          ],
        ),
      ),
    ),
  );
}

// Keep asynchronous sections mounted even when scrolled offscreen. Recreating
// the notification preferences replaces a tall section with a loading indicator.
class _SettingsScrollView extends StatelessWidget {
  const _SettingsScrollView({required this.padding, required this.children});

  final EdgeInsets padding;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: padding,
    physics: const _SettingsPhysics(),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}

class _SettingsPhysics extends ScrollPhysics {
  const _SettingsPhysics({super.parent});

  @override
  _SettingsPhysics applyTo(ScrollPhysics? ancestor) =>
      _SettingsPhysics(parent: buildParent(ancestor));

  @override
  double adjustPositionForNewDimensions({
    required ScrollMetrics oldPosition,
    required ScrollMetrics newPosition,
    required bool isScrolling,
    required double velocity,
  }) {
    // A late first response above the account buttons can still increase height.
    if (!isScrolling &&
        oldPosition.maxScrollExtent > 0 &&
        oldPosition.extentAfter == 0 &&
        !oldPosition.outOfRange &&
        oldPosition.viewportDimension == newPosition.viewportDimension &&
        newPosition.maxScrollExtent > oldPosition.maxScrollExtent) {
      return newPosition.maxScrollExtent;
    }
    return super.adjustPositionForNewDimensions(
      oldPosition: oldPosition,
      newPosition: newPosition,
      isScrolling: isScrolling,
      velocity: velocity,
    );
  }
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 10),
          child: uiHeading(title),
        ),
        Paper(
          child: ListTileTheme(
            data: const ListTileThemeData(contentPadding: EdgeInsets.zero),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 14,
              children: children,
            ),
          ),
        ),
      ],
    ),
  );
}

class DetailScaffold extends StatelessWidget {
  const DetailScaffold({
    super.key,
    required this.title,
    required this.child,
    this.translateTitle = true,
  });
  final String title;
  final Widget child;
  final bool translateTitle;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(translateTitle ? AppCopy.text(context, title) : title),
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      surfaceTintColor: Colors.transparent,
    ),
    body: SafeArea(child: ContentFrame(child: child)),
  );
}
