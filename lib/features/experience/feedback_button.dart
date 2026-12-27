import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/localization/app_language.dart';

class FeedbackButton extends StatelessWidget {
  const FeedbackButton({super.key});

  @override
  Widget build(BuildContext context) => FilledButton.tonalIcon(
    icon: const Icon(Icons.feedback_outlined, size: 20),
    label: const UiText('의견 보내기'),
    onPressed: () => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 540),
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                AppCopy.text(context, '의견 보내기'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              const UiText('불편했던 점이나 바라는 기능을 알려 주세요.'),
              const SizedBox(height: 16),
              const _Contact(
                Icons.mail_outline,
                '이메일',
                'nhs545@hanafos.com',
                'mailto:nhs545@hanafos.com',
              ),
              const Divider(),
              const _Contact(
                Icons.camera_alt_outlined,
                'Instagram',
                '@amenmoa_153',
                'https://www.instagram.com/amenmoa_153/',
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _Contact extends StatefulWidget {
  const _Contact(this.icon, this.label, this.address, this.link);
  final IconData icon;
  final String label, address, link;

  @override
  State<_Contact> createState() => _ContactState();
}

class _ContactState extends State<_Contact> {
  String? status;

  Future<void> _act({required bool copy}) async {
    String? message;
    try {
      if (copy) {
        await Clipboard.setData(ClipboardData(text: widget.address));
        message = '복사했어요.';
      } else if (!await launchUrl(
        Uri.parse(widget.link),
        mode: LaunchMode.externalApplication,
      )) {
        message = '주소를 복사해 직접 열어 주세요.';
      }
    } catch (_) {
      message = copy ? '복사하지 못했어요.' : '주소를 복사해 직접 열어 주세요.';
    }
    if (mounted) setState(() => status = message);
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Row(
        children: [
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => _act(copy: false),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          widget.icon,
                          size: 20,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            widget.label == 'Instagram'
                                ? widget.label
                                : AppCopy.text(context, widget.label),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Icon(Icons.open_in_new, size: 14),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(widget.address),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: AppCopy.text(context, '복사'),
            icon: const Icon(Icons.copy_outlined, size: 20),
            onPressed: () => _act(copy: true),
          ),
        ],
      ),
      if (status case final message?)
        Semantics(liveRegion: true, child: UiText(message)),
    ],
  );
}
