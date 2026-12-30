import 'package:material_ui/material_ui.dart';

import '../../shared/widgets/prayer_text_scale.dart';

import '../../app/localization/app_language.dart';
import '../experience/experience.dart';
import '../prayer_topics/data/prayer_topic_repository.dart';
import 'member_safety.dart';
import 'feed_presentation.dart';
import 'home_feed_page.dart';
import 'prayer_feed.dart';
import 'topic_photos.dart';
import 'prayer_activity_page.dart';
import 'prayer_participants_page.dart';
import 'profile_photo.dart';
import 'topic_composer_page.dart';

Future<void> openMentionProfile(
  BuildContext context, {
  required PrayerFeedRepository repository,
  required String userName,
  PrayerStore? store,
  FeedNameDisplay nameDisplay = FeedNameDisplay.userName,
  ValueChanged<FeedMember>? onFollowChanged,
}) async {
  final target = userName.trim().toLowerCase();
  if (target.isEmpty) return;
  String? matchedId;
  try {
    final results = await repository.searchFeedMembers(userName);
    for (final member in results) {
      if (member.userName.trim().toLowerCase() == target) {
        matchedId = member.id;
        break;
      }
    }
  } on Object {
    // Fall back to following list lookup below.
  }
  if (matchedId == null) {
    try {
      final following = await repository.loadFollowing();
      for (final person in following) {
        if (person.nickname.trim().toLowerCase() == target) {
          matchedId = person.id;
          break;
        }
      }
    } on Object {
      // Ignore and show not-found feedback below.
    }
  }
  if (!context.mounted) return;
  if (matchedId == null) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: UiErrorText('회원 프로필을 찾지 못했어요.')));
    return;
  }
  openPage(
    context,
    FeedMemberPage(
      repository: repository,
      memberId: matchedId,
      store: store,
      nameDisplay: nameDisplay,
      onFollowChanged: onFollowChanged,
    ),
  );
}

class FeedMemberPage extends StatefulWidget {
  const FeedMemberPage({
    super.key,
    required this.repository,
    this.memberId,
    this.store,
    this.onFollowChanged,
    this.nameDisplay = FeedNameDisplay.userName,
  });

