import 'package:flutter/material.dart';

import '../../app/localization/app_language.dart';
import '../experience/experience.dart';
import '../prayer_topics/data/prayer_topic_repository.dart';
import 'prayer_feed.dart';

class PrayerActivitySettingsPage extends StatefulWidget {
  const PrayerActivitySettingsPage({
    super.key,
    required this.repository,
    required this.store,
  });

  final ApiPrayerTopicRepository repository;
  final PrayerStore store;

  @override
  State<PrayerActivitySettingsPage> createState() =>
      _PrayerActivitySettingsPageState();
}

class _PrayerActivitySettingsPageState
    extends State<PrayerActivitySettingsPage> {
  final _followers = <FeedMember>[];
  final _selected = <String>{};
  bool _shareCalendar = false;
  bool _loading = true;
  bool _loadingMore = false;
  bool _saving = false;
  bool _failed = false;
  String? _cursor;
  late String _memberId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final member = await widget.repository.loadMember(null);
      final settings = await widget.repository.loadActivitySharing();
      final page = await widget.repository.loadConnections(
        member.id,
        ConnectionList.followers,
      );
      if (!mounted) return;
      setState(() {
        _memberId = member.id;
        _followers.addAll(page.items);
        _cursor = page.nextBefore;
        _selected.addAll(settings.recipients);
        _shareCalendar = settings.shareCalendar;
      });
    } on Exception {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _more() async {
    setState(() => _loadingMore = true);
    try {
      final page = await widget.repository.loadConnections(
        _memberId,
        ConnectionList.followers,
        before: _cursor,
      );
      if (!mounted) return;
      setState(() {
        _followers.addAll(page.items);
        _cursor = page.nextBefore;
      });
    } on Exception {
      if (mounted) _message('팔로워 목록을 불러오지 못했어요.');
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  void _message(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: UiText(message)));

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await widget.repository.saveActivitySharing(
        recipients: _selected,
        shareCalendar: _shareCalendar,
        minutes: widget.store.dailyPrayerGoalMinutes,
        offsetMinutes: widget.store.activityOffsetMinutes,
      );
      if (mounted) Navigator.of(context).pop();
    } on Exception {
      if (mounted) _message('공유 설정을 저장하지 못했어요. 다시 시도해 주세요.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => DetailScaffold(
    title: '기도 활동 공유',
    child: _loading
        ? const Center(child: CircularProgressIndicator())
        : PageBody(
            title: '기도 활동 공유',
            children: _failed
                ? [
                    const UiText('공유 설정을 불러오지 못했어요.'),
                    OutlinedButton(
                      onPressed: _load,
                      child: const UiText('다시 시도'),
                    ),
                  ]
                : [
                    Paper(
                      child: SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const UiText('기도 캘린더 공유'),
                        subtitle: const UiText('내 팔로워에게 기도한 날짜와 연속 일수를 공개해요.'),
                        value: _shareCalendar,
                        onChanged: _saving
                            ? null
                            : (value) => setState(() => _shareCalendar = value),
                      ),
                    ),
                    uiHeading('기도 목표 달성 알림'),
                    const UiText(
                      '오늘 목표를 달성하면 선택한 팔로워에게 목표 시간과 함께 알려요. 아무도 선택하지 않으면 보내지 않아요.',
                    ),
                    Text(
                      AppCopy.text(context, '선택한 팔로워 {count}명', {
                        'count': '${_selected.length}',
                      }),
                    ),
                    if (_selected.isNotEmpty)
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton(
                          onPressed: _saving
                              ? null
                              : () => setState(_selected.clear),
                          child: const UiText('모두 선택 해제'),
                        ),
                      ),
                    if (_followers.isEmpty) const UiText('아직 팔로워가 없어요.'),
                    for (final follower in _followers)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _selected.contains(follower.id),
                        title: Text('@${follower.userName}'),
                        subtitle: follower.name == null
                            ? null
                            : Text(follower.name!),
                        onChanged: _saving
                            ? null
                            : (value) => setState(() {
                                if (value == true) {
                                  _selected.add(follower.id);
                                } else {
                                  _selected.remove(follower.id);
                                }
                              }),
                      ),
                    if (_cursor != null)
                      OutlinedButton(
                        onPressed: _loadingMore || _saving ? null : _more,
                        child: const UiText('더 보기'),
                      ),
                    FilledButton(
                      onPressed: _saving ? null : _save,
                      child: _saving
                          ? const SizedBox.square(
                              dimension: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const UiText('저장'),
                    ),
                  ],
          ),
  );
}

