import 'feed_presentation.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/localization/app_language.dart';
import '../experience/experience.dart';
import 'prayer_feed.dart';

typedef CommunitySelection = Map<String, String>;

Future<CommunitySelection?> pickCommunityMembers(
  BuildContext context,
  PrayerFeedRepository repository,
  CommunitySelection selected, {
  bool followingOnly = false,
}) => Navigator.of(context).push<CommunitySelection>(
  MaterialPageRoute(
    builder: (_) => _CommunityPicker(
      repository: repository,
      selected: selected,
      followingOnly: followingOnly,
    ),
  ),
);

class _CommunityPicker extends StatefulWidget {
  const _CommunityPicker({
    required this.repository,
    required this.selected,
    required this.followingOnly,
  });
  final PrayerFeedRepository repository;
  final CommunitySelection selected;
  final bool followingOnly;

  @override
  State<_CommunityPicker> createState() => _CommunityPickerState();
}

class _CommunityPickerState extends State<_CommunityPicker> {
  late final _selected = Map<String, String>.of(widget.selected);
  final _versions = <String, String?>{};
  CommunitySelection _matches = {};
  Timer? _debounce;
  int _generation = 0;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load('', _generation));
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _search(String text) {
    _debounce?.cancel();
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
      _matches = {};
    });
    _debounce = Timer(
      const Duration(milliseconds: 250),
      () => _load(text.trim(), generation),
    );
  }

  String remember(String id, String name, String? version) {
    _versions[id] = version;
    return name;
  }

  Future<void> _load(String query, int generation) async {
    try {
      final term = query.toLowerCase().replaceFirst('@', '');
      final members = query.isEmpty || widget.followingOnly
          ? {
              for (final member in await widget.repository.loadFollowing())
                if (member.nickname.toLowerCase().contains(term))
                  member.id: remember(
                    member.id,
                    member.nickname,
                    member.avatarVersion,
                  ),
            }
          : {
              for (final member in await widget.repository.searchFeedMembers(
                query,
              ))
                member.id: remember(
                  member.id,
                  member.userName,
                  member.avatarVersion,
                ),
            };
      if (mounted && generation == _generation) {
        setState(() => _matches = members);
      }
    } on Object {
      if (mounted && generation == _generation) {
        setState(() => _error = '친구를 불러오지 못했어요. 검색어를 다시 입력해 주세요.');
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => DetailScaffold(
    title: widget.followingOnly ? '기도방 친구 초대' : '친구 추가',
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            onChanged: _search,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              labelText: 'userName 검색',
            ),
          ),
        ),
        if (_loading) const LinearProgressIndicator(),
        if (_error case final error?) UiErrorText(error),
        Expanded(
          child: ListView(
            children: [
              if (!_loading && _matches.isEmpty && _error == null)
                ListTile(
                  title: UiText(
                    widget.followingOnly
                        ? '팔로잉 목록에서 초대할 친구를 선택해 주세요.'
                        : 'userName을 입력해 친구를 찾아보세요.',
                  ),
                ),
              for (final member in {..._selected, ..._matches}.entries)
                CheckboxListTile(
                  secondary: FeedAvatar(
                    repository: widget.repository,
                    memberId: member.key,
                    version: _versions[member.key],
                  ),
                  title: Text('@${member.value}'),
                  value: _selected.containsKey(member.key),
                  onChanged: (checked) => setState(() {
                    if (checked == true && _selected.length < 50) {
                      _selected[member.key] = member.value;
                    } else if (checked == false) {
                      _selected.remove(member.key);
                    }
                  }),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: FilledButton(
            onPressed: () => Navigator.pop(context, _selected),
            child: widget.followingOnly
                ? const UiText('초대 보내기')
                : Text('${_selected.length}명 선택 완료'),
          ),
        ),
      ],
    ),
  );
}

String selectedPeopleLabel(CommunitySelection selected) {
  if (selected.isEmpty) return '친구 추가';
  final names = selected.values.take(2).map((name) => '@$name').join(', ');
  return selected.length <= 2 ? names : '$names 외 ${selected.length - 2}명';
}
