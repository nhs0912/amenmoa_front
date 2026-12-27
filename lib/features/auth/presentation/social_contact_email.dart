import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../app/localization/app_language.dart';
import '../data/supabase_email_auth_repository.dart';
import '../domain/email_availability.dart';
import '../domain/session_repository.dart';

class ContactEmailReminder extends StatefulWidget {
  const ContactEmailReminder({
    super.key,
    required this.userId,
    required this.repository,
    required this.child,
  });
  final String userId;
  final SupabaseEmailAuthRepository repository;
  final Widget child;
  @override
  State<ContactEmailReminder> createState() => _ContactEmailReminderState();
}

class _ContactEmailReminderState extends State<ContactEmailReminder> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _offer());
  }

  Future<void> _offer() async {
    if (!mounted || !widget.repository.needsContactEmail(widget.userId)) return;
    final key = 'contact-reminder.${widget.userId}';
    final SharedPreferences prefs;
    try {
      prefs = await SharedPreferences.getInstance();
      if ((prefs.getInt(key) ?? 0) > DateTime.now().millisecondsSinceEpoch) {
        return;
      }
    } on Exception {
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 800));
    if (!mounted ||
        ModalRoute.of(context)?.isCurrent != true ||
        !widget.repository.needsContactEmail(widget.userId)) {
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        icon: const Icon(Icons.mark_email_unread_outlined, size: 36),
        title: const UiText('기도 기록 복구에 대비해 이메일을 등록해 주세요'),
        content: const UiText(
          '앞으로 기도제목과 내용을 암호화한 뒤 복구할 때는 본인 확인을 위해 인증된 이메일이 필요할 예정이에요. 지금 등록하면 새 기기 로그인 알림도 받을 수 있어요. 기존 소셜 로그인은 그대로 유지돼요.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const UiText('7일 후에 다시 알림'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const UiText('이메일 등록하기'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (saved == true) {
      if (widget.repository.needsContactEmail(widget.userId)) {
        await _editContactEmail(
          context,
          widget.repository,
          widget.userId,
          false,
          null,
        );
      }
    } else {
      try {
        await prefs.setInt(
          key,
          DateTime.now().add(const Duration(days: 7)).millisecondsSinceEpoch,
        );
      } on Exception {
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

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
      onTap: () async {
        await _editContactEmail(
          context,
          widget.repository,
          widget.userId,
          widget.loginEmail,
          email,
        );
        if (mounted) setState(() {});
      },
    );
  }
}

Future<void> _editContactEmail(
  BuildContext context,
  SupabaseEmailAuthRepository repository,
  String userId,
  bool loginEmail,
  String? currentEmail,
) async {
  bool saving = false;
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
          if (saving || (!resend && formKey.currentState?.validate() != true)) {
            return;
          }
          saving = true;
          updateDialog(() => saveError = null);
          try {
            if (loginEmail) {
              await repository.requestLoginEmailChange(userId, email);
              if (dialogContext.mounted) {
                Navigator.of(dialogContext).pop(true);
              }
            } else if (!codeSent || resend) {
              await repository.requestContactEmail(userId, email);
              if (dialogContext.mounted) updateDialog(() => codeSent = true);
            } else {
              await repository.verifyContactEmail(userId, email, code);
              if (dialogContext.mounted) Navigator.of(dialogContext).pop(false);
            }
          } on AuthFailure catch (error) {
            if (dialogContext.mounted) {
              updateDialog(() => saveError = error.message);
            }
          } finally {
            saving = false;
            if (dialogContext.mounted) updateDialog(() {});
          }
        }

        return AlertDialog(
          scrollable: true,
          title: UiText(loginEmail ? '로그인 이메일 변경' : '연락처 이메일'),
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
                        enabled: !saving,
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
                        onPressed: saving ? null : () => submit(resend: true),
                        child: const UiText('인증 메일 다시 보내기'),
                      ),
                    ],
                  )
                : TextFormField(
                    key: const ValueKey('contact-email-address'),
                    initialValue: email,
                    autofocus: true,
                    enabled: !saving,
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
              onPressed: saving
                  ? null
                  : () => Navigator.of(dialogContext).pop(),
              child: const UiText('취소'),
            ),
            FilledButton(
              onPressed: saving ? null : submit,
              child: UiText(
                saving ? '처리 중' : (codeSent ? '인증하고 저장' : '인증 메일 보내기'),
              ),
            ),
          ],
        );
      },
    ),
  );
  if (requested == false && context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: UiText('이메일 인증과 등록을 완료했어요.')));
  }
  if (requested == true && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: UiText(
          '인증 메일을 보냈어요. 새 이메일을 확인하고, 기존 이메일에도 메일이 오면 두 주소 모두에서 인증해 주세요.',
        ),
      ),
    );
  }
}
