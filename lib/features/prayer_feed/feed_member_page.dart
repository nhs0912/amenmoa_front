import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../experience/experience.dart';
import '../prayer_topics/data/prayer_topic_repository.dart';
import 'feed_presentation.dart';
import 'prayer_feed.dart';

class FeedMemberPage extends StatefulWidget {
  const FeedMemberPage({
    super.key,
    required this.repository,
    this.memberId,
    this.onFollowChanged,
    this.nameDisplay = FeedNameDisplay.userName,
  });

  final PrayerFeedRepository repository;
  final String? memberId;
  final ValueChanged<FeedMember>? onFollowChanged;
  final FeedNameDisplay nameDisplay;

  @override
  State<FeedMemberPage> createState() => _FeedMemberPageState();
}

class _FeedMemberPageState extends State<FeedMemberPage> {
  late Future<FeedMember> _profile = widget.repository.loadMember(
    widget.memberId,
  );
  bool _saving = false;
  bool _savingPhoto = false;

  void _reload() => setState(() {
    _profile = widget.repository.loadMember(widget.memberId);
  });

  Future<void> _follow(FeedMember member) async {
    setState(() => _saving = true);
    try {
      final updated = await widget.repository.setFollowing(
        member.id,
        !member.followed,
      );
      if (!mounted) return;
      setState(() => _profile = Future.value(updated));
      widget.onFollowChanged?.call(updated);
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_message(error))));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openConnections(FeedMember member, ConnectionList list) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _ConnectionsPage(
          owner: member,
          initialList: list,
          repository: widget.repository,
          onFollowChanged: widget.onFollowChanged,
          nameDisplay: widget.nameDisplay,
        ),
      ),
    );
    if (mounted) _reload();
  }

  Future<void> _changePhoto({bool remove = false}) async {
    if (_savingPhoto) return;
    setState(() => _savingPhoto = true);
    try {
      Uint8List? png;
      if (!remove) {
        final image = await openFile(
          acceptedTypeGroups: const [
            XTypeGroup(
              label: '이미지',
              extensions: ['png', 'jpg', 'jpeg', 'webp'],
              mimeTypes: ['image/png', 'image/jpeg', 'image/webp'],
              uniformTypeIdentifiers: ['public.image'],
            ),
          ],
        );
        if (image == null) return;
        if (await image.length() > 8 * 1024 * 1024) {
          throw const PrayerTopicFailure('8MB 이하의 사진을 선택해 주세요.');
        }
        final buffer = await ui.ImmutableBuffer.fromUint8List(
          await image.readAsBytes(),
        );
        final codec = await ui.instantiateImageCodecWithSize(
          buffer,
          getTargetSize: (width, height) => width >= height
              ? ui.TargetImageSize(width: width > 192 ? 192 : width)
              : ui.TargetImageSize(height: height > 192 ? 192 : height),
        );
        try {
          final frame = await codec.getNextFrame();
          try {
            final data = await frame.image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            if (data == null) throw const PrayerTopicFailure('사진을 읽지 못했어요.');
            png = data.buffer.asUint8List(
              data.offsetInBytes,
              data.lengthInBytes,
            );
          } finally {
            frame.image.dispose();
          }
        } finally {
          codec.dispose();
        }
      }
      if (!mounted) return;
      final updated = await widget.repository.setMyAvatar(png);
      if (mounted) setState(() => _profile = Future.value(updated));
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_message(error))));
      }
    } finally {
      if (mounted) setState(() => _savingPhoto = false);
    }
  }

  @override
  Widget build(BuildContext context) => DetailScaffold(
    title: '회원 프로필',
    child: FutureBuilder<FeedMember>(
      future: _profile,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return PageBody(
            title: '프로필을 불러오지 못했어요.',
            children: [
              TextButton(onPressed: _reload, child: const Text('다시 시도')),
            ],
          );
        }
        final member = snapshot.data;
        if (member == null) {
          return const Center(child: CircularProgressIndicator());
        }
        return PageBody(
          title: widget.nameDisplay.format(
            member.userName,
            member.name,
            markUserName: true,
          ),
          children: [
            Paper(
              child: Row(
                children: [
                  FeedAvatar(
                    repository: widget.repository,
                    memberId: member.id,
                    version: member.avatarVersion,
                    size: 44,
                    onTap: member.mine && !_savingPhoto ? _changePhoto : null,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextButton(
                      onPressed: () =>
                          _openConnections(member, ConnectionList.followers),
                      child: Text('팔로워 ${member.followers}'),
                    ),
                  ),
                  Expanded(
                    child: TextButton(
                      onPressed: () =>
                          _openConnections(member, ConnectionList.following),
                      child: Text('팔로잉 ${member.following}'),
                    ),
                  ),
                ],
              ),
            ),
            if (member.mine)
              Wrap(
                children: [
                  TextButton.icon(
                    onPressed: _savingPhoto ? null : _changePhoto,
                    icon: const Icon(Icons.photo_outlined),
                    label: const Text('프로필 사진 변경'),
                  ),
                  if (member.avatarVersion != null)
                    TextButton(
                      onPressed: _savingPhoto
                          ? null
                          : () => _changePhoto(remove: true),
                      child: const Text('사진 삭제'),
                    ),
                ],
              ),
            if (!member.mine)
              FilledButton.icon(
                onPressed: _saving ? null : () => _follow(member),
                icon: Icon(
                  member.followed
                      ? Icons.person_remove_outlined
                      : Icons.person_add_alt_1,
                ),
                label: Text(member.followed ? '팔로우 취소' : '팔로우'),
              ),
            heading('올린 기도제목'),
            _MemberTopics(
              key: ValueKey((member.id, member.followed)),
              repository: widget.repository,
              memberId: member.id,
            ),
          ],
        );
      },
    ),
  );
}

