import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/localization/app_language.dart';
import '../../shared/widgets/content_frame.dart';
import '../experience/experience.dart';
import '../prayer_topics/data/prayer_topic_repository.dart';
import 'feed_comments_page.dart';
import 'feed_member_page.dart';
import 'feed_presentation.dart';
import 'group_announcements.dart';
import 'prayer_participants_page.dart';
import 'prayer_feed.dart';
import 'topic_composer_page.dart';

Future<void> openFeedTopic(
  BuildContext context, {
  required PrayerStore store,
  required PrayerFeedRepository repository,
  required String topicId,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => DetailScaffold(
      title: '기도제목 상세',
      child: HomeFeedPage(
        store: store,
        repository: repository,
        topicId: topicId,
      ),
    ),
  ),
);

class HomeFeedPage extends StatefulWidget {
  const HomeFeedPage({
    super.key,
    required this.store,
    required this.repository,
    this.nickname,
    this.onOpenConnections,
    this.onViewRecords,
    this.group,
    this.topicId,
  });

  final PrayerStore store;
  final PrayerFeedRepository? repository;
  final String? nickname;
  final VoidCallback? onOpenConnections;
  final VoidCallback? onViewRecords;
  final FeedGroup? group;
  final String? topicId;

  @override
  State<HomeFeedPage> createState() => _HomeFeedPageState();
}

