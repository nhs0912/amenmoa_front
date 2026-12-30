import 'feed_presentation.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/localization/app_language.dart';
import '../experience/experience.dart';
import '../prayer_topics/data/prayer_topic_repository.dart';
import 'community_picker.dart';
import 'mention_suggestions.dart';
import 'feed_text_input.dart';
import 'prayer_feed.dart';
import 'topic_photos.dart';

class TopicComposerPage extends StatefulWidget {
  const TopicComposerPage({
    super.key,
    required this.repository,
    this.editing,
    this.group,
    this.onPublished,
  });
  final PrayerFeedRepository repository;
  final FeedTopic? editing;
  final FeedGroup? group;
  final ValueChanged<FeedTopic>? onPublished;

  @override
  State<TopicComposerPage> createState() => _TopicComposerPageState();
}

class _TopicComposerPageState extends State<TopicComposerPage> {
  final _form = GlobalKey<FormState>();
  final _title = MentionEditingController();
  final _titleFocus = FocusNode();
  final _body = MentionEditingController();
  final _bodyFocus = FocusNode();
  static final _separator = RegExp(r'[,，、\s]');
  late final _photos = PhotoDraft(widget.editing);
  late final _people = widget.repository.loadFollowing();
  Widget _tagPhoto(String tag) => FutureBuilder(
    future: _people,
    builder: (context, snapshot) {
      final member = snapshot.data
          ?.where((p) => '@${p.nickname}'.toLowerCase() == tag.toLowerCase())
          .firstOrNull;
      final known = widget.editing?.tagMembers[tag];
      return FeedAvatar(
        repository: widget.repository,
        memberId: member?.id ?? known?.id,
        version: member?.avatarVersion ?? known?.version,
        size: 24,
      );
    },
  );
  final _tags = MentionEditingController();
  final _confirmedTags = <String>[];
  final _tagsFocus = FocusNode();
  final _requestId = newFeedRequestId();
  FeedVisibility _visibility = FeedVisibility.private;
  String? _groupId, _error, _groupError;
  CommunitySelection _recipients = {};
  List<FeedGroup>? _groups;
  bool _loadingGroups = false;
  bool _saving = false;

  bool get _canChooseAudience => widget.editing != null || widget.group == null;
  String? get _selectedGroupId =>
      _visibility == FeedVisibility.group ? _groupId : null;
  List<String>? get _selectedRecipientIds =>
      _visibility == FeedVisibility.friends ? _recipients.keys.toList() : null;
  bool get _recipientsChanged {
    final original = widget.editing?.recipients.keys.toSet() ?? const {};
    final current = _visibility == FeedVisibility.friends
        ? _recipients.keys.toSet()
        : const <String>{};
    return original.length != current.length || !original.containsAll(current);
  }

  bool get _audienceChanged => switch (widget.editing) {
    final topic? =>
      topic.visibility != _visibility ||
          topic.groupId != _selectedGroupId ||
          _recipientsChanged,
    null => false,
  };
  bool get _needsGroup =>
      _canChooseAudience &&
      _visibility == FeedVisibility.group &&
      (widget.editing == null || _audienceChanged);