typedef _CalendarData = ({
  Set<DateTime> days,
  int currentStreak,
  int longestStreak,
});

class SharedPrayerCalendarPage extends StatefulWidget {
  const SharedPrayerCalendarPage({
    super.key,
    required this.repository,
    required this.memberId,
  });

  final ApiPrayerTopicRepository repository;
  final String memberId;

  @override
  State<SharedPrayerCalendarPage> createState() =>
      _SharedPrayerCalendarPageState();
}

class _SharedPrayerCalendarPageState extends State<SharedPrayerCalendarPage> {
  late Future<_CalendarData> _calendar = widget.repository
      .loadSharedPrayerCalendar(widget.memberId);

  @override
  Widget build(BuildContext context) => DetailScaffold(
    title: '기도 캘린더',
    child: FutureBuilder(
      future: _calendar,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          final error = snapshot.error;
          return PageBody(
            title: '기도 캘린더',
            children: [
              UiErrorText(
                error is PrayerTopicFailure ? error.message : '캘린더를 불러오지 못했어요.',
              ),
              OutlinedButton(
                onPressed: () => setState(
                  () => _calendar = widget.repository.loadSharedPrayerCalendar(
                    widget.memberId,
                  ),
                ),
                child: const UiText('다시 시도'),
              ),
            ],
          );
        }
        final data = snapshot.data;
        if (data == null) {
          return const Center(child: CircularProgressIndicator());
        }
        return PageBody(
          title: '기도 캘린더',
          children: [_PrayerCalendar(data: data)],
        );
      },
    ),
  );
}

DateTime _calendarDay(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day);

class OwnPrayerCalendar extends StatelessWidget {
  const OwnPrayerCalendar({super.key, required this.store});
  final PrayerStore store;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final today = _calendarDay(store.prayerDate(DateTime.now()));
      final days = <DateTime>{
        for (final entry in store.entries)
          if (entry.seconds > 0) _calendarDay(store.prayerDate(entry.date)),
      }..removeWhere((day) => day.isAfter(today));
      final ordered = days.toList()..sort();
      DateTime? previous;
      var streak = 0;
      var longest = 0;
      for (final day in ordered) {
        streak = day.difference(previous ?? day).inDays == 1 ? streak + 1 : 1;
        if (streak > longest) longest = streak;
        previous = day;
      }
      return _PrayerCalendar(
        today: today,
        data: (
          days: days,
          currentStreak:
              previous == today ||
                  previous == today.subtract(const Duration(days: 1))
              ? streak
              : 0,
          longestStreak: longest,
        ),
      );
    },
  );
}

class _PrayerCalendar extends StatefulWidget {
  const _PrayerCalendar({required this.data, this.today});

  final _CalendarData data;
  final DateTime? today;

  @override
  State<_PrayerCalendar> createState() => _PrayerCalendarState();
}

class _PrayerCalendarState extends State<_PrayerCalendar> {
  late DateTime _month = DateTime.utc(_today.year, _today.month);
  DateTime get _today => widget.today ?? _calendarDay(DateTime.now());

