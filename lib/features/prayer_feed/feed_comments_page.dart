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

  Widget _comment(FeedComment comment, {bool isReply = false}) {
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
    final highlighted = comment.id == widget.highlightedCommentId;
    return Container(
      key: ValueKey(comment.id),
      margin: const EdgeInsets.only(bottom: 2),
      decoration: highlighted
          ? BoxDecoration(
              color: const Color(0xFFEAF2E5),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFCCE0C1)),
            )
          : null,
      padding: EdgeInsets.fromLTRB(isReply ? 6 : 8, 12, 4, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FeedAvatar(
            repository: widget.repository,
            memberId: id,
            version: comment.authorAvatarVersion,
            onTap: id == null ? null : openMember,
            size: isReply ? 28 : 34,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: id == null ? null : openMember,
                      child: Text(
                        comment.mine
                            ? AppCopy.text(context, '{name} · 나', {
                                'name': name,
                              })
                            : name,
                        style: const TextStyle(
                          color: Color(0xFF162820),
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          height: 1.25,
                          letterSpacing: -0.15,
                        ),
                      ),
                    ),
                    if (isAuthor)
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: const Color(0xFFEAF2E5),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          child: UiText(
                            '작성자',
                            style: TextStyle(
                              color: forest,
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
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text.rich(
                      replyMention(context, '{mention}에게 답글', author),
                      style: const TextStyle(
                        color: Color(0xFF5D7066),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                const SizedBox(height: 5),
                MentionText(
                  comment.body,
                  style: const TextStyle(
                    color: Color(0xFF25372E),
                    fontSize: 15,
                    height: 1.58,
                    letterSpacing: -0.1,
                  ),
                  onTapMention: (userName) => openMentionProfile(
                    context,
                    repository: widget.repository,
                    userName: userName,
                    store: widget.store,
                    nameDisplay: widget.nameDisplay,
                    onFollowChanged: widget.onFollowChanged,
                  ),
                ),
                if ((widget.topic.commentsEnabled &&
                        comment.parentId == null) ||
                    comment.mine)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Wrap(
                      spacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (widget.topic.commentsEnabled &&
                            comment.parentId == null)
                          TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: const Color(0xFF53665C),
                              minimumSize: const Size(0, 32),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 4,
                              ),
                              textStyle: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            onPressed: _busy ? null : () => _setReply(comment),
                            child: const UiText('답글 달기'),
                          ),
                        if (comment.mine)
                          IconButton(
                            tooltip: AppCopy.text(context, '댓글 삭제'),
                            color: const Color(0xFF7B8C83),
                            constraints: const BoxConstraints.tightFor(
                              width: 34,
                              height: 32,
                            ),
                            padding: EdgeInsets.zero,
                            onPressed: _busy ? null : () => _remove(comment),
                            icon: const Icon(Icons.delete_outline, size: 18),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: AppCopy.text(
                  context,
                  comment.hearted ? '댓글 하트 취소' : '댓글 하트',
                ),
                constraints: const BoxConstraints.tightFor(
                  width: 36,
                  height: 34,
                ),
                padding: EdgeInsets.zero,
                onPressed:
                    _heartUpdates.contains(comment.id) ||
                        _deleting == comment.id
                    ? null
                    : () => _toggleHeart(comment),
                color: comment.hearted
                    ? const Color(0xFFD94452)
                    : const Color(0xFF788A81),
                icon: Icon(
                  comment.hearted ? Icons.favorite : Icons.favorite_border,
                  size: 19,
                ),
              ),
              if (comment.heartCount > 0)
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: comment.hearted
                        ? const Color(0xFFD94452)
                        : const Color(0xFF53665C),
                    minimumSize: const Size(32, 24),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: EdgeInsets.zero,
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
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
  Widget build(BuildContext context) {
    final topLevelComments = [
      for (final comment in _comments)
        if (comment.parentId == null ||
            !_comments.any((item) => item.id == comment.parentId))
          comment,
    ];
    return AnimatedPadding(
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
            if (widget.onViewTopic == null) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 2, 20, 12),
                child: Row(
                  children: [
                    const UiText(
                      '댓글',
                      style: TextStyle(
                        color: Color(0xFF142820),
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
                    ),
                    if (_comments.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEAF2E5),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '${_comments.length}',
                          style: const TextStyle(
                            color: forest,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const Divider(height: 1, color: Color(0xFFEEEAE0)),
            ],
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 10, 14, 16),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                children: [
                  if (widget.onViewTopic case final view?) ...[
                    Material(
                      color: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                        side: const BorderSide(color: Color(0xFFE7E2D8)),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            MentionText(
                              widget.topic.title,
                              style: const TextStyle(
                                color: Color(0xFF12231B),
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                height: 1.4,
                                letterSpacing: -0.3,
                              ),
                              onTapMention: (userName) => openMentionProfile(
                                context,
                                repository: widget.repository,
                                userName: userName,
                                store: widget.store,
                                nameDisplay: widget.nameDisplay,
                                onFollowChanged: widget.onFollowChanged,
                              ),
                            ),
                            if (widget.topic.body.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              MentionText(
                                widget.topic.body,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xFF2B3C34),
                                  fontSize: 14.5,
                                  height: 1.6,
                                ),
                                onTapMention: (userName) => openMentionProfile(
                                  context,
                                  repository: widget.repository,
                                  userName: userName,
                                  store: widget.store,
                                  nameDisplay: widget.nameDisplay,
                                  onFollowChanged: widget.onFollowChanged,
                                ),
                              ),
                            ],
                            const SizedBox(height: 10),
                            const Divider(height: 1, color: Color(0xFFF0ECE3)),
                            const SizedBox(height: 4),
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                foregroundColor: forest,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 6,
                                ),
                                minimumSize: const Size(0, 36),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                textStyle: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              onPressed: view,
                              icon: const Icon(
                                Icons.article_outlined,
                                size: 17,
                              ),
                              label: const UiText('기도글 전체 보기'),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4),
                      child: UiText(
                        '댓글',
                        style: TextStyle(
                          color: Color(0xFF142820),
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.2,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                  ],
                  if (_loading && _comments.isEmpty)
                    const LinearProgressIndicator(),
                  if (!_loading && _comments.isEmpty && _loadError == null)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 32,
                        horizontal: 8,
                      ),
                      child: Center(
                        child: Text(
                          AppCopy.text(context, '아직 댓글이 없어요.'),
                          style: const TextStyle(
                            color: Color(0xFF6B7D73),
                            fontSize: 14.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  for (
                    var index = 0;
                    index < topLevelComments.length;
                    index++
                  ) ...[
                    if (index > 0)
                      const Divider(height: 1, color: Color(0xFFF0ECE3)),
                    if (topLevelComments[index].parentId == null) ...[
                      _comment(topLevelComments[index]),
                      for (final reply in _comments.reversed.where(
                        (item) => item.parentId == topLevelComments[index].id,
                      ))
                        _reply(reply),
                    ] else
                      _reply(topLevelComments[index]),
                  ],
                  if (_loadError case final error?) ...[
                    UiErrorText(error),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => _load(more: _before != null),
                      child: const UiText('댓글 다시 불러오기'),
                    ),
                  ] else if (_before != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: TextButton(
                        onPressed: _busy ? null : () => _load(more: true),
                        child: UiText(_loading ? '불러오는 중' : '이전 댓글 더 보기'),
                      ),
                    ),
                ],
              ),
            ),
            DecoratedBox(
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: Color(0xFFE7E2D8))),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 12, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_error case final error?)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: UiErrorText(
                          error,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    if (!widget.topic.commentsEnabled)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: UiText(
                          '댓글이 꺼져 있어요.',
                          style: TextStyle(color: Color(0xFF6B7D73)),
                        ),
                      )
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
                                    : () => insertFeedText(
                                        _body,
                                        _bodyFocus,
                                        emoji,
                                      ),
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                  ),
                                  minimumSize: const Size(40, 36),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                child: Text(
                                  emoji,
                                  style: const TextStyle(fontSize: 20),
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (_replyTo case final parent?)
                        Padding(
                          padding: const EdgeInsets.only(top: 4, bottom: 6),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: const Color(0xFFF2F6EE),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: const Color(0xFFD8E5D0),
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.only(
                                left: 12,
                                right: 2,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text.rich(
                                      replyMention(
                                        context,
                                        '{mention}에게 답글 작성 중',
                                        parent.author,
                                      ),
                                      style: const TextStyle(
                                        color: forest,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: AppCopy.text(context, '답글 취소'),
                                    color: forest,
                                    constraints: const BoxConstraints.tightFor(
                                      width: 34,
                                      height: 34,
                                    ),
                                    padding: EdgeInsets.zero,
                                    onPressed: _busy
                                        ? null
                                        : () => _setReply(null),
                                    icon: const Icon(Icons.close, size: 18),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      MentionSuggestions(
                        controller: _body,
                        focusNode: _bodyFocus,
                        repository: widget.repository,
                      ),
                      const SizedBox(height: 6),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _body,
                              focusNode: _bodyFocus,
                              magnifierConfiguration:
                                  TextMagnifierConfiguration.disabled,
                              decoration: InputDecoration(
                                hintText: AppCopy.text(context, '댓글 쓰기'),
                                hintStyle: const TextStyle(
                                  color: Color(0xFF7B8C83),
                                  fontSize: 14.5,
                                ),
                                filled: true,
                                fillColor: const Color(0xFFF6F4EE),
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 11,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(20),
                                  borderSide: const BorderSide(
                                    color: Color(0xFFE3DDD0),
                                  ),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(20),
                                  borderSide: const BorderSide(
                                    color: Color(0xFFE3DDD0),
                                  ),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(20),
                                  borderSide: const BorderSide(
                                    color: forest,
                                    width: 1.4,
                                  ),
                                ),
                                counterText: '',
                              ),
                              enabled: !_saving,
                              maxLength: 1000,
                              minLines: 1,
                              maxLines: 3,
                            ),
                          ),
                          const SizedBox(width: 4),
                          FeedEmojiButton(
                            controller: _body,
                            focusNode: _bodyFocus,
                            enabled: !_saving,
                          ),
                          const SizedBox(width: 4),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: forest,
                              foregroundColor: Colors.white,
                              minimumSize: const Size(0, 40),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 9,
                              ),
                              shape: const StadiumBorder(),
                              textStyle: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            onPressed: _busy ? null : _submit,
                            child: UiText(_saving ? '저장 중' : '댓글 올리기'),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _reply(FeedComment comment) => Container(
    margin: const EdgeInsets.only(left: 26),
    decoration: const BoxDecoration(
      border: Border(left: BorderSide(color: Color(0xFFE4DFD4), width: 2)),
    ),
    padding: const EdgeInsets.only(left: 10),
    child: _comment(comment, isReply: true),
  );
}
