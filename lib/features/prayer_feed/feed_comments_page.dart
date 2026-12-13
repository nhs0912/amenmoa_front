import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/localization/app_language.dart';
import '../experience/experience.dart';
import '../prayer_topics/data/prayer_topic_repository.dart';
import 'feed_member_page.dart';
import 'feed_presentation.dart';
import 'feed_text_input.dart';
import 'prayer_participants_page.dart';
import 'prayer_feed.dart';
import 'mention_suggestions.dart';

class FeedCommentsPage extends StatefulWidget {
  const FeedCommentsPage({
    super.key,
    required this.topic,
    required this.repository,
    required this.onChanged,
    this.onFollowChanged,
    this.store,
    this.nameDisplay = FeedNameDisplay.userName,
    this.onViewTopic,
    this.highlightedCommentId,
  });

  final FeedTopic topic;
  final PrayerStore? store;
  final PrayerFeedRepository repository;
  final ValueChanged<int> onChanged;
  final ValueChanged<FeedMember>? onFollowChanged;
  final FeedNameDisplay nameDisplay;
  final VoidCallback? onViewTopic;
  final String? highlightedCommentId;

  @override
  State<FeedCommentsPage> createState() => _FeedCommentsPageState();
}

class _FeedCommentsPageState extends State<FeedCommentsPage> {
  final _body = MentionEditingController();
  final _bodyFocus = FocusNode();
  FeedComment? _replyTo;
  List<FeedComment> _comments = [];
  String? _before, _error, _loadError;
  ({String body, String? parentId, String requestId})? _lastSubmission;
  bool _loading = true;
  bool _saving = false;
  String? _deleting;
  final _heartUpdates = <String>{};

