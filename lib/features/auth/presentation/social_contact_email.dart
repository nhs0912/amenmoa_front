import 'package:flutter/material.dart';

import '../../../app/localization/app_language.dart';
import '../data/supabase_email_auth_repository.dart';
import '../domain/email_availability.dart';
import '../domain/session_repository.dart';

class SocialContactEmailTile extends StatefulWidget {
  const SocialContactEmailTile({
    super.key,
    required this.repository,
    required this.userId,
  });

  final SupabaseEmailAuthRepository repository;
  final String userId;

  @override
  State<SocialContactEmailTile> createState() => _SocialContactEmailTileState();
}

class _SocialContactEmailTileState extends State<SocialContactEmailTile> {
  bool _saving = false;

  Future<void> _edit(String? currentEmail) async {
    final formKey = GlobalKey<FormState>();
    var email = currentEmail ?? '';
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        void submit() {
          if (formKey.currentState?.validate() == true) {
            Navigator.of(dialogContext).pop(email.trim());
          }
        }

        return AlertDialog(
          title: const UiText('연락처 이메일'),
          content: Form(
            key: formKey,
            child: TextFormField(
              initialValue: email,
              autofocus: true,
              maxLength: 254,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: AppCopy.text(dialogContext, '이메일'),
              ),
              onChanged: (value) => email = value,
              onFieldSubmitted: (_) => submit(),
              validator: (value) {
                final error = validateEmail(value);
                return error == null
                    ? null
                    : AppCopy.text(dialogContext, error);
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const UiText('취소'),
            ),
            FilledButton(onPressed: submit, child: const UiText('저장')),
          ],
        );
      },
    );
    if (value == null || value == currentEmail || !mounted) return;
    setState(() => _saving = true);
    try {
      await widget.repository.saveContactEmail(widget.userId, value);
    } on AuthFailure catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: UiText(error.message)));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final email = widget.repository.contactEmail(widget.userId);
    return ListTile(
      leading: const Icon(Icons.mail_outline),
      title: const UiText('연락처 이메일'),
      subtitle: email == null ? const UiText('이메일 주소 추가') : Text(email),
      trailing: const Icon(Icons.chevron_right),
      onTap: _saving ? null : () => _edit(email),
    );
  }
}
