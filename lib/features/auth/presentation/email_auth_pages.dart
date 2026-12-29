import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../../app/localization/app_language.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/theme/theme_toggle_button.dart';
import '../../../app/web_app_features.dart' show offerSignupPassword;
import '../../../shared/widgets/content_frame.dart';
import '../domain/email_availability.dart';
import '../domain/session_repository.dart';
import 'availability_input_decoration.dart';
import 'brand_logo.dart';
import 'email_auth_route.dart';
import 'email_availability_controller.dart';

const _muted = Color(0xFF6C7E74);

String _errorMessage(Object error) => error is AuthFailure
    ? error.message
    : '요청을 완료하지 못했어요. 연결 상태를 확인하고 다시 시도해 주세요.';

String? _localizedEmailError(BuildContext context, String? value) {
  final error = validateEmail(value);
  return error == null ? null : AppCopy.text(context, error);
}

class EmailLoginPage extends StatefulWidget {
  const EmailLoginPage({
    super.key,
    required this.repository,
    required this.onAuthenticated,
    this.emailAvailabilityChecker =
        const UnconfiguredEmailAvailabilityChecker(),
  });

  final EmailAuthRepository repository;
  final EmailAvailabilityChecker emailAvailabilityChecker;
  final ValueChanged<AppSession> onAuthenticated;

  @override
  State<EmailLoginPage> createState() => _EmailLoginPageState();
}

class _EmailLoginPageState extends State<EmailLoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final email = _email.text.trim();
    final password = _password.text;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final session = await widget.repository.signInWithEmail(
        email: email,
        password: password,
      );
      if (!mounted) return;
      _password.clear();
      TextInput.finishAutofillContext();
      widget.onAuthenticated(session);
    } on EmailVerificationRequiredFailure catch (error) {
      if (!mounted) return;
      if (!widget.repository.supportsSignup) {
        setState(() => _error = error.message);
        return;
      }
      _password.clear();
      TextInput.finishAutofillContext(shouldSave: false);
      unawaited(
        Navigator.of(context).push(
          emailAuthRoute(
            builder: (_) => EmailVerificationPage(
              repository: widget.repository,
              email: email,
              recovering: true,
              pendingPassword:
                  widget.repository.verificationMethod ==
                      EmailVerificationMethod.link
                  ? password
                  : null,
              onAuthenticated: widget.onAuthenticated,
              emailAvailabilityChecker: widget.emailAvailabilityChecker,
            ),
          ),
        ),
      );
    } catch (error) {
      if (mounted) setState(() => _error = _errorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => _AuthPage(
    title: '이메일로 로그인',
    subtitle: '가입한 이메일과 비밀번호를 입력해 주세요.',
    child: Form(
      key: _formKey,
      child: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _ConfigurationNotice(configured: widget.repository.isConfigured),
            TextFormField(
              key: const ValueKey('email-login-email'),
              controller: _email,
              enabled: !_busy,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [
                AutofillHints.username,
                AutofillHints.email,
              ],
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: AppCopy.text(context, '이메일'),
              ),
              validator: (value) => _localizedEmailError(context, value),
            ),
            const SizedBox(height: 16),
            TextFormField(
              key: const ValueKey('email-login-password'),
              controller: _password,
              enabled: !_busy,
              obscureText: _obscure,
              autofillHints: const [AutofillHints.password],
              autocorrect: false,
              enableSuggestions: false,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => unawaited(_submit()),
              decoration: InputDecoration(
                labelText: AppCopy.text(context, '비밀번호'),
                suffixIcon: IconButton(
                  tooltip: AppCopy.text(
                    context,
                    _obscure ? '비밀번호 표시' : '비밀번호 숨기기',
                  ),
                  onPressed: _busy
                      ? null
                      : () => setState(() => _obscure = !_obscure),
                  icon: Icon(
                    _obscure
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                ),
              ),
              validator: (value) => value == null || value.isEmpty
                  ? AppCopy.text(context, '비밀번호를 입력해 주세요.')
                  : null,
            ),
            const SizedBox(height: 14),
            const UiText(
              '로그인하면 다음에도 자동으로 로그인돼요.',
              style: TextStyle(color: _muted, height: 1.6),
            ),
            _ErrorNotice(message: _error),
            const SizedBox(height: 24),
            _SubmitButton(
              buttonKey: const ValueKey('email-login-submit'),
              label: '로그인',
              busyLabel: '로그인 중',
              busy: _busy,
              onPressed: _submit,
            ),
            if (widget.repository case final PasswordResetRepository reset
                when reset.supportsPasswordReset)
              TextButton(
                onPressed: _busy
                    ? null
                    : () => Navigator.of(context).push(
                        emailAuthRoute(
                          builder: (_) => PasswordResetRequestPage(
                            repository: reset,
                            initialEmail: _email.text.trim(),
                          ),
                        ),
                      ),
                child: const UiText('비밀번호를 잊으셨나요?'),
              ),
            if (widget.repository.supportsSignup) ...[
              const SizedBox(height: 16),
              TextButton(
                onPressed: _busy
                    ? null
                    : () => Navigator.of(context).pushReplacement(
                        emailAuthRoute(
                          builder: (_) => EmailSignUpPage(
                            repository: widget.repository,
                            onAuthenticated: widget.onAuthenticated,
                            initialEmail: _email.text.trim(),
                            availabilityChecker:
                                widget.emailAvailabilityChecker,
                          ),
                        ),
                      ),
                child: const UiText('처음이신가요? 이메일로 가입'),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

class PasswordResetRequestPage extends StatefulWidget {
  const PasswordResetRequestPage({
    super.key,
    required this.repository,
    this.initialEmail = '',
  });

  final PasswordResetRepository repository;
  final String initialEmail;

  @override
  State<PasswordResetRequestPage> createState() =>
      _PasswordResetRequestPageState();
}

class _PasswordResetRequestPageState extends State<PasswordResetRequestPage> {
  final _form = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.initialEmail);
  bool _sending = false;
  bool _sent = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_sending || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await widget.repository.requestPasswordReset(_email.text.trim());
      if (mounted) setState(() => _sent = true);
    } catch (error) {
      if (mounted) setState(() => _error = _errorMessage(error));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => _AuthPage(
    title: _sent ? '이메일을 확인해 주세요' : '비밀번호 재설정',
    subtitle: _sent
        ? '가입된 이메일이라면 재설정 링크가 발송돼요. 받은편지함과 스팸함을 확인해 주세요.'
        : '가입할 때 사용한 이메일로 비밀번호 재설정 링크를 보내드려요.',
    child: _sent
        ? FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const UiText('로그인으로 돌아가기'),
          )
        : Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _email,
                  enabled: !_sending,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.send,
                  autofillHints: const [AutofillHints.email],
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: AppCopy.text(context, '이메일'),
                  ),
                  validator: (value) => _localizedEmailError(context, value),
                  onFieldSubmitted: (_) => unawaited(_send()),
                ),
                _ErrorNotice(message: _error),
                const SizedBox(height: 20),
                _SubmitButton(
                  buttonKey: const ValueKey('password-reset-send'),
                  label: '재설정 메일 보내기',
                  busyLabel: '메일 보내는 중',
                  busy: _sending,
                  onPressed: _send,
                ),
              ],
            ),
          ),
  );
}

