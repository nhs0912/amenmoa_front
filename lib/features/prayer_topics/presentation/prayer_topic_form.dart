import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/prayer_text_scale.dart';

import '../../../app/localization/app_language.dart';
import '../../../shared/widgets/content_frame.dart';
import '../data/prayer_topic_repository.dart';
import '../domain/prayer_topic.dart';
import 'prayer_date_picker.dart';
import 'prayer_people_picker.dart';

const _forest = Color(0xFF163F34);
const _muted = Color(0xFF728278);
const _line = Color(0xFFE3E9DF);
const _label = TextStyle(
  fontSize: 13,
  color: Color(0xFF52675E),
  fontWeight: FontWeight.w600,
);

class PrayerTopicForm extends StatefulWidget {
  const PrayerTopicForm({super.key, required this.repository});
  final PrayerTopicRepository repository;

  @override
  State<PrayerTopicForm> createState() => _PrayerTopicFormState();
}

class _PrayerTopicFormState extends State<PrayerTopicForm> {
  final _form = GlobalKey<FormState>();
  final _requestId =
      '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 32).toRadixString(16)}';
  String _title = '', _body = '', _visibility = '비공개(나만)', _kind = '일반';
  bool _allFriends = true,
      _hasDday = false,
      _hasPeriod = false,
      _saving = false;
  DateTime? _dDay;
  String _dDayLabel = '', _scheduleNote = '';
  DateTimeRange? _period;
  Set<int> _weekdays = {1, 2, 3, 4, 5, 6, 7};
  List<PrayerPerson> _companions = [], _targets = [];
  String? _error;

  Future<void> _chooseDday() async {
    final result = await pickPrayerDay(context, initialDate: _dDay);
    if (mounted && result != null) setState(() => _dDay = result);
  }

  Future<void> _choosePeriod() async {
    final result = await pickPrayerPeriod(context, initialRange: _period);
    if (mounted && result != null) setState(() => _period = result);
  }

  Future<void> _chooseCompanions() async {
    final result = await pickPrayerCompanions(
      context,
      repository: widget.repository,
      selected: _companions,
    );
    if (mounted && result != null) setState(() => _companions = result);
  }

  Future<void> _chooseTargets() async {
    final result = await pickPrayerTargets(
      context,
      repository: widget.repository,
      selected: _targets,
    );
    if (mounted && result != null) setState(() => _targets = result);
  }

  PrayerTopic _draft() => PrayerTopic(
    _title,
    body: _body,
    visibility: _visibility,
    kind: _kind,
    dDay: _hasDday ? _dDay : null,
    dDayLabel: _hasDday ? _dDayLabel : '',
    start: _hasPeriod ? _period?.start : null,
    end: _hasPeriod ? _period?.end : null,
    weekdays: _hasPeriod ? _weekdays : const {1, 2, 3, 4, 5, 6, 7},
    scheduleNote: _hasPeriod ? _scheduleNote : '',
    allFriends: _allFriends,
    companions: _visibility == '친구만 공개' && !_allFriends ? _companions : [],
    targets: _targets,
  );

