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
    String? saveError;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, updateDialog) {
          Future<void> submit() async {
            if (_saving || formKey.currentState?.validate() != true) return;
            setState(() => _saving = true);
            updateDialog(() => saveError = null);
            try {
              await widget.repository.saveContactEmail(widget.userId, email);
              if (dialogContext.mounted) Navigator.of(dialogContext).pop();
            } on AuthFailure catch (error) {
              if (dialogContext.mounted) {
                updateDialog(() => saveError = error.message);
              }
            } finally {
              if (mounted) setState(() => _saving = false);
              if (dialogContext.mounted) updateDialog(() {});
            }
          }

          return AlertDialog(
            scrollable: true,
            title: const UiText('연락처 이메일'),
            content: Form(
              key: formKey,
              child: TextFormField(
                initialValue: email,
                autofocus: true,
                enabled: !_saving,
                maxLength: 254,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: AppCopy.text(context, '이메일'),
                  errorText: saveError == null
                      ? null
                      : AppCopy.text(context, saveError!),
                  errorMaxLines: 3,
                ),
                onChanged: (value) {
                  email = value;
                  if (saveError != null) updateDialog(() => saveError = null);
                },
                onFieldSubmitted: (_) => submit(),
                validator: (value) {
                  final error = validateEmail(value);
                  return error == null ? null : AppCopy.text(context, error);
                },
              ),
            ),
            actions: [
              TextButton(
                onPressed: _saving
                    ? null
                    : () => Navigator.of(dialogContext).pop(),
                child: const UiText('취소'),
              ),
              FilledButton(
                onPressed: _saving ? null : submit,
                child: UiText(_saving ? '저장 중' : '저장'),
              ),
            ],
          );
        },
      ),
    );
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