  bool get _busy => _loading || _saving || _deleting != null;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _body.dispose();
    _bodyFocus.dispose();
    super.dispose();
  }

  String _message(Object error, String fallback) =>
      error is PrayerTopicFailure ? error.message : fallback;

  Future<void> _load({bool more = false}) async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final page = await widget.repository.loadComments(
        widget.topic.id,
        before: more ? _before : null,
      );
      if (!mounted) return;
      setState(() {
        _comments = more ? [..._comments, ...page.items] : page.items;
        _before = page.nextBefore;
      });
    } on Object catch (error) {
      if (mounted) {
        setState(() => _loadError = _message(error, '댓글을 불러오지 못했어요.'));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _submit() async {
    final body = _body.text.trim();
    if (body.isEmpty || (_replyTo != null && body == '@${_replyTo!.author}')) {
      setState(() => _error = '댓글을 입력해 주세요.');
      return;
    }
    final parentId = _replyTo?.id;
    final previous = _lastSubmission;
    final requestId =
        previous != null &&
            previous.body == body &&
            previous.parentId == parentId
        ? previous.requestId
        : newFeedRequestId();
    final onChanged = widget.onChanged;
    setState(() {
      _saving = true;
      _error = null;
      _lastSubmission = (body: body, parentId: parentId, requestId: requestId);
    });
    try {
      final comment = await widget.repository.addComment(
        widget.topic.id,
        requestId: requestId,
        body: body,
        parentId: parentId,
      );
      if (!_comments.any((item) => item.id == comment.id)) {
        onChanged(1);
        if (mounted) setState(() => _comments = [comment, ..._comments]);
      }
      if (mounted) {
        setState(() => _replyTo = null);
        _lastSubmission = null;
        _body.clear();
        FocusScope.of(context).unfocus();
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() => _error = _message(error, '댓글을 저장하지 못했어요.'));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _setReply(FeedComment? comment) {
    final oldPrefix = _replyTo == null ? '' : '@${_replyTo!.author} ';
    final draft = _body.text.startsWith(oldPrefix)
        ? _body.text.substring(oldPrefix.length)
        : _body.text;
    final prefix = comment == null ? '' : '@${comment.author} ';
    setState(() => _replyTo = comment);
    _body.value = TextEditingValue(
      text: '$prefix$draft',
      selection: TextSelection.collapsed(offset: prefix.length + draft.length),
    );
    if (comment != null) _bodyFocus.requestFocus();
  }

  Future<void> _remove(FeedComment comment) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const UiText('댓글을 삭제할까요?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const UiText('취소'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const UiText('삭제'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    final onChanged = widget.onChanged;
    setState(() {
      _deleting = comment.id;
      _error = null;
    });
    try {
      await widget.repository.deleteComment(widget.topic.id, comment.id);
      onChanged(-1);
      if (mounted) {
        if (_replyTo?.id == comment.id) _setReply(null);
        await _load();
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() => _error = _message(error, '댓글을 삭제하지 못했어요.'));
      }
    } finally {
      if (mounted) setState(() => _deleting = null);
    }
  }

  Future<void> _toggleHeart(FeedComment comment) async {
    if (!_heartUpdates.add(comment.id)) return;
    setState(() {});
    try {
      final updated = await widget.repository.setCommentHeart(
        widget.topic.id,
        comment.id,
        !comment.hearted,
      );
      if (mounted) {
        setState(
          () => _comments = [
            for (final item in _comments)
              item.id == updated.id ? updated : item,
          ],
        );
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() => _error = _message(error, '댓글 하트를 저장하지 못했어요.'));
      }
    } finally {
      if (mounted) setState(() => _heartUpdates.remove(comment.id));
    }
  }

  Widget _comment(FeedComment comment) {
    final name = widget.nameDisplay.format(comment.author, comment.authorName);
    final id = comment.authorId;
    final isAuthor = widget.topic.authorId == null
        ? comment.author == widget.topic.author
        : id == widget.topic.authorId;
    void openMember() => openPage(
      context,
      FeedMemberPage(
        repository: widget.repository,
        memberId: id,
        store: widget.store,
        nameDisplay: widget.nameDisplay,
        onFollowChanged: widget.onFollowChanged,
      ),
    );
    final colors = Theme.of(context).colorScheme;
    final highlighted = comment.id == widget.highlightedCommentId;
    return Container(
      key: ValueKey(comment.id),
      margin: const EdgeInsets.only(bottom: 4),
      decoration: highlighted
          ? BoxDecoration(
              color: colors.primaryContainer.withValues(alpha: .50),
              borderRadius: BorderRadius.circular(16),
            )
          : null,
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FeedAvatar(
            repository: widget.repository,
            memberId: id,
            version: comment.authorAvatarVersion,
            onTap: id == null ? null : openMember,
            size: 34,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    InkWell(
                      onTap: id == null ? null : openMember,
                      child: Text(
                        comment.mine
                            ? AppCopy.text(context, '{name} · 나', {
                                'name': name,
                              })
                            : name,
                        style: Theme.of(context).textTheme.bodyMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    if (isAuthor)
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.primaryContainer,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          child: UiText(
                            '작성자',
                            style: TextStyle(
                              color: colors.onPrimaryContainer,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    FeedTimestamp(comment.createdAt),
                  ],
                ),
                if (comment.parentAuthor case final author?)
                  Text.rich(
                    replyMention(context, '{mention}에게 답글', author),
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: colors.onSurfaceVariant),
                  ),
                SelectableText.rich(
                  TextSpan(children: mentionSpans(comment.body)),
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(height: 1.55),
                ),
                if ((widget.topic.commentsEnabled &&
                        comment.parentId == null) ||
                    comment.mine)
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (widget.topic.commentsEnabled &&
                          comment.parentId == null)
                        TextButton(
                          onPressed: _busy ? null : () => _setReply(comment),
                          child: const UiText('답글 달기'),
                        ),
                      if (comment.mine)
                        IconButton(
                          tooltip: AppCopy.text(context, '댓글 삭제'),
                          onPressed: _busy ? null : () => _remove(comment),
                          icon: const Icon(Icons.delete_outline, size: 20),
                        ),
                    ],
                  ),
              ],
            ),
          ),
          Column(
            children: [
              IconButton(
                tooltip: AppCopy.text(
                  context,
                  comment.hearted ? '댓글 하트 취소' : '댓글 하트',
                ),
                onPressed:
                    _heartUpdates.contains(comment.id) ||
                        _deleting == comment.id
                    ? null
                    : () => _toggleHeart(comment),
                color: comment.hearted ? colors.error : colors.onSurfaceVariant,
                icon: Icon(
                  comment.hearted ? Icons.favorite : Icons.favorite_border,
                  size: 20,
                ),
              ),
              if (comment.heartCount > 0)
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(38, 34),
                    padding: EdgeInsets.zero,
                  ),
                  onPressed: () => showHeartMembers(
                    context,
                    topic: widget.topic,
                    repository: widget.repository,
                    commentId: comment.id,
                    store: widget.store,
                    onFollowChanged: widget.onFollowChanged,
                    nameDisplay: widget.nameDisplay,
                  ),
                  child: Text('${comment.heartCount}'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedPadding(
    padding: EdgeInsets.only(
      bottom: widget.onViewTopic == null
          ? MediaQuery.viewInsetsOf(context).bottom
          : 0,
    ),
    duration: const Duration(milliseconds: 160),
    child: SafeArea(
      top: false,
      child: Column(
        children: [
          if (widget.onViewTopic == null)
            UiText('댓글', style: Theme.of(context).textTheme.titleLarge),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 12, 12),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              children: [
                if (widget.onViewTopic case final view?) ...[
                  Paper(
                    color: const Color(0xFFFFFCF6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 8,
                      children: [
                        Text(
                          widget.topic.title,
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: forest,
                              ),
                        ),
                        if (widget.topic.body.isNotEmpty)
                          Text(
                            widget.topic.body,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(height: 1.5),
                          ),
                        TextButton.icon(
                          onPressed: view,
                          icon: const Icon(Icons.article_outlined, size: 18),
                          label: const UiText('기도글 전체 보기'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  UiText('댓글', style: Theme.of(context).textTheme.titleMedium),
                ],
                if (_loading && _comments.isEmpty)
                  const LinearProgressIndicator(),
                if (!_loading && _comments.isEmpty && _loadError == null)
                  uiNote('아직 댓글이 없어요.'),
                for (final comment in _comments)
                  if (comment.parentId == null) ...[
                    _comment(comment),
                    for (final reply in _comments.reversed.where(
                      (item) => item.parentId == comment.id,
                    ))
                      Padding(
                        padding: const EdgeInsets.only(left: 24),
                        child: _reply(reply),
                      ),
                  ] else if (!_comments.any(
                    (item) => item.id == comment.parentId,
                  ))
                    Padding(
                      padding: const EdgeInsets.only(left: 24),
                      child: _reply(comment),
                    ),
                if (_loadError case final error?) ...[
                  UiErrorText(error),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => _load(more: _before != null),
                    child: const UiText('댓글 다시 불러오기'),
                  ),
                ] else if (_before != null)
                  TextButton(
                    onPressed: _busy ? null : () => _load(more: true),
                    child: UiText(_loading ? '불러오는 중' : '이전 댓글 더 보기'),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_error case final error?)
                  UiErrorText(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                if (!widget.topic.commentsEnabled)
                  const UiText('댓글이 꺼져 있어요.')
                else ...[
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final emoji in const [
                          '🙏',
                          '❤️',
                          '🙌',
                          '😊',
                          '🕊️',
                          '✨',
                        ])
                          TextButton(
                            onPressed: _busy
                                ? null
                                : () =>
                                      insertFeedText(_body, _bodyFocus, emoji),
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              minimumSize: const Size(44, 44),
                            ),
                            child: Text(
                              emoji,
                              style: const TextStyle(fontSize: 21),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (_replyTo case final parent?)
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.only(left: 12),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text.rich(
                                replyMention(
                                  context,
                                  '{mention}에게 답글 작성 중',
                                  parent.author,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: AppCopy.text(context, '답글 취소'),
                              onPressed: _busy ? null : () => _setReply(null),
                              icon: const Icon(Icons.close),
                            ),
                          ],
                        ),
                      ),
                    ),
                  MentionSuggestions(
                    controller: _body,
                    focusNode: _bodyFocus,
                    repository: widget.repository,
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _body,
                          focusNode: _bodyFocus,
                          decoration: const InputDecoration(
                            label: UiText('댓글 쓰기'),
                            counterText: '',
                          ),
                          enabled: !_saving,
                          maxLength: 1000,
                          minLines: 1,
                          maxLines: 3,
                        ),
                      ),
                      FeedEmojiButton(
                        controller: _body,
                        focusNode: _bodyFocus,
                        enabled: !_saving,
                      ),
                      TextButton(
                        onPressed: _busy ? null : _submit,
                        child: UiText(_saving ? '저장 중' : '댓글 올리기'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _reply(FeedComment comment) => Container(
    decoration: BoxDecoration(
      border: Border(
        left: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
    ),
    padding: const EdgeInsets.only(left: 10),
    child: _comment(comment),
  );
}