  final PrayerFeedRepository repository;
  final String? memberId;
  final PrayerStore? store;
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
    if (_saving) return;
    if (member.followed) {
      final confirmed = await confirmUnfollow(context, '@${member.userName}');
      if (!mounted || !confirmed) return;
    }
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
            .showSnackBar(SnackBar(content: UiErrorText(_message(error))));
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
          store: widget.store,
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
      final png = remove ? null : await pickProfilePhoto();
      if (!remove && png == null) return;
      if (!mounted) return;
      final updated = await widget.repository.setMyAvatar(png);
      if (mounted) setState(() => _profile = Future.value(updated));
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: UiErrorText(_message(error))));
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
              TextButton(onPressed: _reload, child: const UiText('다시 시도')),
            ],
          );
        }
        final member = snapshot.data;
        if (member == null) {
          return const Center(child: CircularProgressIndicator());
        }
        final theme = Theme.of(context);
        final colors = theme.colorScheme;
        final repository = widget.repository;
        return PageBody(
          translateTitle: false,
          title: widget.nameDisplay.format(
            member.userName,
            member.name,
            markUserName: true,
          ),
          titleAction: !member.mine && repository is ApiPrayerTopicRepository
              ? ProfileSafetyMenu(
                  api: repository,
                  memberId: member.id,
                  userName: member.userName,
                )
              : null,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final size = (constraints.maxWidth * .22)
                    .clamp(56.0, 84.0)
                    .toDouble();
                return Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(2.5),
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: SweepGradient(
                          colors: [
                            Color(0xFF17856E),
                            Color(0xFF81CC96),
                            Color(0xFFE1B55F),
                            Color(0xFF17856E),
                          ],
                        ),
                      ),
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: theme.scaffoldBackgroundColor,
                        ),
                        child: FeedAvatar(
                          repository: repository,
                          memberId: member.id,
                          version: member.avatarVersion,
                          size: size,
                          onTap: member.avatarVersion != null
                              ? () => showProfilePhoto(
                                  context,
                                  repository,
                                  member,
                                  onChange: _savingPhoto ? null : _changePhoto,
                                )
                              : member.mine && !_savingPhoto
                              ? _changePhoto
                              : null,
                        ),
                      ),
                    ),
                    SizedBox(width: constraints.maxWidth < 340 ? 12 : 20),
                    Expanded(
                      child: Row(
                        children: [
                          if (member.topicCount != null)
                            Expanded(
                              child: _ProfileStat(
                                label: '기도문',
                                count: member.topicCount,
                                onTap: () => _showProfileTopics(
                                  context,
                                  repository,
                                  member,
                                  widget.store,
                                ),
                              ),
                            ),
                          Expanded(
                            child: _ProfileStat(
                              label: '팔로워',
                              count: member.followers,
                              onTap: () => _openConnections(
                                member,
                                ConnectionList.followers,
                              ),
                            ),
                          ),
                          Expanded(
                            child: _ProfileStat(
                              label: '팔로잉',
                              count: member.following,
                              onTap: () => _openConnections(
                                member,
                                ConnectionList.following,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
            if (member.mine)
              Wrap(
                children: [
                  TextButton.icon(
                    onPressed: _savingPhoto ? null : _changePhoto,
                    icon: const Icon(Icons.photo_outlined),
                    label: const UiText('프로필 사진 변경'),
                  ),
                  if (member.avatarVersion != null)
                    TextButton(
                      onPressed: _savingPhoto
                          ? null
                          : () => _changePhoto(remove: true),
                      child: const UiText('사진 삭제'),
                    ),
                ],
              ),
            if (!member.mine)
              FilledButton(
                onPressed: _saving ? null : () => _follow(member),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 40),
                  backgroundColor: member.followed
                      ? colors.surfaceContainerHighest
                      : colors.primary,
                  foregroundColor: member.followed
                      ? colors.onSurface
                      : colors.onPrimary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
                child: _saving
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Flexible(
                            child: UiText(
                              member.followed ? '팔로잉' : '팔로우',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (member.followed) ...[
                            const SizedBox(width: 4),
                            const Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 18,
                            ),
                          ],
                        ],
                      ),
              ),
            if (widget.repository case final ApiPrayerTopicRepository api
                when member.calendarAvailable)
              SharedPrayerCalendar(
                key: ValueKey(member.id),
                repository: api,
                memberId: member.id,
              ),
            uiHeading(member.mine ? '올린 기도제목' : '팔로워 공개 기도제목'),
            _MemberTopics(
              key: ValueKey((member.id, member.followed)),
              repository: widget.repository,
              memberId: member.id,
              store: widget.store,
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
    this.store,
    required this.initialList,
    required this.repository,
    this.onFollowChanged,
    required this.nameDisplay,
  });

  final FeedMember owner;
  final PrayerStore? store;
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
    safetyRevision.addListener(_refreshSafety);
    _load();
  }

  void _refreshSafety() {
    _items.clear();
    _cursor = null;
    _load();
  }

  @override
  void dispose() {
    safetyRevision.removeListener(_refreshSafety);
    super.dispose();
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
            .showSnackBar(SnackBar(content: UiErrorText(_message(error))));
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
        ResponsiveSegments<ConnectionList>(
          segments: [
            for (final list in ConnectionList.values)
              ButtonSegment(value: list, label: UiText(list.label)),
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
                : FeedFollowButton(
                    following: member.followed,
                    onPressed: _updating.contains(member.id)
                        ? null
                        : () => _toggle(member),
                  ),
          ),
        if (_loading)
          const LinearProgressIndicator()
        else if (_error case final message?) ...[
          UiErrorText(message),
          TextButton(onPressed: _load, child: const UiText('다시 시도')),
        ] else if (_items.isEmpty)
          UiText(
            '{list} 목록이 비어 있어요.',
            values: {'list': AppCopy.text(context, _list.label)},
          )
        else if (_cursor != null)
          TextButton(onPressed: _load, child: const UiText('더 보기')),
      ],
    ),
  );
}

String _message(Object error) =>
    error is PrayerTopicFailure ? error.message : '회원 정보를 불러오지 못했어요.';

class OwnFeedProfile extends StatefulWidget {
  const OwnFeedProfile({
    super.key,
    required this.repository,
    required this.store,
    required this.nameDisplay,
    this.onEdit,
  });
  final PrayerFeedRepository repository;
  final PrayerStore store;
  final FeedNameDisplay nameDisplay;
  final VoidCallback? onEdit;

  @override
  State<OwnFeedProfile> createState() => _OwnFeedProfileState();
}

class _OwnFeedProfileState extends State<OwnFeedProfile> {
  late Future<FeedMember> _member = widget.repository.loadMember(null);
  int _postsRevision = 0;

