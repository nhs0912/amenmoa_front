import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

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
    this.kakaoOnly = false,
    this.hideKakao = false,
  });

  final SupabaseEmailAuthRepository repository;
  final bool link;
  final bool kakaoOnly;
  final bool hideKakao;

  @override
  State<SocialButtons> createState() => _SocialButtonsState();
}

class _SocialButtonsState extends State<SocialButtons>
    with WidgetsBindingObserver {
  bool _loadingLinks = false;
  String? _busyProvider;
  Set<String> _linkedProviders = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.link) _refreshLinkedProviders();
  }

  @override
  void dispose() {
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
    if (!mounted || _loadingLinks) return;
    setState(() => _loadingLinks = true);
    try {
      final providers = await widget.repository
          .refreshLinkedIdentities()
          .timeout(const Duration(seconds: 8));
      if (mounted) setState(() => _linkedProviders = providers);
    } catch (_) {
      if (mounted) {
        setState(() {
          _linkedProviders = {
            for (final (id, _, _) in _providers)
              if (widget.repository.isLinked(id)) id,
          };
        });
      }
    } finally {
      if (mounted) setState(() => _loadingLinks = false);
    }
  }

  Future<void> _open(String provider) async {
    if (_busyProvider != null) return;
    setState(() => _busyProvider = provider);
    try {
      await widget.repository.openSocial(provider, link: widget.link);
    } catch (error) {
      if (mounted) {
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
    if (confirmed != true || !mounted) return;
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
    }
  }

  static const _providers = [
    ('kakao', '카카오톡', 'kakaotalk'),
    ('google', 'Google', 'google'),
    ('custom:line', 'LINE', 'line'),
    ('apple', 'Apple', 'apple'),
  ];

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (id, name, logo) in _providers)
        if ((!widget.kakaoOnly || id == 'kakao') &&
            (!widget.hideKakao || id != 'kakao'))
          _buildButton(id, name, logo),
    ],
  );

  Widget _buildButton(String id, String name, String logo) {
    final available = id == 'kakao';
    final linked = widget.link && _linkedProviders.contains(id);
    final busy = _busyProvider == id;
    const muted = Color(0xFF53605A);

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
              Image.asset(
                'assets/brand/social/$logo.png',
                width: 22,
                height: 22,
                excludeFromSemantics: true,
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
                onPressed: _busyProvider == null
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

    final disabled = busy || (widget.link && _loadingLinks) || !available;
    final label = !available
        ? '{provider} · 준비 중'
        : widget.link
        ? (_loadingLinks ? '연결 상태 확인 중' : '{provider} 계정 연결')
        : '카카오톡으로 계속하기';

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: const Color(0xFFFEE500),
          foregroundColor: const Color(0xFF191919),
          disabledBackgroundColor: const Color(0xFFE9ECEA),
          disabledForegroundColor: muted,
          minimumSize: const Size(0, 54),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
        icon: widget.link && _loadingLinks && available
            ? const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : disabled
            ? Image.asset(
                'assets/brand/social/$logo.png',
                width: 20,
                height: 20,
                color: muted,
                colorBlendMode: BlendMode.srcIn,
                excludeFromSemantics: true,
              )
            : Image.asset(
                'assets/brand/social/$logo.png',
                width: 20,
                height: 20,
                excludeFromSemantics: true,
              ),
        label: UiText(label, values: {'provider': name}),
        onPressed: disabled ? null : () => _open(id),
      ),
    );
  }
}
