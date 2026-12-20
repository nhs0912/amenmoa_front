import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../app/localization/app_language.dart';
import '../data/supabase_email_auth_repository.dart';
import '../domain/session_repository.dart';

class AccountConnections extends StatelessWidget {
  const AccountConnections({super.key, required this.repository});

  final SupabaseEmailAuthRepository repository;

  @override
  Widget build(BuildContext context) => ExpansionTile(
    leading: const Icon(Icons.link),
    title: const UiText('로그인 계정 연결'),
    children: [SocialButtons(repository: repository, link: true)],
  );
}

class SocialButtons extends StatefulWidget {
  const SocialButtons({
    super.key,
    required this.repository,
    required this.link,
    this.enabledOnly = false,
    this.pendingOnly = false,
  });

  final SupabaseEmailAuthRepository repository;
  final bool link;
  final bool enabledOnly;
  final bool pendingOnly;

  @override
  State<SocialButtons> createState() => _SocialButtonsState();
}

class _SocialButtonsState extends State<SocialButtons>
    with WidgetsBindingObserver {
  bool _loadingLinks = false;
  bool _checkFailed = false;
  bool _refreshQueued = false;
  StreamSubscription<void>? _identityChanges;
  String? _busyProvider;
  Set<String> _linkedProviders = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.link) {
      _linkedProviders = {
        for (final (id, _, _) in _providers)
          if (widget.repository.isLinked(id)) id,
      };
      _identityChanges = widget.repository.linkedIdentityChanges.listen(
        (_) => _refreshLinkedProviders(),
      );
      unawaited(_refreshLinkedProviders());
    }
  }

  @override
  void dispose() {
    unawaited(_identityChanges?.cancel());
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (widget.link && state == AppLifecycleState.resumed) {
      _refreshLinkedProviders();
    }
  }

  Future<void> _refreshLinkedProviders() async {
    if (!mounted) return;
    if (_loadingLinks || _busyProvider != null) {
      _refreshQueued = true;
      return;
    }
    setState(() {
      _loadingLinks = true;
      _checkFailed = false;
    });
    try {
      final providers = await widget.repository.refreshLinkedIdentities();
      if (mounted) setState(() => _linkedProviders = providers);
    } catch (_) {
      if (mounted) setState(() => _checkFailed = true);
    } finally {
      if (mounted) setState(() => _loadingLinks = false);
      _refreshIfQueued();
    }
  }

  void _refreshIfQueued() {
    if (!mounted || !_refreshQueued) return;
    _refreshQueued = false;
    unawaited(_refreshLinkedProviders());
  }

  Future<void> _open(String provider) async {
    if (_busyProvider != null) return;
    setState(() => _busyProvider = provider);
    try {
      await widget.repository.openSocial(provider, link: widget.link);
    } catch (error) {
      if (mounted) {
        if (widget.link) _refreshQueued = true;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: UiText(
              error is AuthFailure
                  ? error.message
                  : '로그인 화면을 열지 못했어요. 다시 시도해 주세요.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busyProvider = null);
      _refreshIfQueued();
    }
  }

  Future<void> _unlink(String provider, String name) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const UiText('소셜 계정 연결 해제'),
        content: UiText(
          '{provider} 로그인을 이 계정에서 해제할까요?',
          values: {'provider': name},
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const UiText('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const UiText('연결 해제'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _busyProvider != null) return;
    setState(() => _busyProvider = provider);
    try {
      final providers = await widget.repository.unlinkSocial(provider);
      if (mounted) setState(() => _linkedProviders = providers);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: UiText(
              '{provider} 연결을 해제했어요.',
              values: {'provider': name},
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: UiText(
              error is AuthFailure
                  ? error.message
                  : '연결을 해제하지 못했어요. 다시 시도해 주세요.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busyProvider = null);
      _refreshIfQueued();
    }
  }

  static const _providers = [
    ('google', 'Google', 'google'),
    ('kakao', '카카오톡', 'kakaotalk'),
    ('custom:line', 'LINE', 'line'),
    ('apple', 'Apple', 'apple'),
  ];

  static const _enabledProviders = {'google', 'kakao', 'custom:line'};

  static ({
    Color background,
    Color foreground,
    BorderSide? side,
    String loginLabel,
  })
  _styleFor(String id) => switch (id) {
    'google' => (
      background: Colors.white,
      foreground: const Color(0xFF1F1F1F),
      side: const BorderSide(color: Color(0xFFDADCE0)),
      loginLabel: 'Google로 계속하기',
    ),
    'kakao' => (
      background: const Color(0xFFFEE500),
      foreground: const Color(0xFF191919),
      side: null,
      loginLabel: '카카오톡으로 계속하기',
    ),
    'custom:line' => (
      background: const Color(0xFF06C755),
      foreground: Colors.white,
      side: null,
      loginLabel: 'LINE으로 계속하기',
    ),
    _ => (
      background: const Color(0xFF191919),
      foreground: Colors.white,
      side: null,
      loginLabel: 'Apple로 계속하기',
    ),
  };

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (id, name, logo) in _providers)
        if ((!widget.enabledOnly || _enabledProviders.contains(id)) &&
            (!widget.pendingOnly || !_enabledProviders.contains(id)))
          _buildButton(id, AppCopy.text(context, name), logo),
      if (widget.link && _checkFailed)
        TextButton.icon(
          onPressed: _refreshLinkedProviders,
          icon: const Icon(Icons.refresh),
          label: const UiText('연결 상태 다시 확인'),
        ),
    ],
  );

  Widget _buildButton(String id, String name, String logo) {
    final available = _enabledProviders.contains(id);
    final linked = widget.link && _linkedProviders.contains(id);
    final busy = _busyProvider == id;
    const muted = Color(0xFF53605A);
    final style = _styleFor(id);

    if (widget.link && linked) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Container(
          constraints: const BoxConstraints(minHeight: 58),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xFFEAF4EE),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFD5E6DA)),
          ),
          child: Row(
            children: [
              _ProviderLogo(
                logo,
                size: 22,
                tint: id == 'custom:line' ? const Color(0xFF06C755) : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    UiText(
                      '{provider} 연결됨',
                      values: {'provider': name},
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const UiText(
                      '이 계정으로 로그인할 수 있어요.',
                      style: TextStyle(fontSize: 12),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: _busyProvider == null && !_loadingLinks
                    ? () => _unlink(id, name)
                    : null,
                child: busy
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const UiText('연결 해제'),
              ),
            ],
          ),
        ),
      );
    }

    final disabled =
        _busyProvider != null ||
        (widget.link && (_loadingLinks || _checkFailed)) ||
        !available;
    final label = !available
        ? '{provider} · 준비 중'
        : widget.link
        ? (_loadingLinks
              ? '연결 상태 확인 중'
              : _checkFailed
              ? '연결 상태를 확인하지 못했어요.'
              : '{provider} 계정 연결')
        : style.loginLabel;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: style.background,
          foregroundColor: style.foreground,
          disabledBackgroundColor: const Color(0xFFE9ECEA),
          disabledForegroundColor: muted,
          side: disabled ? null : style.side,
          minimumSize: const Size(0, 54),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
        icon: (busy || (widget.link && _loadingLinks && available))
            ? SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: disabled ? muted : style.foreground,
                ),
              )
            : _ProviderLogo(logo, tint: disabled ? muted : null),
        label: UiText(label, values: {'provider': name}),
        onPressed: disabled ? null : () => _open(id),
      ),
    );
  }
}

