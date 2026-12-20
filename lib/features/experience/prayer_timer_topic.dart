import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../app/localization/app_language.dart';
import 'prayer_timer.dart';

class PrayerTimerTopic extends StatelessWidget {
  const PrayerTimerTopic({
    super.key,
    required this.title,
    required this.body,
    required this.onRead,
    this.titleScale = 1,
    this.bodyScale = 1,
  });

  final String title;
  final String body;
  final VoidCallback onRead;
  final double titleScale;
  final double bodyScale;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final compact = constraints.maxHeight < 170;
      final titleFontSize = (compact ? 18.0 : 22.0) * titleScale;
      final bodyFontSize = 14.0 * bodyScale;
      final titleStyle = DefaultTextStyle.of(context).style.copyWith(
        color: const Color(0xFFF6FAEC),
        fontSize: titleFontSize,
        fontWeight: FontWeight.w700,
        height: 1.25,
      );
      final bodyStyle = DefaultTextStyle.of(context).style.copyWith(
        color: const Color(0xFFD1DED5),
        fontSize: bodyFontSize,
        fontWeight: FontWeight.w400,
        height: 1.38,
      );
      const horizontalInset = 14.0;
      final verticalInset = compact ? 8.0 : 12.0;
      final scaler = MediaQuery.textScalerOf(context);
      final titleLineHeight = scaler.scale(titleFontSize) * 1.25;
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
      final titleHeight = painter.height;
      final canRead = body.isNotEmpty || painter.didExceedMaxLines;
      painter
        ..maxLines = 1
        ..text = TextSpan(text: '가', style: bodyStyle)
        ..layout(maxWidth: maxWidth);
      final bodyLineHeight = max(
        scaler.scale(bodyFontSize) * 1.38,
        painter.height,
      );
      painter.dispose();
      final remaining =
          constraints.maxHeight -
          2 * verticalInset -
          titleHeight -
          (canRead ? actionHeight : 0);
      final previewLines = min(4, ((remaining - 5) / bodyLineHeight).floor());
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
    this.titleScale = 1,
    this.bodyScale = 1,
  });

  final String title;
  final String body;
  final double titleScale;
  final double bodyScale;

  @override
  State<PrayerTimerTopicReader> createState() => _PrayerTimerTopicReaderState();
}

class _PrayerTimerTopicReaderState extends State<PrayerTimerTopicReader> {
  int _page = 0;

