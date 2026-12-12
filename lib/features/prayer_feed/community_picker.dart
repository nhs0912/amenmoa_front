import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/localization/app_language.dart';
import '../experience/experience.dart';
import 'prayer_feed.dart';

typedef CommunitySelection = Map<String, String>;

Future<CommunitySelection?> pickCommunityMembers(
  BuildContext context,
  PrayerFeedRepository repository,
  CommunitySelection selected,
) => Navigator.of(context).push<CommunitySelection>(
  MaterialPageRoute(
    builder: (_) =>
        _CommunityPicker(repository: repository, selected: selected),
  ),
);

class _CommunityPicker extends StatefulWidget {
  const _CommunityPicker({required this.repository, required this.selected});
  final PrayerFeedRepository repository;
  final CommunitySelection selected;

  @override
  State<_CommunityPicker> createState() => _CommunityPickerState();
}

class _CommunityPickerState extends State<_CommunityPicker> {
  late final _selected = Map<String, String>.of(widget.selected);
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

  Future<void> _load(String query, int generation) async {
    try {
      final members = query.isEmpty
          ? {
              for (final member in await widget.repository.loadFollowing())
                member.id: member.nickname,
            }
          : {
              for (final member in await widget.repository.searchFeedMembers(
                query,
              ))
                member.id: member.userName,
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
    title: '친구 추가',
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
                const ListTile(title: UiText('userName을 입력해 친구를 찾아보세요.')),
              for (final member in {..._selected, ..._matches}.entries)
                CheckboxListTile(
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
            child: Text('${_selected.length}명 선택 완료'),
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
