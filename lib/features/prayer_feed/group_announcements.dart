import 'package:material_ui/material_ui.dart';

import '../../app/localization/app_language.dart';
import '../experience/experience.dart';
import '../prayer_topics/data/prayer_topic_repository.dart';
import 'feed_presentation.dart';
import 'prayer_feed.dart';

class GroupAnnouncements extends StatefulWidget {
  const GroupAnnouncements({
    super.key,
    required this.repository,
    required this.group,
  });
  final PrayerFeedRepository repository;
  final FeedGroup group;

  @override
  State<GroupAnnouncements> createState() => _GroupAnnouncementsState();
}

class _GroupAnnouncementsState extends State<GroupAnnouncements> {
  late Future<List<GroupAnnouncement>> _announcements = _load();
  Future<List<GroupAnnouncement>> _load() =>
      widget.repository.loadAnnouncements(widget.group.id);

  Future<void> _write() async {
    final body = await textDialog(context, '공지사항 쓰기', '공지 내용');
    if (!mounted || body == null) return;
    try {
      await widget.repository.postAnnouncement(
        widget.group.id,
        newFeedRequestId(),
        body,
      );
      if (mounted) setState(() => _announcements = _load());
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: UiErrorText(
              error is PrayerTopicFailure ? error.message : '공지를 저장하지 못했어요.',
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Paper(
    color: sage,
    child: FutureBuilder<List<GroupAnnouncement>>(
      future: _announcements,
      builder: (context, snapshot) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: uiHeading('공지사항')),
              if (widget.group.inviteCode != null)
                TextButton(onPressed: _write, child: const UiText('공지 쓰기')),
            ],
          ),
          if (snapshot.hasError)
            TextButton(
              onPressed: () => setState(() => _announcements = _load()),
              child: const UiText('공지 다시 불러오기'),
            )
          else if (!snapshot.hasData)
            const LinearProgressIndicator()
          else if (snapshot.data!.isEmpty)
            uiNote('등록된 공지가 없어요.')
          else
            for (final item in snapshot.data!)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: SelectableText(item.body),
                subtitle: FeedTimestamp(item.createdAt),
              ),
        ],
      ),
    ),
  );
}
