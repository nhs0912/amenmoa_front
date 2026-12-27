import 'package:material_ui/material_ui.dart';

import '../../app/localization/app_language.dart';
import 'feed_presentation.dart';
import 'prayer_feed.dart';
import 'reaction_buttons.dart';
import 'prayer_participants_page.dart';

class PrayerAnswersSection extends StatefulWidget {
  const PrayerAnswersSection({
    super.key,
    required this.topic,
    required this.repository,
    this.focus,
    this.onComments,
  });

  final FeedTopic topic;
  final PrayerFeedRepository repository;
  final String? focus;
  final void Function(PrayerAnswer, ValueChanged<int>)? onComments;

  @override
  State<PrayerAnswersSection> createState() => _PrayerAnswersSectionState();
}

class _PrayerAnswersSectionState extends State<PrayerAnswersSection> {
  final _draft = TextEditingController();
  String? _editingAnswerId;
  final _items = <PrayerAnswer>[];
  final _pending = <String>{};
  final _counts = <String, int>{};

  Future<void> _react(PrayerAnswer answer, String code) async {
    if (_pending.contains(answer.id)) return;
    setState(() => _pending.add(answer.id));
    try {
      final next = await widget.repository.reactToAnswer(
        widget.topic.id,
        answer.id,
        answer.myReaction == code ? null : code,
      );
      if (!mounted) return;
      final index = _items.indexWhere((item) => item.id == answer.id);
      if (index >= 0) _items[index] = next;
      _counts.remove(answer.id);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: UiText('반응을 저장하지 못했어요.')));
      }
    } finally {
      if (mounted) setState(() => _pending.remove(answer.id));
    }
  }

  Widget _actions(PrayerAnswer answer) {
    final count = _counts[answer.id] ?? answer.commentCount;
    final canComment =
        widget.onComments != null &&
        (widget.topic.commentsEnabled || count > 0);
    void comments() => widget.onComments!(answer, (delta) {
      if (!mounted) return;
      setState(() {
        final next = (_counts[answer.id] ?? answer.commentCount) + delta;
        _counts[answer.id] = next < 0 ? 0 : next;
      });
    });
    return Row(
      children: [
        ReactionSummary(
          selected: answer.myReaction,
          counts: answer.reactionCounts,
          onReact: _pending.contains(answer.id)
              ? null
              : (code) => _react(answer, code),
        ),
        if (canComment)
          Flexible(
            child: TextButton.icon(
              icon: const Icon(Icons.mode_comment_outlined, size: 19),
              label: Text('${AppCopy.text(context, '댓글')} $count'),
              onPressed: comments,
            ),
          ),
        const Spacer(),
        if (answer.reactionCounts.values.any((n) => n > 0))
          ReactionPeople(
            counts: answer.reactionCounts,
            onPeople: () => showHeartMembers(
              context,
              topic: widget.topic,
              repository: widget.repository,
              nameDisplay: FeedNameDisplay.userName,
              answerId: answer.id,
              counts: answer.reactionCounts,
              onComments: canComment ? comments : null,
              commentCount: count,
            ),
          ),
      ],
    );
  }

  String? _focus, _before, _error;
  String _request = newFeedRequestId();
  bool _editing = false, _busy = false, _more = true;

  @override
  void initState() {
    super.initState();
    _focus = widget.focus;
    _load();
  }

  @override
  void dispose() {
    _draft.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final page = await widget.repository.loadAnswers(
        widget.topic.id,
        focus: _focus,
        before: _before,
      );
      if (!mounted) return;
      if (_focus == null) {
        if (page.isNotEmpty) _before = page.last.id;
        _more = page.length == 20;
      }
      final ids = _items.map((item) => item.id).toSet();
      _items.addAll(page.where((item) => !ids.contains(item.id)));
    } catch (_) {
      _error = '기도 응답을 불러오지 못했어요.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit(PrayerAnswer answer) async {
    final controller = TextEditingController(text: answer.body);
    final body = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const UiText('기도 응답 수정'),
        content: TextField(
          controller: controller,
          autofocus: true,
          minLines: 3,
          maxLines: 8,
          maxLength: 2000,
          decoration: InputDecoration(
            hintText: AppCopy.text(context, '기도 후 어떤 변화가 있었나요?'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const UiText('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const UiText('저장'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (body == null || body.trim().isEmpty || body.length > 2000) {
      return;
    }
    setState(() {
      _busy = true;
      _editingAnswerId = answer.id;
    });
    try {
      final updated = await widget.repository.updateAnswer(
        widget.topic.id,
        answer.id,
        body.trim(),
      );
      if (!mounted) return;
      final index = _items.indexWhere((item) => item.id == answer.id);
      if (index >= 0) _items[index] = updated;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: UiText('기도 응답을 수정하지 못했어요. 다시 시도해 주세요.')),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _editingAnswerId = null;
        });
      }
    }
  }

  Future<void> _publish() async {
    final body = _draft.text.trim();
    if (_busy || body.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final answer = await widget.repository.publishAnswer(
        widget.topic.id,
        _request,
        body,
      );
      if (!mounted) return;
      _items.removeWhere((item) => item.id == answer.id);
      _items.insert(0, answer);
      _editing = false;
      _draft.clear();
      _request = newFeedRequestId();
    } catch (_) {
      _error = '응답을 저장하지 못했어요. 다시 시도해 주세요.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (!widget.topic.mine &&
        !_busy &&
        _items.isEmpty &&
        _error == null &&
        _focus == null) {
      return const SizedBox.shrink();
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Row(
              children: [
                Icon(
                  Icons.auto_awesome_outlined,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: UiText(
                    '아멘 · 기도 응답',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            if (widget.topic.mine && !_editing && _error == null)
              OutlinedButton.icon(
                onPressed: _busy ? null : () => setState(() => _editing = true),
                icon: const Icon(Icons.edit_outlined),
                label: const UiText('기도 응답 쓰기'),
              ),
            if (_editing) ...[
              const UiText('이 기도제목을 볼 수 있는 사람에게 공개되며, 함께 기도한 분들에게 알림이 가요.'),
              TextField(
                controller: _draft,
                autofocus: true,
                readOnly: _busy,
                minLines: 3,
                maxLines: 8,
                maxLength: 2000,
                onChanged: (_) => setState(() => _request = newFeedRequestId()),
                decoration: InputDecoration(
                  hintText: AppCopy.text(context, '기도 후 어떤 변화가 있었나요?'),
                  border: const OutlineInputBorder(),
                ),
              ),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                            _editing = false;
                            _error = null;
                          }),
                    child: const UiText('취소'),
                  ),
                  FilledButton(
                    onPressed: _busy || _draft.text.trim().isEmpty
                        ? null
                        : _publish,
                    child: const UiText('응답 나누기'),
                  ),
                ],
              ),
            ],
            if (_busy) const LinearProgressIndicator(),
            if (_error case final message?) ...[
              UiText(message, style: TextStyle(color: theme.colorScheme.error)),
              if (!_editing)
                TextButton(onPressed: _load, child: const UiText('다시 시도')),
            ],
            for (final answer in _items) ...[
              const Divider(height: 1),
              Text(
                localizedFeedTime(context, answer.createdAt),
                style: theme.textTheme.labelMedium,
              ),
              Text(answer.body, style: theme.textTheme.bodyLarge),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(child: _actions(answer)),
                  if (widget.topic.mine)
                    PopupMenuButton<String>(
                      tooltip: AppCopy.text(context, '기도 응답 메뉴'),
                      enabled: !_busy,
                      onSelected: (value) {
                        if (value == 'edit') _edit(answer);
                      },
                      itemBuilder: (context) => [
                        PopupMenuItem(
                          value: 'edit',
                          child: UiText(
                            _editingAnswerId == answer.id ? '수정 중' : '수정',
                          ),
                        ),
                      ],
                      icon: const Icon(Icons.more_horiz),
                    ),
                ],
              ),
            ],
            if (!_busy && !_editing && _error == null && _more)
              TextButton(
                onPressed: () {
                  _focus = null;
                  _load();
                },
                child: UiText(_focus == null ? '이전 응답 더 보기' : '모든 응답 보기'),
              ),
          ],
        ),
      ),
    );
  }
}
