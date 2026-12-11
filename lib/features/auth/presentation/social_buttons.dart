import 'package:flutter/material.dart';

import '../../../app/localization/app_language.dart';
import '../data/supabase_email_auth_repository.dart';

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
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: UiText('로그인 화면을 열지 못했어요. 다시 시도해 주세요.')),
        );
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  static const options = [
    ('kakao', '카카오톡', 'kakaotalk', Color(0xFFFEE500), Color(0xFF191919)),
    ('google', 'Google', 'google', Colors.white, Color(0xFF1F1F1F)),
    ('custom:line', 'LINE', 'line', Color(0xFF008445), Colors.white),
    ('apple', 'Apple', 'apple', Colors.black, Colors.white),
  ];

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (id, name, logo, background, foreground) in options)
        if ((!widget.kakaoOnly || id == 'kakao') &&
            (!widget.hideKakao || id != 'kakao'))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: background,
                side: id == 'google'
                    ? const BorderSide(color: Color(0xFFDADCE0))
                    : null,
                foregroundColor: foreground,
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
                excludeFromSemantics: true,
              ),
              label: id == 'kakao' && !widget.link
                  ? const UiText('카카오톡으로 계속하기')
                  : UiText(
                      widget.link
                          ? (widget.repository.isLinked(id)
                                ? '{provider} 연결됨'
                                : '{provider} 계정 연결')
                          : '{provider}로 계속하기',
                      values: {'provider': name},
                    ),
              onPressed:
                  _opening || (widget.link && widget.repository.isLinked(id))
                  ? null
                  : () => _open(id),
            ),
          ),
    ],
  );
}
