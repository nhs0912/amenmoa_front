part of 'experience.dart';

class PrayerScreen extends StatefulWidget {
  const PrayerScreen({
    super.key,
    required this.store,
    this.onShareTopic,
    this.repository,
    this.onViewRecords,
  });
  final PrayerStore store;
  final VoidCallback? onShareTopic, onViewRecords;
  final PrayerFeedRepository? repository;

  @override
  State<PrayerScreen> createState() => _PrayerScreenState();
}

class _PrayerScreenState extends State<PrayerScreen> {
  static const _presets = [5, 10, 15, 0];
  PrayerStore get store => widget.store;

  int get _minutes =>
      store.quickMinutes ??
      (store.prayerTimerMode == PrayerTimerMode.countUp
          ? 0
          : store.prayerTimerGoalMinutes);

  int _streak() {
    final days = {
      for (final entry in store.entries)
        if (entry.seconds > 0) DateUtils.dateOnly(store.prayerDate(entry.date)),
    };
    var day = DateUtils.dateOnly(store.prayerDate(DateTime.now()));
    if (!days.contains(day)) day = DateUtils.addDaysToDate(day, -1);
    var count = 0;
    while (days.contains(day)) {
      count++;
      day = DateUtils.addDaysToDate(day, -1);
    }
    return count;
  }

  Future<void> _addLocalTopic() async {
    final title = await textDialog(context, '기도제목 나누기', '함께 기도할 제목');
    if (!mounted || title == null) return;
    final id = '$_localBasketPrefix$title';
    if (!store.topics.contains(title)) store.topics.add(title);
    store.prayerBasket[id] = (id: id, title: title, body: '', author: '');
    store.quickTopicId = id;
    await store.save();
  }

  bool _opening = false;

