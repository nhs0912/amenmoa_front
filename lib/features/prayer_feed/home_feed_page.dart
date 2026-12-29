import 'dart:async';

import 'member_safety.dart';

import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import 'world_prayers.dart';
import '../../app/discovery.dart';

import 'package:material_ui/material_ui.dart';

import '../../app/localization/app_language.dart';
import '../../shared/widgets/content_frame.dart';
import '../experience/experience.dart';
import '../prayer_topics/data/prayer_topic_repository.dart';
import 'community_picker.dart';
import 'feed_comments_page.dart';
import 'feed_member_page.dart';
import 'feed_presentation.dart';
import 'feed_text_input.dart';
import 'group_announcements.dart';
import 'prayer_participants_page.dart';
import 'prayer_answers.dart';
import 'prayer_feed.dart';
import 'reaction_buttons.dart';
import 'topic_composer_page.dart';

Future<void> openFeedTopic(
  BuildContext context, {
  required PrayerStore store,
  required PrayerFeedRepository repository,
  required String topicId,
  String? answerId,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => DetailScaffold(
      title: '기도제목 상세',
      child: HomeFeedPage(
        store: store,
        repository: repository,
        topicId: topicId,
        answerId: answerId,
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
    this.answerId,
  });

  final PrayerStore store;
  final PrayerFeedRepository? repository;
  final String? nickname;
  final VoidCallback? onOpenConnections;
  final VoidCallback? onViewRecords;
  final FeedGroup? group;
  final String? topicId, answerId;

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
    safetyRevision.addListener(_safetyChanged);
    WidgetsBinding.instance.addObserver(this);
    _clock = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
    unawaited(_load());
    unawaited(_loadRecommendations());
  }

  @override
  void dispose() {
    safetyRevision.removeListener(_safetyChanged);
    WidgetsBinding.instance.removeObserver(this);
    _clock.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  Widget answerSection(FeedTopic topic, double gutter) => SliverToBoxAdapter(
    child: Padding(
      padding: EdgeInsets.symmetric(horizontal: gutter),
      child: PrayerAnswersSection(
        key: ValueKey((topic.id, widget.answerId)),
        topic: topic,
        repository: widget.repository!,
        focus: widget.answerId,
        onComments: (answer, changed) =>
            _openComments(topic, answer: answer, changed: changed),
      ),
    ),
  );

  void _safetyChanged() {
    setState(() {
      _topics = [];
      _recommendations = [];
    });
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    await Future.wait([
      _load(),
      _loadRecommendations(),
      if (widget.topicId == null && widget.group == null)
        widget.store.refreshGoal(),
    ]);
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
                if (!topic.mine &&
                    widget.repository is ApiPrayerTopicRepository) ...[
                  item(
                    _TopicMenuAction.hide,
                    Icons.visibility_off_outlined,
                    '기도문 숨기기',
                  ),
                  item(_TopicMenuAction.report, Icons.flag_outlined, '기도문 신고'),
                  if (topic.authorId != null)
                    item(_TopicMenuAction.block, Icons.block, '사용자 차단'),
                ],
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
    ({FeedVisibility visibility, String? groupId, List<String>? recipientIds})?
    audience;
    switch (action) {
      case _TopicMenuAction.hide:
      case _TopicMenuAction.block:
      case _TopicMenuAction.report:
        final choice = switch (action) {
          _TopicMenuAction.block => SafetyAction.block,
          _TopicMenuAction.hide => SafetyAction.hide,
          _ => SafetyAction.report,
        };
        final done = await confirmSafety(
          context,
          widget.repository! as ApiPrayerTopicRepository,
          choice,
          choice == SafetyAction.block ? topic.authorId! : topic.id,
        );
        if (done && mounted && choice != SafetyAction.report) {
          widget.store.prayerBasket.removeWhere(
            (id, entry) =>
                id == topic.id ||
                (choice == SafetyAction.block && entry.author == topic.author),
          );
          await widget.store.save();
          if (mounted && widget.topicId != null) {
            Navigator.of(context).maybePop();
          }
        }
        return;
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
          recipientIds: audience?.recipientIds,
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

  Future<
    ({FeedVisibility visibility, String? groupId, List<String>? recipientIds})?
  >
  _chooseAudience(FeedTopic topic) {
    var visibility = topic.visibility;
    var groupId = topic.groupId;
    var recipients = Map<String, String>.of(topic.recipients);
    Future<List<FeedGroup>>? groups;
    return showDialog<
      ({FeedVisibility visibility, String? groupId, List<String>? recipientIds})
    >(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, updateDialog) {
          final isGroup = visibility == FeedVisibility.group;
          final isFriends = visibility == FeedVisibility.friends;
          if (isGroup) groups ??= widget.repository!.loadGroups();

          Widget dialog(Widget? extraPicker, {required bool canSave}) =>
              AlertDialog(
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
                          DropdownMenuItem(
                            value: scope,
                            child: UiText(scope.label),
                          ),
                      ],
                      onChanged: (scope) {
                        if (scope != null) {
                          updateDialog(() => visibility = scope);
                        }
                      },
                    ),
                    ?extraPicker,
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
                            recipientIds: isFriends
                                ? recipients.keys.toList()
                                : null,
                          ))
                        : null,
                    child: const UiText('저장'),
                  ),
                ],
              );

          if (isFriends) {
            return dialog(
              Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () async {
                        final picked = await pickCommunityMembers(
                          context,
                          widget.repository!,
                          recipients,
                        );
                        if (picked != null) {
                          updateDialog(() => recipients = picked);
                        }
                      },
                      icon: const Icon(Icons.person_add_alt, size: 18),
                      label: UiText(
                        recipients.isEmpty ? '공개할 친구 선택' : '선택한 친구 {count}명',
                        values: {'count': recipients.length},
                      ),
                    ),
                    if (recipients.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final entry in recipients.entries)
                            InputChip(
                              label: Text('@${entry.value}'),
                              onDeleted: () => updateDialog(
                                () => recipients.remove(entry.key),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              canSave: recipients.isNotEmpty,
            );
          }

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

  void _openComments(
    FeedTopic topic, {
    PrayerAnswer? answer,
    ValueChanged<int>? changed,
  }) {
    final repository = widget.repository;
    if (repository == null) return;
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        backgroundColor: Theme.of(context).colorScheme.surfaceContainerLowest,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        constraints: const BoxConstraints(maxWidth: 640),
        builder: (context) {
          // Use the sheet's actual constraints, including its handle and safe area.
          // Move the composer with the keyboard in the same layout pass.
          final keyboardHeight = MediaQuery.viewInsetsOf(context).bottom;
          return Padding(
            padding: EdgeInsets.only(bottom: keyboardHeight),
            child: MediaQuery.removeViewInsets(
              context: context,
              removeBottom: true,
              child: FractionallySizedBox(
                heightFactor: keyboardHeight > 0 ? 1 : 0.85,
                child: FeedCommentsPage(
                  answer: answer,
                  store: widget.store,
                  topic: topic,
                  repository: repository,
                  nameDisplay: widget.store.feedNameDisplay,
                  onFollowChanged: _followChanged,
                  onChanged:
                      changed ??
                      (delta) {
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
        },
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
      final choice = await showDialog<({GroupMember member, bool remove})>(
        context: context,
        builder: (_) => _GroupMembersDialog(group: group, members: members),
      );
      if (!mounted || choice == null) return;
      final successor = choice.member;
      if (choice.remove) {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            scrollable: true,
            title: const UiText('멤버를 내보낼까요?'),
            content: UiText(
              '{name}님을 {group} 모임에서 내보내면 모임 글을 볼 수 없어요. 다시 가입하려면 승인이 필요해요.',
              values: {
                'name': successor.nickname == null
                    ? successor.name ?? AppCopy.text(context, '선택한 멤버')
                    : '@${successor.nickname}',
                'group': group.name,
              },
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const UiText('취소'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.error,
                ),
                onPressed: () => Navigator.pop(dialog, true),
                child: const UiText('내보내기'),
              ),
            ],
          ),
        );
        if (!mounted || confirmed != true) return;
        await repository.removeGroupMember(group.id, successor.id);
        if (!mounted) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: UiText('멤버를 내보냈어요.')));
        await _load();
        return;
      }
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
                    const WorldPrayers(),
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
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            AppCopy.text(context, isGroup ? '모임 피드' : '기도 피드'),
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.4,
                            ),
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (hasFeed)
                                FilledButton.tonalIcon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: const Color(0xFFE9F1E3),
                                    foregroundColor: forest,
                                    side: const BorderSide(
                                      color: Color(0xFFCCE0C1),
                                    ),
                                    minimumSize: const Size(0, 40),
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 9,
                                    ),
                                    shape: const StadiumBorder(),
                                    textStyle: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  onPressed: _compose,
                                  icon: const Icon(
                                    Icons.edit_outlined,
                                    size: 17,
                                  ),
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
                        ],
                      ),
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
                    const SizedBox(height: 10),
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
                                        ? Theme.of(context).colorScheme.primary
                                        : const Color(0xFFE3DDD1),
                                    width: _source == source ? 2.5 : 1,
                                  ),
                                ),
                              ),
                              child: TextButton(
                                style: TextButton.styleFrom(
                                  foregroundColor: _source == source
                                      ? Theme.of(context).colorScheme.primary
                                      : Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant,
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 10,
                                  ),
                                ),
                                onPressed: () => _select(source),
                                child: UiText(
                                  title,
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: _source == source
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: Theme.of(context)
                                .colorScheme
                                .surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: const Color(0xFFE3DDD0)),
                          ),
                          child: DropdownButton<FeedSource>(
                            value: _source,
                            isDense: true,
                            underline: const SizedBox.shrink(),
                            icon: const Icon(
                              Icons.arrow_drop_down,
                              size: 20,
                              color: forest,
                            ),
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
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
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: AppCopy.text(context, '피드 새로고침'),
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          visualDensity: VisualDensity.compact,
                          onPressed: _loading ? null : _load,
                          icon: const Icon(Icons.refresh, size: 20),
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
            if (isDetail &&
                topics.isNotEmpty &&
                !topics.first.reported &&
                widget.answerId != null)
              answerSection(topics.first, gutter),
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: gutter),
              sliver: SliverList.builder(
                itemCount: topics.length,
                itemBuilder: (context, index) {
                  final topic = topics[index];
                  if (topic.reported) {
                    return const Card(
                      child: ListTile(
                        leading: Icon(Icons.flag_outlined),
                        title: UiText('신고 처리된 기도문입니다'),
                      ),
                    );
                  }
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
                    padding: const EdgeInsets.only(bottom: 14),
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
                      onReaction: disabled
                          ? null
                          : (code) => _updateTopic(
                              topic,
                              (repository) => repository.setReaction(
                                topic.id,
                                interactions.myReaction == code ? null : code,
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
            if (isDetail &&
                topics.isNotEmpty &&
                !topics.first.reported &&
                widget.answerId == null)
              answerSection(topics.first, gutter),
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
            style: TextStyle(fontSize: 15, height: 1.55),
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
    final end = (w - 18).clamp(w * .75, w);
    final paint = Paint();
    canvas.drawPath(
      Path()
        ..moveTo(w * .24, h)
        ..cubicTo(w * .45, h * .96, w * .61, h * .60, w * .74, h * .45)
        ..cubicTo(w * .83, h * .34, w * .92, h * .42, end, h)
        ..close(),
      paint..color = const Color(0xFFDDE0D0),
    );
    canvas.drawPath(
      Path()
        ..moveTo(w * .40, h)
        ..cubicTo(w * .58, h * .84, w * .72, h * .92, w * .81, h * .62)
        ..cubicTo(w * .87, h * .43, w * .94, h * .58, end, h)
        ..close(),
      paint..color = const Color(0xFFA9B395),
    );
    final x = w * .84;
    canvas.drawLine(
      Offset(x, h * .28),
      Offset(x, h * .51),
      paint
        ..color = const Color(0xFF637453)
        ..strokeWidth = 1.5,
    );
    canvas.drawLine(Offset(x - 6, h * .36), Offset(x + 6, h * .36), paint);
  }

  @override
  bool shouldRepaint(covariant _LandscapePainter oldDelegate) => false;
}

class _GroupMembersDialog extends StatelessWidget {
  const _GroupMembersDialog({required this.group, required this.members});

  final FeedGroup group;
  final List<GroupMember> members;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final canManage = members.any((m) => m.mine && m.owner);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      backgroundColor: colors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        key: const ValueKey('group-members-panel'),
        constraints: BoxConstraints(
          maxWidth: 440,
          maxHeight: MediaQuery.sizeOf(context).height * .8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 8, 14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          group.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: colors.primary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Flexible(
                              child: UiText(
                                '모임 멤버',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleLarge?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            _badge(context, members.length.toString()),
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: AppCopy.text(context, '닫기'),
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: ListView.separated(
                primary: false,
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 6),
                itemCount: members.length,
                separatorBuilder: (_, _) =>
                    const Divider(height: 1, indent: 74, endIndent: 20),
                itemBuilder: (context, index) =>
                    _memberRow(context, members[index], canManage),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _badge(BuildContext context, String label) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: colors.primaryContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: colors.onPrimaryContainer,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _memberRow(BuildContext context, GroupMember member, bool canManage) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final name = member.name?.trim() ?? '';
    final nickname = member.nickname?.trim() ?? '';
    final label = name.isNotEmpty
        ? name
        : nickname.isNotEmpty
        ? '@$nickname'
        : AppCopy.text(context, '멤버');
    final initial = name.isEmpty ? nickname : name;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 8, 10),
      child: Row(
        children: [
          ExcludeSemantics(
            child: CircleAvatar(
              radius: 21,
              backgroundColor: member.owner
                  ? colors.primary
                  : colors.secondaryContainer,
              foregroundColor: member.owner
                  ? colors.onPrimary
                  : colors.onSecondaryContainer,
              child: initial.isEmpty
                  ? const Icon(Icons.person_outline)
                  : Text(initial.characters.first),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    if (member.mine) ...[
                      const SizedBox(width: 6),
                      UiText(
                        '나',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.primary,
                        ),
                      ),
                    ],
                  ],
                ),
                if (name.isNotEmpty && nickname.isNotEmpty)
                  Text(
                    '@$nickname',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          if (member.owner)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: _badge(context, AppCopy.text(context, '모임장')),
            )
          else if (canManage && !member.mine)
            PopupMenuButton<bool>(
              tooltip: AppCopy.text(context, '멤버 관리'),
              icon: const Icon(Icons.more_horiz),
              onSelected: (remove) =>
                  Navigator.pop(context, (member: member, remove: remove)),
              itemBuilder: (_) => [
                const PopupMenuItem(value: false, child: UiText('모임장 넘기기')),
                PopupMenuItem(
                  value: true,
                  child: UiText('내보내기', style: TextStyle(color: colors.error)),
                ),
              ],
            ),
        ],
      ),
    );
  }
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
                          color: theme.colorScheme.primary,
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
                      color: theme.colorScheme.primary,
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
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        backgroundColor: forest,
        foregroundColor: Colors.white,
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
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
      icon: const Icon(Icons.play_circle_fill, size: 20),
      label: const UiText('기도 시작'),
    );
    return Paper(
      color: const Color(0xFFF6F1E6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              spacing: 12,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const UiText(
                      '오늘 내가 모은 기도',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (nickname case final name? when !firstPrayer)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: UiText(
                          '{name}님',
                          values: {'name': name},
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                  ],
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
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEDE6D7),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: const Color(0xFFDFD6C3)),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.flag_outlined, size: 16, color: forest),
                        SizedBox(width: 5),
                        UiText(
                          '목표 설정',
                          style: TextStyle(
                            color: forest,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Icon(Icons.arrow_drop_down, size: 18, color: forest),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final progressBlock = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    prayerDurationText(context, seconds),
                    style: const TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.6,
                      height: 1.2,
                    ),
                  ),
                  if (goal > 0) ...[
                    const SizedBox(height: 10),
                    LinearProgressIndicator(
                      value: progress,
                      minHeight: 7,
                      backgroundColor: const Color(0xFFDCE3D3),
                      color: forest,
                      borderRadius: BorderRadius.circular(999),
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
                        fontSize: 13,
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
                  spacing: 10,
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
  block,
  hide,
  report,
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
    this.borderRadius,
  });

  final bool liked;
  final VoidCallback? onOpen;
  final VoidCallback? onReact;
  final Widget child;
  final BorderRadius? borderRadius;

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
        borderRadius: widget.borderRadius,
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
    required this.onReaction,
    required this.onComments,
    required this.onRepost,
    required this.onSave,
    required this.onMenu,
  });
  final FeedTopic topic;
  final PrayerStore store;
  final PrayerFeedRepository repository;
  final VoidCallback? onAuthor, onFollow, onOpen;
  final ValueChanged<String>? onReaction;
  VoidCallback? get onReact =>
      onReaction == null ? null : () => onReaction!(FeedInteractions.heart);
  final VoidCallback? onPray, onComments, onRepost, onSave, onMenu;
  final VoidCallback onParticipants;
  final VoidCallback onHearts;

  IconData get _contextIcon {
    if (topic.groupName != null) return Icons.groups_outlined;
    return switch (topic.visibility) {
      FeedVisibility.public => Icons.public_outlined,
      FeedVisibility.followers => Icons.people_outline,
      FeedVisibility.friends => Icons.person_outline,
      FeedVisibility.private => Icons.lock_outline,
      FeedVisibility.group => Icons.groups_outlined,
    };
  }

  @override
  Widget build(BuildContext context) {
    final name = store.feedNameDisplay.format(topic.author, topic.authorName);
    final label =
        topic.groupName ?? AppCopy.text(context, topic.visibility.label);
    final isGroupPost = topic.groupName != null;
    final interactions = topic.interactions;
    final liked = interactions.myReaction == FeedInteractions.heart;
    final heartCount = interactions.reactionCounts[FeedInteractions.heart] ?? 0;
    final isFeedList = onOpen != null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final scaledBody = MediaQuery.textScalerOf(context).scale(14);
        final compact = constraints.maxWidth < 360;
        final largeText = scaledBody >= 18 || constraints.maxWidth < 340;
        final horizontalPadding = compact ? 16.0 : 20.0;
        final verticalPadding = compact ? 16.0 : 20.0;
        final canFollow = !topic.mine && topic.authorId != null;

        final followAction = FeedFollowButton(
          compact: true,
          following: topic.authorFollowed,
          onPressed: onFollow == null
              ? null
              : () async {
                  if (topic.authorFollowed) {
                    final confirmed = await showDialog<bool>(
                      context: context,
                      builder: (dialog) => AlertDialog(
                        scrollable: true,
                        title: const UiText('팔로우 취소'),
                        content: Text(
                          AppCopy.text(dialog, '{name}님의 팔로우를 취소할까요?', {
                            'name': name,
                          }),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(dialog, false),
                            child: const UiText('닫기'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(dialog, true),
                            child: const UiText('팔로우 취소'),
                          ),
                        ],
                      ),
                    );
                    if (!context.mounted || confirmed != true) return;
                  }
                  onFollow?.call();
                },
        );

        final contextMeta = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              _contextIcon,
              size: 13.5,
              color: isGroupPost
                  ? Theme.of(context).colorScheme.primary
                  : Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: isGroupPost
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 12.5,
                  fontWeight: isGroupPost ? FontWeight.w700 : FontWeight.w500,
                  height: 1.25,
                ),
              ),
            ),
          ],
        );

        final reactionAction = ReactionSummary(
          selected: interactions.myReaction,
          counts: interactions.reactionCounts,
          hidden: topic.hideLikeCount,
          onReact: onReaction,
        );
        final peopleAction = ReactionPeople(
          counts: interactions.reactionCounts,
          onPeople: () => showHeartMembers(
            context,
            onComments: onComments,
            commentCount: interactions.commentCount,
            topic: topic,
            repository: repository,
            nameDisplay: store.feedNameDisplay,
            store: store,
            counts: interactions.reactionCounts,
          ),
        );

        final commentAction = _TopicAction(
          label: topic.commentsEnabled
              ? AppCopy.text(context, '댓글')
              : AppCopy.text(context, '댓글 꺼짐'),
          icon: Icons.chat_bubble_outline,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          count: interactions.commentCount,
          onPressed: onComments,
        );

        final repostAction =
            topic.visibility != FeedVisibility.private &&
                topic.visibility != FeedVisibility.friends
            ? _TopicAction(
                label: interactions.reposted
                    ? AppCopy.text(context, '리포스트 취소')
                    : AppCopy.text(context, '리포스트'),
                icon: Icons.repeat,
                color: interactions.reposted
                    ? Theme.of(context).colorScheme.primary
                    : Theme.of(context).colorScheme.onSurfaceVariant,
                count: topic.hideShareCount ? null : interactions.repostCount,
                onPressed: onRepost,
                onCount: topic.hideShareCount || interactions.repostCount == 0
                    ? null
                    : () => showHeartMembers(
                        context,
                        topic: topic,
                        repository: repository,
                        nameDisplay: store.feedNameDisplay,
                        store: store,
                        shares: true,
                      ),
              )
            : null;

        final readers = Tooltip(
          message: AppCopy.text(context, '읽은 사람'),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.visibility_outlined, size: 19),
                const SizedBox(width: 5),
                Text('${topic.readerCount}'),
              ],
            ),
          ),
        );
        final bookmarkAction = IconButton(
          tooltip: AppCopy.text(
            context,
            interactions.saved ? '저장 취소' : '기도제목 저장',
          ),
          icon: Icon(
            interactions.saved ? Icons.bookmark : Icons.bookmark_border,
            size: 21,
          ),
          color: interactions.saved
              ? Theme.of(context).colorScheme.primary
              : Theme.of(context).colorScheme.onSurfaceVariant,
          constraints: const BoxConstraints.tightFor(width: 40, height: 42),
          onPressed: onSave,
        );

        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            boxShadow: const [
              BoxShadow(
                color: Color(0x08163F34),
                blurRadius: 14,
                offset: Offset(0, 3),
              ),
            ],
          ),
          child: Material(
            color: Theme.of(context).colorScheme.surfaceContainerLowest,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                horizontalPadding,
                verticalPadding,
                horizontalPadding,
                verticalPadding - 2,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (topic.repostedBy case final person?)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        children: [
                          const Icon(Icons.repeat, size: 15),
                          const SizedBox(width: 6),
                          Expanded(
                            child: UiText(
                              '{name}님이 리포스트했어요',
                              values: {'name': person},
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      FeedAvatar(
                        repository: repository,
                        memberId: topic.authorId,
                        version: topic.authorAvatarVersion,
                        onTap: onAuthor,
                        size: 38,
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            LayoutBuilder(
                              builder: (context, header) => Row(
                                children: [
                                  Flexible(
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(6),
                                      onTap: onAuthor,
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 1,
                                        ),
                                        child: Text(
                                          topic.mine
                                              ? AppCopy.text(
                                                  context,
                                                  '{name} · 나',
                                                  {'name': name},
                                                )
                                              : name,
                                          maxLines: canFollow ? 1 : null,
                                          overflow: canFollow
                                              ? TextOverflow.ellipsis
                                              : null,
                                          style: const TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w700,
                                            height: 1.28,
                                            letterSpacing: -0.2,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (canFollow) ...[
                                    const SizedBox(width: 14),
                                    ConstrainedBox(
                                      constraints: BoxConstraints(
                                        maxWidth: header.maxWidth * .55,
                                      ),
                                      child: followAction,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(height: 2),
                            Wrap(
                              spacing: 4,
                              runSpacing: 2,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                contextMeta,
                                const Text(
                                  '·',
                                  style: TextStyle(
                                    color: Color(0xFF98A79F),
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                FeedTimestamp(topic.createdAt),
                              ],
                            ),
                          ],
                        ),
                      ),
                      if (canFollow) const SizedBox(width: 10),
                      IconButton(
                        tooltip: AppCopy.text(context, '기도제목 메뉴'),
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        visualDensity: VisualDensity.standard,
                        constraints: const BoxConstraints.tightFor(
                          width: 48,
                          height: 48,
                        ),
                        icon: const Icon(Icons.more_horiz),
                        onPressed: onMenu,
                      ),
                    ],
                  ),
                  SizedBox(height: isFeedList ? 14 : 16),
                  if (isFeedList && topic.latestAnswerId != null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        style: TextButton.styleFrom(
                          backgroundColor: Theme.of(context)
                              .colorScheme
                              .secondaryContainer,
                          foregroundColor: Theme.of(context)
                              .colorScheme
                              .onSecondaryContainer,
                        ),
                        icon: const Icon(Icons.auto_awesome, size: 17),
                        label: const Text('기도응답 읽기 ›'),
                        onPressed: () => openFeedTopic(
                          context,
                          store: store,
                          repository: repository,
                          topicId: topic.id,
                          answerId: topic.latestAnswerId,
                        ),
                      ),
                    ),
                  if (isFeedList)
                    _HeartTap(
                      liked: liked,
                      onOpen: onOpen,
                      onReact: onReact,
                      borderRadius: BorderRadius.circular(12),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: MentionText(
                                    topic.title,
                                    style: const TextStyle(
                                      fontSize: 18.5,
                                      fontWeight: FontWeight.w800,
                                      height: 1.42,
                                      letterSpacing: -0.35,
                                    ),
                                    onTapMention: (userName) =>
                                        openMentionProfile(
                                          context,
                                          repository: repository,
                                          userName: userName,
                                          store: store,
                                        ),
                                  ),
                                ),
                                const Padding(
                                  padding: EdgeInsets.only(top: 4, left: 8),
                                  child: Icon(
                                    Icons.chevron_right,
                                    size: 20,
                                    color: Color(0xFF95A59C),
                                  ),
                                ),
                              ],
                            ),
                            if (topic.body.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              MentionText(
                                topic.body,
                                maxLines: largeText ? 5 : 4,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 15.5,
                                  height: 1.68,
                                  letterSpacing: -0.1,
                                ),
                                onTapMention: (userName) => openMentionProfile(
                                  context,
                                  repository: repository,
                                  userName: userName,
                                  store: store,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    )
                  else
                    _HeartTap(
                      liked: liked,
                      onOpen: onOpen,
                      onReact: onReact,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Divider(height: 1),
                          const SizedBox(height: 16),
                          MentionText(
                            topic.title,
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              height: 1.4,
                              letterSpacing: -0.35,
                            ),
                            onTapMention: (userName) => openMentionProfile(
                              context,
                              repository: repository,
                              userName: userName,
                              store: store,
                            ),
                          ),
                          if (topic.body.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            MentionText(
                              topic.body,
                              style: const TextStyle(
                                fontSize: 16,
                                height: 1.78,
                                letterSpacing: -0.1,
                              ),
                              onTapMention: (userName) => openMentionProfile(
                                context,
                                repository: repository,
                                userName: userName,
                                store: store,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  if (topic.tags.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final tag in topic.tags)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF2F6EE),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              feedTagLabel(tag),
                              style: const TextStyle(
                                color: Color(0xFF2D5B4B),
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                height: 1.25,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      for (final action in <Widget>[
                        reactionAction,
                        commentAction,
                        ?repostAction,
                        readers,
                        bookmarkAction,
                        if (topic.visibility != FeedVisibility.group &&
                            topic.mine &&
                            repository is ApiPrayerTopicRepository)
                          IconButton(
                            tooltip: AppCopy.text(context, '공유하기'),
                            icon: const Icon(Icons.share_outlined, size: 20),
                            onPressed: () =>
                                _sharePrayer(context, topic, repository),
                          ),
                        if (!topic.hideLikeCount &&
                            interactions.reactionCounts.values.any(
                              (n) => n > 0,
                            ))
                          peopleAction,
                      ])
                        Expanded(
                          flex:
                              action == peopleAction &&
                                  interactions.reactionCounts.length > 1
                              ? 3
                              : 2,
                          child: SizedBox(
                            height: 48,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: action,
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (!topic.hideLikeCount &&
                      interactions.followedHearts.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    TextButton(
                      onPressed: onHearts,
                      style: TextButton.styleFrom(
                        foregroundColor: Theme.of(context)
                            .colorScheme
                            .onSurfaceVariant,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                        minimumSize: const Size(0, 32),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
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
                                size: 21,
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
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  const Divider(height: 1),
                  const SizedBox(height: 10),
                  if (interactions.prayerParticipantCount + topic.guestCount >
                      0)
                    PrayerCountRow(
                      seconds: interactions.prayerSeconds + topic.guestSeconds,
                      count:
                          interactions.prayerParticipantCount +
                          topic.guestCount,
                      onTap: onParticipants,
                    ),
                  if (isFeedList)
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.tonalIcon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFEAF2E5),
                          foregroundColor: forest,
                          minimumSize: const Size(double.infinity, 46),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 11,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(13),
                          ),
                          textStyle: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        onPressed: onPray,
                        icon: const Icon(
                          Icons.volunteer_activism_outlined,
                          size: 18,
                        ),
                        label: const UiText('이 제목으로 기도하기'),
                      ),
                    )
                  else ...[
                    const SizedBox(height: 4),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: forest,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(double.infinity, 50),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          textStyle: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        onPressed: onPray,
                        icon: const Icon(
                          Icons.volunteer_activism_outlined,
                          size: 19,
                        ),
                        label: const UiText('이 제목으로 기도하기'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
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
    this.onCount,
  });

  final String label;
  final IconData icon;
  final int? count;
  final VoidCallback? onPressed, onCount;
  final Color? color;

  @override
  Widget build(BuildContext context) => count == null
      ? IconButton(
          tooltip: label,
          icon: Icon(icon, size: 20, color: color),
          constraints: const BoxConstraints.tightFor(width: 38, height: 42),
          onPressed: onPressed,
        )
      : Tooltip(
          message: AppCopy.text(context, label),
          child: TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor:
                  color ?? Theme.of(context).colorScheme.onSurfaceVariant,
              minimumSize: const Size(0, 42),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: const EdgeInsets.symmetric(horizontal: 9),
              textStyle: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            onPressed: onPressed,
            icon: Icon(icon, size: 20, color: color),
            label: onCount == null
                ? Text('$count')
                : GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onCount,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 10,
                      ),
                      child: Text('$count'),
                    ),
                  ),
          ),
        );
}

Future<void> _sharePrayer(
  BuildContext context,
  FeedTopic topic,
  PrayerFeedRepository repository,
) async {
  if (!topic.mine ||
      topic.visibility == FeedVisibility.group ||
      repository is! ApiPrayerTopicRepository) {
    return;
  }
  final messenger = ScaffoldMessenger.of(context);
  final enable = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      scrollable: true,
      title: const UiText('외부 공유 관리'),
      content: const UiText(
        '링크를 가진 누구나 24시간 동안 로그인 없이 제목과 본문을 볼 수 있어요. 개인정보와 당사자의 동의를 확인해 주세요. 새 링크를 만들면 이전 링크는 만료돼요.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog),
          child: const UiText('취소'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(dialog, false),
          child: const UiText('기존 링크 해제'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialog, true),
          child: const UiText('24시간 공유 허용'),
        ),
      ],
    ),
  );
  if (enable == null || !context.mounted) return;
  final String? token;
  try {
    token = await repository.externalShare(topic.id, enable);
  } on PrayerTopicFailure {
    if (context.mounted) {
      messenger.showSnackBar(
        const SnackBar(content: UiText('공유 설정을 변경하지 못했어요.')),
      );
    }
    return;
  }
  if (!context.mounted) return;
  if (token == null) {
    messenger.showSnackBar(const SnackBar(content: UiText('외부 공유 링크를 해제했어요.')));
    return;
  }
  final origin = repository.baseUri;
  final url = origin.resolve('/api/v1/pray/$token').toString();
  await showModalBottomSheet<void>(
    context: context,
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Padding(
            padding: EdgeInsets.all(16),
            child: UiText('링크를 받은 누구나 기도제목과 본문을 읽고 로그인 없이 기도할 수 있어요.'),
          ),
          ListTile(
            leading: const Icon(Icons.share_outlined),
            title: const UiText('다른 앱으로 공유'),
            onTap: () async {
              final shared = await shareLink(url, 'share');
              if (!sheet.mounted) return;
              if (shared) {
                Navigator.pop(sheet);
              } else {
                messenger.showSnackBar(
                  const SnackBar(
                    content: UiText('공유가 완료되지 않았어요. 링크 복사를 이용해 주세요.'),
                  ),
                );
                Navigator.pop(sheet);
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.copy),
            title: const UiText('링크 복사'),
            onTap: () async {
              await Clipboard.setData(ClipboardData(text: url));
              if (!sheet.mounted) return;
              Navigator.pop(sheet);
              messenger.showSnackBar(
                const SnackBar(content: UiText('기도 링크를 복사했어요.')),
              );
            },
          ),
        ],
      ),
    ),
  );
}