class PasswordResetLinkPage extends StatefulWidget {
  const PasswordResetLinkPage({
    super.key,
    required this.repository,
    required this.onContinue,
  });

  final PasswordResetRepository repository;
  final void Function({bool requestNewLink}) onContinue;

  @override
  State<PasswordResetLinkPage> createState() => _PasswordResetLinkPageState();
}

class _PasswordResetLinkPageState extends State<PasswordResetLinkPage> {
  final _form = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  late final _verification = widget.repository.preparePasswordReset();
  bool _saving = false;
  bool _saved = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.completePasswordReset(_password.text);
      if (!mounted) return;
      _password.clear();
      _confirmation.clear();
      setState(() => _saved = true);
    } catch (error) {
      if (mounted) setState(() => _error = _errorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
    future: _verification,
    builder: (context, snapshot) {
      final invalid = snapshot.hasError;
      return _AuthPage(
        title: _saved ? '비밀번호가 변경됐어요' : '비밀번호 재설정',
        subtitle: _saved
            ? '새 비밀번호로 다시 로그인해 주세요.'
            : invalid
            ? _errorMessage(snapshot.error!)
            : '새로 사용할 비밀번호를 입력해 주세요.',
        child: switch (snapshot.connectionState) {
          ConnectionState.done when _saved => FilledButton(
            onPressed: () => widget.onContinue(requestNewLink: false),
            child: const UiText('로그인으로 돌아가기'),
          ),
          ConnectionState.done when invalid => FilledButton(
            onPressed: () => widget.onContinue(requestNewLink: true),
            child: const UiText('새 재설정 메일 요청'),
          ),
          ConnectionState.done => Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _password,
                  enabled: !_saving,
                  obscureText: true,
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.newPassword],
                  decoration: InputDecoration(
                    labelText: AppCopy.text(context, '새 비밀번호'),
                  ),
                  validator: (value) => (value ?? '').length < 8
                      ? AppCopy.text(context, '비밀번호는 8자 이상 입력해 주세요.')
                      : null,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _confirmation,
                  enabled: !_saving,
                  obscureText: true,
                  autocorrect: false,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(
                    labelText: AppCopy.text(context, '새 비밀번호 확인'),
                  ),
                  validator: (value) => value != _password.text
                      ? AppCopy.text(context, '비밀번호가 일치하지 않아요.')
                      : null,
                  onFieldSubmitted: (_) => unawaited(_save()),
                ),
                _ErrorNotice(message: _error),
                const SizedBox(height: 20),
                _SubmitButton(
                  buttonKey: const ValueKey('password-reset-save'),
                  label: '새 비밀번호 저장',
                  busyLabel: '비밀번호 변경 중',
                  busy: _saving,
                  onPressed: _save,
                ),
                TextButton(
                  onPressed: _saving
                      ? null
                      : () => widget.onContinue(requestNewLink: true),
                  child: const UiText('새 재설정 메일 요청'),
                ),
              ],
            ),
          ),
          _ => const Center(child: CircularProgressIndicator()),
        },
      );
    },
  );
}

