import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../../app/localization/app_language.dart';
import '../auth/data/auth_bootstrap.dart';

class WorldPrayers extends StatefulWidget {
  const WorldPrayers({super.key});
  @override
  State<WorldPrayers> createState() => _WorldPrayersState();
}

class _WorldPrayersState extends State<WorldPrayers>
    with WidgetsBindingObserver {
  Timer? _timer;
  static Uri? _key;
  static Future<Map<String, int>>? _pending;
  static DateTime? _expires;
  Uri? _current;
  Map<String, int>? _data;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final origin = configuredApiOrigin();
    if (origin == null) return;
    final now = DateTime.now();
    int midnight(int delta) =>
        DateTime(now.year, now.month, now.day + delta).millisecondsSinceEpoch ~/
        1000;
    final uri = origin.resolve(
      '/api/v1/world-prayers?start=${midnight(-1)}&end=${midnight(0)}',
    );
    _timer?.cancel();
    final next =
        DateTime(now.year, now.month, now.day + 1).difference(now) +
        const Duration(seconds: 1);
    _timer = Timer(
      next < const Duration(minutes: 30) ? next : const Duration(minutes: 30),
      _refresh,
    );
    if (_current != uri && _data != null) setState(() => _data = null);
    _current = uri;
    if (_key != uri || _pending == null || !now.isBefore(_expires!)) {
      _key = uri;
      _expires = now.add(const Duration(minutes: 30));
      _pending = _fetch(uri);
    }
    try {
      final data = await _pending!;
      if (mounted && _current == uri) setState(() => _data = data);
    } catch (_) {
      if (_key == uri) _pending = null;
    }
  }

  static Future<Map<String, int>> _fetch(Uri uri) async {
    final response = await http.get(uri).timeout(const Duration(seconds: 4));
    if (response.statusCode != 200) throw const FormatException();
    final raw = jsonDecode(response.body) as Map;
    return {
      for (final key in [
        'people',
        'seconds',
        'yesterdayPeople',
        'yesterdaySeconds',
      ])
        key: raw[key] as int,
    };
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (data == null) return const SizedBox.shrink();
    String line(String key, int n, int seconds) {
      final duration = [
        if (seconds >= 3600)
          AppCopy.text(context, '{n}시간', {'n': seconds ~/ 3600}),
        if (seconds ~/ 60 % 60 > 0)
          AppCopy.text(context, '{n}분', {'n': seconds ~/ 60 % 60}),
        if (seconds == 0 || seconds % 60 != 0)
          AppCopy.text(context, '{n}초', {'n': seconds % 60}),
      ].join(' ');
      return AppCopy.text(context, key, {
        'count': MaterialLocalizations.of(context).formatDecimal(n),
        'time': duration,
      });
    }

    final colors = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.primaryContainer.withValues(alpha: .38),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Icon(Icons.public, color: colors.primary, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line(
                    '어제까지 전 세계 {count}명 · 총 {time}',
                    data['people']!,
                    data['seconds']!,
                  ),
                  style: TextStyle(
                    color: colors.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  line(
                    '어제 하루 {count}명 · {time}',
                    data['yesterdayPeople']!,
                    data['yesterdaySeconds']!,
                  ),
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
                const SizedBox(height: 6),
                UiText(
                  '비공개 기도 포함',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: colors.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
