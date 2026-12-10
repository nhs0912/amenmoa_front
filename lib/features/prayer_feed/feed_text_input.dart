import 'package:flutter/material.dart';

import '../../app/localization/app_language.dart';

final _mention = RegExp(
  r'(?:^|[^\p{L}\p{M}\p{N}_.@-])(@[\p{L}\p{M}\p{N}_.-]+)',
  unicode: true,
);

List<TextSpan> mentionSpans(String text) {
  final spans = <TextSpan>[];
  var offset = 0;
  for (final match in _mention.allMatches(text)) {
    final mention = match.group(1)!;
    final start = match.end - mention.length;
    if (offset < start) {
      spans.add(TextSpan(text: text.substring(offset, start)));
    }
    spans.add(
      TextSpan(
        text: mention,
        style: const TextStyle(fontWeight: FontWeight.w800),
      ),
    );
    offset = match.end;
  }
  if (offset < text.length) spans.add(TextSpan(text: text.substring(offset)));
  return spans;
}

TextSpan replyMention(BuildContext context, String copy, String userName) {
  final parts = AppCopy.text(context, copy).split('{mention}');
  return TextSpan(
    children: [
      TextSpan(text: parts.first),
      TextSpan(
        text: '@$userName',
        style: const TextStyle(fontWeight: FontWeight.w800),
      ),
      TextSpan(text: parts.last),
    ],
  );
}

class MentionEditingController extends TextEditingController {
  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) =>
      withComposing &&
          value.isComposingRangeValid &&
          !value.composing.isCollapsed
      ? super.buildTextSpan(
          context: context,
          style: style,
          withComposing: withComposing,
        )
      : TextSpan(style: style, children: mentionSpans(text));
}

void insertFeedText(
  TextEditingController controller,
  FocusNode focusNode,
  String text,
) {
  final value = controller.value;
  final selection = value.selection;
  final start = selection.isValid ? selection.start : value.text.length;
  final end = selection.isValid ? selection.end : value.text.length;
  controller.value = TextEditingValue(
    text: value.text.replaceRange(start, end, text),
    selection: TextSelection.collapsed(offset: start + text.length),
  );
  focusNode.requestFocus();
}

class FeedEmojiButton extends StatelessWidget {
  const FeedEmojiButton({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.enabled,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool enabled;

  static const _emojis = [
    '🙏',
    '❤️',
    '🙌',
    '🕊️',
    '✨',
    '😊',
    '🥹',
    '😢',
    '💛',
    '🌿',
    '🤍',
    '💪',
  ];

  Future<void> _pick(BuildContext context) async {
    final emoji = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Wrap(
            alignment: WrapAlignment.center,
            children: [
              for (final emoji in _emojis)
                TextButton(
                  onPressed: () => Navigator.pop(context, emoji),
                  child: Text(emoji, style: const TextStyle(fontSize: 26)),
                ),
            ],
          ),
        ),
      ),
    );
    if (emoji == null || !context.mounted) return;
    insertFeedText(controller, focusNode, emoji);
  }

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: AppCopy.text(context, '이모지 추가'),
    onPressed: enabled ? () => _pick(context) : null,
    icon: const Icon(Icons.sentiment_satisfied_alt),
  );
}
