import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/localization/app_language.dart';
import '../experience/experience.dart';
import '../prayer_topics/data/prayer_topic_repository.dart';
import 'prayer_feed.dart';
import 'mention_suggestions.dart';

class TopicComposerPage extends StatefulWidget {
  const TopicComposerPage({
    super.key,
    required this.repository,
    this.editing,
    this.group,
  });
  final PrayerFeedRepository repository;
  final FeedTopic? editing;
  final FeedGroup? group;

  @override
  State<TopicComposerPage> createState() => _TopicComposerPageState();
}

class _TopicComposerPageState extends State<TopicComposerPage> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _body = TextEditingController();
  final _bodyFocus = FocusNode();
  final _tags = TextEditingController();
  final _requestId = newFeedRequestId();
  FeedVisibility _visibility = FeedVisibility.private;
  String? _groupId, _error, _groupError;
  List<FeedGroup>? _groups;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    if (widget.editing case final topic?) {
      _title.text = topic.title;
      _body.text = topic.body;
      _tags.text = topic.tags.join(', ');
      _visibility = topic.visibility;
    } else if (widget.group case final group?) {
      _visibility = FeedVisibility.group;
      _groupId = group.id;
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    _bodyFocus.dispose();
    _tags.dispose();
    super.dispose();
  }

  List<String> get _tagValues {
    final tags = <String, String>{};
    for (final part in _tags.text.trim().split(RegExp(r'[,\s]+'))) {
      final tag = part.replaceFirst(RegExp(r'^#'), '');
      if (part.isNotEmpty) tags.putIfAbsent(tag.toLowerCase(), () => tag);
    }
    return tags.values.toList();
  }

  String? _validateTags(String? _) {
    final tags = _tagValues;
    if (tags.length > 10) return '태그는 최대 10개까지 넣을 수 있어요.';
    final allowed = RegExp(r'^[\p{L}\p{M}\p{N}_-]{1,30}$', unicode: true);
    if (tags.any((tag) => !allowed.hasMatch(tag))) {
      return '태그는 글자·숫자·밑줄·하이픈을 사용해 1~30자로 입력해 주세요.';
    }
    return null;
  }

  Future<void> _loadGroups() async {
    setState(() => _groupError = null);
    try {
      final groups = await widget.repository.loadGroups();
      if (mounted) setState(() => _groups = groups);
    } on Object catch (error) {
      if (!mounted) return;
      setState(
        () => _groupError = error is PrayerTopicFailure
            ? error.message
            : '모임을 불러오지 못했어요.',
      );
    }
  }

  Future<void> _publish() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (widget.editing case final topic?) {
        await widget.repository.editTopic(
          topic.id,
          title: _title.text.trim(),
          body: _body.text.trim(),
          tags: _tagValues,
        );
      } else {
        await widget.repository.publishTopic(
          requestId: _requestId,
          title: _title.text.trim(),
          body: _body.text.trim(),
          visibility: _visibility,
          groupId: _visibility == FeedVisibility.group ? _groupId : null,
          tags: _tagValues,
        );
      }
      if (mounted) Navigator.pop(context, true);
    } on Object catch (error) {
      if (!mounted) return;
      setState(
        () => _error = error is PrayerTopicFailure
            ? error.message
            : '기도제목을 저장하지 못했어요. 다시 시도해 주세요.',
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String get _audienceSummary {
    final group =
        widget.editing?.groupName ??
        widget.group?.name ??
        _groups?.where((group) => group.id == _groupId).firstOrNull?.name;
    return switch (_visibility) {
      FeedVisibility.private => '나만 보기',
      FeedVisibility.followers => '나를 팔로우한 사람에게 공개',
      FeedVisibility.public => '전체 공개',
      FeedVisibility.group => group == null ? '공유할 모임 선택' : '$group 멤버에게 공개',
    };
  }

  @override
  Widget build(BuildContext context) => DetailScaffold(
    title: widget.editing == null ? '기도제목 쓰기' : '기도제목 수정',
    child: Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          TextFormField(
            controller: _title,
            decoration: InputDecoration(
              labelText: AppCopy.text(context, '기도제목'),
            ),
            maxLength: 120,
            enabled: !_saving,
            validator: (value) =>
                value == null || value.trim().isEmpty ? '기도제목을 입력해 주세요.' : null,
          ),
          TextFormField(
            controller: _body,
            focusNode: _bodyFocus,
            decoration: InputDecoration(
              labelText: AppCopy.text(context, '내용 (선택)'),
            ),
            maxLength: 3000,
            minLines: 4,
            maxLines: 8,
            enabled: !_saving,
          ),
          MentionSuggestions(
            controller: _body,
            focusNode: _bodyFocus,
            repository: widget.repository,
          ),
          TextFormField(
            controller: _tags,
            decoration: const InputDecoration(
              labelText: '태그 (선택)',
              helperText: '쉼표나 공백으로 구분해 주세요.',
            ),
            enabled: !_saving,
            validator: _validateTags,
          ),
          const SizedBox(height: 8),
          if (widget.editing == null && widget.group == null)
            DropdownButtonFormField<FeedVisibility>(
              initialValue: _visibility,
              decoration: InputDecoration(
                labelText: AppCopy.text(context, '공개 범위'),
              ),
              isExpanded: true,
              items: [
                for (final value in FeedVisibility.values)
                  DropdownMenuItem(value: value, child: UiText(value.label)),
              ],
              onChanged: _saving
                  ? null
                  : (value) {
                      if (value == null) return;
                      setState(() => _visibility = value);
                      if (value == FeedVisibility.group && _groups == null) {
                        unawaited(_loadGroups());
                      }
                    },
            ),
          if (widget.editing == null &&
              widget.group == null &&
              _visibility == FeedVisibility.group) ...[
            const SizedBox(height: 12),
            if (_groups case final groups?)
              if (groups.isEmpty)
                uiNote('모임 탭에서 모임에 가입하면 여기에 표시돼요.')
              else
                DropdownButtonFormField<String>(
                  initialValue: _groupId,
                  decoration: InputDecoration(
                    labelText: AppCopy.text(context, '공유할 모임'),
                  ),
                  isExpanded: true,
                  items: [
                    for (final group in groups)
                      DropdownMenuItem(
                        value: group.id,
                        child: Text(
                          group.name,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: _saving
                      ? null
                      : (value) => setState(() => _groupId = value),
                  validator: (value) => value == null ? '모임을 선택해 주세요.' : null,
                )
            else if (_groupError case final message?) ...[
              Text(message),
              TextButton(
                onPressed: _loadGroups,
                child: const UiText('모임 다시 불러오기'),
              ),
            ] else
              const LinearProgressIndicator(),
          ],
          if (_error case final message?) ...[
            const SizedBox(height: 12),
            Text(
              message,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          const SizedBox(height: 20),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(switch (_visibility) {
              FeedVisibility.private => Icons.lock_outline,
              FeedVisibility.public => Icons.public,
              _ => Icons.people_outline,
            }),
            title: const UiText('공개 범위'),
            subtitle: UiText(_audienceSummary),
          ),
          FilledButton(
            onPressed:
                _saving ||
                    (widget.editing == null &&
                        _visibility == FeedVisibility.group &&
                        _groupId == null)
                ? null
                : _publish,
            child: UiText(
              _saving
                  ? '저장 중'
                  : widget.editing == null
                  ? '기도제목 올리기'
                  : '수정 저장',
            ),
          ),
        ],
      ),
    ),
  );
}
