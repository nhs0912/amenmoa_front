import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../../app/localization/app_language.dart';
import '../domain/session_repository.dart';

class SpringPasswordDialog extends StatefulWidget {
  const SpringPasswordDialog({
    super.key,
    required this.email,
    required this.onSave,
  });

  final String? email;
  final Future<void> Function(String password) onSave;

  @override
  State<SpringPasswordDialog> createState() => _SpringPasswordDialogState();
}

class _SpringPasswordDialogState extends State<SpringPasswordDialog> {
  final _form = GlobalKey<FormState>();
  final _password = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(_password.text);
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error is AuthFailure
            ? error.message
            : '저장하지 못했어요. 잠시 후 다시 시도해 주세요.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      scrollable: true,
      title: const UiText('이메일 로그인 비밀번호'),
      content: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const UiText('다음 이메일 로그인부터 사용할 새 비밀번호를 입력해 주세요.'),
            if (widget.email != null) Text(widget.email!),
            const SizedBox(height: 16),
            TextFormField(
              controller: _password,
              enabled: !_saving,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(label: UiText('새 비밀번호')),
              validator: (value) {
                if (value == null ||
                    value.trim().isEmpty ||
                    value.runes.length < 12) {
                  return AppCopy.text(context, '비밀번호를 12자 이상 입력해 주세요.');
                }
                if (utf8.encode(value).length > 72) {
                  return AppCopy.text(context, '비밀번호를 72바이트 이내로 입력해 주세요.');
                }
                return null;
              },
            ),
            TextFormField(
              enabled: !_saving,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(label: UiText('새 비밀번호 확인')),
              validator: (value) => value == _password.text
                  ? null
                  : AppCopy.text(context, '비밀번호가 일치하지 않아요.'),
              onFieldSubmitted: (_) => _submit(),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Semantics(
                  liveRegion: true,
                  child: UiErrorText(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const UiText('취소'),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: UiText(_saving ? '저장 중' : '저장'),
        ),
      ],
    ),
  );
}
