import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/localization/app_language.dart';
import '../experience/experience.dart';
import '../prayer_topics/data/prayer_topic_repository.dart';
import 'feed_member_page.dart';
import 'feed_presentation.dart';
import 'prayer_feed.dart';
import 'reaction_buttons.dart';

String _durationLabel(
  BuildContext context,
  int seconds, {
  bool compact = false,
}) {
  final hours = seconds ~/ 3600;
  final minutes = seconds ~/ 60 % 60;
  final remaining = seconds % 60;
  return [
    if (hours > 0) AppCopy.text(context, '{n}시간', {'n': hours}),
    if (minutes > 0) AppCopy.text(context, '{n}분', {'n': minutes}),
    if (seconds < 60 || (!compact && hours == 0 && remaining > 0))
      AppCopy.text(context, '{n}초', {'n': remaining}),
  ].join(' ');
}

class PrayerCountRow extends StatelessWidget {
  const PrayerCountRow({
    super.key,
    required this.count,
    required this.seconds,
    required this.onTap,
  });
  final int count, seconds;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(12),
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
      child: Row(
        children: [
          const Icon(Icons.people_outline, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Wrap(
              spacing: 12,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  AppCopy.text(context, '기도 참여자 총 {count}명', {'count': count}),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  AppCopy.text(context, '총 시간 {time}', {
                    'time': _durationLabel(context, seconds, compact: true),
                  }),
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, size: 20),
        ],
      ),
    ),
  );
}

class _PrayerBreakdown extends StatelessWidget {
  const _PrayerBreakdown(this.topic);
  final FeedTopic topic;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final members = topic.interactions.prayerParticipantCount;
    final seconds = topic.interactions.prayerSeconds;
    Widget line(String key, int count, int duration, {bool total = false}) {
      final time = _durationLabel(context, duration);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: DefaultTextStyle(
          style:
              (total
                      ? theme.textTheme.titleMedium!
                      : theme.textTheme.bodyMedium!)
                  .copyWith(
                    fontWeight: total ? FontWeight.bold : FontWeight.w500,
                    color: total
                        ? theme.colorScheme.primary
                        : theme.colorScheme.onSurface,
                  ),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            children: [
              Text(AppCopy.text(context, key, {'count': count})),
              Text(time),
            ],
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          line(
            '총 {count}명',
            members + topic.guestCount,
            seconds + topic.guestSeconds,
            total: true,
          ),
          const Divider(),
          line('회원 {count}명', members, seconds),
          line('비회원 {count}명', topic.guestCount, topic.guestSeconds),
        ],
      ),
    );
  }
}

