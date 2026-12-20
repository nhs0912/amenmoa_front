import 'package:material_ui/material_ui.dart';

import '../../../app/localization/app_language.dart';
import '../data/supabase_email_auth_repository.dart';
import '../domain/email_availability.dart';
import '../domain/session_repository.dart';

class SocialContactEmailTile extends StatefulWidget {
  const SocialContactEmailTile({
    super.key,
    required this.repository,
    required this.userId,
    this.loginEmail = false,
  });

  final SupabaseEmailAuthRepository repository;
  final String userId;
  final bool loginEmail;

  @override
  State<SocialContactEmailTile> createState() => _SocialContactEmailTileState();
}

class _SocialContactEmailTileState extends State<SocialContactEmailTile> {
  bool _saving = false;

  Future<void> _edit(String? currentEmail) async {
    final formKey = GlobalKey<FormState>();
    var email = currentEmail ?? '';
    var codeSent = false;
    var code = '';
    String? saveError;
    final requested = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, updateDialog) {
          Future<void> submit({bool resend = false}) async {
            if (_saving ||
                (!resend && formKey.currentState?.validate() != true)) {
              return;
            }
            setState(() => _saving = true);
            updateDialog(() => saveError = null);
            try {
              if (widget.loginEmail) {
                await widget.repository.requestLoginEmailChange(
                  widget.userId,
                  email,
                );
                if (dialogContext.mounted) {
                  Navigator.of(dialogContext).pop(true);
                }
              } else if (!codeSent || resend) {
                await widget.repository.requestContactEmail(
                  widget.userId,
                  email,
                );
                if (dialogContext.mounted) updateDialog(() => codeSent = true);
              } else {
                await widget.repository.verifyContactEmail(
                  widget.userId,
                  email,
                  code,
                );
                if (dialogContext.mounted) Navigator.of(dialogContext).pop();
              }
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
            title: UiText(widget.loginEmail ? '로그인 이메일 변경' : '연락처 이메일'),
            content: Form(
              key: formKey,
              child: codeSent
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(email.trim()),
                        const UiText('메일의 인증 버튼을 누르거나 8자리 인증번호를 입력해 주세요.'),
                        TextFormField(
                          key: const ValueKey('contact-email-code'),
                          enabled: !_saving,
                          autofocus: true,
                          maxLength: 8,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: AppCopy.text(context, '인증번호'),
                            errorText: saveError == null
                                ? null
                                : AppCopy.error(context, saveError!),
                            errorMaxLines: 3,
                          ),
                          onChanged: (value) {
                            code = value.trim();
                            if (saveError != null) {
                              updateDialog(() => saveError = null);
                            }
                          },
                          onFieldSubmitted: (_) => submit(),
                          validator: (_) => RegExp(r'^[0-9]{8}$').hasMatch(code)
                              ? null
                              : AppCopy.text(
                                  context,
                                  '메일의 인증 버튼을 누르거나 8자리 인증번호를 입력해 주세요.',
                                ),
                        ),
                        TextButton(
                          onPressed: _saving
                              ? null
                              : () => submit(resend: true),
                          child: const UiText('인증 메일 다시 보내기'),
                        ),
                      ],
                    )
                  : TextFormField(
                      key: const ValueKey('contact-email-address'),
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
                            : AppCopy.error(context, saveError!),
                        errorMaxLines: 3,
                      ),
                      onChanged: (value) {
                        email = value;
                        if (saveError != null) {
                          updateDialog(() => saveError = null);
                        }
                      },
                      onFieldSubmitted: (_) => submit(),
                      validator: (value) {
                        final error = validateEmail(value);
                        return error == null
                            ? null
                            : AppCopy.text(context, error);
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
                child: UiText(
                  _saving ? '처리 중' : (codeSent ? '인증하고 저장' : '인증 메일 보내기'),
                ),
              ),
            ],
          );
        },
      ),
    );
    if (requested == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: UiText(
            '인증 메일을 보냈어요. 새 이메일을 확인하고, 기존 이메일에도 메일이 오면 두 주소 모두에서 인증해 주세요.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final email = widget.loginEmail
        ? widget.repository.client.auth.currentUser?.email
        : widget.repository.contactEmail(widget.userId);
    return ListTile(
      leading: const Icon(Icons.mail_outline),
      title: UiText(widget.loginEmail ? '로그인 이메일 변경' : '연락처 이메일'),
      subtitle: email == null ? const UiText('이메일 주소 추가') : Text(email),
      trailing: const Icon(Icons.chevron_right),
      onTap: _saving ? null : () => _edit(email),
    );
  }
}
