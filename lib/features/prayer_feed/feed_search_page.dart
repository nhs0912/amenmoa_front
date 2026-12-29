import 'member_safety.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/localization/app_language.dart';
import '../experience/experience.dart';
import 'feed_connections_page.dart';
import 'feed_member_page.dart';
import 'feed_presentation.dart';
import 'prayer_feed.dart';

class FeedSearchPage extends StatefulWidget {
  const FeedSearchPage({super.key, required this.repository, this.store});
  final PrayerFeedRepository repository;
  final PrayerStore? store;

  @override
  State<FeedSearchPage> createState() => _FeedSearchPageState();
}

class _FeedSearchPageState extends State<FeedSearchPage> {
  Timer? _debounce;
  var _generation = 0;
  var _members = <FeedMember>[];
  var _active = false;
  var _loading = false;
  var _failed = false;
  final _updating = <String>{};

  @override
  void initState() {
    super.initState();
    safetyRevision.addListener(_refreshSearch);
  }

  String _lastQuery = '';
  void _refreshSearch() => _query(_lastQuery);
  @override
  void dispose() {
    safetyRevision.removeListener(_refreshSearch);
    _debounce?.cancel();
    super.dispose();
  }

  void _query(String value) {
    _lastQuery = value;
    final query = value.trim();
    final generation = ++_generation;
    _debounce?.cancel();
    setState(() {
      _active = query.isNotEmpty;
      _loading = _active;
      _failed = false;
      _members = [];
    });
    if (!_active) return;
    _debounce = Timer(const Duration(milliseconds: 250), () async {
      try {
        final members = await widget.repository.searchFeedMembers(query);
        if (mounted && generation == _generation) {
          setState(() => _members = members);
        }
      } on Object {
        if (mounted && generation == _generation) {
          setState(() => _failed = true);
        }
      } finally {
        if (mounted && generation == _generation) {
          setState(() => _loading = false);
        }
      }
    });
  }

  void _updateResult(FeedMember member) => setState(() {
    _members = [
      for (final item in _members)
        if (item.id == member.id) member else item,
    ];
  });

  Future<void> _follow(FeedMember member) async {
    if (!_updating.add(member.id)) return;
    setState(() {});
    try {
      final updated = await widget.repository.setFollowing(
        member.id,
        !member.followed,
      );
      if (mounted) _updateResult(updated);
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: UiText('팔로우를 변경하지 못했어요.')));
      }
    } finally {
      if (mounted) setState(() => _updating.remove(member.id));
    }
  }

  @override
  Widget build(BuildContext context) => DetailScaffold(
    title: '검색',
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: TextField(
            autofocus: true,
            textInputAction: TextInputAction.search,
            onChanged: _query,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              labelText: '이름 또는 userName',
            ),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.group_add_outlined),
          title: const UiText('모임 만들기'),
          onTap: () async {
            final created = await showCreateGathering(
              context,
              widget.repository,
            );
            if (context.mounted && created == true) {
              Navigator.pop(context, true);
            }
          },
        ),
        if (_loading) const LinearProgressIndicator(),
        if (_failed) const UiText('검색 결과를 불러오지 못했어요.'),
        if (_active && !_loading && !_failed && _members.isEmpty)
          const UiText('검색 결과가 없어요.'),
        Expanded(
          child: ListView.builder(
            itemCount: _members.length,
            itemBuilder: (context, index) {
              final member = _members[index];
              return ListTile(
                leading: FeedAvatar(
                  repository: widget.repository,
                  memberId: member.id,
                  version: member.avatarVersion,
                ),
                title: Text(member.name ?? member.userName),
                subtitle: Text('@${member.userName}'),
                onTap: () => openPage(
                  context,
                  FeedMemberPage(
                    repository: widget.repository,
                    memberId: member.id,
                    store: widget.store,
                    onFollowChanged: (updated) {
                      if (mounted) _updateResult(updated);
                    },
                  ),
                ),
                trailing: FeedFollowButton(
                  following: member.followed,
                  onPressed: _updating.contains(member.id)
                      ? null
                      : () => _follow(member),
                ),
              );
            },
          ),
        ),
      ],
    ),
  );
}
