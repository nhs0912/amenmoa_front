import 'package:flutter/material.dart';

import '../data/supabase_email_auth_repository.dart';

class SocialButtons extends StatelessWidget {
  const SocialButtons({
    super.key,
    required this.repository,
    required this.link,
  });
  final SupabaseEmailAuthRepository repository;
  final bool link;

  static const options = [
    ('kakao', '카카오', '💬', Color(0xfffee500), Colors.black),
    ('custom:line', 'LINE', '🗨', Color(0xff087c42), Colors.white),
    ('google', 'Google', 'G', Color(0xff174ea6), Colors.white),
    ('apple', 'Apple', '', Colors.black, Colors.white),
  ];

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (id, name, mark, background, foreground) in options)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: background,
              foregroundColor: foreground,
            ),
            icon: id == 'apple' ? const Icon(Icons.apple) : Text(mark),
            label: Text(
              link
                  ? '$name ${repository.isLinked(id) ? "연결됨" : "계정 연결"}'
                  : '$name 로그인',
            ),
            onPressed: link && repository.isLinked(id)
                ? null
                : () async {
                    try {
                      await repository.openSocial(id, link: link);
                    } catch (_) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('$name 연결을 시작하지 못했어요. 다시 시도해 주세요.'),
                          ),
                        );
                      }
                    }
                  },
          ),
        ),
    ],
  );
}