  @override
  void initState() {
    super.initState();
    _tags.addListener(_confirmTags);
    if (widget.editing case final topic?) {
      _title.text = topic.title;
      _body.text = topic.body;
      _confirmedTags.addAll(topic.tags);
      _visibility = topic.visibility;
      _groupId = topic.groupId;
      _recipients = Map<String, String>.of(topic.recipients);
      if (_visibility == FeedVisibility.group) unawaited(_loadGroups());
    } else if (widget.group case final group?) {
      _visibility = FeedVisibility.group;
      _groupId = group.id;
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _titleFocus.dispose();
    _body.dispose();
    _bodyFocus.dispose();
    _photos.dispose();
    _tags.dispose();
    _tagsFocus.dispose();
    super.dispose();
  }

  List<String> _collectTags(String input) {
    final tags = {for (final tag in _confirmedTags) tag.toLowerCase(): tag};
    for (final part in input.split(_separator)) {
      final tag = part.replaceFirst(RegExp(r'^#'), '');
      if (tag.isNotEmpty) tags.putIfAbsent(tag.toLowerCase(), () => tag);
    }
    return tags.values.toList();
  }

  List<String> get _tagValues => _collectTags(_tags.text);

  void _confirmTags({bool finish = false}) {
    final value = _tags.value;
    final text = value.text;
    if (value.isComposingRangeValid && !value.composing.isCollapsed) return;
    final end = finish ? text.length : text.lastIndexOf(_separator) + 1;
    if (end == 0) return;
    final tags = _collectTags(text.substring(0, end));
    final draft = text.substring(end);
    setState(() {
      _confirmedTags
        ..clear()
        ..addAll(tags);
      _tags.value = TextEditingValue(
        text: draft,
        selection: TextSelection.collapsed(
          offset: (value.selection.extentOffset - end).clamp(0, draft.length),
        ),
      );
    });
  }

  String? _validateTags(String? _) {
    final tags = _tagValues;
    if (tags.length > 10) {
      return AppCopy.text(context, '태그는 최대 10개까지 넣을 수 있어요.');
    }
    final allowed = RegExp(
      r'^(?:[\p{L}\p{M}\p{N}_-]+|@[\p{L}\p{M}\p{N}_-]+(?:\.[\p{L}\p{M}\p{N}_-]+)*)$',
      unicode: true,
    );
    if (tags.any((tag) => tag.runes.length > 30 || !allowed.hasMatch(tag))) {
      return AppCopy.text(context, '태그는 글자·숫자·밑줄·하이픈을 사용해 1~30자로 입력해 주세요.');
    }
    return null;
  }

  Future<void> _loadGroups() async {
    if (_loadingGroups) return;
    _loadingGroups = true;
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
    } finally {
      _loadingGroups = false;
    }
  }

  Future<void> _pickFriends() async {
    final selected = await pickCommunityMembers(
      context,
      widget.repository,
      _recipients,
    );
    if (!mounted || selected == null) return;
    setState(() {
      _recipients = selected;
      _error = null;
    });
  }

