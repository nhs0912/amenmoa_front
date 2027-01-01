import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../app/localization/app_language.dart';
import '../experience/experience.dart';
import '../prayer_topics/data/prayer_topic_repository.dart';
import 'community_picker.dart';
import 'group_invitation_list.dart';
import 'group_requests_page.dart';
import 'home_feed_page.dart';
import 'prayer_feed.dart';
import 'prayer_rooms.dart';

Future<bool?> showCreateGathering(
  BuildContext context,
  PrayerFeedRepository repository,
) => Navigator.of(context).push<bool>(
  MaterialPageRoute(
    builder: (_) => _CreateGatheringPage(repository: repository),
  ),
);

class FeedConnectionsPage extends StatefulWidget {
  const FeedConnectionsPage({
    super.key,
    required this.repository,
    required this.store,
    this.showRooms = false,
    this.onSegmentChanged,
  });

  final PrayerFeedRepository repository;
  final PrayerStore store;
  final bool showRooms;
  final ValueChanged<bool>? onSegmentChanged;

  @override
  State<FeedConnectionsPage> createState() => _FeedConnectionsPageState();
}

class _FeedConnectionsPageState extends State<FeedConnectionsPage> {
  late bool _rooms = widget.showRooms;
  List<FeedGroup> _groups = [];
  List<FeedGroup> _discover = [];
  bool _loading = false, _working = false;
  String? _error;
  PrayerFeedRepository get _repository => widget.repository;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final (groups, discover) = await (
        _repository.loadGroups(),
        _repository.discoverGroups(),
      ).wait;
      if (!mounted) return;
      setState(() {
        _groups = groups;
        _discover = discover;
      });
    } on Object {
      if (mounted) setState(() => _error = '모임을 불러오지 못했어요.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _showRequests() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => GroupRequestsPage(
          repository: _repository,
          received: _groups.any((g) => g.inviteCode != null),
        ),
      ),
    );
    if (mounted) await _load();
  }

  void _submitted() => ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: UiText('가입을 요청했어요. 모임장이 승인하면 참여할 수 있어요.')),
  );

  Future<void> _enter(
    String title,
    String label,
    Future<void> Function(String) action, {
    required int maxLength,
  }) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ConnectionDialog(
        title: title,
        label: label,
        action: action,
        maxLength: maxLength,
      ),
    );
    if (mounted && saved == true) {
      _submitted();
      await _load();
    }
  }

  Future<void> _remove(
    String prompt,
    String button,
    Future<void> Function()? action, {
    FeedGroup? deleting,
  }) async {
    var typed = '';
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: deleting == null,
      builder: (context) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          scrollable: true,
          title: Text(prompt),
          content: deleting == null
              ? null
              : TextField(
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: AppCopy.text(context, '모임 이름 입력'),
                    helperText: deleting.name,
                    helperMaxLines: 3,
                  ),
                  onChanged: (value) => refresh(() => typed = value),
                ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const UiText('취소'),
            ),
            FilledButton(
              style: deleting == null
                  ? null
                  : FilledButton.styleFrom(
                      backgroundColor: Theme.of(context).colorScheme.error,
                    ),
              onPressed:
                  deleting != null && (typed.isEmpty || typed != deleting.name)
                  ? null
                  : () => Navigator.pop(context, true),
              child: Text(button),
            ),
          ],
        ),
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() => _working = true);
    try {
      if (deleting != null) {
        await _repository.deleteGroup(deleting.id, typed);
      } else {
        await action!();
      }
      if (mounted) await _load();
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: UiErrorText(
              error is PrayerTopicFailure
                  ? error.message
                  : '변경하지 못했어요. 다시 시도해 주세요.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _showInvite(FeedGroup group) async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: UiText('{name} 초대 코드', values: {'name': group.name}),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            QrImageView(
              data: group.inviteCode!,
              size: 180,
              backgroundColor: Colors.white,
              semanticsLabel: AppCopy.text(context, '모임 초대 코드 QR'),
            ),
            const SizedBox(height: 8),
            SelectableText(group.inviteCode!),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const UiText('닫기'),
          ),
          FilledButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: group.inviteCode!));
              if (!context.mounted) return;
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(const SnackBar(content: UiText('초대 코드를 복사했어요.')));
              Navigator.pop(context);
            },
            icon: const Icon(Icons.copy),
            label: const UiText('복사'),
          ),
        ],
      ),
    );
  }

  Widget _deleteGroup(FeedGroup group) => TextButton.icon(
    style: TextButton.styleFrom(
      foregroundColor: Theme.of(context).colorScheme.error,
    ),
    onPressed: _working || _loading
        ? null
        : () => _remove(
            AppCopy.text(
              context,
              '{name} 모임과 모임 기도제목, 공지를 모두 삭제할까요? 되돌릴 수 없어요.',
              {'name': group.name},
            ),
            AppCopy.text(context, '모임 삭제'),
            null,
            deleting: group,
          ),
    icon: const Icon(Icons.delete_outline),
    label: const UiText('모임 삭제'),
  );

  Future<void> _openGroup(FeedGroup group) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => DetailScaffold(
          title: group.name,
          translateTitle: false,
          child: HomeFeedPage(
            repository: _repository,
            store: widget.store,
            group: group,
          ),
        ),
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final busy = _working || _loading;
    return PageBody(
      title: '함께',
      children: [
        TogetherSegments(
          rooms: _rooms,
          onChanged: (rooms) {
            setState(() => _rooms = rooms);
            widget.onSegmentChanged?.call(rooms);
          },
        ),
        if (_rooms)
          PrayerRoomDirectory(repository: _repository, store: widget.store)
        else ...[
          if (_loading) const LinearProgressIndicator(),
          if (_error case final message?) ...[
            UiErrorText(message),
            TextButton(
              onPressed: busy ? null : _load,
              child: const UiText('다시 불러오기'),
            ),
          ],
          FilledButton.tonalIcon(
            onPressed: busy ? null : _showRequests,
            icon: const Icon(Icons.how_to_reg_outlined),
            label: const UiText('모임 가입 요청'),
          ),
          uiHeading('가입한 모임'),
          if (_groups.isEmpty && !_loading && _error == null)
            uiNote('모임을 만들거나 초대 코드로 가입해 보세요.'),
          for (final group in _groups)
            Paper(
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Tooltip(
                  message: AppCopy.text(
                    context,
                    group.public ? '공개 모임' : '비공개 모임',
                  ),
                  child: Icon(group.public ? Icons.public : Icons.lock_outline),
                ),
                title: Text(group.name),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    UiText(group.public ? '공개 · 모임 피드' : '비공개 · 모임 피드'),
                    if (group.canDelete) _deleteGroup(group),
                  ],
                ),
                onTap: busy ? null : () => _openGroup(group),
                trailing: group.inviteCode == null
                    ? IconButton(
                        tooltip: AppCopy.text(context, '모임 나가기'),
                        icon: const Icon(Icons.exit_to_app),
                        onPressed: busy
                            ? null
                            : () => _remove(
                                AppCopy.text(context, '{name} 모임에서 나갈까요?', {
                                  'name': group.name,
                                }),
                                '나가기',
                                () => _repository.leaveGroup(group.id),
                              ),
                      )
                    : PopupMenuButton<bool>(
                        tooltip: AppCopy.text(context, '모임 관리'),
                        onSelected: (visibility) {
                          if (!visibility) {
                            _showInvite(group);
                          } else {
                            _remove(
                              group.public ? '비공개 모임으로 바꿀까요?' : '공개 모임으로 바꿀까요?',
                              '변경',
                              () => _repository.setGroupVisibility(
                                group.id,
                                !group.public,
                              ),
                            );
                          }
                        },
                        itemBuilder: (_) => [
                          const PopupMenuItem(
                            value: false,
                            child: UiText('모임 초대 코드'),
                          ),
                          PopupMenuItem(
                            value: true,
                            child: UiText(group.public ? '비공개로 변경' : '공개로 변경'),
                          ),
                        ],
                      ),
              ),
            ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                onPressed: busy
                    ? null
                    : () async {
                        final created = await showCreateGathering(
                          context,
                          _repository,
                        );
                        if (mounted && created == true) await _load();
                      },
                icon: const Icon(Icons.add),
                label: const UiText('모임 만들기'),
              ),
              OutlinedButton.icon(
                onPressed: busy
                    ? null
                    : () => _enter(
                        '모임 가입 요청',
                        '모임장의 초대 코드',
                        _repository.joinGroup,
                        maxLength: 32,
                      ),
                icon: const Icon(Icons.vpn_key_outlined),
                label: const UiText('초대 코드로 가입 요청'),
              ),
            ],
          ),
          const Divider(),
          uiHeading('초대 받은 모임'),
          GroupInvitationList(repository: _repository, onChanged: _load),
          uiHeading('공개 모임 둘러보기'),
          if (_discover.isEmpty && !_loading && _error == null)
            uiNote('아직 가입할 수 있는 공개 모임이 없어요.'),
          for (final group in _discover)
            Paper(
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.public),
                title: Text(group.name),
                subtitle: group.canDelete ? _deleteGroup(group) : null,
                trailing: group.pending
                    ? const UiText('승인 대기 중')
                    : TextButton(
                        onPressed: busy
                            ? null
                            : () => _remove(
                                AppCopy.text(context, '{name} 모임에 가입을 요청할까요?', {
                                  'name': group.name,
                                }),
                                AppCopy.text(context, '가입 요청'),
                                () async {
                                  await _repository.joinPublicGroup(group.id);
                                  if (mounted) _submitted();
                                },
                              ),
                        child: const UiText('가입 요청'),
                      ),
              ),
            ),
        ],
      ],
    );
  }
}

