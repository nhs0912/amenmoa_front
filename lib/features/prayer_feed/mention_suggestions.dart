import 'feed_presentation.dart';

import 'package:material_ui/material_ui.dart';

import '../../app/localization/app_language.dart';
import 'prayer_feed.dart';

class MentionSuggestions extends StatefulWidget {
  const MentionSuggestions({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.repository,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final PrayerFeedRepository repository;

  @override
  State<MentionSuggestions> createState() => _MentionSuggestionsState();
}

class _MentionSuggestionsState extends State<MentionSuggestions> {
  static final _mention = RegExp(r'(?:^|[\s,(])@([^@\s,]*)$');
  Future<List<FollowedPerson>>? _following;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.controller, widget.focusNode]),
    builder: (context, _) {
      final value = widget.controller.value;
      final end = value.selection.extentOffset;
      if (!widget.focusNode.hasFocus ||
          !value.selection.isCollapsed ||
          end < 0 ||
          end > value.text.length) {
        return const SizedBox.shrink();
      }
      final match = _mention.firstMatch(value.text.substring(0, end));
      if (match == null) return const SizedBox.shrink();
      final term = match.group(1)!.toLowerCase();
      return FutureBuilder<List<FollowedPerson>>(
        future: _following ??= widget.repository.loadFollowing(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return TextButton(
              onPressed: () => setState(() => _following = null),
              child: const UiText('팔로잉 다시 불러오기'),
            );
          }
          final following = snapshot.data;
          if (following == null) return const LinearProgressIndicator();
          final results = following
              .where((person) => person.nickname.toLowerCase().contains(term))
              .take(4)
              .toList();
          if (results.isEmpty) return const UiText('일치하는 팔로잉이 없어요.');
          return Wrap(
            spacing: 6,
            children: [
              for (final person in results)
                ActionChip(
                  avatar: FeedAvatar(
                    repository: widget.repository,
                    memberId: person.id,
                    version: person.avatarVersion,
                    size: 24,
                  ),
                  label: Text('@${person.nickname}'),
                  onPressed: () {
                    final mention = '@${person.nickname} ';
                    final start = end - match.group(1)!.length - 1;
                    widget.controller.value = TextEditingValue(
                      text: value.text.replaceRange(start, end, mention),
                      selection: TextSelection.collapsed(
                        offset: start + mention.length,
                      ),
                    );
                    widget.focusNode.requestFocus();
                  },
                ),
            ],
          );
        },
      );
    },
  );
}
