import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../experience/experience.dart';
import '../prayer_topics/data/prayer_topic_repository.dart';
import 'home_feed_page.dart';
import 'prayer_feed.dart';

Future<bool?> showCreateGathering(
  BuildContext context,
  PrayerFeedRepository repository,
) {
  final requestId = newFeedRequestId();
  return showDialog<bool>(
    context: context,
    builder: (_) => _ConnectionDialog(
      title: '모임 만들기',
      label: '모임 이름',
      action: (name) => repository.createGroup(requestId, name),
      maxLength: 60,
    ),
  );
}

class FeedConnectionsPage extends StatefulWidget {
  const FeedConnectionsPage({
    super.key,
    required this.repository,
    required this.store,
  });

  final PrayerFeedRepository repository;
  final PrayerStore store;

  @override
  State<FeedConnectionsPage> createState() => _FeedConnectionsPageState();
}

class _FeedConnectionsPageState extends State<FeedConnectionsPage> {
  List<FeedGroup> _groups = [];
  List<FollowedPerson> _following = [];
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
      final (groups, following) = await (
        _repository.loadGroups(),
        _repository.loadFollowing(),
      ).wait;
      if (!mounted) return;
      setState(() {
        _groups = groups;
        _following = following;
      });
    } on Object {
      if (mounted) setState(() => _error = '모임과 팔로잉을 불러오지 못했어요.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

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
    if (mounted && saved == true) await _load();
  }

  Future<void> _remove(
    String prompt,
    String button,
    Future<void> Function() action,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(prompt),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(button),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() => _working = true);
    try {
      await action();
      if (mounted) await _load();
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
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
        title: Text('${group.name} 초대 코드'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            QrImageView(
              data: group.inviteCode!,
              size: 180,
              backgroundColor: Colors.white,
              semanticsLabel: '모임 초대 코드 QR',
            ),
            const SizedBox(height: 8),
            SelectableText(group.inviteCode!),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('닫기'),
          ),
          FilledButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: group.inviteCode!));
              if (!context.mounted) return;
              ScaffoldMessenger.of(context)
                  .showSnackBar(const SnackBar(content: Text('초대 코드를 복사했어요.')));
              Navigator.pop(context);
            },
            icon: const Icon(Icons.copy),
            label: const Text('복사'),
          ),
        ],
      ),
    );
  }

  void _openGroup(FeedGroup group) => openPage(
    context,
    DetailScaffold(
      title: group.name,
      child: HomeFeedPage(
        repository: _repository,
        store: widget.store,
        group: group,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final busy = _working || _loading;
    return PageBody(
      title: '모임',
      children: [
        if (_loading) const LinearProgressIndicator(),
        if (_error case final message?) ...[
          Text(message),
          TextButton(
            onPressed: busy ? null : _load,
            child: const Text('다시 불러오기'),
          ),
        ],
        heading('가입한 모임'),
        if (_groups.isEmpty && !_loading && _error == null)
          note('모임을 만들거나 초대 코드로 가입해 보세요.'),
        for (final group in _groups)
          Paper(
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.groups_outlined),
              title: Text(group.name),
              subtitle: const Text('모임 피드 보기'),
              onTap: busy ? null : () => _openGroup(group),
              trailing: group.inviteCode == null
                  ? IconButton(
                      tooltip: '모임 나가기',
                      icon: const Icon(Icons.exit_to_app),
                      onPressed: busy
                          ? null
                          : () => _remove(
                              '${group.name} 모임에서 나갈까요?',
                              '나가기',
                              () => _repository.leaveGroup(group.id),
                            ),
                    )
                  : IconButton(
                      tooltip: '모임 초대 코드',
                      icon: const Icon(Icons.key_outlined),
                      onPressed: () => _showInvite(group),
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
              label: const Text('모임 만들기'),
            ),
            OutlinedButton.icon(
              onPressed: busy
                  ? null
                  : () => _enter(
                      '모임 가입',
                      '모임장의 초대 코드',
                      _repository.joinGroup,
                      maxLength: 32,
                    ),
              icon: const Icon(Icons.vpn_key_outlined),
              label: const Text('초대 코드로 가입'),
            ),
          ],
        ),
        const Divider(),
        heading('내가 팔로우하는 친구'),
        if (_following.isEmpty && !_loading && _error == null)
          note('친구의 User name을 입력해 팔로우할 수 있어요.'),
        for (final person in _following)
          Paper(
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.person_outline),
              title: Text(person.nickname),
              trailing: IconButton(
                tooltip: '팔로우 해제',
                onPressed: busy
                    ? null
                    : () => _remove(
                        '${person.nickname}님 팔로우를 해제할까요?',
                        '해제',
                        () => _repository.unfollow(person.id),
                      ),
                icon: const Icon(Icons.person_remove_outlined),
              ),
            ),
          ),
        OutlinedButton.icon(
          onPressed: busy
              ? null
              : () => _enter(
                  '친구 팔로우',
                  '친구의 User name',
                  _repository.follow,
                  maxLength: 50,
                ),
          icon: const Icon(Icons.person_add_alt_outlined),
          label: const Text('친구 팔로우'),
        ),
        TextButton.icon(
          onPressed: () => openPage(
            context,
            DetailScaffold(
              title: '기도방과 일정',
              child: GroupsScreen(store: widget.store),
            ),
          ),
          icon: const Icon(Icons.calendar_month_outlined),
          label: const Text('기기에 저장된 기도방과 일정'),
        ),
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
    title: Text(widget.title),
    scrollable: true,
    content: TextField(
      enabled: !_sending,
      autofocus: true,
      maxLength: widget.maxLength,
      decoration: InputDecoration(labelText: widget.label, errorText: _error),
      onChanged: (value) => setState(() => _value = value),
      onSubmitted: (_) => _submit(),
    ),
    actions: [
      TextButton(
        onPressed: _sending ? null : () => Navigator.pop(context),
        child: const Text('취소'),
      ),
      FilledButton(
        onPressed: _sending || _value.trim().isEmpty ? null : _submit,
        child: Text(_sending ? '처리 중' : '확인'),
      ),
    ],
  );
}
