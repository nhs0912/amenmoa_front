import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import '../../shared/widgets/prayer_text_scale.dart';

import '../../app/localization/app_language.dart';
import '../experience/experience.dart';
import '../prayer_topics/data/prayer_topic_repository.dart';
import 'feed_comments_page.dart';
import 'feed_member_page.dart';
import 'feed_presentation.dart';
import 'group_invitation_list.dart';
import 'group_requests_page.dart';
import 'home_feed_page.dart';
import 'prayer_feed.dart';
import 'prayer_notification.dart';
import 'prayer_rooms.dart';
import 'web_push_setting.dart';

class NotificationsPage extends StatelessWidget {
  const NotificationsPage({
    super.key,
    required this.store,
    this.repository,
    this.onRead,
    this.onGroupChanged,
    this.initialNotificationId,
  });

  final PrayerStore store;
  final PrayerFeedRepository? repository;
  final VoidCallback? onRead, onGroupChanged;
  final String? initialNotificationId;

  @override
  Widget build(BuildContext context) {
    final feed = repository;
    return DetailScaffold(
      title: '알림',
      child: switch (feed) {
        final ApiPrayerTopicRepository api => _NotificationInbox(
          repository: api,
          store: store,
          onRead: onRead,
          onGroupChanged: onGroupChanged,
          initialNotificationId: initialNotificationId,
        ),
        final PrayerFeedRepository legacy => PageBody(
          title: '모임 초대',
          children: [
            GroupInvitationList(repository: legacy, onChanged: onGroupChanged),
          ],
        ),
        null => const Center(child: UiText('로그인하면 받은 알림을 볼 수 있어요.')),
      },
    );
  }
}

class _NotificationInbox extends StatefulWidget {
  const _NotificationInbox({
    required this.repository,
    required this.store,
    this.onRead,
    this.onGroupChanged,
    this.initialNotificationId,
  });

  final ApiPrayerTopicRepository repository;
  final PrayerStore store;
  final VoidCallback? onRead, onGroupChanged;
  final String? initialNotificationId;

  @override
  State<_NotificationInbox> createState() => _NotificationInboxState();
}