  Future<void> _start() async {
    if (_opening) return;
    _opening = true;
    try {
      final topic = store.prayerBasket[store.quickTopicId];
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => TimerPage(
            store: store,
            repository: widget.repository,
            onViewRecords: widget.onViewRecords,
            title: topic?.title ?? (store.entries.isEmpty ? '첫 기도' : '오늘의 감사'),
            body: topic?.body ?? '',
            topicAuthor: topic == null || topic.author.isEmpty
                ? null
                : topic.author,
            topicId: topic == null ? null : _feedTopicId(topic),
            kind: topic == null ? '개인 기도' : '기도바구니',
            timerOptions: (
              mode: _minutes == 0
                  ? PrayerTimerMode.countUp
                  : PrayerTimerMode.countDown,
              minutes: _minutes == 0 ? defaultPrayerTimerGoal : _minutes,
            ),
          ),
        ),
      );
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final goal = store.dailyPrayerGoalMinutes;
    final seconds = store.todaySeconds;
    final progress = goal > 0 ? (seconds / (goal * 60)).clamp(0.0, 1.0) : 0.0;
    final streak = _streak();
    return RadioGroup<String>(
      groupValue: store.quickTopicId,
      onChanged: (id) => setState(() => store.quickTopicId = id),
      child: PageBody(
        title: '기도',
        titleAction: PopupMenuButton<int>(
          tooltip: AppCopy.text(context, '하루 기도 목표'),
          initialValue: goal,
          onSelected: (minutes) => unawaited(store.setDailyPrayerGoal(minutes)),
          itemBuilder: (_) => [
            for (final minutes in dailyPrayerGoals)
              CheckedPopupMenuItem(
                value: minutes,
                checked: minutes == goal,
                child: UiText(
                  minutes == 0 ? '설정 안 함' : '{minutes}분',
                  values: {'minutes': minutes},
                ),
              ),
          ],
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * .52,
              minHeight: 48,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: UiText(
                    goal > 0 ? '오늘 {done} / {goal}분' : '오늘 {done}분 · 목표 설정',
                    values: {'done': seconds ~/ 60, 'goal': goal},
                  ),
                ),
                const Icon(Icons.arrow_drop_down),
              ],
            ),
          ),
        ),
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [forest, Color(0xFF22594A)],
              ),
            ),
            child: Padding(
              padding: EdgeInsets.all(
                MediaQuery.sizeOf(context).width < 360 ? 16 : 22,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  if (!store.recordsLoading && store.recordError == null)
                    UiText(
                      streak > 0 ? '연속 {days}일째 기도 중' : '오늘의 기도를 시작해 보세요',
                      values: {'days': streak},
                      style: const TextStyle(
                        color: Color(0xFFD9E8AF),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  const Row(
                    children: [
                      Expanded(
                        child: UiText(
                          '오늘 기도 시작',
                          style: TextStyle(
                            fontSize: 24,
                            letterSpacing: -.6,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      SizedBox(width: 12),
                      ExcludeSemantics(
                        child: Icon(
                          Icons.wb_twilight_rounded,
                          size: 36,
                          color: Color(0xFFFFD4B7),
                        ),
                      ),
                    ],
                  ),
                  if (goal > 0) ...[
                    LinearProgressIndicator(
                      value: progress,
                      minHeight: 6,
                      borderRadius: BorderRadius.circular(6),
                      color: sage,
                      backgroundColor: Colors.white24,
                    ),
                    UiText(
                      progress == 1
                          ? '목표 {minutes}분 · 달성'
                          : '목표 {minutes}분 · {percent}%',
                      values: {
                        'minutes': goal,
                        'percent': (progress * 100).floor(),
                      },
                      style: const TextStyle(color: Colors.white),
                    ),
                  ],
                  FilledButton.icon(
                    onPressed: _start,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFD9E8AF),
                      foregroundColor: forest,
                    ),
                    icon: const Icon(Icons.play_arrow_rounded, size: 22),
                    label: const UiText(
                      '타이머 바로 시작',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Row(
            children: [
              Expanded(child: uiHeading('빠른 시간 설정')),
              if (!_presets.contains(_minutes))
                UiText('{minutes}분', values: {'minutes': _minutes}),
              IconButton(
                tooltip: AppCopy.text(context, '기도 타이머 설정'),
                onPressed: () => openPage(
                  context,
                  SetupPage(
                    store: store,
                    repository: widget.repository,
                    onViewRecords: widget.onViewRecords,
                  ),
                ),
                icon: const Icon(Icons.tune),
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final minutes in _presets)
                ChoiceChip(
                  showCheckmark: false,
                  selectedColor: forest,
                  labelStyle: minutes == _minutes
                      ? const TextStyle(color: Colors.white)
                      : null,
                  shape: const StadiumBorder(),
                  label: minutes == 0
                      ? const UiText('자유')
                      : UiText('{minutes}분', values: {'minutes': minutes}),
                  selected: minutes == _minutes,
                  onSelected: (_) =>
                      setState(() => store.quickMinutes = minutes),
                ),
            ],
          ),
          uiHeading('오늘 마음에 담은 기도제목'),
          if (store.prayerBasket.isEmpty) uiNote('담은 기도제목이 없어요.'),
          for (final topic in store.prayerBasket.values)
            Material(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: topic.id == store.quickTopicId
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
              color: topic.id == store.quickTopicId
                  ? Theme.of(context).colorScheme.secondaryContainer
                        .withValues(alpha: .6)
                  : Theme.of(context).colorScheme.surfaceContainerLowest,
              child: RadioListTile<String>(
                toggleable: true,
                value: topic.id,
                selected: topic.id == store.quickTopicId,
                title: Text(topic.title),
                subtitle: topic.author.isEmpty ? null : Text(topic.author),
              ),
            ),
          OutlinedButton(
            onPressed: widget.onShareTopic ?? _addLocalTopic,
            child: const UiText('새 기도제목 나누기'),
          ),
        ],
      ),
    );
  }
}
