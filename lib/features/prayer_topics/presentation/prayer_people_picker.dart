import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../app/localization/app_language.dart';
import '../data/prayer_topic_repository.dart';
import '../domain/prayer_topic.dart';

Future<List<PrayerPerson>?> pickPrayerCompanions(
  BuildContext context, {
  required PrayerTopicRepository repository,
  required List<PrayerPerson> selected,
}) => showDialog<List<PrayerPerson>>(
  context: context,
  builder: (_) => _PrayerPeoplePicker(
    repository: repository,
    initialSelection: selected,
    friendsOnly: true,
  ),
);

Future<List<PrayerPerson>?> pickPrayerTargets(
  BuildContext context, {
  required PrayerTopicRepository repository,
  required List<PrayerPerson> selected,
}) => showDialog<List<PrayerPerson>>(
  context: context,
  builder: (_) => _PrayerPeoplePicker(
    repository: repository,
    initialSelection: selected,
    friendsOnly: false,
  ),
);

class _PrayerPeoplePicker extends StatefulWidget {
  const _PrayerPeoplePicker({
    required this.repository,
    required this.initialSelection,
    required this.friendsOnly,
    this.manageFriends = false,
  });

  final PrayerTopicRepository repository;
  final List<PrayerPerson> initialSelection;
  final bool friendsOnly, manageFriends;

  @override
  State<_PrayerPeoplePicker> createState() => _PrayerPeoplePickerState();
}

class _PrayerPeoplePickerState extends State<_PrayerPeoplePicker> {
  static const forest = Color(0xFF163F34);
  final _query = TextEditingController();
  late final List<PrayerPerson> _selected;
  List<PrayerPerson> _friends = [];
  List<PrayerPerson> _results = [];
  Timer? _debounce;
  int _generation = 0;
  bool _loading = false;
  bool _searched = false;
  String? _error;
  List<PrayerPerson> _requests = [];
  final _busyPeople = <String>{};
  final _sentRequests = <String>{};
  bool _loadingRequests = false;
  String? _requestError, _actionMessage;

  @override
  void initState() {
    super.initState();
    _selected = List.of(widget.initialSelection);
    if (widget.friendsOnly) unawaited(_loadFriends());
    if (widget.manageFriends) unawaited(_loadRequests());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _generation++;
    _query.dispose();
    super.dispose();
  }

  bool _isSelected(PrayerPerson person) =>
      _selected.any((value) => value.key == person.key);

  void _toggle(PrayerPerson person) {
    setState(() {
      if (_isSelected(person)) {
        _selected.removeWhere((value) => value.key == person.key);
      } else {
        _selected.add(person);
      }
    });
  }

  List<PrayerPerson> _filterFriends() {
    final query = _query.text.trim().toLowerCase();
    return _friends
        .where((person) => person.name.toLowerCase().contains(query))
        .toList();
  }