class _NotificationInboxState extends State<_NotificationInbox> {
  late final Timer _clock;
  List<PrayerNotification> _items = [];
  String? _nextBefore, _error;
  bool _loading = false, _changing = false, _onlyUnread = false;

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
    unawaited(_loadInitial());
  }

  @override
  void dispose() {
    _clock.cancel();
    super.dispose();
  }

  Future<void> _loadInitial() async {
    await _load();
    final id = widget.initialNotificationId;
    if (!mounted || id == null) return;
    try {
      final item = await widget.repository.loadNotification(id);
      if (mounted) await _open(item);
    } on Object {
      if (mounted) _showError('알림을 열지 못했어요.');
    }
  }

  Future<void> _load({bool more = false}) async {
    if (_loading || _changing) return;
    setState(() {
      _error = null;
      _loading = true;
    });
    try {
      final page = await widget.repository.loadNotifications(
        before: more ? _nextBefore : null,
      );
      if (!mounted) return;
      setState(() {
        _items = more ? [..._items, ...page.items] : page.items;
        _nextBefore = page.nextBefore;
      });
      widget.onRead?.call();
    } on Object {
      if (mounted) setState(() => _error = '알림을 불러오지 못했어요.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _markAllRead() async {
    if (_changing || _loading) return;
    setState(() => _changing = true);
    try {
      await widget.repository.markAllNotificationsRead();
      if (!mounted) return;
      setState(() => _items = _items.map((item) => item.markRead()).toList());
      widget.onRead?.call();
    } on Object {
      if (mounted) _showError('읽음 상태를 저장하지 못했어요.');
    } finally {
      if (mounted) setState(() => _changing = false);
    }
  }

  Future<void> _open(PrayerNotification item) async {
    if (_changing || _loading) return;
    setState(() => _changing = true);
    try {
      if (!item.read) {
        await widget.repository.markNotificationRead(item.id);
        if (!mounted) return;
        setState(() {
          _items = [
            for (final notification in _items)
              if (notification.id == item.id)
                notification.markRead()
              else
                notification,
          ];
        });
        widget.onRead?.call();
      }
      switch (item.kind) {
        case PrayerNotificationKind.groupRequest:
        case PrayerNotificationKind.groupApproved:
        case PrayerNotificationKind.groupRejected:
        case PrayerNotificationKind.groupRemoved:
          await Navigator.of(context).push<void>(
            MaterialPageRoute(
              builder: (_) => GroupRequestsPage(
                repository: widget.repository,
                received: item.kind == PrayerNotificationKind.groupRequest,
              ),
            ),
          );
          if (mounted) widget.onGroupChanged?.call();
        case PrayerNotificationKind.groupInvite:
          _openInvitations(groupId: item.targetId, title: item.title);
        case PrayerNotificationKind.tagComment:
        case PrayerNotificationKind.comment:
        case PrayerNotificationKind.reply:
          final topic = await widget.repository.loadTopic(item.targetId);
          final answer = item.answerId == null
              ? null
              : (await widget.repository.loadAnswers(
                  topic.id,
                  focus: item.answerId,
                )).single;
          if (!mounted) return;
          openPage(
            context,
            DetailScaffold(
              title: '기도글과 댓글',
              child: FeedCommentsPage(
                store: widget.store,
                topic: topic,
                repository: widget.repository,
                onChanged: (_) {},
                highlightedCommentId: item.commentId,
                answer: answer,
                onViewTopic: () => openFeedTopic(
                  context,
                  store: widget.store,
                  repository: widget.repository,
                  topicId: topic.id,
                  answerId: item.answerId,
                ),
              ),
            ),
          );
        case PrayerNotificationKind.follow:
        case PrayerNotificationKind.prayerGoal:
          openPage(
            context,
            FeedMemberPage(
              repository: widget.repository,
              memberId: item.targetId,
              store: widget.store,
            ),
          );
        case PrayerNotificationKind.answerReminder:
        case PrayerNotificationKind.prayerAnswer:
        case PrayerNotificationKind.tagReaction:
        case PrayerNotificationKind.topicHeart:
        case PrayerNotificationKind.topicTimerStart:
        case PrayerNotificationKind.topicTimerFinish:
        case PrayerNotificationKind.mention:
          await openFeedTopic(
            context,
            store: widget.store,
            repository: widget.repository,
            topicId: item.targetId,
            answerId: item.answerId,
          );
        case PrayerNotificationKind.mentionDigest:
          final digest = await widget.repository.loadMentionDigest(
            item.targetId,
          );
          if (!mounted) return;
          openPage(
            context,
            _MentionDigestPage(
              digest: digest,
              store: widget.store,
              repository: widget.repository,
            ),
          );
        case PrayerNotificationKind.roomStart:
        case PrayerNotificationKind.roomInvite:
          openPage(
            context,
            DetailScaffold(
              title: '기도방',
              child: PageBody(
                title: item.title,
                translateTitle: false,
                children: [
                  PrayerRoomDirectory(
                    repository: widget.repository,
                    store: widget.store,
                    focusRoomId: item.targetId,
                  ),
                ],
              ),
            ),
          );
      }
    } on Object {
      if (mounted) _showError('알림을 열지 못했어요.');
    } finally {
      if (mounted) setState(() => _changing = false);
    }
  }

  void _openInvitations({String? groupId, String? title}) => openPage(
    context,
    DetailScaffold(
      title: '모임 초대',
      child: PageBody(
        title: title ?? '받은 모임 초대',
        translateTitle: title == null,
        children: [
          GroupInvitationList(
            repository: widget.repository,
            groupId: groupId,
            onChanged: widget.onGroupChanged,
          ),
        ],
      ),
    ),
  );

  void _showError(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: UiErrorText(message)));

  String? _activityMessage(BuildContext context, PrayerNotification item) {
    final actor = item.preview;
    final topic = item.title;
    return switch (item.kind) {
      PrayerNotificationKind.follow => AppCopy.text(
        context,
        '{actor} 님이 팔로우했어요.',
        {'actor': topic.startsWith('@') ? topic : '@$topic'},
      ),
      PrayerNotificationKind.roomInvite when actor != null => AppCopy.text(
        context,
        '{actor} 님이 “{room}” 기도방에 초대했어요.',
        {'actor': actor, 'room': topic},
      ),
      PrayerNotificationKind.prayerGoal when actor != null => AppCopy.text(
        context,
        '{actor} 님이 오늘 기도 목표 {minutes}분을 달성했어요.',
        {'actor': topic.startsWith('@') ? topic : '@$topic', 'minutes': actor},
      ),
      PrayerNotificationKind.topicTimerStart when actor != null => AppCopy.text(
        context,
        '{actor} 님이 “{topic}”으로 기도를 시작했어요.',
        {'actor': actor, 'topic': topic},
      ),
      PrayerNotificationKind.topicTimerStart => AppCopy.text(
        context,
        '누군가 “{topic}”으로 기도를 시작했어요.',
        {'topic': topic},
      ),
      PrayerNotificationKind.topicTimerFinish
          when actor != null &&
              item.durationSeconds != null &&
              item.durationSeconds! > 0 =>
        AppCopy.text(context, '{actor} 님이 “{topic}”으로 {duration} 기도했어요.', {
          'actor': actor,
          'topic': topic,
          'duration': prayerDurationText(context, item.durationSeconds!),
        }),
      PrayerNotificationKind.topicTimerFinish when actor != null =>
        AppCopy.text(context, '{actor} 님이 “{topic}”으로 기도를 마쳤어요.', {
          'actor': actor,
          'topic': topic,
        }),
      PrayerNotificationKind.topicHeart when actor != null => AppCopy.text(
        context,
        '{actor} 님이 “{topic}”에 하트를 눌렀어요.',
        {'actor': actor, 'topic': topic},
      ),
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = _onlyUnread
        ? _items.where((item) => !item.read).toList()
        : _items;
    final today = DateTime.now();
    bool isToday(PrayerNotification item) =>
        DateUtils.isSameDay(today, item.createdAt.toLocal());
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            alignment: WrapAlignment.spaceBetween,
            children: [
              OutlinedButton.icon(
                onPressed: () => _openInvitations(),
                icon: const Icon(Icons.group_add_outlined),
                label: const UiText('받은 모임 초대'),
              ),
              if (_items.isNotEmpty)
                TextButton.icon(
                  onPressed: _changing || _loading ? null : _markAllRead,
                  icon: const Icon(Icons.done_all),
                  label: const UiText('모두 읽음'),
                ),
            ],
          ),
          if (kIsWeb)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              leading: const Icon(Icons.notifications_active_outlined),
              title: const UiText('이 기기의 알림 설정'),
              children: [WebPushSetting(repository: widget.repository)],
            ),
          const SizedBox(height: 12),
          ResponsiveSegments<bool>(
            segments: const [
              ButtonSegment(value: false, label: UiText('전체')),
              ButtonSegment(value: true, label: UiText('읽지 않은 알림')),
            ],
            selected: {_onlyUnread},
            showSelectedIcon: false,
            onSelectionChanged: (selection) =>
                setState(() => _onlyUnread = selection.single),
          ),
          const SizedBox(height: 12),
          if (_loading || _changing) const LinearProgressIndicator(),
          if (_error case final error?)
            ListTile(
              title: UiErrorText(error),
              trailing: TextButton(
                onPressed: _load,
                child: const UiText('다시 시도'),
              ),
            )
          else if (!_loading && items.isEmpty && _nextBefore == null)
            Paper(
              child: UiText(_onlyUnread ? '읽지 않은 알림이 없어요.' : '아직 받은 알림이 없어요.'),
            ),
          for (final (index, item) in items.indexed) ...[
            if (index == 0 || isToday(item) != isToday(items[index - 1]))
              Padding(
                padding: const EdgeInsets.fromLTRB(2, 10, 0, 6),
                child: uiHeading(isToday(item) ? '오늘' : '이전'),
              ),
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                color: Colors.transparent,
                shape: const Border(
                  bottom: BorderSide(color: Color(0xFFE1DBCF)),
                ),
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  enabled: !_changing && !_loading,
                  onTap: () => _open(item),
                  leading: CircleAvatar(
                    radius: 23,
                    backgroundColor:
                        item.kind == PrayerNotificationKind.topicHeart
                        ? const Color(0xFFEBD8CC)
                        : const Color(0xFFE3E5D3),
                    foregroundColor:
                        item.kind == PrayerNotificationKind.topicHeart
                        ? const Color(0xFF935D45)
                        : forest,
                    child: Icon(switch (item.kind) {
                      PrayerNotificationKind.groupRequest =>
                        Icons.person_add_alt,
                      PrayerNotificationKind.groupApproved =>
                        Icons.check_circle_outline,
                      PrayerNotificationKind.groupRejected =>
                        Icons.cancel_outlined,
                      PrayerNotificationKind.groupRemoved =>
                        Icons.person_remove_outlined,
                      PrayerNotificationKind.groupInvite =>
                        Icons.group_add_outlined,
                      PrayerNotificationKind.tagReaction =>
                        Icons.add_reaction_outlined,
                      PrayerNotificationKind.tagComment ||
                      PrayerNotificationKind.comment =>
                        Icons.mode_comment_outlined,
                      PrayerNotificationKind.reply => Icons.reply,
                      PrayerNotificationKind.follow =>
                        Icons.person_add_alt_1_outlined,
                      PrayerNotificationKind.prayerGoal => Icons.flag_outlined,
                      PrayerNotificationKind.answerReminder =>
                        Icons.auto_stories_outlined,
                      PrayerNotificationKind.prayerAnswer =>
                        Icons.auto_awesome_outlined,
                      PrayerNotificationKind.topicHeart =>
                        Icons.favorite_border,
                      PrayerNotificationKind.topicTimerStart =>
                        Icons.timer_outlined,
                      PrayerNotificationKind.topicTimerFinish =>
                        Icons.volunteer_activism_outlined,
                      PrayerNotificationKind.mention => Icons.alternate_email,
                      PrayerNotificationKind.mentionDigest =>
                        Icons.summarize_outlined,
                      PrayerNotificationKind.roomInvite =>
                        Icons.person_add_alt_1_outlined,
                      PrayerNotificationKind.roomStart =>
                        Icons.volunteer_activism_outlined,
                    }),
                  ),
                  title: UiText(
                    item.kind.label,
                    style: TextStyle(
                      fontWeight: item.read ? FontWeight.w500 : FontWeight.w700,
                    ),
                  ),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [
                        if (item.previewEnabled &&
                            item.kind !=
                                PrayerNotificationKind.mentionDigest) ...[
                          if (_activityMessage(context, item)
                              case final message?)
                            Text(
                              message,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            )
                          else ...[
                            Text(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (item.preview case final preview?
                                when preview.isNotEmpty)
                              Text(
                                preview,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                          ],
                        ],
                        if (item.kind == PrayerNotificationKind.mentionDigest)
                          Text(
                            MaterialLocalizations.of(context)
                                .formatMediumDate(DateTime.parse(item.title)),
                          ),
                        _NotificationTimestamp(item.createdAt),
                      ],
                    ),
                  ),
                  trailing: item.read
                      ? const Icon(Icons.chevron_right)
                      : Semantics(
                          container: true,
                          label: AppCopy.text(context, '읽지 않음'),
                          child: const Icon(
                            Icons.circle,
                            size: 10,
                            color: forest,
                          ),
                        ),
                ),
              ),
            ),
          ],
          if (_nextBefore != null && _error == null)
            TextButton(
              onPressed: _loading || _changing ? null : () => _load(more: true),
              child: const UiText('더 보기'),
            ),
        ],
      ),
    );
  }
}

