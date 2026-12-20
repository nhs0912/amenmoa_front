import 'package:material_ui/material_ui.dart';

import '../../../app/localization/app_language.dart';

const _forest = Color(0xFF163F34);
const _muted = Color(0xFF75847C);
const _border = Color(0xFFE2E9DF);

Future<DateTime?> pickPrayerDay(
  BuildContext context, {
  DateTime? initialDate,
}) async {
  final result = await showDialog<DateTimeRange>(
    context: context,
    builder: (_) => _PrayerDateDialog(initialDate: initialDate),
  );
  return result?.start;
}

Future<DateTimeRange?> pickPrayerPeriod(
  BuildContext context, {
  DateTimeRange? initialRange,
}) => showDialog<DateTimeRange>(
  context: context,
  builder: (_) => _PrayerDateDialog(initialRange: initialRange, period: true),
);

class _PrayerDateDialog extends StatefulWidget {
  const _PrayerDateDialog({
    this.initialDate,
    this.initialRange,
    this.period = false,
  });

  final DateTime? initialDate;
  final DateTimeRange? initialRange;
  final bool period;

  @override
  State<_PrayerDateDialog> createState() => _PrayerDateDialogState();
}

class _PrayerDateDialogState extends State<_PrayerDateDialog> {
  static final _firstDate = DateTime(1900);
  static final _lastDate = DateTime(2200, 12, 31);
  late DateTime _start;
  late DateTime _end;
  bool _editingEnd = false;

  DateTime _supportedDay(DateTime value) {
    final day = DateUtils.dateOnly(value);
    if (day.isBefore(_firstDate)) return _firstDate;
    if (day.isAfter(_lastDate)) return _lastDate;
    return day;
  }

  @override
  void initState() {
    super.initState();
    _start = _supportedDay(
      widget.initialRange?.start ?? widget.initialDate ?? DateTime.now(),
    );
    _end = _supportedDay(widget.initialRange?.end ?? _start);
  }

  void _selectDate(DateTime value) {
    setState(() {
      final day = DateUtils.dateOnly(value);
      if (_editingEnd) {
        _end = day;
      } else {
        _start = day;
        if (_end.isBefore(_start)) _end = _start;
        if (widget.period) _editingEnd = true;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final localizations = MaterialLocalizations.of(context);
    final theme = Theme.of(context);
    final selectedDate = _editingEnd ? _end : _start;
    final dateTheme = theme.copyWith(
      colorScheme: theme.colorScheme.copyWith(
        primary: _forest,
        onPrimary: Colors.white,
        surface: Colors.white,
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: Colors.white,
        dividerColor: _border,
        dayShape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        todayBorder: const BorderSide(color: _forest),
      ),
    );

    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 440,
          maxHeight: MediaQuery.sizeOf(context).height * .88,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          UiText(
                            widget.period ? '기도 기간 선택' : '중요한 날 선택',
                            style: const TextStyle(
                              color: _forest,
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          UiText(
                            widget.period
                                ? '기도를 시작하고 마치는 날짜를 골라주세요.'
                                : '시험·수술처럼 기억할 중요한 날짜를 골라주세요.',
                            style: const TextStyle(
                              color: _muted,
                              fontSize: 13,
                              height: 1.6,
                            ),
                          ),
                          const SizedBox(height: 20),
                          if (widget.period)
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: _DateEndpoint(
                                    label: '시작일',
                                    date: localizations.formatMediumDate(
                                      _start,
                                    ),
                                    selected: !_editingEnd,
                                    onPressed: () =>
                                        setState(() => _editingEnd = false),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: _DateEndpoint(
                                    label: '종료일',
                                    date: localizations.formatMediumDate(_end),
                                    selected: _editingEnd,
                                    onPressed: () =>
                                        setState(() => _editingEnd = true),
                                  ),
                                ),
                              ],
                            )
                          else
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF1F5ED),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Text(
                                localizations.formatFullDate(_start),
                                style: const TextStyle(
                                  color: _forest,
                                  fontSize: 16,
                                  height: 1.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
                      child: Theme(
                        data: dateTheme,
                        child: CalendarDatePicker(
                          key: ValueKey((_editingEnd, _start)),
                          initialDate: selectedDate,
                          firstDate: _editingEnd ? _start : _firstDate,
                          lastDate: _lastDate,
                          onDateChanged: _selectDate,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: _border)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: () => Navigator.pop(context),
                      style: TextButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                        foregroundColor: _muted,
                      ),
                      child: const UiText('취소'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.pop(
                        context,
                        DateTimeRange(
                          start: _start,
                          end: widget.period ? _end : _start,
                        ),
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: _forest,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(48),
                      ),
                      child: const UiText('날짜 적용'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DateEndpoint extends StatelessWidget {
  const _DateEndpoint({
    required this.label,
    required this.date,
    required this.selected,
    required this.onPressed,
  });

  final String label;
  final String date;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    child: OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
        alignment: Alignment.centerLeft,
        foregroundColor: selected ? _forest : _muted,
        backgroundColor: selected ? const Color(0xFFF1F5ED) : Colors.white,
        side: BorderSide(color: selected ? _forest : _border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 12)),
          const SizedBox(height: 5),
          Text(
            date,
            style: const TextStyle(
              fontSize: 14,
              height: 1.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    ),
  );
}
