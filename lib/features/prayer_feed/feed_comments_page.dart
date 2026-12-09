import 'dart:async';

import 'package:flutter/material.dart';

import '../experience/experience.dart';
import '../prayer_topics/data/prayer_topic_repository.dart';
import 'feed_member_page.dart';
import 'prayer_feed.dart';

class FeedCommentsPage extends StatefulWidget {
  const FeedCommentsPage({
    super.key,
    required this.topic,
    required this.repository,
    required this.onChanged,
    this.onFollowChanged,
  });

  final FeedTopic topic;
  final PrayerFeedRepository repository;
  final ValueChanged<int> onChanged;
  final ValueChanged<FeedMember>? onFollowChanged;

  @override
  State<FeedCommentsPage> createState() => _FeedCommentsPageState();
}

class _FeedCommentsPageState extends State<FeedCommentsPage> {
  final _body = TextEditingController();
  List<FeedComment> _comments = [];
  String? _before, _error, _loadError;
  ({String body, String requestId})? _lastSubmission;
  bool _loading = true;
  bool _saving = false;
  String? _deleting;

  bool get _busy => _loading || _saving || _deleting != null;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _body.dispose();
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
    if (body.isEmpty) {
      setState(() => _error = '댓글을 입력해 주세요.');
      return;
    }
    final previous = _lastSubmission;
    final requestId = previous != null && previous.body == body
        ? previous.requestId
        : newFeedRequestId();
    final onChanged = widget.onChanged;
    setState(() {
      _saving = true;
      _error = null;
      _lastSubmission = (body: body, requestId: requestId);
    });
    try {
      final comment = await widget.repository.addComment(
        widget.topic.id,
        requestId: requestId,
        body: body,
      );
      if (!_comments.any((item) => item.id == comment.id)) {
        onChanged(1);
        if (mounted) setState(() => _comments = [comment, ..._comments]);
      }
      if (mounted) {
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

  Future<void> _remove(FeedComment comment) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('댓글을 삭제할까요?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('삭제'),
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
        setState(() => _comments.removeWhere((item) => item.id == comment.id));
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() => _error = _message(error, '댓글을 삭제하지 못했어요.'));
      }
    } finally {
      if (mounted) setState(() => _deleting = null);
    }
  }

  @override
  Widget build(BuildContext context) => DetailScaffold(
    title: '댓글',
    child: ListView(
      padding: const EdgeInsets.all(16),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        heading(widget.topic.title),
        const SizedBox(height: 12),
        TextField(
          controller: _body,
          decoration: const InputDecoration(labelText: '댓글 쓰기'),
          enabled: !_saving,
          maxLength: 1000,
          minLines: 2,
          maxLines: 5,
        ),
        if (_error case final error?)
          Text(
            error,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton(
            onPressed: _busy ? null : _submit,
            child: Text(_saving ? '저장 중' : '댓글 올리기'),
          ),
        ),
        const Divider(height: 24),
        if (_loading && _comments.isEmpty) const LinearProgressIndicator(),
        if (!_loading && _comments.isEmpty && _loadError == null)
          note('아직 댓글이 없어요.'),
        for (final comment in _comments)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: InkWell(
              onTap: comment.authorId == null
                  ? null
                  : () => openPage(
                      context,
                      FeedMemberPage(
                        repository: widget.repository,
                        memberId: comment.authorId,
                        onFollowChanged: widget.onFollowChanged,
                      ),
                    ),
              child: Text(
                comment.mine ? '${comment.author} · 나' : comment.author,
              ),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (comment.authorName case final name?) note(name),
                note(
                  MaterialLocalizations.of(context)
                      .formatShortDate(comment.createdAt.toLocal()),
                ),
                const SizedBox(height: 4),
                SelectableText(comment.body),
              ],
            ),
            trailing: comment.mine
                ? IconButton(
                    tooltip: '댓글 삭제',
                    onPressed: _busy ? null : () => _remove(comment),
                    icon: const Icon(Icons.delete_outline),
                  )
                : null,
          ),
        if (_loadError case final error?) ...[
          Text(error),
          TextButton(
            onPressed: _busy ? null : () => _load(more: _before != null),
            child: const Text('댓글 다시 불러오기'),
          ),
        ] else if (_before != null)
          TextButton(
            onPressed: _busy ? null : () => _load(more: true),
            child: Text(_loading ? '불러오는 중' : '이전 댓글 더 보기'),
          ),
      ],
    ),
  );
}