class _NotificationTimestamp extends StatelessWidget {
  const _NotificationTimestamp(this.createdAt);
  final DateTime createdAt;

  @override
  Widget build(BuildContext context) {
    final date = createdAt.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    final theme = Theme.of(context);
    return SizedBox(
      width: double.infinity,
      child: DefaultTextStyle(
        style: theme.textTheme.bodySmall!.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 8,
          children: [
            Text(localizedFeedTime(context, date)),
            Text(
              '${date.year}.${two(date.month)}.${two(date.day)} ${two(date.hour)}:${two(date.minute)}',
            ),
          ],
        ),
      ),
    );
  }
}

class _MentionDigestPage extends StatelessWidget {
  const _MentionDigestPage({
    required this.digest,
    required this.store,
    required this.repository,
  });

  final PrayerMentionDigest digest;
  final PrayerStore store;
  final PrayerFeedRepository repository;

  @override
  Widget build(BuildContext context) => DetailScaffold(
    title: '태그된 기도 요약',
    child: PageBody(
      title: MaterialLocalizations.of(context).formatFullDate(digest.day),
      translateTitle: false,
      children: [
        if (digest.topics.isEmpty)
          const Paper(child: UiText('지금 볼 수 있는 기도제목이 없어요.')),
        for (final topic in digest.topics)
          Paper(
            onTap: () => unawaited(
              openFeedTopic(
                context,
                store: store,
                repository: repository,
                topicId: topic.id,
              ),
            ),
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(topic.title),
              subtitle: UiText(
                '{count}명 참여 · {time}',
                values: {
                  'count': topic.participants,
                  'time': prayerDurationText(context, topic.seconds),
                },
              ),
              trailing: const Icon(Icons.chevron_right),
            ),
          ),
      ],
    ),
  );
}