Future<void> showHeartMembers(
  BuildContext context, {
  required FeedTopic topic,
  required PrayerFeedRepository repository,
  required FeedNameDisplay nameDisplay,
  ValueChanged<FeedMember>? onFollowChanged,
  String? commentId,
  String? answerId,
  Map<String, int>? counts,
  VoidCallback? onComments,
  int commentCount = 0,
  bool shares = false,
  PrayerStore? store,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  constraints: const BoxConstraints(maxWidth: 560),
  builder: (context) => FractionallySizedBox(
    heightFactor: .82,
    child: PrayerParticipantsPage(
      topic: topic,
      repository: repository,
      nameDisplay: nameDisplay,
      hearts: true,
      shares: shares,
      answerId: answerId,
      counts: counts,
      onComments: onComments,
      commentCount: commentCount,
      store: store,
      commentId: commentId,
      onFollowChanged: onFollowChanged,
    ),
  ),
);

class PrayerParticipantsPage extends StatefulWidget {
  const PrayerParticipantsPage({
    super.key,
    required this.topic,
    required this.repository,
    this.onFollowChanged,
    this.hearts = false,
    this.shares = false,
    this.answerId,
    this.counts,
    this.onComments,
    this.commentCount = 0,
    this.store,
    this.commentId,
    this.nameDisplay = FeedNameDisplay.userName,
  });

  final FeedTopic topic;
  final PrayerStore? store;
  final PrayerFeedRepository repository;
  final ValueChanged<FeedMember>? onFollowChanged;
  final FeedNameDisplay nameDisplay;
  final bool hearts, shares;
  final String? answerId;
  final Map<String, int>? counts;
  final VoidCallback? onComments;
  final int commentCount;
  final String? commentId;

  @override
  State<PrayerParticipantsPage> createState() => _PrayerParticipantsPageState();
}

class _PrayerParticipantsPageState extends State<PrayerParticipantsPage> {
  final _participants = <PrayerParticipant>[];
  String? _before;
  String? _error;
  bool _loading = false;
  Timer? _searchDelay;
  String _query = '';
  static const emojis = reactionIcons;
  late String reaction = widget.counts == null ? 'HEART' : 'ALL';
  final _badges = <PrayerParticipant, String>{};
  final _cursors = <String, String?>{};
  void _clear() {
    _participants.clear();
    _badges.clear();
    _cursors.clear();
    _before = null;
  }

  int _loadGeneration = 0;
  final _followUpdates = <String>{};
  final _changedMembers = <String, FeedMember>{};

  @override
  void initState() {
    super.initState();
    if (widget.hearts ||
        widget.topic.interactions.prayerParticipantCount > 0 ||
        widget.topic.guestCount == 0) {
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    _searchDelay?.cancel();
    super.dispose();
  }

  void _search(String query) {
    _searchDelay?.cancel();
    setState(() {
      _query = query.trim();
      _loadGeneration++;
      _clear();
      _error = null;
      _loading = true;
    });
    _searchDelay = Timer(
      const Duration(milliseconds: 240),
      () => _load(reset: true),
    );
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading && !reset) return;
    final generation = ++_loadGeneration;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (reaction == 'ALL') {
        final types = emojis.keys.where(
          (code) =>
              (widget.counts![code] ?? 0) > 0 &&
              (!_cursors.containsKey(code) || _cursors[code] != null),
        );
        final pages = await Future.wait(
          types.map(
            (code) async => (
              code,
              await widget.repository.loadHeartMembers(
                widget.topic.id,
                answerId: widget.answerId,
                reaction: code,
                before: _cursors[code],
                query: _query.isEmpty ? null : _query,
              ),
            ),
          ),
        );
        if (!mounted || generation != _loadGeneration) return;
        setState(() {
          for (final (code, page) in pages) {
            _cursors[code] = page.nextBefore;
            for (final person in page.items) {
              _participants.add(person);
              _badges[person] = emojis[code]!;
            }
          }
          _loading = false;
        });
        return;
      }
      final page = widget.hearts
          ? await widget.repository.loadHeartMembers(
              widget.topic.id,
              commentId: widget.commentId,
              answerId: widget.answerId,
              reaction: widget.counts == null ? null : reaction,
              shares: widget.shares,
              before: _before,
              query: _query.isEmpty ? null : _query,
            )
          : await widget.repository.loadPrayerParticipants(
              widget.topic.id,
              before: _before,
            );
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _participants.addAll(page.items);
        _before = page.nextBefore;
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _loading = false;
        _error = error is PrayerTopicFailure
            ? error.message
            : widget.hearts
            ? '목록을 불러오지 못했어요.'
            : '기도 참여자를 불러오지 못했어요.';
      });
    }
  }

  void _memberChanged(FeedMember member) {
    if (!mounted) return;
    setState(() => _changedMembers[member.id] = member);
    widget.onFollowChanged?.call(member);
  }

  Future<void> _follow(String id, bool following) async {
    if (!_followUpdates.add(id)) return;
    setState(() {});
    try {
      _memberChanged(await widget.repository.setFollowing(id, !following));
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: UiText(
              error is PrayerTopicFailure ? error.message : '팔로우를 변경하지 못했어요.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _followUpdates.remove(id));
    }
  }

  Widget _row(PrayerParticipant person) {
    final id = person.id;
    final following = _changedMembers[id]?.followed ?? person.followed;
    final name = person.name;
    return ListTile(
      leading: Stack(
        clipBehavior: Clip.none,
        children: [
          FeedAvatar(
            repository: widget.repository,
            memberId: id,
            version: person.avatarVersion,
            size: widget.hearts ? 42 : 34,
          ),
          if (widget.counts != null)
            Positioned(
              right: -4,
              bottom: -3,
              child: Text(_badges[person] ?? emojis[reaction] ?? ''),
            ),
        ],
      ),
      title: Text(
        widget.hearts
            ? person.userName
            : widget.nameDisplay.format(person.userName, name),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: widget.hearts
            ? const TextStyle(fontWeight: FontWeight.w700)
            : null,
      ),
      subtitle: widget.hearts && name != null && name.isNotEmpty
          ? Text(name, maxLines: 1, overflow: TextOverflow.ellipsis)
          : null,
      trailing: widget.hearts && id != null && !person.mine
          ? FeedFollowButton(
              following: following,
              onPressed: _followUpdates.contains(id)
                  ? null
                  : () => _follow(id, following),
            )
          : null,
      onTap: id == null
          ? null
          : () => openPage(
              context,
              FeedMemberPage(
                repository: widget.repository,
                memberId: id,
                store: widget.store,
                onFollowChanged: _memberChanged,
                nameDisplay: widget.nameDisplay,
              ),
            ),
    );
  }

  List<Widget> get _people => [
    for (final person in _participants) _row(person),
    if (_loading)
      const LinearProgressIndicator()
    else if (_error case final message?) ...[
      UiErrorText(message),
      TextButton(onPressed: _load, child: const UiText('다시 불러오기')),
    ] else if (_participants.isEmpty)
      UiText(
        _query.isNotEmpty
            ? '검색 결과가 없어요.'
            : widget.hearts
            ? '표시할 사람이 없어요.'
            : '아직 기도 참여 기록이 없어요.',
      )
    else if (_before != null || _cursors.values.any((v) => v != null))
      TextButton(onPressed: _load, child: const UiText('더 보기')),
  ];

  @override
  Widget build(BuildContext context) {
    if (!widget.hearts) {
      return DetailScaffold(
        title: '기도 참여자',
        child: PageBody(
          title: widget.topic.title,
          translateTitle: false,
          children: [
            _PrayerBreakdown(widget.topic),
            if (widget.topic.interactions.prayerParticipantCount > 0 ||
                widget.topic.guestCount == 0)
              ..._people,
          ],
        ),
      );
    }
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: AnimatedPadding(
        duration: const Duration(milliseconds: 150),
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
              child: Row(
                children: [
                  CircleAvatar(
                    backgroundColor: theme.colorScheme.primaryContainer,
                    foregroundColor: theme.colorScheme.onPrimaryContainer,
                    child: widget.shares
                        ? const Icon(Icons.repeat)
                        : Text(emojis[reaction] ?? '❤️'),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: UiText(
                      widget.shares
                          ? '공유한 사람'
                          : widget.counts != null
                          ? '반응한 사람'
                          : '하트를 누른 사람',
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  if (widget.onComments != null)
                    TextButton.icon(
                      icon: const Icon(Icons.chat_bubble_outline, size: 18),
                      label: Text(
                        "${AppCopy.text(context, '댓글')} ${widget.commentCount}",
                      ),
                      onPressed: () {
                        Navigator.pop(context);
                        widget.onComments!();
                      },
                    ),
                  IconButton(
                    tooltip: AppCopy.text(context, '닫기'),
                    onPressed: Navigator.of(context).pop,
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            if (widget.counts != null)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final e in {
                      'ALL': AppCopy.text(context, '전체'),
                      ...emojis,
                    }.entries)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 6,
                        ),
                        child: ChoiceChip(
                          showCheckmark: false,
                          label: Text(
                            '${e.value}  ${e.key == 'ALL' ? widget.counts!.values.fold<int>(0, (a, b) => a + b) : widget.counts![e.key] ?? 0}',
                          ),
                          selected: reaction == e.key,
                          onSelected: (_) {
                            if (reaction == e.key) return;
                            _searchDelay?.cancel();
                            setState(() {
                              reaction = e.key;
                              _clear();
                            });
                            unawaited(_load(reset: true));
                          },
                        ),
                      ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: TextField(
                onChanged: _search,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  labelText: AppCopy.text(context, 'userName 또는 Name 검색'),
                  prefixIcon: const Icon(Icons.search),
                  filled: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                children: _people,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
