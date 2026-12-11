import 'dart:math';

import 'package:flutter/material.dart';

import '../../app/localization/app_language.dart';

class PrayerTimerTopic extends StatelessWidget {
  const PrayerTimerTopic({
    super.key,
    required this.title,
    required this.body,
    required this.onRead,
  });

  final String title;
  final String body;
  final VoidCallback onRead;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final compact = constraints.maxHeight < 182;
      final titleStyle = DefaultTextStyle.of(context).style.copyWith(
        color: const Color(0xFFF6FAEC),
        fontSize: compact ? 18 : 23,
        fontWeight: FontWeight.w700,
        height: 1.22,
      );
      const bodyStyle = TextStyle(
        color: Color(0xFFD1DED5),
        fontSize: 14,
        height: 1.38,
      );
      final scaler = MediaQuery.textScalerOf(context);
      final titleLines =
          constraints.maxHeight <
              max(84.0, scaler.scale(compact ? 18 : 23) * 2.44 + 20)
          ? 1
          : 2;
      const inset = 14.0;
      const readButtonWidth = 78.0;
      final direction = Directionality.of(context);
      final titlePainter =
          TextPainter(
            text: TextSpan(text: title, style: titleStyle),
            textDirection: direction,
            textScaler: scaler,
            maxLines: titleLines,
          )..layout(
            maxWidth: max(
              1.0,
              constraints.maxWidth - 2 * inset - readButtonWidth,
            ),
          );
      final canRead = body.isNotEmpty || titlePainter.didExceedMaxLines;
      final titleHeight = titlePainter.height;
      titlePainter.dispose();
      final remaining =
          constraints.maxHeight - 2 * inset - max(48.0, titleHeight);
      final previewLines = min(
        4,
        ((remaining - 6) / (scaler.scale(14) * 1.38)).floor(),
      );

      return DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xFF214D40),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFF426756)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: inset, vertical: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        title,
                        style: titleStyle,
                        maxLines: titleLines,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  if (canRead)
                    SizedBox(
                      width: readButtonWidth,
                      child: TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xFFD9E8AF),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        onPressed: onRead,
                        child: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: UiText('전체 보기'),
                        ),
                      ),
                    ),
                ],
              ),
              if (body.isNotEmpty && previewLines > 0) ...[
                const SizedBox(height: 6),
                Text(
                  body,
                  style: bodyStyle,
                  maxLines: previewLines,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}

class PrayerTimerTopicReader extends StatefulWidget {
  const PrayerTimerTopicReader({
    super.key,
    required this.title,
    required this.body,
  });

  final String title;
  final String body;

  @override
  State<PrayerTimerTopicReader> createState() => _PrayerTimerTopicReaderState();
}

class _PrayerTimerTopicReaderState extends State<PrayerTimerTopicReader> {
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style
        .copyWith(color: const Color(0xFFF6FAEC), fontSize: 17, height: 1.45);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final locale = Localizations.maybeLocaleOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final text = widget.body.isEmpty
              ? widget.title
              : '${widget.title}\n\n${widget.body}';
          // Lay out with the same style and width used to render each page.
          final painter = TextPainter(
            text: TextSpan(text: text, style: style),
            textDirection: direction,
            textScaler: scaler,
            locale: locale,
          )..layout(maxWidth: constraints.maxWidth);
          final lines = painter.computeLineMetrics();
          final pageHeight = max(1.0, constraints.maxHeight - 54);
          final starts = [0];
          var pageTop = 0.0;
          for (final line in lines) {
            final top = line.baseline - line.ascent;
            if (top > pageTop &&
                line.baseline + line.descent - pageTop > pageHeight) {
              final position = painter.getPositionForOffset(
                Offset(
                  line.left + line.width / 2,
                  line.baseline - line.ascent / 2,
                ),
              );
              final start = painter.getLineBoundary(position).start;
              if (start > starts.last && start < text.length) {
                starts.add(start);
                pageTop = top;
              }
            }
          }
          painter.dispose();
          final page = min(_page, starts.length - 1);
          final end = page + 1 < starts.length ? starts[page + 1] : text.length;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Text(
                  text.substring(starts[page], end).trimRight(),
                  style: style,
                ),
              ),
              if (starts.length > 1)
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      color: Colors.white,
                      disabledColor: Colors.white38,
                      tooltip: AppCopy.text(context, '이전 페이지'),
                      onPressed: page == 0
                          ? null
                          : () => setState(() => _page = page - 1),
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Text(
                      '${page + 1} / ${starts.length}',
                      style: const TextStyle(color: Colors.white70),
                    ),
                    IconButton(
                      color: Colors.white,
                      disabledColor: Colors.white38,
                      tooltip: AppCopy.text(context, '다음 페이지'),
                      onPressed: page + 1 == starts.length
                          ? null
                          : () => setState(() => _page = page + 1),
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }
}