Map<String, bool> _passwordRules(String password) => {
  '8자 이상': password.runes.length >= 8,
  '영문 대문자': password.contains(RegExp('[A-Z]')),
  '영문 소문자': password.contains(RegExp('[a-z]')),
  '숫자': password.contains(RegExp('[0-9]')),
  '특수문자': password.contains(
    RegExp(r'''[!@#$%^&*()_+\-=\[\]{};':"\\|,.<>/?]'''),
  ),
};

class _PasswordChecklist extends StatelessWidget {
  const _PasswordChecklist(this.password);

  final String password;

  @override
  Widget build(BuildContext context) {
    final rules = _passwordRules(password);
    final count = rules.values.where((met) => met).length;
    final complete = count == rules.length;
    final theme = Theme.of(context);
    const green = Color(0xFF146746);
    final pending = password.isEmpty
        ? const Color(0xFF596760)
        : const Color(0xFFAF3B32);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 11),
      decoration: BoxDecoration(
        color: complete ? const Color(0xFFEDF6EE) : const Color(0xFFFAF9F4),
        border: Border.all(
          color: complete ? const Color(0xFFBBDAC7) : const Color(0xFFE3E2D9),
        ),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Row(
            spacing: 6,
            children: [
              Icon(
                complete
                    ? Icons.verified_user_outlined
                    : Icons.lock_outline_rounded,
                size: 15,
                color: complete ? green : AppTheme.seedColor,
              ),
              Expanded(
                child: UiText(
                  complete ? '비밀번호 조건을 모두 충족했어요' : '비밀번호 조건',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: AppTheme.seedColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: complete
                      ? const Color(0xFFD9EEDF)
                      : const Color(0xFFEFECE3),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$count / ${rules.length}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: complete ? green : const Color(0xFF3E4E46),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          Row(
            spacing: 4,
            children: [
              for (var i = 0; i < rules.length; i++)
                Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    height: 3.5,
                    decoration: BoxDecoration(
                      color: i < count ? green : const Color(0xFFE5E9E3),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
            ],
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final rule in rules.entries)
                Semantics(
                  checked: rule.value,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: rule.value
                          ? const Color(0xFFE6F4EC)
                          : password.isEmpty
                          ? const Color(0xFFF2F1EB)
                          : const Color(0xFFFDF0EF),
                      border: Border.all(
                        color: rule.value
                            ? const Color(0xFFB7DEC8)
                            : password.isEmpty
                            ? const Color(0xFFE3E2D9)
                            : const Color(0xFFF0C9C6),
                      ),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 4,
                      children: [
                        Icon(
                          rule.value
                              ? Icons.check_circle_rounded
                              : Icons.radio_button_unchecked_rounded,
                          size: 13,
                          color: rule.value ? green : pending,
                        ),
                        UiText(
                          rule.key,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: rule.value ? green : pending,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class EmailSignUpPage extends StatefulWidget {
  const EmailSignUpPage({
    super.key,
    required this.repository,
    required this.onAuthenticated,
    this.initialEmail = '',
    this.initialPassword = '',
    this.availabilityChecker = const UnconfiguredEmailAvailabilityChecker(),
  });

  final EmailAuthRepository repository;
  final EmailAvailabilityChecker availabilityChecker;
  final ValueChanged<AppSession> onAuthenticated;
  final String initialEmail;
  final String initialPassword;

  @override
  State<EmailSignUpPage> createState() => _EmailSignUpPageState();
}

class _EmailSignUpPageState extends State<EmailSignUpPage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _email;
  late EmailAvailabilityController _availability;
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  final _passwordFocus = FocusNode();
  final _confirmationFocus = FocusNode();
  bool _obscurePassword = true;
  bool _obscureConfirmation = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _email = TextEditingController(text: widget.initialEmail);
    _password.text = widget.initialPassword;
    _confirmation.text = widget.initialPassword;
    _setUpAvailability();
    _email.addListener(_handleEmailInputChanged);
  }

  void _setUpAvailability() {
    _availability = EmailAvailabilityController(
      checker: widget.availabilityChecker,
    );
    _availability.addListener(_handleAvailabilityChanged);
    _handleEmailInputChanged();
  }

  void _handleEmailInputChanged() {
    final value = _email.value;
    _availability.updateInput(
      value.text,
      isComposing: value.composing.isValid && !value.composing.isCollapsed,
    );
  }

  void _handleAvailabilityChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant EmailSignUpPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.availabilityChecker != widget.availabilityChecker) {
      _availability.removeListener(_handleAvailabilityChanged);
      _availability.dispose();
      _setUpAvailability();
    }
  }

  @override
  void dispose() {
    _email.removeListener(_handleEmailInputChanged);
    _availability.removeListener(_handleAvailabilityChanged);
    _availability.dispose();
    _email.dispose();
    _passwordFocus.dispose();
    _confirmationFocus.dispose();
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  InputDecoration _emailDecoration() {
    final status = _availability.status;
    final failed =
        status == EmailCheckStatus.taken ||
        status == EmailCheckStatus.error ||
        (status == EmailCheckStatus.unavailable &&
            widget.availabilityChecker.isConfigured);
    return availabilityInputDecoration(
      labelText: AppCopy.text(context, '이메일 주소'),
      hintText: 'name@example.com',
      state: status == EmailCheckStatus.checking
          ? AvailabilityInputState.checking
          : status == EmailCheckStatus.available
          ? AvailabilityInputState.available
          : failed
          ? AvailabilityInputState.invalid
          : AvailabilityInputState.neutral,
      checkingSemanticLabel: AppCopy.text(context, '이메일 중복 확인 중'),
      successSemanticLabel: AppCopy.text(context, '사용 가능한 이메일'),
      failureSemanticLabel: AppCopy.text(context, '이메일 확인 필요'),
    );
  }

  Widget _buildEmailAvailabilityStatus() {
    final status = _availability.status;
    final configured = widget.availabilityChecker.isConfigured;
    final (color, message, icon) = switch (status) {
      EmailCheckStatus.idle => (
        availabilityNeutralColor,
        configured ? null : '중복 확인 연결을 준비 중이에요.',
        Icons.info_outline,
      ),
      EmailCheckStatus.waiting => (
        availabilityNeutralColor,
        '입력이 끝나면 중복을 확인할게요.',
        Icons.hourglass_empty,
      ),
      EmailCheckStatus.checking => (
        availabilityNeutralColor,
        '이메일 중복 확인 중…',
        Icons.hourglass_empty,
      ),
      EmailCheckStatus.available => (
        availabilitySuccessColor,
        '사용할 수 있는 이메일이에요.',
        Icons.check_circle_outline,
      ),
      EmailCheckStatus.pendingVerification => (
        availabilityNeutralColor,
        '이메일 인증이 아직 끝나지 않았어요. 인증 메일을 다시 받을 수 있어요.',
        Icons.mark_email_unread_outlined,
      ),
      EmailCheckStatus.taken => (
        availabilityFailureColor,
        '이미 가입된 이메일이에요.',
        Icons.error_outline,
      ),
      EmailCheckStatus.unavailable => (
        configured ? availabilityFailureColor : availabilityNeutralColor,
        configured
            ? '지금은 이메일 중복을 확인할 수 없어요. 다시 확인해 주세요.'
            : '중복 확인 연결을 준비 중이에요.',
        configured ? Icons.error_outline : Icons.info_outline,
      ),
      EmailCheckStatus.error => (
        availabilityFailureColor,
        '이메일 중복 확인 중 오류가 발생했어요. 다시 시도해 주세요.',
        Icons.error_outline,
      ),
    };
    if (message == null) return const SizedBox.shrink();
    final retryable =
        status == EmailCheckStatus.error ||
        (status == EmailCheckStatus.unavailable && configured);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: true,
            child: Row(
              key: const ValueKey('email-availability-status'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (status == EmailCheckStatus.checking)
                  const SizedBox(width: 26)
                else ...[
                  Icon(icon, size: 18, color: color),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: UiErrorText(
                    message,
                    style: TextStyle(color: color, height: 1.5),
                  ),
                ),
              ],
            ),
          ),
          if (retryable)
            TextButton(
              key: const ValueKey('email-availability-retry'),
              onPressed: _busy ? null : () => unawaited(_availability.retry()),
              child: const UiText('다시 확인'),
            ),
        ],
      ),
    );
  }

  bool get _pending =>
      _availability.status == EmailCheckStatus.pendingVerification;

  Future<void> _submit() async {
    if (_busy) return;
    if (!_pending && !_formKey.currentState!.validate()) {
      if (_localizedEmailError(context, _email.text) == null) {
        if (_passwordRules(_password.text).containsValue(false)) {
          _passwordFocus.requestFocus();
        } else {
          _confirmationFocus.requestFocus();
        }
      }
      return;
    }
    final resend = _pending;
    if (!resend && !_availability.canSubmit) return;
    FocusScope.of(context).unfocus();
    final email = _email.text.trim();
    final password = _password.text;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (resend) {
        await widget.repository.resendVerificationEmail(email: email);
      } else {
        await widget.repository.signUpWithEmail(
          email: email,
          password: password,
        );
      }
      if (!mounted) return;
      final mailSentAt = DateTime.now();
      _password.clear();
      _confirmation.clear();
      TextInput.finishAutofillContext(shouldSave: false);
      unawaited(
        Navigator.of(context).pushReplacement(
          emailAuthRoute(
            builder: (_) => EmailVerificationPage(
              repository: widget.repository,
              email: email,
              mailSentAt: mailSentAt,
              emailAvailabilityChecker: widget.availabilityChecker,
              pendingPassword: resend ? null : password,
              onAuthenticated: widget.onAuthenticated,
            ),
          ),
        ),
      );
    } catch (error) {
      if (mounted) setState(() => _error = _errorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => _AuthPage(
    title: '이메일로 가입',
    subtitle: '이메일을 인증한 뒤 아멘모아를 시작할 수 있어요.',
    child: Form(
      key: _formKey,
      onChanged: () {
        if (_error != null) setState(() => _error = null);
      },
      child: AutofillGroup(
        onDisposeAction: AutofillContextAction.cancel,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _ConfigurationNotice(configured: widget.repository.isConfigured),
            TextFormField(
              key: const ValueKey('email-signup-email'),
              controller: _email,
              enabled: !_busy,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.email],
              autocorrect: false,
              enableSuggestions: false,
              decoration: _emailDecoration(),
              autovalidateMode: AutovalidateMode.onUserInteraction,
              validator: (value) => _localizedEmailError(context, value),
            ),
            _buildEmailAvailabilityStatus(),
            if (!_pending) ...[
              const SizedBox(height: 18),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _password,
                builder: (context, value, _) => _PasswordChecklist(value.text),
              ),
              const SizedBox(height: 10),
              TextFormField(
                key: const ValueKey('email-signup-password'),
                controller: _password,
                focusNode: _passwordFocus,
                magnifierConfiguration: TextMagnifierConfiguration.disabled,
                enabled: !_busy,
                obscureText: _obscurePassword,
                autofillHints: kIsWeb
                    ? null
                    : const [AutofillHints.newPassword],
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: AppCopy.text(context, '비밀번호'),
                  suffixIcon: IconButton(
                    tooltip: AppCopy.text(
                      context,
                      _obscurePassword ? '비밀번호 표시' : '비밀번호 숨기기',
                    ),
                    onPressed: _busy
                        ? null
                        : () => setState(
                            () => _obscurePassword = !_obscurePassword,
                          ),
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                  ),
                ),
                autovalidateMode: AutovalidateMode.onUserInteraction,
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return AppCopy.text(context, '비밀번호를 입력해 주세요.');
                  }
                  return _passwordRules(value).values.every((met) => met)
                      ? null
                      : AppCopy.text(context, '비밀번호 조건을 모두 충족해 주세요.');
                },
              ),
              const SizedBox(height: 16),
              TextFormField(
                key: const ValueKey('email-signup-confirm-password'),
                controller: _confirmation,
                focusNode: _confirmationFocus,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                enabled: !_busy,
                obscureText: _obscureConfirmation,
                autofillHints: kIsWeb
                    ? null
                    : const [AutofillHints.newPassword],
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => unawaited(_submit()),
                decoration: InputDecoration(
                  labelText: AppCopy.text(context, '비밀번호 확인'),
                  suffixIcon: IconButton(
                    tooltip: AppCopy.text(
                      context,
                      _obscureConfirmation ? '비밀번호 확인 표시' : '비밀번호 확인 숨기기',
                    ),
                    onPressed: _busy
                        ? null
                        : () => setState(
                            () => _obscureConfirmation = !_obscureConfirmation,
                          ),
                    icon: Icon(
                      _obscureConfirmation
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                  ),
                ),
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return AppCopy.text(context, '비밀번호를 한 번 더 입력해 주세요.');
                  }
                  if (value != _password.text) {
                    return AppCopy.text(context, '비밀번호가 일치하지 않아요.');
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              UiText(
                widget.repository.verificationMethod ==
                        EmailVerificationMethod.link
                    ? '입력한 주소로 인증 메일을 보내요.\n메일의 인증 링크를 눌러 가입을 완료해 주세요.'
                    : '입력한 주소로 인증 메일을 보내요.\n메일에 적힌 인증번호를 다음 화면에서 입력해 주세요.',
                style: TextStyle(color: _muted, height: 1.6),
              ),
            ],
            _ErrorNotice(message: _error),
            const SizedBox(height: 24),
            _SubmitButton(
              buttonKey: const ValueKey('email-signup-submit'),
              label: _pending ? '인증 메일 다시 보내기' : '인증 메일 보내기',
              busyLabel: '인증 메일 보내는 중',
              busy: _busy,
              onPressed: _pending || _availability.canSubmit ? _submit : null,
            ),
            const SizedBox(height: 16),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => Navigator.of(context).pushReplacement(
                      emailAuthRoute(
                        builder: (_) => EmailLoginPage(
                          repository: widget.repository,
                          onAuthenticated: widget.onAuthenticated,
                          emailAvailabilityChecker: widget.availabilityChecker,
                        ),
                      ),
                    ),
              child: const UiText('이미 계정이 있나요? 이메일로 로그인'),
            ),
          ],
        ),
      ),
    ),
  );
}