class _HomeFeedPageState extends State<HomeFeedPage>
    with WidgetsBindingObserver {
  FeedSource _source = FeedSource.all;
  List<FeedTopic> _topics = [];
  List<FeedMember> _recommendations = [];
  bool _showRecommendations = true;
  int _recommendationGeneration = 0;
  final _pendingActions = <String>{};
  final _followingUpdates = <String>{};
  String? _nextBefore;
  String? _error;
  bool _loading = false;
  int _loadGeneration = 0;
  late final Timer _clock;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _clock = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
    unawaited(_load());
    unawaited(_loadRecommendations());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clock.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  Future<void> _refresh() async {
    await Future.wait([_load(), _loadRecommendations()]);
  }

  void _toggleRecommendations() {
    setState(() => _showRecommendations = !_showRecommendations);
  }

  Future<void> _loadRecommendations() async {
    final repository = widget.repository;
    if (widget.group != null ||
        widget.topicId != null ||
        repository is! ApiPrayerTopicRepository) {
      return;
    }
    final generation = ++_recommendationGeneration;
    try {
      final members = await repository.loadRecommendedMembers();
      if (!mounted || generation != _recommendationGeneration) return;
      setState(
        () => _recommendations = members
            .where(
              (member) =>
                  !member.mine && !member.followed && !member.privateProfile,
            )
            .toList(),
      );
    } on Object {
      // Recommendations are optional and should not block the prayer feed.
    }
  }

  Future<void> _load({bool more = false}) async {
    final repository = widget.repository;
    if (repository == null) {
      if (mounted) setState(() {});
      return;
    }
    final generation = ++_loadGeneration;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final before = more ? _nextBefore : null;
      final group = widget.group;
      final topicId = widget.topicId;
      final result = topicId != null
          ? (items: [await repository.loadTopic(topicId)], nextBefore: null)
          : group == null
          ? await repository.loadFeed(_source, before: before)
          : await repository.loadGroupFeed(group.id, before: before);
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _topics = more ? [..._topics, ...result.items] : result.items;
        _nextBefore = result.nextBefore;
      });
    } on Object catch (error) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        if (widget.topicId != null) _topics = [];
        _error = error is PrayerTopicFailure
            ? error.message
            : '기도 피드를 불러오지 못했어요.';
      });
    } finally {
      if (mounted && generation == _loadGeneration) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _openTopic(FeedTopic topic) async {
    await openFeedTopic(
      context,
      store: widget.store,
      repository: widget.repository!,
      topicId: topic.id,
    );
    if (mounted) await _load();
  }

  void _select(FeedSource source) {
    if (source == _source) return;
    setState(() {
      _source = source;
      _topics = [];
      _nextBefore = null;
    });
    unawaited(_load());
  }

  Future<void> _compose({FeedTopic? editing}) async {
    final posted = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => TopicComposerPage(
          repository: widget.repository!,
          editing: editing,
          group: widget.group,
        ),
      ),
    );
    if (!mounted || posted != true) return;
    if (editing != null || _source == FeedSource.all) {
      await _load();
    } else {
      _select(FeedSource.all);
    }
  }

  Future<void> _updateTopic(
    FeedTopic topic,
    Future<FeedInteractions> Function(PrayerFeedRepository) action,
  ) async {
    final repository = widget.repository;
    if (repository == null || !_pendingActions.add(topic.id)) return;
    setState(() {});
    try {
      final updated = await action(repository);
      if (!mounted) return;
      if (_loading) {
        await _load();
      } else {
        setState(() {
          _topics = [
            for (final item in _topics)
              if (item.id != topic.id)
                item
              else if ((_source != FeedSource.saved || updated.saved) &&
                  (_source != FeedSource.reposted || updated.reposted) &&
                  (_source != FeedSource.liked ||
                      updated.myReaction == FeedInteractions.heart))
                FeedTopic.withInteractions(item, updated),
          ];
        });
      }
    } on Object catch (error) {
      if (mounted) _showChangeError(error);
    } finally {
      if (mounted) setState(() => _pendingActions.remove(topic.id));
    }
  }

  void _showChangeError(Object error) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: UiErrorText(
          error is PrayerTopicFailure
              ? error.message
              : '변경을 저장하지 못했어요. 다시 시도해 주세요.',
        ),
      ),
    );
  }

  Future<void> _openTopicMenu(FeedTopic topic, VoidCallback? onSave) async {
    final saved = topic.interactions.saved;
    final action = await showModalBottomSheet<_TopicMenuAction>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 480),
      builder: (sheetContext) {
        Widget item(_TopicMenuAction value, IconData icon, String label) {
          final color = value == _TopicMenuAction.delete
              ? Theme.of(sheetContext).colorScheme.error
              : null;
          return ListTile(
            leading: Icon(icon, color: color),
            title: UiText(label, style: TextStyle(color: color)),
            onTap: () => Navigator.pop(sheetContext, value),
          );
        }

        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                item(
                  _TopicMenuAction.save,
                  saved ? Icons.bookmark : Icons.bookmark_border,
                  saved ? '저장 취소' : '기도제목 저장',
                ),
                item(
                  _TopicMenuAction.basket,
                  Icons.shopping_basket_outlined,
                  widget.store.prayerBasket.containsKey(topic.id)
                      ? '기도바구니에서 빼기'
                      : '기도바구니에 담기',
                ),
                if (topic.mine) ...[
                  const Divider(height: 12),
                  item(
                    _TopicMenuAction.likes,
                    Icons.favorite_border,
                    topic.hideLikeCount ? '좋아요 수 표시' : '좋아요 수 숨기기',
                  ),
                  if (topic.visibility != FeedVisibility.private)
                    item(
                      _TopicMenuAction.shares,
                      Icons.repeat,
                      topic.hideShareCount ? '리포스트 수 표시' : '리포스트 수 숨기기',
                    ),
                  item(
                    _TopicMenuAction.comments,
                    Icons.chat_bubble_outline,
                    topic.commentsEnabled ? '댓글 끄기' : '댓글 켜기',
                  ),
                  item(
                    _TopicMenuAction.visibility,
                    Icons.visibility_outlined,
                    '공개 범위 변경',
                  ),
                  item(_TopicMenuAction.edit, Icons.edit_outlined, '기도제목 수정'),
                ],
                if (topic.canDelete)
                  item(
                    _TopicMenuAction.delete,
                    Icons.delete_outline,
                    '기도제목 삭제',
                  ),
              ],
            ),
          ),
        );
      },
    );
    if (!mounted || action == null) return;
    ({FeedVisibility visibility, String? groupId})? audience;
    switch (action) {
      case _TopicMenuAction.basket:
        if (widget.store.prayerBasket.remove(topic.id) == null) {
          widget.store.prayerBasket[topic.id] = (
            id: topic.id,
            title: topic.title,
            body: topic.body,
            author: topic.author,
          );
        }
        await widget.store.save();
        return;
      case _TopicMenuAction.save:
        onSave?.call();
        return;
      case _TopicMenuAction.edit:
        await _compose(editing: topic);
        return;
      case _TopicMenuAction.visibility:
        audience = await _chooseAudience(topic);
        if (!mounted || audience == null) return;
      case _TopicMenuAction.delete:
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const UiText('기도제목을 삭제할까요?'),
            content: Text(topic.title),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const UiText('취소'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const UiText('삭제'),
              ),
            ],
          ),
        );
        if (!mounted || confirmed != true) return;
      case _TopicMenuAction.likes:
      case _TopicMenuAction.shares:
      case _TopicMenuAction.comments:
        break;
    }

    if (!_pendingActions.add(topic.id)) return;
    setState(() {});
    final repository = widget.repository!;
    try {
      FeedTopic? updated;
      if (action == _TopicMenuAction.delete) {
        await repository.deleteTopic(topic.id);
        if (mounted && widget.topicId != null) {
          Navigator.pop(context);
          return;
        }
      } else {
        updated = await repository.updateTopicSettings(
          topic.id,
          visibility: audience?.visibility,
          groupId: audience?.groupId,
          hideLikeCount: action == _TopicMenuAction.likes
              ? !topic.hideLikeCount
              : null,
          hideShareCount: action == _TopicMenuAction.shares
              ? !topic.hideShareCount
              : null,
          commentsEnabled: action == _TopicMenuAction.comments
              ? !topic.commentsEnabled
              : null,
        );
      }
      if (!mounted) return;
      if (audience != null || _loading) {
        await _load();
      } else {
        setState(
          () => _topics = [
            for (final item in _topics)
              if (item.id != topic.id) item else ?updated,
          ],
        );
      }
    } on Object catch (error) {
      if (mounted) _showChangeError(error);
    } finally {
      if (mounted) setState(() => _pendingActions.remove(topic.id));
    }
  }

  Future<({FeedVisibility visibility, String? groupId})?> _chooseAudience(
    FeedTopic topic,
  ) {
    var visibility = topic.visibility;
    var groupId = topic.groupId;
    Future<List<FeedGroup>>? groups;
    return showDialog<({FeedVisibility visibility, String? groupId})>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, updateDialog) {
          final isGroup = visibility == FeedVisibility.group;
          if (isGroup) groups ??= widget.repository!.loadGroups();

          Widget dialog(
            Widget? groupPicker, {
            required bool canSave,
          }) => AlertDialog(
            scrollable: true,
            title: const UiText('공개 범위 변경'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButton<FeedVisibility>(
                  value: visibility,
                  isExpanded: true,
                  items: [
                    for (final scope in FeedVisibility.values)
                      DropdownMenuItem(value: scope, child: Text(scope.label)),
                  ],
                  onChanged: (scope) {
                    if (scope != null) updateDialog(() => visibility = scope);
                  },
                ),
                ?groupPicker,
                if (visibility != FeedVisibility.private)
                  uiNote('기존 댓글과 기도 참여자 목록도 선택한 범위에 표시됩니다.'),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const UiText('취소'),
              ),
              FilledButton(
                onPressed: canSave
                    ? () => Navigator.pop(dialogContext, (
                        visibility: visibility,
                        groupId: isGroup ? groupId : null,
                      ))
                    : null,
                child: const UiText('저장'),
              ),
            ],
          );

          if (!isGroup) return dialog(null, canSave: true);
          return FutureBuilder<List<FeedGroup>>(
            future: groups,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return dialog(
                  TextButton(
                    onPressed: () => updateDialog(() => groups = null),
                    child: const UiText('모임 다시 불러오기'),
                  ),
                  canSave: false,
                );
              }
              final items = snapshot.data;
              if (items == null) {
                return dialog(const LinearProgressIndicator(), canSave: false);
              }
              if (items.isEmpty) {
                return dialog(uiNote('가입한 모임이 없어요.'), canSave: false);
              }
              final selected = items.any((group) => group.id == groupId)
                  ? groupId
                  : null;
              return dialog(
                DropdownButton<String>(
                  value: selected,
                  isExpanded: true,
                  hint: const UiText('공유할 모임'),
                  items: [
                    for (final group in items)
                      DropdownMenuItem(
                        value: group.id,
                        child: Text(group.name),
                      ),
                  ],
                  onChanged: (id) => updateDialog(() => groupId = id),
                ),
                canSave: selected != null,
              );
            },
          );
        },
      ),
    );
  }

  void _openComments(FeedTopic topic) {
    final repository = widget.repository;
    if (repository == null) return;
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        constraints: const BoxConstraints(maxWidth: 640),
        builder: (context) => FractionallySizedBox(
          heightFactor: .85,
          child: FeedCommentsPage(
            store: widget.store,
            topic: topic,
            repository: repository,
            nameDisplay: widget.store.feedNameDisplay,
            onFollowChanged: _followChanged,
            onChanged: (delta) {
              if (!mounted) return;
              setState(() {
                _topics = [
                  for (final item in _topics)
                    if (item.id == topic.id)
                      FeedTopic.withInteractions(
                        item,
                        item.interactions.withCommentChange(delta),
                      )
                    else
                      item,
                ];
              });
            },
          ),
        ),
      ),
    );
  }

  void _followChanged(FeedMember member) {
    if (!mounted) return;
    _recommendationGeneration++;
    setState(() {
      if (member.followed) {
        _recommendations = _recommendations
            .where((candidate) => candidate.id != member.id)
            .toList();
      }
      _topics = [
        for (final topic in _topics)
          if (topic.authorId != member.id)
            topic
          else if (member.followed ||
              topic.mine ||
              (_source != FeedSource.following &&
                  topic.visibility != FeedVisibility.followers))
            FeedTopic.withInteractions(
              topic,
              topic.interactions,
              authorFollowed: member.followed,
            ),
      ];
    });
    unawaited(_load());
  }

  void _openMember(String id) => openPage(
    context,
    FeedMemberPage(
      repository: widget.repository!,
      memberId: id,
      store: widget.store,
      onFollowChanged: _followChanged,
      nameDisplay: widget.store.feedNameDisplay,
    ),
  );

  Future<void> _setFollowing(String id, bool following) async {
    if (!_followingUpdates.add(id)) return;
    setState(() {});
    try {
      final member = await widget.repository!.setFollowing(id, following);
      _followChanged(member);
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: UiErrorText(
              error is PrayerTopicFailure ? error.message : '팔로우를 변경하지 못했어요.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _followingUpdates.remove(id));
    }
  }

  void _basketTopicPublished(FeedTopic topic) {
    if (!mounted || widget.topicId != null) return;
    final source = topic.visibility == FeedVisibility.private
        ? FeedSource.mine
        : FeedSource.all;
    if (widget.group == null && _source != source) {
      _select(source);
    } else {
      unawaited(_load());
    }
  }

  void _prayForTopic(FeedTopic topic) => openTopicPrayer(
    context,
    widget.store,
    topic,
    repository: widget.repository,
    group: widget.group,
    onPublished: _basketTopicPublished,
    onSaved: () {
      if (!mounted) return;
      unawaited(
        _updateTopic(
          topic,
          (repository) => repository.loadTopicInteractions(topic.id),
        ),
      );
    },
  );

  Future<void> _openGroupMembers(FeedGroup group) async {
    final repository = widget.repository!;
    try {
      final members = await repository.loadGroupMembers(group.id);
      if (!mounted) return;
      final canTransfer = members.any((member) => member.mine && member.owner);
      final successor = await showDialog<GroupMember>(
        context: context,
        builder: (context) => AlertDialog(
          title: const UiText('모임 멤버'),
          content: SizedBox(
            width: 420,
            height: MediaQuery.sizeOf(context).height * 0.45,
            child: ListView.builder(
              itemCount: members.length,
              itemBuilder: (context, index) {
                final member = members[index];
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    member.name ??
                        member.nickname ??
                        AppCopy.text(context, '모임 멤버'),
                  ),
                  subtitle: Text(
                    [
                      if (member.nickname case final nickname?) '@$nickname',
                      AppCopy.text(context, member.owner ? '모임장' : '멤버'),
                    ].join(' · '),
                  ),
                  trailing: canTransfer && !member.mine
                      ? TextButton(
                          onPressed: () => Navigator.pop(context, member),
                          child: const UiText('모임장 넘기기'),
                        )
                      : null,
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const UiText('닫기'),
            ),
          ],
        ),
      );
      if (!mounted || successor == null) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const UiText('모임장 권한을 넘길까요?'),
          content: UiText(
            '{name}님에게 모임장 권한을 넘기면 내 역할은 멤버로 바뀝니다.',
            values: {
              'name':
                  successor.name ??
                  successor.nickname ??
                  AppCopy.text(context, '선택한 멤버'),
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const UiText('취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const UiText('모임장 넘기기'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      await repository.transferGroupOwner(group.id, successor.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: UiText('모임장 권한을 넘겼어요.')));
      Navigator.pop(context);
    } on Object catch (error) {
      if (!mounted) return;
      final message = error is PrayerTopicFailure
          ? error.message
          : '모임 정보를 처리하지 못했어요. 다시 시도해 주세요.';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: UiErrorText(message)));
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final gutter = pageGutter(constraints.maxWidth);
      final compactHeader =
          constraints.maxWidth < 500 &&
          MediaQuery.textScalerOf(context).scale(14) >= 19;
      final topics = _topics;
      final hasFeed = widget.repository != null;
      final isGroup = widget.group != null;
      final isDetail = widget.topicId != null;
      return RefreshIndicator(
        onRefresh: _refresh,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(gutter, 16, gutter, 12),
              sliver: SliverList.list(
                children: [
                  if (!isGroup && !isDetail) ...[
                    if (!compactHeader) const _PrayerLandscape(),
                    _PrayerSummary(
                      store: widget.store,
                      nickname: widget.nickname,
                      repository: widget.repository,
                      onPublished: _basketTopicPublished,
                      onViewRecords: widget.onViewRecords,
                    ),
                    if (widget.store.error case final message?)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: UiErrorText(message),
                      ),
                    SizedBox(height: compactHeader ? 12 : 24),
                  ],
                  if (widget.group case final group?) ...[
                    OutlinedButton.icon(
                      onPressed: () => _openGroupMembers(group),
                      icon: const Icon(Icons.people_outline),
                      label: const UiText('모임 멤버'),
                    ),
                    const SizedBox(height: 12),
                    GroupAnnouncements(
                      repository: widget.repository!,
                      group: group,
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (!isDetail)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          AppCopy.text(context, isGroup ? '모임 피드' : '기도 피드'),
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: forest,
                              ),
                        ),
                        if (hasFeed)
                          FilledButton.tonalIcon(
                            onPressed: _compose,
                            icon: const Icon(Icons.edit_outlined),
                            label: const UiText('기도제목 쓰기'),
                          ),
                        if (isGroup)
                          IconButton(
                            tooltip: AppCopy.text(context, '피드 새로고침'),
                            onPressed: _loading ? null : _load,
                            icon: const Icon(Icons.refresh),
                          ),
                      ],
                    ),
                  if (hasFeed &&
                      !isGroup &&
                      !isDetail &&
                      _recommendations.isNotEmpty)
                    _RecommendedPrayerMembers(
                      repository: widget.repository!,
                      members: _recommendations,
                      expanded: _showRecommendations,
                      onToggle: _toggleRecommendations,
                      busy: _followingUpdates,
                      onProfile: _openMember,
                      onFollow: (id) => _setFollowing(id, true),
                    ),
                  if (hasFeed && !isGroup && !isDetail) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        for (final (source, title) in [
                          (FeedSource.all, '기도 나눔'),
                          (FeedSource.groups, '내 모임 소식'),
                        ])
                          Expanded(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                border: Border(
                                  bottom: BorderSide(
                                    color: _source == source
                                        ? forest
                                        : const Color(0xFFE1DBCF),
                                    width: _source == source ? 3 : 1,
                                  ),
                                ),
                              ),
                              child: TextButton(
                                onPressed: () => _select(source),
                                child: UiText(
                                  title,
                                  style: TextStyle(
                                    fontWeight: _source == source
                                        ? FontWeight.w800
                                        : FontWeight.w500,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    Row(
                      children: [
                        DropdownButton<FeedSource>(
                          value: _source,
                          underline: const SizedBox.shrink(),
                          items: [
                            for (final source in FeedSource.values)
                              DropdownMenuItem(
                                value: source,
                                child: UiText(source.label),
                              ),
                          ],
                          onChanged: (source) {
                            if (source != null) _select(source);
                          },
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: AppCopy.text(context, '피드 새로고침'),
                          onPressed: _loading ? null : _load,
                          icon: const Icon(Icons.refresh),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 8),
                  if (_loading && topics.isEmpty)
                    const LinearProgressIndicator(),
                  if (!hasFeed)
                    const Paper(
                      child: UiText('로그인하면 나와 친구, 모임의 기도제목을 볼 수 있어요.'),
                    )
                  else if (!isDetail &&
                      !_loading &&
                      topics.isEmpty &&
                      _error == null)
                    Paper(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          uiHeading('아직 기도제목이 없어요'),
                          const SizedBox(height: 6),
                          note(
                            isGroup
                                ? '모임에 첫 기도제목을 나눠 보세요.'
                                : switch (_source) {
                                    FeedSource.mine => '첫 기도제목을 기록해 보세요.',
                                    FeedSource.saved =>
                                      '피드에서 저장한 기도제목을 여기에서 볼 수 있어요.',
                                    FeedSource.liked => '하트를 누른 기도제목이 여기에 모여요.',
                                    FeedSource.reposted =>
                                      '리포스트한 기도제목을 여기에서 볼 수 있어요.',
                                    _ =>
                                      '친구를 팔로우하거나 모임에 가입하면 공유한 기도제목이 여기에 모여요.',
                                  },
                          ),
                          if (!isGroup &&
                              [
                                FeedSource.all,
                                FeedSource.following,
                                FeedSource.groups,
                              ].contains(_source))
                            TextButton(
                              onPressed: widget.onOpenConnections,
                              child: const UiText('친구와 모임'),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: gutter),
              sliver: SliverList.builder(
                itemCount: topics.length,
                itemBuilder: (context, index) {
                  final topic = topics[index];
                  final authorId = topic.authorId;
                  final interactions = topic.interactions;
                  final disabled =
                      _loading || _pendingActions.contains(topic.id);
                  void save() => _updateTopic(
                    topic,
                    (repository) =>
                        repository.setBookmark(topic.id, !interactions.saved),
                  );
                  return Padding(
                    key: ValueKey(topic.id),
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _TopicCard(
                      topic: topic,
                      store: widget.store,
                      onOpen: isDetail ? null : () => _openTopic(topic),
                      repository: widget.repository!,
                      onAuthor: authorId == null
                          ? null
                          : () => _openMember(authorId),
                      onFollow:
                          authorId == null ||
                              topic.mine ||
                              _followingUpdates.contains(authorId)
                          ? null
                          : () =>
                                _setFollowing(authorId, !topic.authorFollowed),
                      onPray: () => _prayForTopic(topic),
                      onParticipants: () => openPage(
                        context,
                        PrayerParticipantsPage(
                          store: widget.store,
                          topic: topic,
                          repository: widget.repository!,
                          onFollowChanged: _followChanged,
                          nameDisplay: widget.store.feedNameDisplay,
                        ),
                      ),
                      onHearts: () => showHeartMembers(
                        context,
                        store: widget.store,
                        topic: topic,
                        repository: widget.repository!,
                        onFollowChanged: _followChanged,
                        nameDisplay: widget.store.feedNameDisplay,
                      ),
                      onReact: disabled
                          ? null
                          : () => _updateTopic(
                              topic,
                              (repository) => repository.setReaction(
                                topic.id,
                                interactions.myReaction ==
                                        FeedInteractions.heart
                                    ? null
                                    : FeedInteractions.heart,
                              ),
                            ),
                      onComments: disabled ? null : () => _openComments(topic),
                      onRepost: disabled
                          ? null
                          : () => _updateTopic(
                              topic,
                              (repository) => repository.setRepost(
                                topic.id,
                                !interactions.reposted,
                              ),
                            ),
                      onSave: disabled ? null : save,
                      onMenu: disabled
                          ? null
                          : () => _openTopicMenu(topic, save),
                    ),
                  );
                },
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 24),
              sliver: SliverList.list(
                children: [
                  if (_error case final message?) ...[
                    UiErrorText(
                      message,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                    TextButton(
                      onPressed: _load,
                      child: const UiText('다시 불러오기'),
                    ),
                  ] else if (_nextBefore != null)
                    OutlinedButton(
                      onPressed: _loading ? null : () => _load(more: true),
                      child: UiText(_loading ? '불러오는 중' : '이전 기도제목 더 보기'),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _PrayerLandscape extends StatelessWidget {
  const _PrayerLandscape();

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 86,
    child: CustomPaint(
      painter: const _LandscapePainter(),
      child: const Align(
        alignment: AlignmentDirectional.centerStart,
        child: Padding(
          padding: EdgeInsetsDirectional.only(start: 12, end: 70),
          child: UiText(
            '함께 기도하고, 끝까지 기도하는\n기도 커뮤니티 아멘모아',
            style: TextStyle(
              color: Color(0xFF303B28),
              fontSize: 15,
              height: 1.55,
            ),
          ),
        ),
      ),
    ),
  );
}

class _LandscapePainter extends CustomPainter {
  const _LandscapePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final paint = Paint();
    canvas.drawPath(
      Path()
        ..moveTo(w * .26, h)
        ..cubicTo(w * .47, h * .96, w * .63, h * .64, w * .75, h * .49)
        ..cubicTo(w * .83, h * .39, w * .85, h * .25, w, h * .56)
        ..lineTo(w, h)
        ..close(),
      paint..color = const Color(0xFFDDE0D0),
    );
    canvas.drawPath(
      Path()
        ..moveTo(w * .42, h)
        ..cubicTo(w * .60, h * .84, w * .76, h * .96, w * .84, h * .63)
        ..quadraticBezierTo(w * .90, h * .40, w, h * .67)
        ..lineTo(w, h)
        ..close(),
      paint..color = const Color(0xFFA9B395),
    );
    final x = w * .89;
    canvas.drawLine(
      Offset(x, h * .30),
      Offset(x, h * .54),
      paint
        ..color = const Color(0xFF637453)
        ..strokeWidth = 1.5,
    );
    canvas.drawLine(Offset(x - 6, h * .38), Offset(x + 6, h * .38), paint);
  }

  @override
  bool shouldRepaint(covariant _LandscapePainter oldDelegate) => false;
}

class _RecommendedPrayerMembers extends StatelessWidget {
  const _RecommendedPrayerMembers({
    required this.repository,
    required this.members,
    required this.expanded,
    required this.onToggle,
    required this.busy,
    required this.onProfile,
    required this.onFollow,
  });

  final PrayerFeedRepository repository;
  final List<FeedMember> members;
  final bool expanded;
  final VoidCallback onToggle;
  final Set<String> busy;
  final ValueChanged<String> onProfile, onFollow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Semantics(
            button: true,
            expanded: expanded,
            child: InkWell(
              onTap: onToggle,
              borderRadius: BorderRadius.circular(12),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: UiText(
                        '함께 기도할 사람',
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: forest,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Badge(
                      backgroundColor: theme.colorScheme.secondaryContainer,
                      textColor: theme.colorScheme.onSecondaryContainer,
                      label: Text('${members.length}'),
                    ),
                    Icon(
                      expanded ? Icons.expand_less : Icons.expand_more,
                      color: forest,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (expanded)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 10,
                children: [
                  for (final member in members)
                    Card(
                      margin: EdgeInsets.zero,
                      elevation: 0,
                      color: theme.colorScheme.surfaceContainerLow,
                      child: SizedBox(
                        width: 148,
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: Column(
                            children: [
                              InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => onProfile(member.id),
                                child: Padding(
                                  padding: const EdgeInsets.all(4),
                                  child: Column(
                                    spacing: 4,
                                    children: [
                                      FeedAvatar(
                                        repository: repository,
                                        memberId: member.id,
                                        version: member.avatarVersion,
                                        size: 42,
                                      ),
                                      Text(
                                        member.name?.trim().isNotEmpty == true
                                            ? member.name!
                                            : member.userName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.labelLarge,
                                      ),
                                      Text(
                                        '@${member.userName}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.bodySmall,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              FeedFollowButton(
                                following: false,
                                onPressed: busy.contains(member.id)
                                    ? null
                                    : () => onFollow(member.id),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _PrayerSummary extends StatelessWidget {
  const _PrayerSummary({
    required this.store,
    this.nickname,
    this.repository,
    this.onPublished,
    this.onViewRecords,
  });
  final PrayerStore store;
  final String? nickname;
  final PrayerFeedRepository? repository;
  final ValueChanged<FeedTopic>? onPublished;
  final VoidCallback? onViewRecords;

  @override
  Widget build(BuildContext context) {
    final seconds = store.todaySeconds;
    final goal = store.dailyPrayerGoalMinutes;
    final progress = goal > 0 ? (seconds / (goal * 60)).clamp(0.0, 1.0) : 0.0;
    final percent = (progress * 100).floor();
    final firstPrayer =
        store.loaded &&
        !store.recordsLoading &&
        store.recordError == null &&
        store.entries.isEmpty;
    final start = FilledButton.icon(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 46),
        backgroundColor: forest,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
      onPressed: () => openPage(
        context,
        SetupPage(
          store: store,
          initialTitle: firstPrayer ? '첫 기도' : null,
          onViewRecords: onViewRecords,
          repository: repository,
          onPublished: onPublished,
        ),
      ),
      icon: const Icon(Icons.play_circle_fill),
      label: const UiText('기도 시작'),
    );
    return Paper(
      color: const Color(0xFFF7F1E7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 4,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const UiText(
                '오늘 내가 모은 기도',
                style: TextStyle(color: forest, fontWeight: FontWeight.w700),
              ),
              PopupMenuButton<int>(
                tooltip: AppCopy.text(context, '하루 기도 목표'),
                initialValue: goal,
                onSelected: (minutes) {
                  unawaited(store.setDailyPrayerGoal(minutes));
                },
                itemBuilder: (context) => [
                  for (final minutes in dailyPrayerGoals)
                    CheckedPopupMenuItem(
                      value: minutes,
                      checked: minutes == goal,
                      child: UiText(
                        minutes == 0 ? '설정 안 함' : '{minutes}분',
                        values: {'minutes': minutes},
                      ),
                    ),
                ],
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4, vertical: 10),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.flag_outlined, size: 18, color: forest),
                      SizedBox(width: 6),
                      UiText(
                        '목표 설정',
                        style: TextStyle(
                          color: forest,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Icon(Icons.arrow_drop_down, size: 20, color: forest),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (nickname case final name? when !firstPrayer)
            UiText('{name}님', values: {'name': name}),
          const SizedBox(height: 4),
          LayoutBuilder(
            builder: (context, constraints) {
              final progressBlock = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    prayerDurationText(context, seconds),
                    style: Theme.of(context).textTheme.headlineMedium
                        ?.copyWith(color: forest, fontWeight: FontWeight.w800),
                  ),
                  if (goal > 0) ...[
                    const SizedBox(height: 12),
                    LinearProgressIndicator(
                      value: progress,
                      minHeight: 8,
                      borderRadius: BorderRadius.circular(8),
                      semanticsLabel: AppCopy.text(context, '하루 기도 목표'),
                      semanticsValue: '$percent%',
                    ),
                    const SizedBox(height: 6),
                    UiText(
                      percent == 100
                          ? '목표 {minutes}분 · 달성'
                          : '목표 {minutes}분 · {percent}%',
                      values: {'minutes': goal, 'percent': percent},
                      style: const TextStyle(
                        color: forest,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              );
              final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
              if (constraints.maxWidth < (268 * scale).clamp(268, 440)) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [progressBlock, start],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                spacing: 14,
                children: [
                  Expanded(child: progressBlock),
                  start,
                ],
              );
            },
          ),
          if (firstPrayer) ...[
            const SizedBox(height: 10),
            uiHeading('첫 기도를 시작해 보세요'),
            uiNote('기도를 마치면 오늘 기록에서 확인할 수 있어요.'),
          ],
        ],
      ),
    );
  }
}

enum _TopicMenuAction {
  basket,
  save,
  likes,
  shares,
  comments,
  visibility,
  edit,
  delete,
}

class _HeartTap extends StatefulWidget {
  const _HeartTap({
    required this.liked,
    required this.onOpen,
    required this.onReact,
    required this.child,
  });

  final bool liked;
  final VoidCallback? onOpen;
  final VoidCallback? onReact;
  final Widget child;

  @override
  State<_HeartTap> createState() => _HeartTapState();
}

class _HeartTapState extends State<_HeartTap>
    with SingleTickerProviderStateMixin {
  late final _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 560),
    value: 1,
  );
  bool _addingHeart = true;

  void _toggleHeart() {
    final react = widget.onReact;
    if (react == null) return;
    if (!MediaQuery.disableAnimationsOf(context)) {
      _addingHeart = !widget.liked;
      _animation.forward(from: 0);
    }
    react();
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      InkWell(
        onTap: widget.onOpen,
        onDoubleTap: widget.onReact == null ? null : _toggleHeart,
        child: widget.child,
      ),
      Positioned.fill(
        child: IgnorePointer(
          child: ExcludeSemantics(
            child: AnimatedBuilder(
              animation: _animation,
              builder: (context, _) {
                final time = _animation.value;
                if (time == 1) return const SizedBox.shrink();
                final scale = _addingHeart
                    ? 0.60 +
                          0.40 *
                              Curves.easeOutBack.transform(
                                (time * 3).clamp(0.0, 1.0),
                              )
                    : 1.12 - 0.58 * Curves.easeIn.transform(time);
                final opacity = time < 0.15
                    ? time / 0.15
                    : 1 - ((time - 0.45) / 0.55).clamp(0.0, 1.0);
                return Center(
                  child: Opacity(
                    opacity: opacity,
                    child: Transform.scale(
                      scale: scale,
                      child: Icon(
                        _addingHeart ? Icons.favorite : Icons.favorite_border,
                        color: const Color(0xFFE05275),
                        size: 64,
                        shadows: const [
                          Shadow(color: Colors.white, blurRadius: 10),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    ],
  );
}

class _TopicCard extends StatelessWidget {
  const _TopicCard({
    required this.topic,
    required this.store,
    required this.repository,
    required this.onAuthor,
    required this.onOpen,
    required this.onFollow,
    required this.onPray,
    required this.onParticipants,
    required this.onHearts,
    required this.onReact,
    required this.onComments,
    required this.onRepost,
    required this.onSave,
    required this.onMenu,
  });
  final FeedTopic topic;
  final PrayerStore store;
  final PrayerFeedRepository repository;
  final VoidCallback? onAuthor, onFollow, onOpen;
  final VoidCallback? onPray, onReact, onComments, onRepost, onSave, onMenu;
  final VoidCallback onParticipants;
  final VoidCallback onHearts;

  @override
  Widget build(BuildContext context) {
    final name = store.feedNameDisplay.format(topic.author, topic.authorName);
    final label =
        topic.groupName ?? AppCopy.text(context, topic.visibility.label);
    final interactions = topic.interactions;
    final liked = interactions.myReaction == FeedInteractions.heart;
    final heartCount = interactions.reactionCounts[FeedInteractions.heart] ?? 0;
    return Paper(
      feedRow: onOpen != null,
      color: onOpen != null ? Colors.transparent : const Color(0xFFFFFCF6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (topic.repostedBy case final person?)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: UiText('{name}님이 리포스트했어요', values: {'name': person}),
            ),
          if (onOpen == null) ...[
            Text(
              topic.title,
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                color: forest,
                fontWeight: FontWeight.w800,
                fontFamily: 'serif',
              ),
            ),
            const SizedBox(height: 18),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FeedAvatar(
                repository: repository,
                memberId: topic.authorId,
                version: topic.authorAvatarVersion,
                onTap: onAuthor,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    InkWell(
                      onTap: onAuthor,
                      child: Text(
                        topic.mine
                            ? AppCopy.text(context, '{name} · 나', {
                                'name': name,
                              })
                            : name,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        uiNote(label),
                        if (onOpen != null) FeedTimestamp(topic.createdAt),
                      ],
                    ),
                  ],
                ),
              ),
              if (!topic.mine && topic.authorId != null)
                FeedFollowButton(
                  following: topic.authorFollowed,
                  onPressed: onFollow,
                ),
              IconButton(
                tooltip: AppCopy.text(context, '기도제목 메뉴'),
                icon: const Icon(Icons.more_horiz),
                onPressed: onMenu,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Padding(
            padding: EdgeInsetsDirectional.only(start: onOpen != null ? 46 : 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _HeartTap(
                  liked: liked,
                  onOpen: onOpen,
                  onReact: onReact,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (onOpen != null)
                        Row(
                          children: [
                            Expanded(child: heading(topic.title)),
                            const Icon(Icons.chevron_right, size: 20),
                          ],
                        ),
                      if (onOpen == null) ...[
                        const Divider(color: Color(0xFFDED7CA)),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: AspectRatio(
                            aspectRatio: 1.65,
                            child: Image.asset(
                              'assets/design/prayer-forest.jpg',
                              fit: BoxFit.cover,
                              excludeFromSemantics: true,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                      if (topic.body.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        if (onOpen == null)
                          SelectableText(
                            topic.body,
                            style: const TextStyle(height: 1.6),
                          )
                        else
                          Text(
                            topic.body,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(height: 1.6),
                          ),
                      ],
                    ],
                  ),
                ),
                if (topic.tags.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [for (final tag in topic.tags) note('#$tag')],
                  ),
                ],
                const SizedBox(height: 6),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: AppCopy.text(
                            context,
                            liked ? '좋아요 취소' : '좋아요',
                          ),
                          icon: Icon(
                            liked ? Icons.favorite : Icons.favorite_border,
                          ),
                          color: liked
                              ? Theme.of(context).colorScheme.error
                              : null,
                          constraints: const BoxConstraints.tightFor(
                            width: 44,
                            height: 48,
                          ),
                          padding: const EdgeInsets.only(right: 3),
                          alignment: Alignment.centerRight,
                          onPressed: onReact,
                        ),
                        if (!topic.hideLikeCount)
                          Tooltip(
                            message: AppCopy.text(context, '하트를 누른 사람'),
                            child: TextButton(
                              onPressed: heartCount > 0 ? onHearts : null,
                              style: TextButton.styleFrom(
                                minimumSize: const Size(40, 48),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                alignment: Alignment.centerLeft,
                                padding: const EdgeInsets.only(
                                  left: 2,
                                  right: 4,
                                ),
                              ),
                              child: Text('$heartCount'),
                            ),
                          ),
                      ],
                    ),
                    _TopicAction(
                      label: topic.commentsEnabled
                          ? AppCopy.text(context, '댓글')
                          : AppCopy.text(context, '댓글 꺼짐'),
                      icon: Icons.chat_bubble_outline,
                      count: interactions.commentCount,
                      onPressed: onComments,
                    ),
                    if (topic.visibility != FeedVisibility.private)
                      _TopicAction(
                        label: interactions.reposted
                            ? AppCopy.text(context, '리포스트 취소')
                            : AppCopy.text(context, '리포스트'),
                        icon: Icons.repeat,
                        color: interactions.reposted ? forest : null,
                        count: topic.hideShareCount
                            ? null
                            : interactions.repostCount,
                        onPressed: onRepost,
                      ),
                    IconButton(
                      tooltip: AppCopy.text(
                        context,
                        interactions.saved ? '저장 취소' : '기도제목 저장',
                      ),
                      icon: Icon(
                        interactions.saved
                            ? Icons.bookmark
                            : Icons.bookmark_border,
                      ),
                      onPressed: onSave,
                    ),
                  ],
                ),
                if (!topic.hideLikeCount &&
                    interactions.followedHearts.isNotEmpty)
                  TextButton(
                    onPressed: onHearts,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      alignment: Alignment.centerLeft,
                    ),
                    child: Row(
                      children: [
                        for (final person in interactions.followedHearts)
                          Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: FeedAvatar(
                              repository: repository,
                              memberId: person.id,
                              version: person.avatarVersion,
                              size: 23,
                            ),
                          ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: UiText(
                            heartCount > interactions.followedHearts.length
                                ? '{names}님 외 {count}명이 하트를 눌렀어요'
                                : '{names}님이 하트를 눌렀어요',
                            values: {
                              'count':
                                  heartCount -
                                  interactions.followedHearts.length,
                              'names': interactions.followedHearts
                                  .map(
                                    (person) => store.feedNameDisplay.format(
                                      person.userName,
                                      person.name,
                                    ),
                                  )
                                  .join(', '),
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                if (interactions.prayerParticipantCount > 0)
                  TextButton(
                    onPressed: onParticipants,
                    child: Text(
                      AppCopy.text(context, '{count}명이 총 {time} 기도했어요', {
                        'count': interactions.prayerParticipantCount,
                        'time': prayerTimeLabel(
                          interactions.prayerSeconds,
                          english: AppCopy.isEnglish(context),
                        ),
                      }),
                    ),
                  ),
                if (onOpen != null)
                  FilledButton.tonalIcon(
                    onPressed: onPray,
                    icon: const Icon(
                      Icons.volunteer_activism_outlined,
                      size: 17,
                    ),
                    label: const UiText('이 제목으로 기도하기'),
                  )
                else ...[
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: onPray,
                      icon: const Icon(Icons.volunteer_activism_outlined),
                      label: const UiText('이 제목으로 기도하기'),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (onOpen == null) FeedTimestamp(topic.createdAt),
        ],
      ),
    );
  }
}

class _TopicAction extends StatelessWidget {
  const _TopicAction({
    required this.label,
    required this.icon,
    required this.count,
    required this.onPressed,
    this.color,
  });

  final String label;
  final IconData icon;
  final int? count;
  final VoidCallback? onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) => count == null
      ? IconButton(
          tooltip: label,
          icon: Icon(icon, color: color),
          onPressed: onPressed,
        )
      : Tooltip(
          message: AppCopy.text(context, label),
          child: TextButton.icon(
            onPressed: onPressed,
            icon: Icon(icon, color: color),
            label: Text('$count'),
          ),
        );
}