  Future<void> _connections(FeedMember member, ConnectionList list) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _ConnectionsPage(
          owner: member,
          store: widget.store,
          initialList: list,
          repository: widget.repository,
          nameDisplay: widget.nameDisplay,
        ),
      ),
    );
    if (mounted) setState(() => _member = widget.repository.loadMember(null));
  }

  Future<void> _openMyTopics(FeedMember member) async {
    await _showProfileTopics(context, widget.repository, member, widget.store);
    if (!mounted) return;
    setState(() {
      _postsRevision++;
      _member = widget.repository.loadMember(null);
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<FeedMember>(
    future: _member,
    builder: (context, snapshot) {
      final member = snapshot.data;
      if (snapshot.hasError) {
        return TextButton(
          onPressed: () =>
              setState(() => _member = widget.repository.loadMember(null)),
          child: const UiText('프로필 다시 불러오기'),
        );
      }
      if (member == null) return const LinearProgressIndicator();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (member.privateProfile) ...[
                Icon(
                  Icons.lock_outline,
                  size: 19,
                  semanticLabel: AppCopy.text(context, '비공개 계정'),
                ),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  '@${member.userName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              IconButton(
                tooltip: AppCopy.text(context, '프로필 편집'),
                onPressed: widget.onEdit,
                icon: const Icon(Icons.edit_outlined),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              ProfilePhotoButton(repository: widget.repository, size: 76),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      member.name ?? member.userName,
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: _ProfileStat(
                            label: '기도문',
                            count: member.topicCount,
                            onTap: () => _openMyTopics(member),
                          ),
                        ),
                        Expanded(
                          child: _ProfileStat(
                            label: '팔로워',
                            count: member.followers,
                            onTap: () =>
                                _connections(member, ConnectionList.followers),
                          ),
                        ),
                        Expanded(
                          child: _ProfileStat(
                            label: '팔로잉',
                            count: member.following,
                            onTap: () =>
                                _connections(member, ConnectionList.following),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          OutlinedButton(
            onPressed: widget.onEdit,
            child: const UiText('프로필 편집'),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(child: uiHeading('내 기도제목')),
              TextButton(
                onPressed: () async {
                  final saved = await Navigator.of(context).push<bool>(
                    MaterialPageRoute(
                      builder: (_) =>
                          TopicComposerPage(repository: widget.repository),
                    ),
                  );
                  if (mounted && saved == true) {
                    setState(() {
                      _postsRevision++;
                      _member = widget.repository.loadMember(null);
                    });
                  }
                },
                child: const UiText('기도제목 쓰기'),
              ),
            ],
          ),
          _MemberTopics(
            key: ValueKey((member.id, _postsRevision)),
            repository: widget.repository,
            memberId: member.id,
            store: widget.store,
          ),
        ],
      );
    },
  );
}

Future<void> _showProfileTopics(
  BuildContext context,
  PrayerFeedRepository repository,
  FeedMember member,
  PrayerStore? store,
) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => DetailScaffold(
      title: member.mine ? '내 기도문' : '팔로워 공개 기도제목',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
        children: [
          _MemberTopics(
            repository: repository,
            memberId: member.id,
            store: store,
          ),
        ],
      ),
    ),
  ),
);

class _ProfileStat extends StatelessWidget {
  const _ProfileStat({required this.label, required this.count, this.onTap});
  final String label;
  final int? count;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(10),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            count?.toString() ?? '–',
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          UiText(
            label,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelMedium,
          ),
        ],
      ),
    ),
  );
}

class _MemberTopics extends StatefulWidget {
  const _MemberTopics({
    super.key,
    required this.repository,
    required this.memberId,
    this.store,
  });

  final PrayerFeedRepository repository;
  final String memberId;
  final PrayerStore? store;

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

