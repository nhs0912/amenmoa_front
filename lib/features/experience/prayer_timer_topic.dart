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
      final compact = constraints.maxHeight < 170;
      final titleStyle = DefaultTextStyle.of(context).style.copyWith(
        color: const Color(0xFFF6FAEC),
        fontSize: compact ? 18 : 22,
        fontWeight: FontWeight.w700,
        height: 1.25,
      );
      const bodyStyle = TextStyle(
        color: Color(0xFFD1DED5),
        fontSize: 14,
        height: 1.38,
      );
      const horizontalInset = 14.0;
      final verticalInset = compact ? 8.0 : 12.0;
      final scaler = MediaQuery.textScalerOf(context);
      final titleLineHeight = scaler.scale(titleStyle.fontSize!) * 1.25;
      final actionHeight = scaler.scale(13) * 1.3 + 8;
      final maxWidth = max(1.0, constraints.maxWidth - 2 * horizontalInset);
      final availableTitleLines =
          ((constraints.maxHeight - 2 * verticalInset - actionHeight) /
                  titleLineHeight)
              .floor();
      final titleLines = max(1, min(availableTitleLines, compact ? 2 : 3));
      final painter = TextPainter(
        textDirection: Directionality.of(context),
        textScaler: scaler,
        locale: Localizations.maybeLocaleOf(context),
        maxLines: 1,
      );
      // Keep Korean words together when they fit on a fresh line.
      final lines = <String>[];
      var line = '';
      for (final word in title.trim().split(RegExp(r'\s+'))) {
        final next = line.isEmpty ? word : '$line $word';
        painter.text = TextSpan(text: next, style: titleStyle);
        painter.layout(maxWidth: maxWidth);
        if (line.isNotEmpty && painter.didExceedMaxLines) {
          lines.add(line);
          line = word;
        } else {
          line = next;
        }
      }
      lines.add(line);
      final wrappedTitle = lines.join('\n');
      painter
        ..maxLines = titleLines
        ..text = TextSpan(text: wrappedTitle, style: titleStyle)
        ..layout(maxWidth: maxWidth);
      final canRead = body.isNotEmpty || painter.didExceedMaxLines;
      final remaining =
          constraints.maxHeight -
          2 * verticalInset -
          painter.height -
          (canRead ? actionHeight : 0);
      painter.dispose();
      final previewLines = min(
        4,
        ((remaining - 5) / (scaler.scale(14) * 1.38)).floor(),
      );
      final border = RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Color(0xFF426756)),
      );

      return Material(
        color: const Color(0xFF214D40),
        shape: border,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: canRead ? onRead : null,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: horizontalInset,
              vertical: verticalInset,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Flexible(
                  child: Semantics(
                    header: true,
                    child: Text(
                      wrappedTitle,
                      semanticsLabel: title,
                      style: titleStyle,
                      maxLines: titleLines,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                if (body.isNotEmpty && previewLines > 0) ...[
                  const SizedBox(height: 5),
                  Text(
                    body,
                    style: bodyStyle,
                    maxLines: previewLines,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                if (canRead)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            UiText(
                              '전체 보기',
                              style: TextStyle(
                                color: Color(0xFFD9E8AF),
                                fontSize: 13,
                                height: 1.3,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            SizedBox(width: 3),
                            Icon(
                              Icons.chevron_right,
                              size: 16,
                              color: Color(0xFFD9E8AF),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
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
