import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/localization/app_language.dart';
import 'prayer_feed.dart';

enum _Phase { hidden, ready, praying, saving, done }

/// Guest links use the same anonymous endpoints as the web guest timer.
/// Neither the invitation token nor the shared text is saved on the device.
class GuestPrayerPage extends StatefulWidget {
  const GuestPrayerPage({super.key, required this.token, this.client});

  final String token;
  final http.Client? client;

  @override
  State<GuestPrayerPage> createState() => _GuestPrayerPageState();
}

class _GuestPrayerPageState extends State<GuestPrayerPage> {
  late final _client = widget.client ?? http.Client();
  final _watch = Stopwatch();
  Timer? _tick;
  var _phase = _Phase.hidden;
  var _busy = false;
  var _failed = false;
  String? _title;
  String? _body;
  String? _guest;
  String? _session;
  int _seconds = 0;

  @override
  void dispose() {
    _tick?.cancel();
    if (widget.client == null) _client.close();
    super.dispose();
  }

  Future<Map<String, dynamic>> _post(
    String action,
    Map<String, Object?> data,
  ) async {
    final url = Uri.https(
      'www.amenmoa.com',
      '/api/v1/pray/${widget.token}/$action',
    );
    final request = http.Request('POST', url)
      ..followRedirects = false
      ..headers['Content-Type'] = 'application/json'
      ..body = jsonEncode(data);
    final response = await _client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) throw const FormatException();
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  Future<String> _guestId() async {
    const key = 'amenmoa.guest';
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(key);
    if (saved != null) return saved;
    final id = newFeedRequestId();
    await prefs.setString(key, id);
    return id;
  }

  Future<void> _advance() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      switch (_phase) {
        case _Phase.hidden:
          final topic = await _post('content', {});
          _title = topic['title'] as String;
          _body = topic['body'] as String;
          _phase = _Phase.ready;
        case _Phase.ready:
          _guest ??= await _guestId();
          final start = await _post('start', {'guest': _guest});
          if (!mounted) return;
          _session = start['session'] as String;
          _phase = _Phase.praying;
          _watch.start();
          _tick = Timer.periodic(const Duration(seconds: 1), (_) {
            setState(() => _seconds = _watch.elapsed.inSeconds.clamp(1, 14400));
            if (_seconds == 14400) unawaited(_advance());
          });
        case _Phase.praying:
        case _Phase.saving:
          if (_phase == _Phase.praying) {
            _tick?.cancel();
            _watch.stop();
            _seconds = _watch.elapsed.inSeconds.clamp(1, 14400);
            _phase = _Phase.saving;
          }
          final result = await _post('finish', {
            'guest': _guest,
            'session': _session,
            'seconds': _seconds,
          });
          _seconds = result['seconds'] as int;
          _phase = _Phase.done;
        case _Phase.done:
          Navigator.of(context).pop();
      }
    } on Object {
      _failed = true;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final label = switch (_phase) {
      _Phase.hidden => '기도제목 보기',
      _Phase.ready => '기도 시작',
      _Phase.praying => '기도 마치기',
      _Phase.saving => '기록 저장 다시 시도',
      _Phase.done => '닫기',
    };
    return Scaffold(
      appBar: AppBar(title: const UiText('함께 기도하기')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(24),
              children: [
                if (_phase == _Phase.hidden)
                  const UiText('로그인 없이 함께 기도할 수 있어요.')
                else ...[
                  Text(_title!, style: text.headlineSmall),
                  const SizedBox(height: 16),
                  Text(_body!, style: text.bodyLarge),
                ],
                if (_phase == _Phase.done) const UiText('함께 기도해 주셔서 감사해요.'),
                if (_session != null)
                  Text(
                    '${_seconds ~/ 60}:${(_seconds % 60).toString().padLeft(2, '0')}',
                    style: text.displayMedium,
                    textAlign: TextAlign.center,
                  ),
                const SizedBox(height: 24),
                if (_failed) const UiText('연결과 공유 상태를 확인하고 다시 시도해 주세요.'),
                FilledButton(
                  onPressed:
                      _busy || (_phase == _Phase.praying && _seconds == 0)
                      ? null
                      : _advance,
                  child: UiText(label),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
