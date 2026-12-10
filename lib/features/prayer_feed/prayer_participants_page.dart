import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/localization/app_language.dart';
import '../experience/experience.dart';
import '../prayer_topics/data/prayer_topic_repository.dart';
import 'feed_member_page.dart';
import 'feed_presentation.dart';
import 'prayer_feed.dart';

String prayerTimeLabel(int seconds) {
  final minutes = seconds ~/ 60;
  final remainder = seconds % 60;
  if (minutes == 0) return '$remainder초';
  return remainder == 0 ? '$minutes분' : '$minutes분 $remainder초';
}

class PrayerParticipantsPage extends StatefulWidget {
  const PrayerParticipantsPage({
    super.key,
    required this.topic,
    required this.repository,
    this.onFollowChanged,
    this.hearts = false,
    this.commentId,
    this.nameDisplay = FeedNameDisplay.userName,
  });

  final FeedTopic topic;
  final PrayerFeedRepository repository;
  final ValueChanged<FeedMember>? onFollowChanged;
  final FeedNameDisplay nameDisplay;
  final bool hearts;
  final String? commentId;

  @override
  State<PrayerParticipantsPage> createState() => _PrayerParticipantsPageState();
}

class _PrayerParticipantsPageState extends State<PrayerParticipantsPage> {
  final _participants = <PrayerParticipant>[];
  String? _before;
  String? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = widget.hearts
          ? await widget.repository.loadHeartMembers(
              widget.topic.id,
              commentId: widget.commentId,
              before: _before,
            )
          : await widget.repository.loadPrayerParticipants(
              widget.topic.id,
              before: _before,
            );
      if (!mounted) return;
      setState(() {
        _participants.addAll(page.items);
        _before = page.nextBefore;
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is PrayerTopicFailure
            ? error.message
            : widget.hearts
            ? '하트 목록을 불러오지 못했어요.'
            : '기도 참여자를 불러오지 못했어요.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => DetailScaffold(
    title: widget.hearts ? '하트를 누른 사람' : '기도 참여자',
    child: PageBody(
      title: widget.topic.title,
      children: [
        for (final person in _participants)
          ListTile(
            leading: FeedAvatar(
              repository: widget.repository,
              memberId: person.id,
              version: person.avatarVersion,
              size: 34,
            ),
            title: Text(
              widget.nameDisplay.format(person.userName, person.name),
            ),
            onTap: person.id == null
                ? null
                : () => openPage(
                    context,
                    FeedMemberPage(
                      repository: widget.repository,
                      memberId: person.id,
                      onFollowChanged: widget.onFollowChanged,
                      nameDisplay: widget.nameDisplay,
                    ),
                  ),
          ),
        if (_loading)
          const LinearProgressIndicator()
        else if (_error case final message?) ...[
          UiText(message),
          TextButton(onPressed: _load, child: const UiText('다시 불러오기')),
        ] else if (_participants.isEmpty)
          UiText(widget.hearts ? '아직 하트가 없어요.' : '아직 기도 참여 기록이 없어요.')
        else if (_before != null)
          TextButton(onPressed: _load, child: const UiText('더 보기')),
      ],
    ),
  );
}