class _ProviderLogo extends StatelessWidget {
  const _ProviderLogo(this.logo, {this.size = 20, this.tint});

  final String logo;
  final double size;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    if (logo == 'kakaotalk') {
      return CustomPaint(
        size: const Size.square(24),
        painter: _KakaoBubble(tint ?? const Color(0xFF191919)),
      );
    }
    final dimension = logo == 'line' ? 26.0 : size;
    return Image.asset(
      'assets/brand/social/$logo.png',
      width: dimension,
      height: dimension,
      color: tint,
      colorBlendMode: tint == null ? null : BlendMode.srcIn,
      excludeFromSemantics: true,
    );
  }
}

class _KakaoBubble extends CustomPainter {
  const _KakaoBubble(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final bubble = Path()
      ..moveTo(12, 2)
      ..cubicTo(5.65, 2, 0.5, 5.98, 0.5, 10.9)
      ..cubicTo(0.5, 14.1, 2.7, 16.9, 6, 18.45)
      ..lineTo(4.95, 22.2)
      ..quadraticBezierTo(4.8, 22.85, 5.5, 22.45)
      ..lineTo(10.2, 19.7)
      ..cubicTo(17.3, 20.55, 23.5, 16.38, 23.5, 10.9)
      ..cubicTo(23.5, 5.98, 18.35, 2, 12, 2)
      ..close();
    canvas.drawPath(bubble, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_KakaoBubble oldDelegate) => oldDelegate.color != color;
}