  Future<void> _loadFriends() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final friends = await widget.repository.loadFriends();
      if (!mounted) return;
      setState(() {
        _friends = friends;
        _results = _filterFriends();
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _errorMessage(error);
      });
    }
  }

  String _errorMessage(Object error) => error is PrayerTopicFailure
      ? error.message
      : '목록을 불러오지 못했어요. 다시 시도해 주세요.';

  void _queryChanged(String value) {
    if (widget.friendsOnly) {
      setState(() => _results = _filterFriends());
      return;
    }
    _debounce?.cancel();
    final generation = ++_generation;
    final query = value.trim();
    setState(() {
      _loading = query.isNotEmpty;
      _searched = false;
      _results = [];
      _error = null;
    });
    if (query.isNotEmpty) {
      _debounce = Timer(
        const Duration(milliseconds: 300),
        () => unawaited(_searchMembers(query, generation)),
      );
    }
  }

  Future<void> _searchMembers(String query, int generation) async {
    try {
      final results = await widget.repository.searchMembers(query);
      if (!mounted || generation != _generation) return;
      setState(() {
        _results = results;
        _loading = false;
        _searched = true;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _searched = false;
        _error = _errorMessage(error);
      });
    }
  }

  void _retry() {
    if (widget.friendsOnly) {
      unawaited(_loadFriends());
      return;
    }
    _queryChanged(_query.text);
  }

  bool get _canAddName =>
      !widget.friendsOnly &&
      !widget.manageFriends &&
      _searched &&
      !_loading &&
      _error == null &&
      _results.isEmpty &&
      _query.text.trim().isNotEmpty;

  void _addName() {
    if (!_canAddName) return;
    final person = PrayerPerson(name: _query.text.trim());
    if (!_isSelected(person)) setState(() => _selected.add(person));
    _query.clear();
    _queryChanged('');
  }

  Future<void> _manageFriends() async {
    await showDialog<void>(
      context: context,
      builder: (_) => _PrayerPeoplePicker(
        repository: widget.repository,
        initialSelection: const [],
        friendsOnly: false,
        manageFriends: true,
      ),
    );
    if (mounted) await _loadFriends();
  }

  Future<void> _loadRequests() async {
    setState(() {
      _loadingRequests = true;
      _requestError = null;
    });
    try {
      final repository = widget.repository as PrayerFriendshipRepository;
      final requests = await repository.loadFriendRequests();
      if (!mounted) return;
      setState(() {
        _requests = requests;
        _loadingRequests = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _requestError = _errorMessage(error);
        _loadingRequests = false;
      });
    }
  }

  Future<void> _friendAction(
    PrayerPerson person, {
    required bool accept,
  }) async {
    final userId = person.userId;
    if (userId == null || _busyPeople.contains(userId)) return;
    setState(() {
      _busyPeople.add(userId);
      _requestError = null;
      _actionMessage = null;
    });
    try {
      final repository = widget.repository as PrayerFriendshipRepository;
      if (accept) {
        await repository.acceptFriend(userId);
      } else {
        await repository.requestFriend(userId);
      }
      if (!mounted) return;
      setState(() {
        if (accept) {
          _requests.removeWhere((request) => request.userId == userId);
        } else {
          _sentRequests.add(userId);
        }
        _actionMessage = accept
            ? '${person.name}님과 친구가 되었어요.'
            : '${person.name}님에게 친구 요청을 보냈어요.';
      });
    } catch (error) {
      if (mounted) setState(() => _requestError = _errorMessage(error));
    } finally {
      if (mounted) setState(() => _busyPeople.remove(userId));
    }
  }

  Widget _incomingRequests() => Padding(
    padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const UiText(
          '받은 친구 요청',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: forest,
          ),
        ),
        if (_loadingRequests)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          )
        else if (_requests.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: UiText(
              '새로운 친구 요청이 없어요.',
              style: TextStyle(fontSize: 12, color: Color(0xFF7F8D84)),
            ),
          )
        else
          for (final person in _requests)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(person.name),
              trailing: FilledButton.tonal(
                onPressed: _busyPeople.contains(person.userId)
                    ? null
                    : () => _friendAction(person, accept: true),
                child: Text(
                  _busyPeople.contains(person.userId) ? '처리 중' : '수락',
                ),
              ),
            ),
        if (_actionMessage != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _actionMessage!,
              style: const TextStyle(fontSize: 12, color: forest),
            ),
          ),
        if (_requestError != null) ...[
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _requestError!,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: _loadingRequests ? null : _loadRequests,
              child: const UiText('요청 다시 불러오기'),
            ),
          ),
        ],
        const Divider(height: 24, color: Color(0xFFE3E9DF)),
      ],
    ),
  );

  Widget _status(IconData icon, String message, {Widget? action}) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 30, color: const Color(0xFF8A9A90)),
          const SizedBox(height: 12),
          UiErrorText(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 14,
              height: 1.6,
              color: Color(0xFF61746A),
            ),
          ),
          if (action != null) ...[const SizedBox(height: 16), action],
        ],
      ),
    ),
  );

  Widget _resultList() {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 64),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    if (_error != null) {
      return _status(
        Icons.cloud_off_outlined,
        _error!,
        action: OutlinedButton(onPressed: _retry, child: const UiText('다시 시도')),
      );
    }
    if (_canAddName) {
      final name = _query.text.trim();
      final selected = _isSelected(PrayerPerson(name: name));
      return _status(
        Icons.person_add_alt_outlined,
        '검색된 회원이 없어요.\n이름으로 기도 대상을 추가할 수 있어요.',
        action: FilledButton.tonalIcon(
          onPressed: selected ? null : _addName,
          icon: const Icon(Icons.add, size: 18),
          label: Text(selected ? '이미 선택한 이름이에요' : '“$name” 이름으로 추가'),
        ),
      );
    }
    if (_results.isEmpty) {
      final message = widget.manageFriends
          ? _searched
                ? '검색된 회원이 없어요.'
                : '이름으로 회원을 검색하고 친구 요청을 보내세요.'
          : widget.friendsOnly
          ? _friends.isEmpty
                ? '등록된 친구가 없어요.'
                : '이 이름의 친구를 찾지 못했어요.'
          : '이름으로 회원을 검색해 주세요.\n회원이 없으면 이름을 직접 추가할 수 있어요.';
      return _status(Icons.person_search_outlined, message);
    }
    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      itemCount: _results.length,
      separatorBuilder: (_, _) => const Divider(
        height: 1,
        indent: 16,
        endIndent: 16,
        color: Color(0xFFF0F3ED),
      ),
      itemBuilder: (context, index) {
        final person = _results[index];
        final selected = _isSelected(person);
        if (widget.manageFriends) {
          final sent = _sentRequests.contains(person.userId);
          final busy = _busyPeople.contains(person.userId);
          return ListTile(
            title: Text(
              person.name,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
            ),
            subtitle: const UiText(
              '아멘모아 회원',
              style: TextStyle(fontSize: 12, color: Color(0xFF7F8D84)),
            ),
            trailing: OutlinedButton(
              onPressed: sent || busy
                  ? null
                  : () => _friendAction(person, accept: false),
              child: Text(
                sent
                    ? '요청 보냄'
                    : busy
                    ? '처리 중'
                    : '친구 요청',
              ),
            ),
          );
        }
        return CheckboxListTile(
          value: selected,
          onChanged: (_) => _toggle(person),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 6,
          ),
          secondary: CircleAvatar(
            backgroundColor: selected
                ? const Color(0xFFE6EEE3)
                : const Color(0xFFF0F3ED),
            foregroundColor: forest,
            child: const Icon(Icons.person_outline, size: 22),
          ),
          title: Text(
            person.name,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
          ),
          subtitle: UiText(
            widget.friendsOnly ? '친구 · 함께 기도하기' : '아멘모아 회원',
            style: const TextStyle(color: Color(0xFF7F8D84), fontSize: 12),
          ),
          activeColor: forest,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: Colors.white,
    surfaceTintColor: Colors.transparent,
    insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    clipBehavior: Clip.antiAlias,
    child: SizedBox(
      width: 520,
      height: 640,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 16, 12, 0),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            widget.manageFriends
                                ? '친구 추가·요청 확인'
                                : widget.friendsOnly
                                ? '함께 기도할 친구'
                                : '기도 대상',
                            style: const TextStyle(
                              color: forest,
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: AppCopy.text(context, '닫기'),
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.close, size: 20),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 2, 24, 16),
                    child: Text(
                      widget.manageFriends
                          ? '친구 요청을 수락하면 함께 기도할 친구로 선택할 수 있어요.'
                          : widget.friendsOnly
                          ? '선택한 친구의 기도제목에도 함께 추가돼요.'
                          : '한 명 또는 여러 명을 위해 기도할 수 있어요.',
                      style: const TextStyle(
                        color: Color(0xFF7F8D84),
                        fontSize: 12,
                        height: 1.5,
                      ),
                    ),
                  ),
                  if (widget.friendsOnly &&
                      widget.repository is PrayerFriendshipRepository)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                      child: OutlinedButton.icon(
                        onPressed: _manageFriends,
                        icon: const Icon(
                          Icons.person_add_alt_outlined,
                          size: 18,
                        ),
                        label: const UiText('친구 추가·요청 확인'),
                      ),
                    ),
                  if (widget.manageFriends) _incomingRequests(),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: TextField(
                      controller: _query,
                      onChanged: _queryChanged,
                      decoration: InputDecoration(
                        hintText: widget.friendsOnly
                            ? '친구 이름 검색'
                            : '이름으로 회원 검색',
                        prefixIcon: const Icon(Icons.search, size: 21),
                        suffixIcon: _query.text.isEmpty
                            ? null
                            : IconButton(
                                tooltip: AppCopy.text(context, '검색어 지우기'),
                                onPressed: () {
                                  _query.clear();
                                  _queryChanged('');
                                },
                                icon: const Icon(Icons.close, size: 18),
                              ),
                        filled: true,
                        fillColor: const Color(0xFFF4F6F0),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide.none,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide.none,
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(color: forest),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 14,
                        ),
                      ),
                      style: const TextStyle(fontSize: 14),
                      textInputAction: TextInputAction.search,
                    ),
                  ),
                  if (_selected.isNotEmpty)
                    SizedBox(
                      height: 62,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 10,
                        ),
                        itemCount: _selected.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 6),
                        itemBuilder: (context, index) {
                          final person = _selected[index];
                          return InputChip(
                            label: Text(person.name),
                            tooltip: person.userId == null
                                ? '이름으로 추가한 대상'
                                : '회원',
                            onDeleted: () => _toggle(person),
                            backgroundColor: const Color(0xFFEAF0E8),
                            deleteIcon: const Icon(Icons.close, size: 16),
                            side: BorderSide.none,
                          );
                        },
                      ),
                    ),
                  const SizedBox(height: 8),
                  _resultList(),
                ],
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: Color(0xFFEDF0E9))),
            ),
            child: FilledButton(
              onPressed: () => Navigator.pop(
                context,
                widget.manageFriends ? null : List.of(_selected),
              ),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                backgroundColor: forest,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: Text(
                widget.manageFriends
                    ? '완료'
                    : _selected.isEmpty
                    ? '선택 완료'
                    : '${_selected.length}명 선택 완료',
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