  Future<void> _load({bool refresh = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await widget.repository.loadMemberTopics(
        widget.memberId,
        before: refresh ? null : _before,
      );
      if (mounted) {
        setState(() {
          _posts = refresh ? page.items : [..._posts, ...page.items];
          _before = page.nextBefore;
        });
      }
    } on Object catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openTopic(PrayerStore store, FeedTopic post) async {
    await openFeedTopic(
      context,
      store: store,
      repository: widget.repository,
      topicId: post.id,
    );
    if (mounted) await _load(refresh: true);
  }

  IconData _contextIcon(FeedTopic post) {
    if (post.groupName != null) return Icons.groups_outlined;
    return switch (post.visibility) {
      FeedVisibility.public => Icons.public_outlined,
      FeedVisibility.followers => Icons.people_outline,
      FeedVisibility.friends => Icons.person_outline,
      FeedVisibility.private => Icons.lock_outline,
      FeedVisibility.group => Icons.groups_outlined,
    };
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final colors = Theme.of(context).colorScheme;
      final scaledBody = MediaQuery.textScalerOf(context).scale(14);
      final compact = constraints.maxWidth < 360;
      final largeText = scaledBody >= 18 || constraints.maxWidth < 340;
      final horizontalPadding = compact ? 16.0 : 20.0;
      final verticalPadding = compact ? 16.0 : 18.0;

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final post in _posts)
            if (post.reported)
              const Card(
                child: ListTile(
                  leading: Icon(Icons.flag_outlined),
                  title: UiText('신고 처리된 기도문입니다'),
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x08163F34),
                        blurRadius: 14,
                        offset: Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Material(
                    color: Theme.of(context).colorScheme.surfaceContainerLowest,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                      side: BorderSide(
                        color: Theme.of(context).colorScheme.outlineVariant,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: widget.store == null
                          ? null
                          : () => _openTopic(widget.store!, post),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          horizontalPadding,
                          verticalPadding,
                          horizontalPadding,
                          verticalPadding,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 4,
                              runSpacing: 2,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      _contextIcon(post),
                                      size: 13.5,
                                      color: post.groupName != null
                                          ? colors.primary
                                          : colors.onSurfaceVariant,
                                    ),
                                    const SizedBox(width: 4),
                                    Flexible(
                                      child: Text(
                                        post.groupName ??
                                            AppCopy.text(
                                              context,
                                              post.visibility.label,
                                            ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: post.groupName != null
                                              ? colors.primary
                                              : colors.onSurfaceVariant,
                                          fontSize: 12.5,
                                          fontWeight: post.groupName != null
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                          height: 1.25,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const Text(
                                  '·',
                                  style: TextStyle(
                                    color: Color(0xFF98A79F),
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                FeedTimestamp(
                                  post.createdAt,
                                  key: ValueKey(post.id),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Text(
                                    post.title,
                                    style: const TextStyle(
                                      fontSize: 18.5,
                                      fontWeight: FontWeight.w800,
                                      height: 1.42,
                                      letterSpacing: -0.35,
                                    ),
                                  ),
                                ),
                                if (widget.store != null)
                                  const Padding(
                                    padding: EdgeInsets.only(top: 4, left: 8),
                                    child: Icon(
                                      Icons.chevron_right,
                                      size: 20,
                                      color: Color(0xFF95A59C),
                                    ),
                                  ),
                              ],
                            ),
                            if (post.body.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Text(
                                post.body,
                                maxLines: largeText ? 5 : 4,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 15.5,
                                  height: 1.68,
                                  letterSpacing: -0.1,
                                ),
                              ),
                            ],
                            if (post.photoIds.isNotEmpty)
                              TopicGallery(
                                widget.repository,
                                post,
                                key: ValueKey((post.id, post.photoIds.join())),
                              ),
                            if (post.tags.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  for (final tag in post.tags)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF2F6EE),
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                      ),
                                      child: Text(
                                        feedTagLabel(tag),
                                        style: const TextStyle(
                                          color: Color(0xFF2D5B4B),
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          height: 1.25,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                            if (post.interactions.prayerParticipantCount +
                                        post.guestCount >
                                    0 ||
                                widget.store != null) ...[
                              const SizedBox(height: 12),
                              const Divider(height: 1),
                              const SizedBox(height: 10),
                            ],
                            if (post.interactions.prayerParticipantCount +
                                    post.guestCount >
                                0)
                              PrayerCountRow(
                                seconds:
                                    post.interactions.prayerSeconds +
                                    post.guestSeconds,
                                count:
                                    post.interactions.prayerParticipantCount +
                                    post.guestCount,
                                onTap: () => openPage(
                                  context,
                                  PrayerParticipantsPage(
                                    topic: post,
                                    repository: widget.repository,
                                    store: widget.store,
                                    nameDisplay:
                                        widget.store?.feedNameDisplay ??
                                        FeedNameDisplay.userName,
                                  ),
                                ),
                              ),
                            if (widget.store case final store?)
                              SizedBox(
                                width: double.infinity,
                                child: FilledButton.tonalIcon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: const Color(0xFFEAF2E5),
                                    foregroundColor: forest,
                                    minimumSize: const Size(
                                      double.infinity,
                                      46,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 11,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(13),
                                    ),
                                    textStyle: const TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  onPressed: () => openTopicPrayer(
                                    context,
                                    store,
                                    post,
                                    repository: widget.repository,
                                    onPublished: (_) => _load(refresh: true),
                                  ),
                                  icon: const Icon(
                                    Icons.volunteer_activism_outlined,
                                    size: 18,
                                  ),
                                  label: const UiText('이 제목으로 기도하기'),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          if (_loading)
            const LinearProgressIndicator()
          else if (_error case final error?) ...[
            UiErrorText(error),
            TextButton(onPressed: _load, child: const UiText('다시 시도')),
          ] else if (_posts.isEmpty)
            uiNote('볼 수 있는 기도제목이 아직 없어요.')
          else if (_before != null)
            TextButton(onPressed: _load, child: const UiText('더 보기')),
        ],
      );
    },
  );
}