class _ConnectionDialog extends StatefulWidget {
  const _ConnectionDialog({
    required this.title,
    required this.label,
    required this.action,
    required this.maxLength,
  });
  final String title, label;
  final Future<void> Function(String) action;
  final int maxLength;

  @override
  State<_ConnectionDialog> createState() => _ConnectionDialogState();
}

class _ConnectionDialogState extends State<_ConnectionDialog> {
  String _value = '';
  String? _error;
  bool _sending = false;

  Future<void> _submit() async {
    if (_sending || _value.trim().isEmpty) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await widget.action(_value.trim());
      if (mounted) Navigator.pop(context, true);
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _sending = false;
          _error = error is PrayerTopicFailure
              ? error.message
              : '요청을 처리하지 못했어요.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: UiText(widget.title),
    scrollable: true,
    content: TextField(
      enabled: !_sending,
      autofocus: true,
      maxLength: widget.maxLength,
      decoration: InputDecoration(
        labelText: AppCopy.text(context, widget.label),
        errorText: _error == null ? null : AppCopy.error(context, _error!),
      ),
      onChanged: (value) => setState(() => _value = value),
      onSubmitted: (_) => _submit(),
    ),
    actions: [
      TextButton(
        onPressed: _sending ? null : () => Navigator.pop(context),
        child: const UiText('취소'),
      ),
      FilledButton(
        onPressed: _sending || _value.trim().isEmpty ? null : _submit,
        child: UiText(_sending ? '처리 중' : '확인'),
      ),
    ],
  );
}