class _ConnectionsPage extends StatefulWidget {
  const _ConnectionsPage({
    required this.owner,
    required this.initialList,
    required this.repository,
    this.onFollowChanged,
    required this.nameDisplay,
  });

  final FeedMember owner;
  final ConnectionList initialList;
  final PrayerFeedRepository repository;
  final ValueChanged<FeedMember>? onFollowChanged;
  final FeedNameDisplay nameDisplay;

  @override
  State<_ConnectionsPage> createState() => _ConnectionsPageState();
}

class _ConnectionsPageState extends State<_ConnectionsPage> {
  late ConnectionList _list = widget.initialList;
  final _items = <FeedMember>[];
  final _updating = <String>{};
  int _generation = 0;
  String? _cursor;
  String? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await widget.repository.loadConnections(
        widget.owner.id,
        _list,
        before: _cursor,
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _items.addAll(page.items);
        _cursor = page.nextBefore;
      });
    } on Object catch (error) {
      if (mounted && generation == _generation) {
        setState(() => _error = _message(error));
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loading = false);
      }
    }
  }

  void _select(ConnectionList list) {
    if (list == _list) return;
    setState(() {
      _list = list;
      _cursor = null;
      _items.clear();
    });
    _load();
  }

  void _applyMember(FeedMember member) {
    if (!mounted) return;
    final index = _items.indexWhere((entry) => entry.id == member.id);
    if (index >= 0) {
      setState(() {
        if (widget.owner.mine &&
            _list == ConnectionList.following &&
            !member.followed) {
          _items.removeAt(index);
        } else {
          _items[index] = member;
        }
      });
    }
    widget.onFollowChanged?.call(member);
  }

  Future<void> _toggle(FeedMember member) async {
    if (!_updating.add(member.id)) return;
    setState(() {});
    try {
      _applyMember(
        await widget.repository.setFollowing(member.id, !member.followed),
      );
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_message(error))));
      }
    } finally {
      if (mounted) setState(() => _updating.remove(member.id));
    }
  }

  @override
  Widget build(BuildContext context) => DetailScaffold(
    title: '@${widget.owner.userName}',
    child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SegmentedButton<ConnectionList>(
          segments: [
            for (final list in ConnectionList.values)
              ButtonSegment(value: list, label: Text(list.label)),
          ],
          selected: {_list},
          onSelectionChanged: (selection) => _select(selection.single),
        ),
        const SizedBox(height: 12),
        for (final member in _items)
          ListTile(
            leading: FeedAvatar(
              repository: widget.repository,
              memberId: member.id,
              version: member.avatarVersion,
            ),
            title: Text(
              widget.nameDisplay.format(
                member.userName,
                member.name,
                markUserName: true,
              ),
            ),
            onTap: () => openPage(
              context,
              FeedMemberPage(
                repository: widget.repository,
                memberId: member.id,
                onFollowChanged: _applyMember,
                nameDisplay: widget.nameDisplay,
              ),
            ),
            trailing: member.mine
                ? null
                : TextButton(
                    onPressed: _updating.contains(member.id)
                        ? null
                        : () => _toggle(member),
                    child: Text(member.followed ? '팔로우 취소' : '팔로우'),
                  ),
          ),
        if (_loading)
          const LinearProgressIndicator()
        else if (_error case final message?) ...[
          Text(message),
          TextButton(onPressed: _load, child: const Text('다시 시도')),
        ] else if (_items.isEmpty)
          Text('${_list.label} 목록이 비어 있어요.')
        else if (_cursor != null)
          TextButton(onPressed: _load, child: const Text('더 보기')),
      ],
    ),
  );
}

String _message(Object error) =>
    error is PrayerTopicFailure ? error.message : '회원 정보를 불러오지 못했어요.';

class _MemberTopics extends StatefulWidget {
  const _MemberTopics({
    super.key,
    required this.repository,
    required this.memberId,
  });

  final PrayerFeedRepository repository;
  final String memberId;

  @override
  State<_MemberTopics> createState() => _MemberTopicsState();
}

class _MemberTopicsState extends State<_MemberTopics> {
  List<FeedTopic> _posts = [];
  String? _before, _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await widget.repository.loadMemberTopics(
        widget.memberId,
        before: _before,
      );
      if (mounted) {
        setState(() {
          _posts = [..._posts, ...page.items];
          _before = page.nextBefore;
        });
      }
    } on Object catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final post in _posts)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Paper(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                heading(post.title),
                if (post.body.isNotEmpty) SelectableText(post.body),
                if (post.tags.isNotEmpty)
                  note(post.tags.map((tag) => '#$tag').join(' ')),
                FeedTimestamp(post.createdAt, key: ValueKey(post.id)),
              ],
            ),
          ),
        ),
      if (_loading)
        const LinearProgressIndicator()
      else if (_error case final error?) ...[
        Text(error),
        TextButton(onPressed: _load, child: const Text('다시 시도')),
      ] else if (_posts.isEmpty)
        note('볼 수 있는 기도제목이 아직 없어요.')
      else if (_before != null)
        TextButton(onPressed: _load, child: const Text('더 보기')),
    ],
  );
}