  @override
  Widget build(BuildContext context) {
    final localizations = MaterialLocalizations.of(context);
    final theme = Theme.of(context);
    final firstWeekday = localizations.firstDayOfWeekIndex;
    final offset = (_month.weekday % 7 - firstWeekday + 7) % 7;
    final length = DateUtils.getDaysInMonth(_month.year, _month.month);
    final cells = ((offset + length + 6) ~/ 7) * 7;
    final currentMonth = DateTime.utc(_today.year, _today.month);
    return Paper(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.calendar_month_outlined, color: forest),
              const SizedBox(width: 8),
              Expanded(child: uiHeading('기도 캘린더')),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: _Streak(
                  label: '현재 연속 기도',
                  days: widget.data.currentStreak,
                  icon: Icons.local_fire_department_outlined,
                ),
              ),
              Expanded(
                child: _Streak(
                  label: '최장 연속 기도',
                  days: widget.data.longestStreak,
                  icon: Icons.emoji_events_outlined,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              IconButton(
                tooltip: AppCopy.text(context, '이전 달'),
                onPressed: () => setState(
                  () => _month = DateTime.utc(_month.year, _month.month - 1),
                ),
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Text(
                  localizations.formatMonthYear(_month),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: AppCopy.text(context, '다음 달'),
                onPressed: _month.isBefore(currentMonth)
                    ? () => setState(
                        () => _month = DateTime.utc(
                          _month.year,
                          _month.month + 1,
                        ),
                      )
                    : null,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          Row(
            children: [
              for (var index = 0; index < 7; index++)
                Expanded(
                  child: Text(
                    localizations.narrowWeekdays[(index + firstWeekday) % 7],
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelMedium,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          for (var start = 0; start < cells; start += 7)
            Row(
              children: [
                for (var index = start; index < start + 7; index++)
                  Expanded(
                    child: index < offset || index >= offset + length
                        ? const SizedBox(height: 36)
                        : _PrayerDay(
                            day: DateTime.utc(
                              _month.year,
                              _month.month,
                              index - offset + 1,
                            ),
                            prayed: widget.data.days.contains(
                              DateTime.utc(
                                _month.year,
                                _month.month,
                                index - offset + 1,
                              ),
                            ),
                            today:
                                widget.today ==
                                DateTime.utc(
                                  _month.year,
                                  _month.month,
                                  index - offset + 1,
                                ),
                          ),
                  ),
              ],
            ),
          const SizedBox(height: 12),
          const Row(
            children: [
              Icon(Icons.check_circle, size: 16, color: forest),
              SizedBox(width: 6),
              UiText('기도한 날'),
            ],
          ),
        ],
      ),
    );
  }
}

class _Streak extends StatelessWidget {
  const _Streak({required this.label, required this.days, required this.icon});
  final String label;
  final int days;
  final IconData icon;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: sage,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          Icon(icon, color: forest, size: 20),
          Text(
            AppCopy.text(context, '{count}일', {'count': '$days'}),
            style: const TextStyle(
              color: forest,
              fontSize: 22,
              fontWeight: FontWeight.w800,
            ),
          ),
          UiText(label, style: const TextStyle(color: forest, fontSize: 12)),
        ],
      ),
    ),
  );
}

class _PrayerDay extends StatelessWidget {
  const _PrayerDay({
    required this.day,
    required this.prayed,
    required this.today,
  });

  final DateTime day;
  final bool prayed, today;

  @override
  Widget build(BuildContext context) => Semantics(
    label: MaterialLocalizations.of(context).formatFullDate(day),
    value: prayed ? AppCopy.text(context, '기도한 날') : null,
    excludeSemantics: true,
    child: Padding(
      padding: const EdgeInsets.all(2),
      child: Container(
        constraints: const BoxConstraints(minHeight: 34),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: prayed ? sage : null,
          border: today ? Border.all(color: forest) : null,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${day.day}',
              style: TextStyle(
                color: prayed ? forest : null,
                fontWeight: prayed || today ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
            if (prayed) const Icon(Icons.check, size: 11, color: forest),
          ],
        ),
      ),
    ),
  );
}
