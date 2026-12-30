import 'member_safety.dart';

import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../app/localization/app_language.dart';
import '../experience/experience.dart';
import '../prayer_topics/data/prayer_topic_repository.dart';
import 'feed_member_page.dart';
import 'feed_presentation.dart';
import 'feed_text_input.dart';
import 'mention_suggestions.dart';
import 'prayer_feed.dart';
import 'topic_photos.dart';
import 'prayer_participants_page.dart';

const _igTextSecondary = Color(0xFF737373);
const _igDivider = Color(0xFFEFEFEF);
const _igBorder = Color(0xFFDBDBDB);
const _igHeartRed = Color(0xFFFF3040);
const _igDangerRed = Color(0xFFED4956);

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
    this.answer,
  });

  final FeedTopic topic;
  final PrayerStore? store;
  final PrayerFeedRepository repository;
  final ValueChanged<int> onChanged;
  final ValueChanged<FeedMember>? onFollowChanged;
  final FeedNameDisplay nameDisplay;
  final VoidCallback? onViewTopic;
  final String? highlightedCommentId;
  final PrayerAnswer? answer;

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
  bool _hasDraft = false;
  String? _deleting;
  final _heartUpdates = <String>{};
  final _expandedReplyParents = <String>{};

  bool get _busy => _loading || _saving || _deleting != null;

  @override
  void initState() {
    super.initState();
    safetyRevision.addListener(_refreshSafety);
    _body.addListener(_onDraftChanged);
    unawaited(_load());
  }

  @override
  void dispose() {
    safetyRevision.removeListener(_refreshSafety);
    _body.removeListener(_onDraftChanged);
    _body.dispose();
    _bodyFocus.dispose();
    super.dispose();
  }

  void _refreshSafety() {
    _comments = [];
    _replyTo = null;
    _before = null;
    unawaited(_load());
  }

  void _onDraftChanged() {
    final trimmed = _body.text.trim();
    final hasDraft =
        trimmed.isNotEmpty &&
        (_replyTo == null || trimmed != '@${_replyTo!.author}');
    if (hasDraft != _hasDraft) {
      setState(() => _hasDraft = hasDraft);
    }
  }

  String _message(Object error, String fallback) =>
      error is PrayerTopicFailure ? error.message : fallback;

  Future<void> _load({bool more = false}) async {
    final revision = safetyRevision.value;
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final page = await widget.repository.loadComments(
        widget.topic.id,
        answerId: widget.answer?.id,
        before: more ? _before : null,
      );
      if (!mounted || revision != safetyRevision.value) return;
      final nextComments = more ? [..._comments, ...page.items] : page.items;
      final highlightedId = widget.highlightedCommentId;
      if (highlightedId != null) {
        for (final item in nextComments) {
          if (item.id == highlightedId && item.parentId != null) {
            _expandedReplyParents.add(item.parentId!);
            break;
          }
        }
      }
      setState(() {
        _comments = nextComments;
        _before = page.nextBefore;
      });
    } on Object catch (error) {
      if (mounted && revision == safetyRevision.value) {
        setState(() => _loadError = _message(error, '댓글을 불러오지 못했어요.'));
      }
    } finally {
      if (mounted && revision == safetyRevision.value) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _submit() async {
    final body = _body.text.trim();
    if (body.isEmpty || (_replyTo != null && body == '@${_replyTo!.author}')) {
      setState(() => _error = '댓글을 입력해 주세요.');
      return;
    }
    final parentId = _replyTo == null
        ? null
        : (_replyTo!.parentId ?? _replyTo!.id);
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
        answerId: widget.answer?.id,
        requestId: requestId,
        body: body,
        parentId: parentId,
      );
      if (!_comments.any((item) => item.id == comment.id)) {
        onChanged(1);
        if (mounted) {
          setState(() {
            _comments = [comment, ..._comments];
            if (comment.parentId != null) {
              _expandedReplyParents.add(comment.parentId!);
            }
          });
        }
      }
      if (mounted) {
        setState(() {
          _replyTo = null;
          _hasDraft = false;
        });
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
    _onDraftChanged();
    if (comment != null) _bodyFocus.requestFocus();
  }

  Future<void> _shareComment(FeedComment comment) async {
    final displayName = widget.nameDisplay.format(
      comment.author,
      comment.authorName,
    );
    final text = '$displayName: ${comment.body}';
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: const UiText('댓글을 복사했어요.'),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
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
            style: TextButton.styleFrom(foregroundColor: _igDangerRed),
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

  Future<void> _showCommentActions(
    FeedComment comment,
    BuildContext itemContext,
  ) async {
    if (_busy) return;
    unawaited(HapticFeedback.mediumImpact());
    Rect? anchorRect;
    final renderObject = itemContext.findRenderObject();
    if (renderObject is RenderBox && renderObject.hasSize) {
      final topLeft = renderObject.localToGlobal(Offset.zero);
      anchorRect = topLeft & renderObject.size;
    }

    final action = await showGeneralDialog<_CommentMenuAction>(
      context: context,
      barrierDismissible: true,
      barrierLabel: AppCopy.text(context, '닫기'),
      barrierColor: Colors.black.withValues(alpha: 0.28),
      transitionDuration: const Duration(milliseconds: 170),
      pageBuilder: (dialogContext, animation, secondaryAnimation) =>
          _CommentActionOverlay(
            comment: comment,
            anchorRect: anchorRect,
            repository: widget.repository,
            nameDisplay: widget.nameDisplay,
          ),
      transitionBuilder: (dialogContext, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );

    if (!mounted || action == null) return;
    switch (action) {
      case _CommentMenuAction.share:
        await _shareComment(comment);
      case _CommentMenuAction.delete:
        await _remove(comment);
    }
  }

  Future<void> _react(FeedComment comment, String code) async {
    if (!_heartUpdates.add(comment.id)) return;
    setState(() {});
    try {
      final updated = code == 'HEART'
          ? await widget.repository.setCommentHeart(
              widget.topic.id,
              comment.id,
              !comment.hearted,
            )
          : await widget.repository.setCommentReaction(
              widget.topic.id,
              comment.id,
              comment.myReaction == code ? null : code,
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
        setState(() => _error = _message(error, '반응을 저장하지 못했어요.'));
      }
    } finally {
      if (mounted) setState(() => _heartUpdates.remove(comment.id));
    }
  }

  Widget _comment(FeedComment comment, {bool isReply = false}) {
    if (comment.authorId == null && comment.body == '탈퇴한 회원입니다') {
      return Padding(
        padding: EdgeInsets.fromLTRB(isReply ? 48 : 16, 16, 16, 16),
        child: const UiText('탈퇴한 회원입니다'),
      );
    }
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
    final showReplyToSubtitle =
        comment.parentAuthor != null &&
        !comment.body.trimLeft().startsWith('@${comment.parentAuthor}');

    return Builder(
      builder: (itemContext) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPress: _busy
            ? null
            : () => _showCommentActions(comment, itemContext),
        onSecondaryTap: _busy
            ? null
            : () => _showCommentActions(comment, itemContext),
        child: Container(
          key: ValueKey(comment.id),
          margin: highlighted
              ? EdgeInsets.fromLTRB(isReply ? 50 : 10, 2, 10, 2)
              : EdgeInsets.zero,
          decoration: highlighted
              ? BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(14),
                )
              : null,
          padding: highlighted
              ? const EdgeInsets.fromLTRB(10, 10, 8, 8)
              : EdgeInsets.fromLTRB(isReply ? 58 : 16, 10, 10, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: FeedAvatar(
                  repository: widget.repository,
                  memberId: id,
                  version: comment.authorAvatarVersion,
                  onTap: id == null ? null : openMember,
                  size: isReply ? 26 : 34,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 5,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        InkWell(
                          borderRadius: BorderRadius.circular(4),
                          onTap: id == null ? null : openMember,
                          child: Text(
                            name,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              height: 1.25,
                              letterSpacing: -0.15,
                            ),
                          ),
                        ),
                        _CompactTimestamp(comment.createdAt),
                        if (isAuthor) ...[
                          const Text(
                            '·',
                            style: TextStyle(
                              color: _igTextSecondary,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const UiText(
                            '작성자',
                            style: TextStyle(
                              color: _igTextSecondary,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ] else if (comment.mine) ...[
                          const Text(
                            '·',
                            style: TextStyle(
                              color: _igTextSecondary,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const UiText(
                            '나',
                            style: TextStyle(
                              color: _igTextSecondary,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (showReplyToSubtitle)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text.rich(
                          replyMention(
                            context,
                            '{mention}에게 답글',
                            comment.parentAuthor!,
                          ),
                          style: const TextStyle(
                            color: _igTextSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    const SizedBox(height: 3),
                    MentionText(
                      comment.body,
                      style: const TextStyle(
                        fontSize: 14,
                        height: 1.42,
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
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (widget.topic.commentsEnabled)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(4),
                              onTap: _busy ? null : () => _setReply(comment),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                  vertical: 3,
                                  horizontal: 2,
                                ),
                                child: UiText(
                                  '답글 달기',
                                  style: TextStyle(
                                    color: _igTextSecondary,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: AppCopy.text(
                        context,
                        comment.hearted ? '댓글 하트 취소' : '댓글 하트',
                      ),
                      constraints: const BoxConstraints.tightFor(
                        width: 32,
                        height: 28,
                      ),
                      padding: EdgeInsets.zero,
                      onPressed:
                          _heartUpdates.contains(comment.id) ||
                              _deleting == comment.id
                          ? null
                          : () => _react(comment, 'HEART'),
                      color: comment.hearted ? _igHeartRed : _igTextSecondary,
                      icon: Icon(
                        comment.hearted
                            ? Icons.favorite
                            : Icons.favorite_border,
                        size: 16,
                      ),
                    ),
                    if (comment.heartCount > 0)
                      InkWell(
                        borderRadius: BorderRadius.circular(4),
                        onTap: () => showHeartMembers(
                          context,
                          topic: widget.topic,
                          repository: widget.repository,
                          commentId: comment.id,
                          store: widget.store,
                          onFollowChanged: widget.onFollowChanged,
                          nameDisplay: widget.nameDisplay,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          child: Text(
                            '${comment.heartCount}',
                            style: TextStyle(
                              color: comment.hearted
                                  ? _igHeartRed
                                  : _igTextSecondary,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _replyToggle({
    required String label,
    required VoidCallback onTap,
    Map<String, Object> values = const {},
  }) => Padding(
    padding: const EdgeInsets.only(left: 60, top: 2, bottom: 8, right: 16),
    child: Align(
      alignment: Alignment.centerLeft,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 24, height: 1, color: const Color(0xFFD9D9D9)),
              const SizedBox(width: 10),
              UiText(
                label,
                values: values,
                style: const TextStyle(
                  color: _igTextSecondary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  FeedComment? get _myLatestComment {
    for (final item in _comments) {
      if (item.mine) return item;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final topLevelComments = [
      for (final comment in _comments)
        if (comment.parentId == null ||
            !_comments.any((item) => item.id == comment.parentId))
          comment,
    ];
    final myComment = _myLatestComment;

    return ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerLowest,
      child: SafeArea(
        top: false,
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            children: [
              if (widget.onViewTopic == null) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const UiText(
                            '댓글',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.2,
                            ),
                          ),
                          if (_comments.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            Text(
                              '${_comments.length}',
                              style: const TextStyle(
                                color: _igTextSecondary,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: _igDivider),
              ],
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.only(top: 6, bottom: 16),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  children: [
                    if (widget.answer case final answer?)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const UiText('아멘 · 기도 응답'),
                            const SizedBox(height: 6),
                            Text(answer.body),
                            if (widget.onViewTopic != null)
                              TextButton(
                                onPressed: widget.onViewTopic,
                                child: Text(widget.topic.title),
                              ),
                          ],
                        ),
                      )
                    else if (widget.onViewTopic case final view?) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                        child: Material(
                          color: Theme.of(context)
                              .colorScheme
                              .surfaceContainerHigh,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: const BorderSide(color: _igDivider),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                MentionText(
                                  widget.topic.title,
                                  style: const TextStyle(
                                    fontSize: 16.5,
                                    fontWeight: FontWeight.w700,
                                    height: 1.4,
                                    letterSpacing: -0.25,
                                  ),
                                  onTapMention: (userName) =>
                                      openMentionProfile(
                                        context,
                                        repository: widget.repository,
                                        userName: userName,
                                        store: widget.store,
                                        nameDisplay: widget.nameDisplay,
                                        onFollowChanged: widget.onFollowChanged,
                                      ),
                                ),
                                if (widget.topic.body.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  MentionText(
                                    widget.topic.body,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      height: 1.5,
                                    ),
                                    onTapMention: (userName) =>
                                        openMentionProfile(
                                          context,
                                          repository: widget.repository,
                                          userName: userName,
                                          store: widget.store,
                                          nameDisplay: widget.nameDisplay,
                                          onFollowChanged:
                                              widget.onFollowChanged,
                                        ),
                                  ),
                                ],
                                if (widget.topic.photoIds.isNotEmpty)
                                  TopicGallery(
                                    widget.repository,
                                    widget.topic,
                                    key: ValueKey(widget.topic.photoIds.join()),
                                  ),
                                const SizedBox(height: 8),
                                const Divider(height: 1, color: _igDivider),
                                const SizedBox(height: 2),
                                TextButton.icon(
                                  style: TextButton.styleFrom(
                                    foregroundColor: forest,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 2,
                                      vertical: 4,
                                    ),
                                    minimumSize: const Size(0, 34),
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                    textStyle: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  onPressed: view,
                                  icon: const Icon(
                                    Icons.article_outlined,
                                    size: 16,
                                  ),
                                  label: const UiText('기도글 전체 보기'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const Divider(height: 1, color: _igDivider),
                      const Padding(
                        padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
                        child: UiText(
                          '댓글',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ),
                    ],
                    if (_loading && _comments.isEmpty)
                      const LinearProgressIndicator(minHeight: 2),
                    if (!_loading && _comments.isEmpty && _loadError == null)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: 48,
                          horizontal: 24,
                        ),
                        child: Center(
                          child: Text(
                            AppCopy.text(context, '아직 댓글이 없어요.'),
                            style: const TextStyle(
                              color: _igTextSecondary,
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    for (final topLevel in topLevelComments) ...[
                      if (topLevel.parentId == null) ...[
                        _comment(topLevel),
                        ..._buildRepliesSection(topLevel),
                      ] else
                        _comment(topLevel, isReply: true),
                    ],
                    if (_loadError case final error?) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: UiErrorText(error),
                      ),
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
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerLowest,
                  border: const Border(top: BorderSide(color: _igDivider)),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_error case final error?)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
                          child: UiErrorText(
                            error,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                      if (!widget.topic.commentsEnabled)
                        const Padding(
                          padding: EdgeInsets.symmetric(
                            vertical: 10,
                            horizontal: 4,
                          ),
                          child: UiText(
                            '댓글이 꺼져 있어요.',
                            style: TextStyle(
                              color: _igTextSecondary,
                              fontSize: 13.5,
                            ),
                          ),
                        )
                      else ...[
                        MentionSuggestions(
                          controller: _body,
                          focusNode: _bodyFocus,
                          repository: widget.repository,
                        ),
                        const SizedBox(height: 4),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: FeedAvatar(
                                repository: widget.repository,
                                memberId: myComment?.authorId,
                                version: myComment?.authorAvatarVersion,
                                size: 32,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Container(
                                clipBehavior: Clip.antiAlias,
                                decoration: BoxDecoration(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .surfaceContainerLowest,
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(color: _igBorder),
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (_replyTo case final parent?)
                                      ColoredBox(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .surfaceContainerHigh,
                                        child: Padding(
                                          padding: const EdgeInsets.fromLTRB(
                                            12,
                                            4,
                                            4,
                                            4,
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
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    color: _igTextSecondary,
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w500,
                                                  ),
                                                ),
                                              ),
                                              IconButton(
                                                tooltip: AppCopy.text(
                                                  context,
                                                  '답글 취소',
                                                ),
                                                color: _igTextSecondary,
                                                constraints:
                                                    const BoxConstraints.tightFor(
                                                      width: 26,
                                                      height: 26,
                                                    ),
                                                padding: EdgeInsets.zero,
                                                onPressed: _busy
                                                    ? null
                                                    : () => _setReply(null),
                                                icon: const Icon(
                                                  Icons.close,
                                                  size: 15,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        Expanded(
                                          child: TextField(
                                            controller: _body,
                                            selectAllOnFocus: false,
                                            focusNode: _bodyFocus,
                                            keyboardType:
                                                TextInputType.multiline,
                                            textInputAction:
                                                TextInputAction.newline,
                                            textAlignVertical:
                                                TextAlignVertical.center,
                                            scrollPadding: EdgeInsets.zero,
                                            magnifierConfiguration:
                                                TextMagnifierConfiguration
                                                    .disabled,
                                            style: const TextStyle(
                                              fontSize: 16,
                                              height: 1.35,
                                            ),
                                            strutStyle: const StrutStyle(
                                              fontSize: 16,
                                              height: 1.35,
                                              forceStrutHeight: true,
                                            ),
                                            decoration: InputDecoration(
                                              hintText: AppCopy.text(
                                                context,
                                                '댓글 쓰기',
                                              ),
                                              hintStyle: const TextStyle(
                                                color: _igTextSecondary,
                                                fontSize: 16,
                                                height: 1.35,
                                              ),
                                              filled: false,
                                              isDense: true,
                                              contentPadding:
                                                  const EdgeInsets.fromLTRB(
                                                    14,
                                                    11,
                                                    4,
                                                    11,
                                                  ),
                                              border: InputBorder.none,
                                              enabledBorder: InputBorder.none,
                                              focusedBorder: InputBorder.none,
                                              counterText: '',
                                            ),
                                            enabled: !_saving,
                                            maxLength: 1000,
                                            minLines: 1,
                                            maxLines: 5,
                                          ),
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            bottom: 3,
                                          ),
                                          child: IconButtonTheme(
                                            data: IconButtonThemeData(
                                              style: IconButton.styleFrom(
                                                minimumSize: const Size(34, 34),
                                                fixedSize: const Size(34, 34),
                                                padding: EdgeInsets.zero,
                                                tapTargetSize:
                                                    MaterialTapTargetSize
                                                        .shrinkWrap,
                                                iconSize: 21,
                                                foregroundColor:
                                                    _igTextSecondary,
                                              ),
                                            ),
                                            child: FeedEmojiButton(
                                              controller: _body,
                                              focusNode: _bodyFocus,
                                              enabled: !_saving,
                                            ),
                                          ),
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.fromLTRB(
                                            2,
                                            4,
                                            5,
                                            4,
                                          ),
                                          child: Tooltip(
                                            message: AppCopy.text(
                                              context,
                                              _saving ? '저장 중' : '댓글 올리기',
                                            ),
                                            child: Material(
                                              color: _hasDraft && !_busy
                                                  ? forest
                                                  : const Color(0xFFD9DFDC),
                                              shape: const StadiumBorder(),
                                              child: InkWell(
                                                customBorder:
                                                    const StadiumBorder(),
                                                onTap: _busy ? null : _submit,
                                                child: SizedBox(
                                                  width: 34,
                                                  height: 32,
                                                  child: Center(
                                                    child: _saving
                                                        ? const SizedBox.square(
                                                            dimension: 14,
                                                            child:
                                                                CircularProgressIndicator(
                                                                  strokeWidth:
                                                                      2,
                                                                  color: Colors
                                                                      .white,
                                                                ),
                                                          )
                                                        : const Icon(
                                                            Icons
                                                                .arrow_upward_rounded,
                                                            color: Colors.white,
                                                            size: 18,
                                                          ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            for (final emoji in const [
                              '🙏',
                              '❤️',
                              '🙌',
                              '😊',
                              '🕊️',
                              '✨',
                            ])
                              InkWell(
                                borderRadius: BorderRadius.circular(16),
                                onTap: _busy
                                    ? null
                                    : () => insertFeedText(
                                        _body,
                                        _bodyFocus,
                                        emoji,
                                      ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 3,
                                  ),
                                  child: Text(
                                    emoji,
                                    style: const TextStyle(fontSize: 20),
                                  ),
                                ),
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
      ),
    );
  }

  List<Widget> _buildRepliesSection(FeedComment parent) {
    final replies = _comments.reversed
        .where((item) => item.parentId == parent.id)
        .toList();
    if (replies.isEmpty) return const [];
    final expanded = _expandedReplyParents.contains(parent.id);
    if (!expanded) {
      return [
        _replyToggle(
          label: '답글 {count}개 보기',
          values: {'count': replies.length},
          onTap: () => setState(() => _expandedReplyParents.add(parent.id)),
        ),
      ];
    }
    return [
      for (final reply in replies) _comment(reply, isReply: true),
      _replyToggle(
        label: '답글 숨기기',
        onTap: () => setState(() => _expandedReplyParents.remove(parent.id)),
      ),
    ];
  }
}

enum _CommentMenuAction { share, delete }

class _CommentActionOverlay extends StatelessWidget {
  const _CommentActionOverlay({
    required this.comment,
    required this.anchorRect,
    required this.repository,
    required this.nameDisplay,
  });

  final FeedComment comment;
  final Rect? anchorRect;
  final PrayerFeedRepository repository;
  final FeedNameDisplay nameDisplay;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final screen = media.size;
    final padding = media.padding;
    final name = nameDisplay.format(comment.author, comment.authorName);

    final menuHeight = comment.mine ? 106.0 : 54.0;
    final estimatedCardHeight = (anchorRect?.height ?? 84.0).clamp(64.0, 180.0);
    final totalHeight = estimatedCardHeight + 10 + menuHeight;

    final rawTop = anchorRect?.top ?? (screen.height - totalHeight) / 2;
    final minTop = padding.top + 16;
    final maxTop = (screen.height - padding.bottom - totalHeight - 16).clamp(
      minTop,
      screen.height,
    );
    final cardTop = rawTop.clamp(minTop, maxTop);
    final horizontalMargin = screen.width > 640
        ? (screen.width - 560) / 2
        : 16.0;

    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.of(context).pop(),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 2.5, sigmaY: 2.5),
                child: const SizedBox.expand(),
              ),
            ),
          ),
          Positioned(
            top: cardTop,
            left: horizontalMargin,
            right: horizontalMargin,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.14),
                        blurRadius: 24,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FeedAvatar(
                        repository: repository,
                        memberId: comment.authorId,
                        version: comment.authorAvatarVersion,
                        size: 34,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    name,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  localizedFeedTime(
                                    context,
                                    comment.createdAt.toLocal(),
                                  ),
                                  style: const TextStyle(
                                    color: _igTextSecondary,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              comment.body,
                              maxLines: 4,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 14, height: 1.4),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  width: 224,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.14),
                        blurRadius: 24,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _CommentMenuRow(
                        icon: Icons.send_outlined,
                        label: '공유',
                        color: Theme.of(context).colorScheme.onSurface,
                        onTap: () =>
                            Navigator.of(context).pop(_CommentMenuAction.share),
                      ),
                      if (comment.mine) ...[
                        const Divider(height: 1, color: _igDivider),
                        _CommentMenuRow(
                          icon: Icons.delete_outline,
                          label: '삭제',
                          color: _igDangerRed,
                          onTap: () =>
                              Navigator.of(context)
                                  .pop(_CommentMenuAction.delete),
                        ),
                      ],
                    ],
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

class _CommentMenuRow extends StatelessWidget {
  const _CommentMenuRow({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      child: Row(
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 14),
          Expanded(
            child: UiText(
              label,
              style: TextStyle(
                color: color,
                fontSize: 15.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _CompactTimestamp extends StatefulWidget {
  const _CompactTimestamp(this.date);

  final DateTime date;

  @override
  State<_CompactTimestamp> createState() => _CompactTimestampState();
}

class _CompactTimestampState extends State<_CompactTimestamp> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final date = widget.date.toLocal();
    final minutes = date.minute.toString().padLeft(2, '0');
    final hours = date.hour.toString().padLeft(2, '0');
    return GestureDetector(
      onTap: () => setState(() => _expanded = !_expanded),
      child: Text(
        _expanded
            ? (!AppCopy.isKorean(context)
                  ? '${MaterialLocalizations.of(context).formatMediumDate(date)} $hours:$minutes'
                  : '${date.year}년 ${date.month}월 ${date.day}일 $hours:$minutes')
            : localizedFeedTime(context, date),
        style: const TextStyle(
          color: _igTextSecondary,
          fontSize: 12,
          fontWeight: FontWeight.w400,
        ),
      ),
    );
  }
}