class EmailVerificationPage extends StatefulWidget {
  const EmailVerificationPage({
    super.key,
    required this.repository,
    required this.email,
    required this.onAuthenticated,
    this.pendingPassword,
    this.mailSentAt,
    this.recovering = false,
    this.now,
    this.emailAvailabilityChecker =
        const UnconfiguredEmailAvailabilityChecker(),
  });

  final EmailAuthRepository repository;
  final EmailAvailabilityChecker emailAvailabilityChecker;
  final String email;
  final String? pendingPassword;
  final DateTime? mailSentAt;
  final bool recovering;

  @visibleForTesting
  final DateTime Function()? now;
  final ValueChanged<AppSession> onAuthenticated;

  @override
  State<EmailVerificationPage> createState() => _EmailVerificationPageState();
}

class _EmailVerificationPageState extends State<EmailVerificationPage>
    with WidgetsBindingObserver {
  static const _mailLifetime = Duration(minutes: 10);
  static const _resendDelay = Duration(minutes: 1);
  final _formKey = GlobalKey<FormState>();
  final _token = TextEditingController();
  Timer? _ticker;
  DateTime? _mailSentAt;
  bool _busy = false;
  bool _resending = false;
  String? _error;
  String? _notice;
  String? _pendingPassword;

  bool get _usesLink =>
      widget.repository.verificationMethod == EmailVerificationMethod.link;

  DateTime _now() => widget.now?.call() ?? DateTime.now();

  int _secondsLeft(Duration duration) {
    final sentAt = _mailSentAt;
    if (sentAt == null) return 0;
    final remaining = sentAt.add(duration).difference(_now());
    return ((remaining.inMicroseconds + Duration.microsecondsPerSecond - 1) ~/
            Duration.microsecondsPerSecond)
        .clamp(0, duration.inSeconds);
  }

  bool get _expired => _mailSentAt != null && _secondsLeft(_mailLifetime) == 0;

  @override
  void initState() {
    super.initState();
    _pendingPassword = widget.pendingPassword;
    WidgetsBinding.instance.addObserver(this);
    if (widget.mailSentAt case final sentAt?) _trackMail(sentAt);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    _pendingPassword = null;
    _token.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) setState(() {});
  }

  void _trackMail(DateTime sentAt) {
    _ticker?.cancel();
    _mailSentAt = sentAt;
    if (!_expired) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (timer) {
        setState(() {});
        if (_expired) timer.cancel();
      });
    }
  }

  Future<void> _verify() async {
    if (_busy || _resending) return;
    if (_usesLink && _pendingPassword == null) {
      _openEmailLogin();
      return;
    }
    if (!_usesLink && (_expired || !_formKey.currentState!.validate())) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      final session = _usesLink
          ? await widget.repository.signInWithEmail(
              email: widget.email,
              password: _pendingPassword!,
            )
          : await widget.repository.verifyEmail(
              email: widget.email,
              token: _token.text.trim(),
            );
      if (!mounted) return;
      _ticker?.cancel();
      _token.clear();
      final password = _pendingPassword;
      _pendingPassword = null;
      if (session.isValid) {
        if (kIsWeb && !widget.recovering && password != null) {
          offerSignupPassword(widget.email, password);
        }
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: UiText('이메일 인증이 완료됐어요.')));
      }
      widget.onAuthenticated(session);
    } catch (error) {
      if (mounted) setState(() => _error = _errorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resend() async {
    if (_secondsLeft(_resendDelay) > 0 || _busy || _resending) return;
    setState(() {
      _resending = true;
      _error = null;
      _notice = null;
    });
    try {
      await widget.repository.resendVerificationEmail(email: widget.email);
      if (!mounted) return;
      setState(() {
        _notice = _usesLink
            ? '인증 메일을 다시 보냈어요. 최근 메일의 인증 링크를 눌러 주세요.'
            : '인증 메일을 다시 보냈어요. 최근 메일의 인증번호를 입력해 주세요.';
        _token.clear();
        _trackMail(_now());
      });
    } catch (error) {
      if (mounted) setState(() => _error = _errorMessage(error));
    } finally {
      if (mounted) setState(() => _resending = false);
    }
  }

  void _openEmailLogin() {
    _pendingPassword = null;
    unawaited(
      Navigator.of(context).pushReplacement(
        emailAuthRoute(
          builder: (_) => EmailLoginPage(
            repository: widget.repository,
            onAuthenticated: widget.onAuthenticated,
            emailAvailabilityChecker: widget.emailAvailabilityChecker,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final seconds = _secondsLeft(_mailLifetime);
    final cooldown = _secondsLeft(_resendDelay);
    final expired = _expired;
    final needsMail = _mailSentAt == null || expired;
    final time =
        '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
    final resendLabel = _resending
        ? '인증 메일 보내는 중'
        : cooldown > 0
        ? '인증 메일 다시 보내기 · {seconds}초 후'
        : '인증 메일 다시 보내기';
    const resendKey = ValueKey('email-verification-resend');
    final resendAction = cooldown > 0 || _busy || _resending ? null : _resend;
    final resend = needsMail
        ? FilledButton.tonalIcon(
            key: resendKey,
            onPressed: resendAction,
            icon: const Icon(Icons.outgoing_mail),
            label: UiText(resendLabel),
          )
        : TextButton(
            key: resendKey,
            onPressed: resendAction,
            child: UiText(resendLabel, values: {'seconds': cooldown}),
          );

    return _AuthPage(
      title: '이메일 인증',
      subtitle: needsMail
          ? '받은 메일을 확인하거나 인증 메일을 다시 보내 주세요.'
          : _usesLink
          ? '메일의 인증 링크를 눌러 주세요.'
          : '메일을 확인하고 인증번호를 입력해 주세요.',
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _ConfigurationNotice(configured: widget.repository.isConfigured),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: const Color(0xFFE8EEDC),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.mark_email_unread_outlined, size: 30),
                  const SizedBox(height: 14),
                  UiText(
                    expired
                        ? '인증 시간이 끝났어요'
                        : _mailSentAt == null
                        ? '이메일 인증을 먼저 완료해 주세요.'
                        : '인증 메일을 보냈어요',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  SelectableText(
                    widget.email,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  if (_mailSentAt != null) ...[
                    const SizedBox(height: 12),
                    if (expired)
                      const UiText('계속하려면 새 인증 메일을 보내 주세요.')
                    else ...[
                      UiText(
                        '인증 남은 시간 {time}',
                        key: const ValueKey('email-verification-time'),
                        values: {'time': time},
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 8),
                      ExcludeSemantics(
                        child: LinearProgressIndicator(
                          value: seconds / _mailLifetime.inSeconds,
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
            const SizedBox(height: 24),
            if (needsMail) ...[resend, const SizedBox(height: 12)],
            if (_usesLink)
              UiText(
                expired
                    ? '이미 인증 링크를 열어 인증했다면 아래 버튼으로 계속할 수 있어요.'
                    : '메일에서 인증을 마친 뒤 이 화면으로 돌아와 아래 버튼을 눌러 주세요.',
                style: const TextStyle(
                  color: AppTheme.seedColor,
                  fontWeight: FontWeight.w600,
                  height: 1.7,
                ),
              )
            else
              TextFormField(
                key: const ValueKey('email-verification-token'),
                controller: _token,
                enabled: !_busy && !_resending && !expired,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.oneTimeCode],
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                maxLength: 8,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: AppCopy.text(context, '8자리 인증번호'),
                  hintText: AppCopy.text(context, '메일에 적힌 숫자 8자리'),
                  counterText: '',
                ),
                validator: (value) => RegExp(r'^\d{8}$').hasMatch(value ?? '')
                    ? null
                    : AppCopy.text(context, '인증번호 8자리를 입력해 주세요.'),
                onFieldSubmitted: (_) => unawaited(_verify()),
              ),
            const SizedBox(height: 16),
            const UiText(
              '인증을 마치면 가입이 완료되고 자동으로 로그인돼요.\n메일이 보이지 않으면 스팸함도 확인해 주세요.',
              style: TextStyle(color: _muted, height: 1.7),
            ),
            _ErrorNotice(message: _error),
            if (_notice != null)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Semantics(
                  liveRegion: true,
                  child: UiText(
                    _notice!,
                    style: const TextStyle(
                      color: AppTheme.seedColor,
                      height: 1.6,
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 24),
            _SubmitButton(
              buttonKey: const ValueKey('email-verification-submit'),
              label: _usesLink
                  ? _pendingPassword == null
                        ? '이메일로 로그인'
                        : '인증했어요 · 계속하기'
                  : '인증하고 시작하기',
              busyLabel: '인증 확인 중',
              busy: _busy,
              onPressed: _resending || (!_usesLink && expired) ? null : _verify,
            ),
            const SizedBox(height: 12),
            if (!needsMail) resend,
            TextButton(
              onPressed: _busy || _resending
                  ? null
                  : widget.recovering
                  ? () => Navigator.of(context).pop()
                  : () => Navigator.of(context).pushReplacement(
                      emailAuthRoute(
                        builder: (_) => EmailSignUpPage(
                          repository: widget.repository,
                          initialEmail: widget.email,
                          initialPassword: _pendingPassword ?? '',
                          onAuthenticated: widget.onAuthenticated,
                          availabilityChecker: widget.emailAvailabilityChecker,
                        ),
                      ),
                    ),
              child: UiText(widget.recovering ? '로그인 화면으로' : '이메일 주소 수정'),
            ),
          ],
        ),
      ),
    );
  }
}

class _AuthPage extends StatelessWidget {
  const _AuthPage({
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final gutter = pageGutter(MediaQuery.sizeOf(context).width, wide: 24);
    return Scaffold(
      appBar: AppBar(
        title: const UiText('아멘모아'),
        actions: const [ThemeToggleButton()],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(gutter, 20, gutter, 32),
              children: [
                const Align(
                  alignment: Alignment.centerLeft,
                  child: BrandLogo(size: 56),
                ),
                const SizedBox(height: 24),
                UiText(
                  title,
                  style: const TextStyle(
                    fontSize: 27,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.seedColor,
                  ),
                ),
                const SizedBox(height: 10),
                UiText(
                  subtitle,
                  style: const TextStyle(color: _muted, height: 1.6),
                ),
                const SizedBox(height: 28),
                child,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ConfigurationNotice extends StatelessWidget {
  const _ConfigurationNotice({required this.configured});

  final bool configured;

  @override
  Widget build(BuildContext context) => configured
      ? const SizedBox.shrink()
      : Container(
          margin: const EdgeInsets.only(bottom: 20),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFFF3EBDD),
            borderRadius: BorderRadius.circular(16),
          ),
          child: const UiText(
            '이메일 인증 서비스 연결이 필요해요.\n연결 전에는 인증 메일 전송과 로그인을 완료할 수 없어요.',
            style: TextStyle(height: 1.6),
          ),
        );
}

class _ErrorNotice extends StatelessWidget {
  const _ErrorNotice({required this.message});

  final String? message;

  @override
  Widget build(BuildContext context) => message == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Semantics(
            liveRegion: true,
            child: UiErrorText(
              message!,
              style: const TextStyle(color: Color(0xFF9B342F), height: 1.6),
            ),
          ),
        );
}

class _SubmitButton extends StatelessWidget {
  const _SubmitButton({
    required this.buttonKey,
    required this.label,
    required this.busyLabel,
    required this.busy,
    required this.onPressed,
  });

  final Key buttonKey;
  final String label;
  final String busyLabel;
  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => FilledButton(
    key: buttonKey,
    onPressed: busy ? null : onPressed,
    style: FilledButton.styleFrom(minimumSize: const Size(double.infinity, 52)),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (busy) ...[
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Colors.white,
            ),
          ),
          const SizedBox(width: 10),
        ],
        Flexible(child: UiText(busy ? busyLabel : label)),
      ],
    ),
  );
}
