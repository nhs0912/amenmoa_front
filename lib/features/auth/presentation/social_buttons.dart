import 'package:flutter/material.dart';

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

class _SocialButtonsState extends State<SocialButtons> {
  bool _opening = false;

  Future<void> _open(String provider) async {
    if (_opening) return;
    setState(() => _opening = true);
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
      if (mounted) setState(() => _opening = false);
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
    final linked = widget.link && widget.repository.isLinked(id);
    final disabled = _opening || linked || !available;
    const muted = Color(0xFF53605A);
    final label = linked
        ? '{provider} 연결됨'
        : !available
        ? '{provider} · 준비 중'
        : widget.link
        ? '{provider} 계정 연결'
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
        icon: Image.asset(
          'assets/brand/social/$logo.png',
          width: 20,
          height: 20,
          color: disabled ? muted : null,
          colorBlendMode: BlendMode.srcIn,
          excludeFromSemantics: true,
        ),
        label: UiText(label, values: {'provider': name}),
        onPressed: disabled ? null : () => _open(id),
      ),
    );
  }
}
