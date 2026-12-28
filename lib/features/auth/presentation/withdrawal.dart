import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../app/localization/app_language.dart';
import '../data/supabase_email_auth_repository.dart';

String _two(int n) => n.toString().padLeft(2, '0');

String withdrawalDate(int millis) {
  final d = DateTime.fromMillisecondsSinceEpoch(millis);
  return '${d.year}.${_two(d.month)}.${_two(d.day)}  ${_two(d.hour)}:${_two(d.minute)}  ${d.timeZoneName}';
}

String withdrawalRemaining(Duration time) {
  final seconds = (time.inMilliseconds / 1000).ceil();
  if (seconds <= 0) return '00:00:00';
  return '${_two(seconds ~/ 3600)}:${_two(seconds ~/ 60 % 60)}:${_two(seconds % 60)}';
}

Future<int?> confirmWithdrawal(BuildContext context, int serverNow) {
  final elapsed = Stopwatch()..start();
  var agreed = false;
  int minute() =>
      (serverNow +
          elapsed.elapsedMilliseconds +
          const Duration(days: 7).inMilliseconds) ~/
      60000;
  var displayed = minute();
  return showDialog<int>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => AlertDialog(
        scrollable: true,
        title: const UiText('회원 탈퇴'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const UiText('탈퇴하면 로그아웃돼요. 7일 안에 다시 로그인해 계정 살리기를 누르면 복구할 수 있어요.'),
            const SizedBox(height: 16),
            const UiText('지금 신청하면 영구 삭제되는 시각'),
            StreamBuilder<int>(
              stream: Stream<int>.periodic(
                const Duration(seconds: 1),
                (i) => i,
              ),
              builder: (context, _) {
                displayed = minute();
                return Text(
                  withdrawalDate(displayed * 60000),
                  style: Theme.of(context).textTheme.titleMedium,
                );
              },
            ),
            const SizedBox(height: 12),
            const UiText(
              '기한이 지나면 계정과 기도 데이터는 복구할 수 없어요. 다른 사람의 글에 남긴 댓글은 탈퇴 안내로 바뀌어요. 등록된 이메일로 신청과 삭제 완료를 알려드려요.',
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: agreed,
              title: const UiText('안내 내용을 읽고 확인했어요.'),
              onChanged: (v) => update(() => agreed = v == true),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const UiText('취소'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: agreed ? () => Navigator.pop(context, displayed) : null,
            child: const UiText('탈퇴하기'),
          ),
        ],
      ),
    ),
  );
}

class WithdrawalRecovery extends StatefulWidget {
  const WithdrawalRecovery({
    super.key,
    required this.repository,
    required this.userId,
    required this.onRestored,
    required this.onExit,
  });
  final SupabaseEmailAuthRepository repository;
  final String userId;
  final Future<void> Function() onRestored, onExit;
  @override
  State<WithdrawalRecovery> createState() => _WithdrawalRecoveryState();
}

class _WithdrawalRecoveryState extends State<WithdrawalRecovery>
    with WidgetsBindingObserver {
  final _elapsed = Stopwatch();
  Timer? _ticker;
  int? _deadline;
  int _now = 0, _revision = 0;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_busy) unawaited(_load());
  }

  Future<void> _load() async {
    final revision = ++_revision;
    try {
      final status = await widget.repository.withdrawalStatus(widget.userId);
      if (!mounted || revision != _revision) return;
      if (!status.pending) {
        await widget.onRestored();
        return;
      }
      _elapsed
        ..reset()
        ..start();
      setState(() {
        _deadline = status.deadline;
        _now = status.now;
        _error = null;
      });
      _ticker?.cancel();
      _ticker = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (_remaining <= Duration.zero) timer.cancel();
        setState(() {});
      });
    } catch (_) {
      if (mounted && revision == _revision) {
        setState(() => _error = '탈퇴 일정을 확인하지 못했어요. 다시 시도해 주세요.');
      }
    }
  }

  Duration get _remaining => Duration(
    milliseconds: (_deadline ?? 0) - _now - _elapsed.elapsedMilliseconds,
  );

  Future<void> _act(bool restore) async {
    if (_busy) return;
    ++_revision;
    setState(() => _busy = true);
    try {
      if (restore) {
        await widget.repository.restoreAccount(widget.userId);
        if (mounted) await widget.onRestored();
      } else {
        await widget.onExit();
      }
    } catch (_) {
      if (mounted) setState(() => _error = '복구하지 못했어요. 다시 로그인하고 기한을 확인해 주세요.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final remaining = _remaining;
    final expired = remaining <= Duration.zero;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    Icons.history,
                    size: 48,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(height: 20),
                  const Center(child: UiText('회원 탈퇴 신청 중')),
                  if (_deadline != null) ...[
                    const SizedBox(height: 24),
                    const Center(child: UiText('영구 삭제 예정 시각')),
                    Text(
                      withdrawalDate(_deadline!),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 24),
                    const Center(child: UiText('남은 시간 (시·분·초)')),
                    Text(
                      withdrawalRemaining(remaining),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineLarge,
                    ),
                    const SizedBox(height: 16),
                    if (expired) const UiText('복구 기한이 지났어요. 계정을 복구할 수 없어요.'),
                  ] else if (_error == null)
                    const LinearProgressIndicator(),
                  if (_error != null) UiText(_error!),
                  const SizedBox(height: 24),
                  if (_deadline != null && !expired)
                    FilledButton(
                      onPressed: _busy ? null : () => _act(true),
                      child: const UiText('계정 살리기'),
                    ),
                  if (_error != null)
                    TextButton(
                      onPressed: _busy ? null : _load,
                      child: const UiText('다시 시도'),
                    ),
                  TextButton(
                    onPressed: _busy ? null : () => _act(false),
                    child: const UiText('로그아웃'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