  Future<void> _publish() async {
    if (_saving || !_form.currentState!.validate()) return;
    if (_canChooseAudience &&
        _visibility == FeedVisibility.friends &&
        _recipients.isEmpty) {
      setState(() => _error = '공개할 친구를 1명 이상 선택해 주세요.');
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final ids = await _photos.upload(widget.repository);
      if (!mounted) return;
      if (widget.editing case final topic?) {
        await widget.repository.editTopic(
          topic.id,
          title: _title.text.trim(),
          body: _body.text.trim(),
          tags: _tagValues,
          photoIds: ids,
          visibility: _audienceChanged ? _visibility : null,
          groupId: _audienceChanged ? _selectedGroupId : null,
          recipientIds: _audienceChanged ? _selectedRecipientIds : null,
        );
      } else {
        final topic = await widget.repository.publishTopic(
          requestId: _requestId,
          title: _title.text.trim(),
          body: _body.text.trim(),
          visibility: _visibility,
          groupId: _selectedGroupId,
          recipientIds: _selectedRecipientIds,
          tags: _tagValues,
          photoIds: ids,
        );
        widget.onPublished?.call(topic);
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

  @override
  Widget build(BuildContext context) => DetailScaffold(
    title: widget.editing == null ? '기도제목 쓰기' : '기도제목 수정',
    child: Form(
      key: _form,
      child: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 40),
        children: [
          TextFormField(
            controller: _title,
            focusNode: _titleFocus,
            selectAllOnFocus: false,
            magnifierConfiguration: TextMagnifierConfiguration.disabled,
            decoration: InputDecoration(
              labelText: AppCopy.text(context, '기도제목'),
              suffixIcon: FeedEmojiButton(
                controller: _title,
                focusNode: _titleFocus,
                enabled: !_saving,
              ),
            ),
            maxLength: 120,
            enabled: !_saving,
            validator: (value) => value == null || value.trim().isEmpty
                ? AppCopy.text(context, '기도제목을 입력해 주세요.')
                : null,
          ),
          MentionSuggestions(
            controller: _title,
            focusNode: _titleFocus,
            repository: widget.repository,
          ),
          TextFormField(
            controller: _body,
            scrollPadding: const EdgeInsets.all(32),
            focusNode: _bodyFocus,
            selectAllOnFocus: false,
            magnifierConfiguration: TextMagnifierConfiguration.disabled,
            decoration: InputDecoration(
              labelText: AppCopy.text(context, '내용 (선택)'),
              suffixIcon: FeedEmojiButton(
                controller: _body,
                focusNode: _bodyFocus,
                enabled: !_saving,
              ),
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
          PhotoStrip(_photos, widget.repository, _saving),
          FormField<String>(
            validator: _validateTags,
            builder: (field) => ListenableBuilder(
              listenable: _tagsFocus,
              builder: (context, _) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _saving ? null : () => _tagsFocus.requestFocus(),
                child: InputDecorator(
                  isFocused: _tagsFocus.hasFocus,
                  decoration: InputDecoration(
                    enabled: !_saving,
                    labelText: AppCopy.text(context, '태그 (선택)'),
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                    helperText: AppCopy.text(
                      context,
                      '쉼표나 공백으로 구분하고, @userName으로 태그할 수 있어요.',
                    ),
                    helperMaxLines: 2,
                    errorText: field.errorText,
                    errorMaxLines: 4,
                  ),
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final tag in _confirmedTags)
                        InputChip(
                          key: ValueKey(tag),
                          avatar: tag.startsWith("@") ? _tagPhoto(tag) : null,
                          label: Text(feedTagLabel(tag)),
                          onDeleted: _saving
                              ? null
                              : () {
                                  setState(() => _confirmedTags.remove(tag));
                                  if (field.hasError) field.validate();
                                },
                        ),
                      // Keep the editable mounted as chips are inserted before it.
                      IntrinsicWidth(
                        key: const ValueKey<int>(0),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minWidth: 96,
                            minHeight: 32,
                          ),
                          child: TextFormField(
                            controller: _tags,
                            focusNode: _tagsFocus,
                            magnifierConfiguration:
                                TextMagnifierConfiguration.disabled,
                            decoration: const InputDecoration.collapsed(
                              hintText: null,
                              filled: false,
                            ),
                            enabled: !_saving,
                            onFieldSubmitted: (_) => _confirmTags(finish: true),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          MentionSuggestions(
            controller: _tags,
            focusNode: _tagsFocus,
            repository: widget.repository,
          ),
          const SizedBox(height: 8),
          if (_canChooseAudience)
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
          if (_canChooseAudience && _visibility == FeedVisibility.group) ...[
            const SizedBox(height: 12),
            if (_groups case final groups?)
              if (groups.isEmpty)
                uiNote('모임 탭에서 모임에 가입하면 여기에 표시돼요.')
              else
                DropdownButtonFormField<String>(
                  initialValue: groups.any((group) => group.id == _groupId)
                      ? _groupId
                      : null,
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
                  validator: (value) => value == null && _needsGroup
                      ? AppCopy.text(context, '모임을 선택해 주세요.')
                      : null,
                )
            else if (_groupError case final message?) ...[
              UiErrorText(message),
              TextButton(
                onPressed: _loadGroups,
                child: const UiText('모임 다시 불러오기'),
              ),
            ] else
              const LinearProgressIndicator(),
          ],
          if (_canChooseAudience && _visibility == FeedVisibility.friends) ...[
            const SizedBox(height: 12),
            Material(
              color: Theme.of(context).colorScheme.surfaceContainerLowest,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(color: Color(0xFFE3DDD0)),
              ),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                leading: const Icon(Icons.person_add_alt, color: forest),
                title: UiText(
                  _recipients.isEmpty ? '공개할 친구 선택' : '선택한 친구 {count}명',
                  values: {'count': _recipients.length},
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: _recipients.isEmpty
                    ? const UiText('선택한 친구만 이 기도제목을 볼 수 있어요.')
                    : null,
                trailing: const Icon(Icons.chevron_right),
                onTap: _saving ? null : _pickFriends,
              ),
            ),
            if (_recipients.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final entry in _recipients.entries)
                    InputChip(
                      label: Text('@${entry.value}'),
                      onDeleted: _saving
                          ? null
                          : () => setState(() => _recipients.remove(entry.key)),
                    ),
                ],
              ),
            ],
          ],
          if (_audienceChanged && _visibility != FeedVisibility.private)
            uiNote('기존 댓글과 기도 참여자 목록도 선택한 범위에 표시됩니다.'),
          if (_error case final message?) ...[
            const SizedBox(height: 12),
            UiErrorText(
              message,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          const SizedBox(height: 20),
          if (widget.group case final group? when !_canChooseAudience)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.people_outline),
              title: const UiText('공개 범위'),
              subtitle: UiText(
                '{group} 멤버에게 공개',
                values: {'group': group.name},
              ),
            ),
          FilledButton(
            onPressed:
                _saving ||
                    (_needsGroup &&
                        _groups?.any((group) => group.id == _groupId) != true)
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