class _CreateGatheringPage extends StatefulWidget {
  const _CreateGatheringPage({required this.repository});
  final PrayerFeedRepository repository;

  @override
  State<_CreateGatheringPage> createState() => _CreateGatheringPageState();
}

class _CreateGatheringPageState extends State<_CreateGatheringPage> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _requestId = newFeedRequestId();
  CommunitySelection _selected = {};
  bool _public = false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.createGroup(
        _requestId,
        _name.text.trim(),
        public: _public,
        inviteeIds: _selected.keys.toList(),
      );
      if (mounted) Navigator.pop(context, true);
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _error = error is PrayerTopicFailure
              ? error.message
              : '모임을 만들지 못했어요.';
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => DetailScaffold(
    title: '모임 만들기',
    child: Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          TextFormField(
            controller: _name,
            enabled: !_saving,
            maxLength: 60,
            decoration: InputDecoration(
              labelText: AppCopy.text(context, '모임 이름'),
            ),
            validator: (value) => (value ?? '').trim().isEmpty
                ? AppCopy.text(context, '모임 이름을 입력해 주세요.')
                : null,
          ),
          SwitchListTile(
            value: _public,
            secondary: Icon(_public ? Icons.public : Icons.lock_outline),
            title: UiText(_public ? '공개 모임' : '비공개 모임'),
            subtitle: UiText(
              _public
                  ? '누구나 찾아보고 가입을 요청할 수 있어요.'
                  : '초대받거나 초대 코드가 있으면 가입을 요청할 수 있어요.',
            ),
            onChanged: _saving
                ? null
                : (value) => setState(() => _public = value),
          ),
          ListTile(
            leading: const Icon(Icons.person_add_alt),
            title: Text(selectedPeopleLabel(_selected)),
            subtitle: const UiText('초대할 친구 선택 · 선택 사항'),
            onTap: _saving
                ? null
                : () async {
                    final result = await pickCommunityMembers(
                      context,
                      widget.repository,
                      _selected,
                    );
                    if (mounted && result != null) {
                      setState(() => _selected = result);
                    }
                  },
          ),
          if (_error case final error?) UiErrorText(error),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _saving ? null : _create,
            child: UiText(_saving ? '만드는 중' : '모임 만들기'),
          ),
        ],
      ),
    ),
  );
}