  Future<void> _save() async {
    if (_saving || !widget.repository.isAvailable) return;
    FocusScope.of(context).unfocus();
    final valid = _form.currentState!.validate();
    String? error;
    if (_visibility == '친구만 공개' && !_allFriends && _companions.isEmpty) {
      error = '함께 기도할 친구를 선택해 주세요.';
    } else if (_hasDday && _dDay == null) {
      error = '중요한 날의 날짜를 선택해 주세요.';
    } else if (_hasPeriod && _period == null) {
      error = '기도 시작일과 종료일을 선택해 주세요.';
    } else if (_hasPeriod &&
        (_weekdays.isEmpty || _draft().prayerDayCount == 0)) {
      error = '선택한 기간에 기도할 수 있는 요일을 골라 주세요.';
    }
    setState(() => _error = error ?? (valid ? null : '입력한 항목을 확인해 주세요.'));
    if (!valid || error != null) return;
    setState(() => _saving = true);
    try {
      final saved = await widget.repository.createTopic(
        _draft(),
        requestId: _requestId,
      );
      if (mounted) Navigator.of(context).pop(saved);
    } on PrayerTopicFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } catch (_) {
      if (mounted) setState(() => _error = '저장하지 못했어요. 연결을 확인한 뒤 다시 시도해 주세요.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final localizations = MaterialLocalizations.of(context);
    final horizontalInset = min(
      20.0,
      pageGutter(MediaQuery.sizeOf(context).width),
    );
    final segmentStyle = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(0, 46)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 10),
      ),
      textStyle: WidgetStatePropertyAll(
        Theme.of(context).textTheme.labelLarge!
            .copyWith(fontSize: 14, fontWeight: FontWeight.w600),
      ),
      foregroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? _forest : _muted,
      ),
      backgroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? const Color(0xFFEAF0E8)
            : Colors.white,
      ),
      side: const WidgetStatePropertyAll(BorderSide(color: _line)),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
    const inputDecoration = InputDecoration(
      filled: false,
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
      errorBorder: InputBorder.none,
      focusedErrorBorder: InputBorder.none,
      contentPadding: EdgeInsets.symmetric(vertical: 12),
      hintStyle: TextStyle(
        color: Color(0xFF9AA69F),
        fontWeight: FontWeight.w400,
      ),
    );

    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(
          title: const UiText(
            '기도제목 나누기',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          centerTitle: true,
          scrolledUnderElevation: 0,
          automaticallyImplyLeading: !_saving,
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: AbsorbPointer(
                  absorbing: _saving,
                  child: Form(
                    key: _form,
                    child: SingleChildScrollView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: EdgeInsets.fromLTRB(
                        horizontalInset,
                        20,
                        horizontalInset,
                        28,
                      ),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 600),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _TopicFormCard(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const UiText('함께할 기도', style: _label),
                                    TextFormField(
                                      magnifierConfiguration:
                                          TextMagnifierConfiguration.disabled,
                                      decoration: inputDecoration.copyWith(
                                        hintText: '기도 제목을 적어주세요',
                                      ),
                                      style: const TextStyle(
                                        fontSize: 20,
                                        height: 1.5,
                                        fontWeight: FontWeight.w600,
                                        color: _forest,
                                      ),
                                      textInputAction: TextInputAction.next,
                                      onChanged: (value) =>
                                          _title = value.trim(),
                                      validator: (value) =>
                                          value!.trim().isEmpty
                                          ? AppCopy.text(
                                              context,
                                              '기도 제목을 입력해 주세요.',
                                            )
                                          : value.trim().runes.length > 200
                                          ? AppCopy.text(
                                              context,
                                              '제목은 200자까지 입력해 주세요.',
                                            )
                                          : null,
                                    ),
                                    const Padding(
                                      padding: EdgeInsets.symmetric(
                                        vertical: 16,
                                      ),
                                      child: Divider(height: 1, color: _line),
                                    ),
                                    const UiText('함께할 기도 내용', style: _label),
                                    TextFormField(
                                      magnifierConfiguration:
                                          TextMagnifierConfiguration.disabled,
                                      decoration: inputDecoration.copyWith(
                                        hintText: '함께 기도하고 싶은 마음을 나눠주세요.',
                                      ),
                                      style: const TextStyle(
                                        fontSize: 15,
                                        height: 1.8,
                                      ),
                                      minLines: 4,
                                      maxLines: 10,
                                      keyboardType: TextInputType.multiline,
                                      onChanged: (value) =>
                                          _body = value.trim(),
                                      validator: (value) =>
                                          value!.trim().isEmpty
                                          ? AppCopy.text(
                                              context,
                                              '기도 내용을 입력해 주세요.',
                                            )
                                          : value.trim().runes.length > 10000
                                          ? AppCopy.text(
                                              context,
                                              '내용은 10,000자까지 입력해 주세요.',
                                            )
                                          : null,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 16),
                              _TopicFormCard(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    const UiText('기도 대상', style: _label),
                                    const SizedBox(height: 6),
                                    const UiText(
                                      '누구를 위해 기도하나요?',
                                      style: TextStyle(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w600,
                                        color: _forest,
                                      ),
                                    ),
                                    const SizedBox(height: 14),
                                    if (_targets.isNotEmpty) ...[
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 6,
                                        children: [
                                          for (final person in _targets)
                                            InputChip(
                                              avatar: Icon(
                                                person.userId == null
                                                    ? Icons.person_outline
                                                    : Icons.person,
                                                size: 16,
                                              ),
                                              label: Text(person.name),
                                              onDeleted: () => setState(
                                                () => _targets.remove(person),
                                              ),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 10),
                                    ],
                                    OutlinedButton.icon(
                                      onPressed: _chooseTargets,
                                      icon: const Icon(
                                        Icons.person_search_outlined,
                                        size: 20,
                                      ),
                                      label: const UiText('기도 대상 검색·추가'),
                                    ),
                                    const SizedBox(height: 8),
                                    const UiText(
                                      '한 명 또는 여러 명을 선택할 수 있어요. 검색 결과가 없으면 이름으로 추가해 주세요.',
                                      style: TextStyle(
                                        fontSize: 12,
                                        height: 1.6,
                                        color: _muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 16),
                              _TopicFormCard(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    const UiText('공개 범위', style: _label),
                                    const SizedBox(height: 14),
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        for (final option in const [
                                          ('공개', '공개', Icons.public_outlined),
                                          (
                                            '친구만 공개',
                                            '친구만',
                                            Icons.people_outline,
                                          ),
                                          ('비공개(나만)', '나만', Icons.lock_outline),
                                        ]) ...[
                                          if (option.$1 != '공개')
                                            const SizedBox(width: 8),
                                          Expanded(
                                            child: _TopicVisibilityOption(
                                              label: option.$2,
                                              semanticLabel: option.$1,
                                              icon: option.$3,
                                              selected:
                                                  _visibility == option.$1,
                                              onPressed: () => setState(
                                                () => _visibility = option.$1,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    if (_visibility == '친구만 공개') ...[
                                      const SizedBox(height: 18),
                                      ResponsiveSegments<bool>(
                                        style: segmentStyle,
                                        showSelectedIcon: false,
                                        expandedInsets: EdgeInsets.zero,
                                        segments: const [
                                          ButtonSegment(
                                            value: true,
                                            label: UiText('모든 친구'),
                                          ),
                                          ButtonSegment(
                                            value: false,
                                            label: UiText('친구 선택'),
                                          ),
                                        ],
                                        selected: {_allFriends},
                                        onSelectionChanged: (values) =>
                                            setState(
                                              () => _allFriends = values.single,
                                            ),
                                      ),
                                      const SizedBox(height: 12),
                                      if (!_allFriends) ...[
                                        if (_companions.isNotEmpty)
                                          Wrap(
                                            spacing: 6,
                                            runSpacing: 6,
                                            children: [
                                              for (final person in _companions)
                                                InputChip(
                                                  label: Text(person.name),
                                                  onDeleted: () => setState(
                                                    () => _companions.remove(
                                                      person,
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        OutlinedButton.icon(
                                          onPressed: _chooseCompanions,
                                          icon: const Icon(
                                            Icons.group_add_outlined,
                                            size: 20,
                                          ),
                                          label: const UiText('함께 기도할 친구 선택'),
                                        ),
                                      ],
                                      UiText(
                                        _allFriends
                                            ? '모든 친구가 이 기도제목을 볼 수 있어요.'
                                            : '선택한 친구의 기도제목에도 함께 추가돼요.',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          height: 1.6,
                                          color: _muted,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(height: 16),
                              _TopicFormCard(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    const UiText('기도 구분', style: _label),
                                    const SizedBox(height: 14),
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Expanded(
                                          child: _TopicKindOption(
                                            label: '일반 기도',
                                            description: '일상에 담는 기도',
                                            icon: Icons.spa_outlined,
                                            special: false,
                                            selected: _kind == '일반',
                                            onPressed: () =>
                                                setState(() => _kind = '일반'),
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: _TopicKindOption(
                                            label: '특별 기도',
                                            description: '마음을 모으는 기도',
                                            icon: Icons.auto_awesome_outlined,
                                            special: true,
                                            selected: _kind == '특별',
                                            onPressed: () =>
                                                setState(() => _kind = '특별'),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 16),
                              _TopicFormCard(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    SwitchListTile.adaptive(
                                      contentPadding: EdgeInsets.zero,
                                      title: const UiText(
                                        '중요한 날 · D-day',
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w600,
                                          color: _forest,
                                        ),
                                      ),
                                      subtitle: const UiText(
                                        '시험·수술 등 기억할 날짜',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: _muted,
                                        ),
                                      ),
                                      value: _hasDday,
                                      onChanged: (value) =>
                                          setState(() => _hasDday = value),
                                    ),
                                    if (_hasDday) ...[
                                      const SizedBox(height: 12),
                                      TextFormField(
                                        initialValue: _dDayLabel,
                                        decoration: const InputDecoration(
                                          label: UiText('일정 이름'),
                                          hintText: '예) 시험 보는 날',
                                          contentPadding: EdgeInsets.all(14),
                                        ),
                                        onChanged: (value) =>
                                            _dDayLabel = value.trim(),
                                        validator: (value) =>
                                            value!.trim().runes.length > 120
                                            ? AppCopy.text(
                                                context,
                                                '일정 이름은 120자까지 입력해 주세요.',
                                              )
                                            : null,
                                      ),
                                      const SizedBox(height: 12),
                                      _TopicDateTile(
                                        label: '중요한 날',
                                        value: _dDay == null
                                            ? '날짜 선택'
                                            : localizations.formatMediumDate(
                                                _dDay!,
                                              ),
                                        onPressed: _chooseDday,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(height: 16),
                              _TopicFormCard(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    SwitchListTile.adaptive(
                                      contentPadding: EdgeInsets.zero,
                                      title: const UiText(
                                        '기도 기간',
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w600,
                                          color: _forest,
                                        ),
                                      ),
                                      subtitle: const UiText(
                                        '기도를 이어갈 시작일과 종료일',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: _muted,
                                        ),
                                      ),
                                      value: _hasPeriod,
                                      onChanged: (value) =>
                                          setState(() => _hasPeriod = value),
                                    ),
                                    if (_hasPeriod) ...[
                                      const SizedBox(height: 14),
                                      _TopicDateTile(
                                        label: '시작일 ~ 종료일',
                                        value: _period == null
                                            ? '기도 기간 선택'
                                            : '${localizations.formatMediumDate(_period!.start)}\n~ ${localizations.formatMediumDate(_period!.end)}',
                                        onPressed: _choosePeriod,
                                      ),
                                      const SizedBox(height: 22),
                                      const UiText('기도할 요일', style: _label),
                                      const SizedBox(height: 10),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 6,
                                        children: [
                                          for (final preset in [
                                            ('매일', {1, 2, 3, 4, 5, 6, 7}),
                                            ('평일', {1, 2, 3, 4, 5}),
                                            ('주일 제외', {1, 2, 3, 4, 5, 6}),
                                          ])
                                            ChoiceChip(
                                              label: UiText(preset.$1),
                                              showCheckmark: false,
                                              selected:
                                                  _weekdays.length ==
                                                      preset.$2.length &&
                                                  _weekdays.containsAll(
                                                    preset.$2,
                                                  ),
                                              onSelected: (_) => setState(
                                                () => _weekdays = Set.of(
                                                  preset.$2,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 10),
                                      Row(
                                        children: [
                                          for (var day = 1; day <= 7; day++)
                                            Expanded(
                                              child: Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 2,
                                                    ),
                                                child: Semantics(
                                                  selected: _weekdays.contains(
                                                    day,
                                                  ),
                                                  label:
                                                      '${['월', '화', '수', '목', '금', '토', '일'][day - 1]}요일',
                                                  child: TextButton(
                                                    onPressed: () =>
                                                        setState(() {
                                                          if (!_weekdays.remove(
                                                            day,
                                                          )) {
                                                            _weekdays.add(day);
                                                          }
                                                        }),
                                                    style: TextButton.styleFrom(
                                                      minimumSize: const Size(
                                                        0,
                                                        44,
                                                      ),
                                                      padding: EdgeInsets.zero,
                                                      backgroundColor:
                                                          _weekdays.contains(
                                                            day,
                                                          )
                                                          ? _forest
                                                          : const Color(
                                                              0xFFF3F5EF,
                                                            ),
                                                      foregroundColor:
                                                          _weekdays.contains(
                                                            day,
                                                          )
                                                          ? Colors.white
                                                          : _muted,
                                                    ),
                                                    child: Text(
                                                      [
                                                        '월',
                                                        '화',
                                                        '수',
                                                        '목',
                                                        '금',
                                                        '토',
                                                        '일',
                                                      ][day - 1],
                                                      style: const TextStyle(
                                                        fontSize: 13,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 12),
                                      if (_period != null)
                                        UiText(
                                          '선택한 기간 중 {days}일 기도',
                                          values: {
                                            'days': _draft().prayerDayCount,
                                          },
                                          style: const TextStyle(
                                            fontSize: 13,
                                            color: _forest,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      const SizedBox(height: 16),
                                      TextFormField(
                                        initialValue: _scheduleNote,
                                        decoration: const InputDecoration(
                                          label: UiText('기도 일정 메모'),
                                          hintText: '예) 월·수·금 저녁 예배 후',
                                          contentPadding: EdgeInsets.all(14),
                                        ),
                                        minLines: 2,
                                        maxLines: 4,
                                        onChanged: (value) =>
                                            _scheduleNote = value.trim(),
                                        validator: (value) =>
                                            value!.trim().runes.length > 500
                                            ? AppCopy.text(
                                                context,
                                                '일정 메모는 500자까지 입력해 주세요.',
                                              )
                                            : null,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Container(
                width: double.infinity,
                decoration: const BoxDecoration(
                  color: Color(0xFFFAFBF6),
                  border: Border(top: BorderSide(color: _line)),
                ),
                padding: EdgeInsets.fromLTRB(
                  horizontalInset,
                  14,
                  horizontalInset,
                  16,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 600),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_error != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: UiErrorText(
                              _error!,
                              style: TextStyle(
                                fontSize: 13,
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                        if (!widget.repository.isAvailable)
                          const Padding(
                            padding: EdgeInsets.only(bottom: 10),
                            child: UiText(
                              '로그인 후 기도제목을 저장할 수 있어요.',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 13, color: _muted),
                            ),
                          ),
                        FilledButton(
                          onPressed: _saving || !widget.repository.isAvailable
                              ? null
                              : _save,
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(52),
                            textStyle: Theme.of(context).textTheme.labelLarge!
                                .copyWith(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                          child: _saving
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const UiText('기도제목 저장'),
                        ),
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
  }
}

class _TopicFormCard extends StatelessWidget {
  const _TopicFormCard({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(20),
      side: const BorderSide(color: _line),
    ),
    child: Padding(padding: const EdgeInsets.all(20), child: child),
  );
}

class _TopicVisibilityOption extends StatelessWidget {
  const _TopicVisibilityOption({
    required this.label,
    required this.semanticLabel,
    required this.icon,
    required this.selected,
    required this.onPressed,
  });
  final String label, semanticLabel;
  final IconData icon;
  final bool selected;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => Semantics(
    label: AppCopy.text(context, semanticLabel),
    selected: selected,
    child: TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: selected ? Colors.white : _muted,
        backgroundColor: selected ? _forest : const Color(0xFFF4F6F0),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      child: Column(
        children: [
          Icon(icon, size: 22),
          const SizedBox(height: 8),
          UiText(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    ),
  );
}

class _TopicKindOption extends StatelessWidget {
  const _TopicKindOption({
    required this.label,
    required this.description,
    required this.icon,
    required this.special,
    required this.selected,
    required this.onPressed,
  });
  final String label, description;
  final IconData icon;
  final bool special, selected;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) {
    final color = special ? const Color(0xFF956B2A) : _forest;
    return Semantics(
      selected: selected,
      child: Material(
        color: selected
            ? (special ? const Color(0xFFFBF2DF) : const Color(0xFFEBF1E7))
            : const Color(0xFFFAFBF8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: selected ? color : _line,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(icon, size: 26, color: color),
                    const Spacer(),
                    if (selected)
                      Icon(Icons.check_circle, color: color, size: 18),
                  ],
                ),
                const SizedBox(height: 12),
                UiText(
                  label,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
                const SizedBox(height: 4),
                UiText(
                  description,
                  style: const TextStyle(
                    fontSize: 11,
                    height: 1.5,
                    color: _muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TopicDateTile extends StatelessWidget {
  const _TopicDateTile({
    required this.label,
    required this.value,
    required this.onPressed,
  });
  final String label, value;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xFFF5F7F1),
    borderRadius: BorderRadius.circular(12),
    child: InkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            const Icon(Icons.calendar_today_outlined, size: 20, color: _forest),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  UiText(
                    label,
                    style: const TextStyle(fontSize: 12, color: _muted),
                  ),
                  const SizedBox(height: 4),
                  UiText(
                    value,
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.6,
                      color: _forest,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const Icon(Icons.chevron_right, size: 20, color: _muted),
          ],
        ),
      ),
    ),
  );
}