  TextSpan _buildPageSpan({
    required String text,
    required int titleLength,
    required int start,
    required int end,
    required TextStyle titleStyle,
    required TextStyle bodyStyle,
  }) {
    var sliceStart = start;
    if (sliceStart > 0) {
      while (sliceStart < end && text[sliceStart] == '\n') {
        sliceStart++;
      }
    }
    var sliceEnd = end;
    while (sliceEnd > sliceStart &&
        RegExp(r'\s').hasMatch(text[sliceEnd - 1])) {
      sliceEnd--;
    }
    if (sliceStart >= sliceEnd) {
      return TextSpan(text: '', style: bodyStyle);
    }
    if (sliceEnd <= titleLength) {
      return TextSpan(
        text: text.substring(sliceStart, sliceEnd),
        style: titleStyle,
      );
    }
    if (sliceStart >= titleLength) {
      return TextSpan(
        text: text.substring(sliceStart, sliceEnd),
        style: bodyStyle,
      );
    }
    return TextSpan(
      children: [
        TextSpan(
          text: text.substring(sliceStart, titleLength),
          style: titleStyle,
        ),
        TextSpan(text: text.substring(titleLength, sliceEnd), style: bodyStyle),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final baseStyle = DefaultTextStyle.of(context).style;
    final titleStyle = baseStyle.copyWith(
      color: const Color(0xFFF6FAEC),
      fontSize: 20 * widget.titleScale,
      fontWeight: FontWeight.w700,
      height: 1.35,
    );
    final bodyStyle = baseStyle.copyWith(
      color: const Color(0xFFE6F0E9),
      fontSize: 17 * widget.bodyScale,
      fontWeight: FontWeight.w400,
      height: 1.45,
    );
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
          final fullSpan = widget.body.isEmpty
              ? TextSpan(text: widget.title, style: titleStyle)
              : TextSpan(
                  children: [
                    TextSpan(text: widget.title, style: titleStyle),
                    TextSpan(text: '\n\n${widget.body}', style: bodyStyle),
                  ],
                );
          // Lay out with the same style and width used to render each page.
          final painter = TextPainter(
            text: fullSpan,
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
                child: Text.rich(
                  _buildPageSpan(
                    text: text,
                    titleLength: widget.title.length,
                    start: starts[page],
                    end: end,
                    titleStyle: titleStyle,
                    bodyStyle: bodyStyle,
                  ),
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

class PrayerTimerTextSizeSheet extends StatelessWidget {
  const PrayerTimerTextSizeSheet({
    super.key,
    required this.titleScale,
    required this.bodyScale,
    required this.onTitleScaleChanged,
    required this.onBodyScaleChanged,
    required this.onReset,
    required this.onClose,
  });

  final double titleScale;
  final double bodyScale;
  final ValueChanged<double> onTitleScaleChanged;
  final ValueChanged<double> onBodyScaleChanged;
  final VoidCallback onReset;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final normalizedTitle = normalizePrayerTimerTextScale(titleScale);
    final normalizedBody = normalizePrayerTimerTextScale(bodyScale);
    final isCustomized =
        normalizedTitle != defaultPrayerTimerTextScale ||
        normalizedBody != defaultPrayerTimerTextScale;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFF527763),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  const Expanded(
                    child: UiText(
                      '기도 글씨 크기',
                      style: TextStyle(
                        color: Color(0xFFF6FAEC),
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (isCustomized)
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: const Color(0xFFD9E8AF),
                      ),
                      onPressed: onReset,
                      child: const UiText('기본값'),
                    ),
                  IconButton(
                    tooltip: AppCopy.text(context, '닫기'),
                    color: const Color(0xFFF6FAEC),
                    onPressed: onClose,
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _TextScaleRow(
                label: '기도 제목',
                decreaseTooltip: '기도 제목 작게',
                increaseTooltip: '기도 제목 크게',
                scale: normalizedTitle,
                onChanged: onTitleScaleChanged,
              ),
              const SizedBox(height: 12),
              _TextScaleRow(
                label: '기도 내용',
                decreaseTooltip: '기도 내용 작게',
                increaseTooltip: '기도 내용 크게',
                scale: normalizedBody,
                onChanged: onBodyScaleChanged,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TextScaleRow extends StatelessWidget {
  const _TextScaleRow({
    required this.label,
    required this.decreaseTooltip,
    required this.increaseTooltip,
    required this.scale,
    required this.onChanged,
  });

  final String label;
  final String decreaseTooltip;
  final String increaseTooltip;
  final double scale;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final index = prayerTimerTextScales.indexOf(scale);
    final currentIndex = index < 0 ? 1 : index;
    final buttonStyle = IconButton.styleFrom(
      foregroundColor: const Color(0xFFF6FAEC),
      disabledForegroundColor: Colors.white38,
      backgroundColor: const Color(0xFF214D40),
      disabledBackgroundColor: const Color(0xFF1D4539),
      side: const BorderSide(color: Color(0xFF527763)),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      minimumSize: const Size(44, 40),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: UiText(
                label,
                style: const TextStyle(
                  color: Color(0xFFF6FAEC),
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text(
              '${(scale * 100).round()}%',
              style: const TextStyle(
                color: Color(0xFFD9E8AF),
                fontSize: 14,
                fontWeight: FontWeight.w700,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            IconButton(
              style: buttonStyle,
              tooltip: AppCopy.text(context, decreaseTooltip),
              onPressed: currentIndex > 0
                  ? () => onChanged(prayerTimerTextScales[currentIndex - 1])
                  : null,
              icon: const Icon(Icons.remove_circle_outline, size: 20),
            ),
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  activeTrackColor: const Color(0xFFD9E8AF),
                  inactiveTrackColor: const Color(0xFF426756),
                  thumbColor: const Color(0xFFF6FAEC),
                  overlayColor: const Color(0x33D9E8AF),
                  activeTickMarkColor: const Color(0xFF1A4337),
                  inactiveTickMarkColor: const Color(0xFF6B8E7B),
                ),
                child: Slider(
                  value: currentIndex.toDouble(),
                  min: 0,
                  max: (prayerTimerTextScales.length - 1).toDouble(),
                  divisions: prayerTimerTextScales.length - 1,
                  semanticFormatterCallback: (value) =>
                      '${(prayerTimerTextScales[value.round()] * 100).round()}%',
                  onChanged: (value) =>
                      onChanged(prayerTimerTextScales[value.round()]),
                ),
              ),
            ),
            IconButton(
              style: buttonStyle,
              tooltip: AppCopy.text(context, increaseTooltip),
              onPressed: currentIndex < prayerTimerTextScales.length - 1
                  ? () => onChanged(prayerTimerTextScales[currentIndex + 1])
                  : null,
              icon: const Icon(Icons.add, size: 20),
            ),
          ],
        ),
      ],
    );
  }
}
