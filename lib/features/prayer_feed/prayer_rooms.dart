import 'dart:async';

import 'package:qr_flutter/qr_flutter.dart';

import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import '../../app/discovery.dart';

import 'package:material_ui/material_ui.dart';

import '../../app/localization/app_language.dart';
import '../experience/experience.dart';
import '../experience/prayer_timer_journal.dart';
import '../prayer_topics/data/prayer_topic_repository.dart';
import 'community_picker.dart';
import 'feed_presentation.dart';
import 'prayer_feed.dart';
import 'profile_photo.dart';

Future<void> enterPrayerRoom(
  BuildContext context,
  PrayerRoom room,
  PrayerFeedRepository repository,
  PrayerStore store,
) async {
  final session = newFeedRequestId();
  try {
    if (room.startsAt?.isAfter(DateTime.now()) == true) {
      final ready = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => RoomCountdown(room, repository: repository),
        ),
      );
      if (!context.mounted || ready != true) return;
    }
    await repository.setRoomPresence(room.id, session, true);
    if (!context.mounted) {
      await repository.setRoomPresence(room.id, session, false);
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _RoomTimer(
          room: room,
          session: session,
          repository: repository,
          store: store,
        ),
      ),
    );
  } on Object catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: UiErrorText(
            error is PrayerTopicFailure ? error.message : '기도방에 참여하지 못했어요.',
          ),
        ),
      );
    }
  }
}

class PrayerRoomDirectory extends StatefulWidget {
  const PrayerRoomDirectory({
    super.key,
    required this.repository,
    required this.store,
    this.focusRoomId,
    this.createOnOpen = false,
  });
  final PrayerFeedRepository repository;
  final PrayerStore store;
  final String? focusRoomId;
  final bool createOnOpen;

  @override
  State<PrayerRoomDirectory> createState() => _PrayerRoomDirectoryState();
}

enum _RoomFilter {
  all('전체'),
  live('라이브 기도방'),
  goals('목표기도방');

  const _RoomFilter(this.label);
  final String label;
}

class _PrayerRoomDirectoryState extends State<PrayerRoomDirectory> {
  var _filter = _RoomFilter.all;

  var _rooms = <PrayerRoom>[];
  late final Timer _poll;
  bool _loading = false;
  int _loadVersion = 0;
  String? _managing;
  String? _error;
  String? _joining;

  @override
  void initState() {
    super.initState();
    if (widget.createOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_edit());
      });
    }
    unawaited(_load());
    _poll = Timer.periodic(const Duration(seconds: 20), (_) => _load());
  }

  @override
  void dispose() {
    _poll.cancel();
    super.dispose();
  }

  Future<void> _load({bool refresh = false}) async {
    if (_loading && !refresh) return;
    final version = ++_loadVersion;
    setState(() => _loading = true);
    try {
      final repository = widget.repository;
      final roomId = widget.focusRoomId;
      final rooms = roomId != null && repository is ApiPrayerTopicRepository
          ? [await repository.loadRoom(roomId)]
          : await repository.loadRooms();
      if (mounted && version == _loadVersion) {
        setState(() {
          _rooms = rooms;
          _error = null;
        });
      }
    } on Object {
      if (mounted && version == _loadVersion) {
        setState(() => _error = '기도방을 불러오지 못했어요.');
      }
    } finally {
      if (mounted && version == _loadVersion) setState(() => _loading = false);
    }
  }

  Future<void> _link(PrayerRoom room, ApiPrayerTopicRepository api) async {
    if (_managing != null) return;
    setState(() => _managing = room.id);
    try {
      final action = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: const UiText('기도방 초대 링크'),
          content: const UiText(
            '방 제목과 참여 인원이 공개됩니다. 새 링크를 만들면 이전 링크가 취소됩니다. 24시간 동안 최대 100명이 사용할 수 있어요.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const UiText('취소'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'revoke'),
              child: const UiText('기존 링크 취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 'create'),
              child: const UiText('새 링크 만들기'),
            ),
          ],
        ),
      );
      if (action == null || !mounted) return;
      if (action == 'revoke') {
        await api.revokeRoomLink(room.id);
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: UiText('링크를 취소했어요.')));
        }
        return;
      }
      final url = await api.createRoomLink(room.id);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) {
          Future<void> send(String channel) async {
            final ok = channel == 'copy'
                ? await Clipboard.setData(ClipboardData(text: url))
                      .then((_) => true, onError: (Object _) => false)
                : await shareLink(url, channel);
            if (!ctx.mounted) return;
            if (ok) Navigator.pop(ctx);
            if (mounted && (!ok || channel == 'copy')) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: UiText(
                    ok ? '초대 링크를 복사했어요.' : '공유를 완료하지 못했어요. 링크를 복사해 주세요.',
                  ),
                ),
              );
            }
          }

          return AlertDialog(
            scrollable: true,
            title: const UiText('기도방 초대 링크'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(room.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 12),
                SizedBox.square(
                  dimension: 208,
                  child: QrImageView(
                    data: url,
                    padding: const EdgeInsets.all(20),
                    backgroundColor: Colors.white,
                    semanticsLabel: AppCopy.text(context, '기도방 초대 링크'),
                  ),
                ),
                const SizedBox(height: 12),
                const UiText('공유 메뉴에서 카카오톡을 선택하거나 링크를 복사해 보내세요.'),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () => send('share'),
                  icon: const Icon(Icons.share_outlined),
                  label: const UiText('공유 · 카카오톡'),
                ),
                Wrap(
                  alignment: WrapAlignment.center,
                  children: [
                    TextButton(
                      onPressed: () => send('whatsapp'),
                      child: const Text('WhatsApp'),
                    ),
                    TextButton(
                      onPressed: () => send('line'),
                      child: const Text('LINE'),
                    ),
                  ],
                ),
                TextButton.icon(
                  onPressed: () => send('copy'),
                  icon: const Icon(Icons.copy_outlined),
                  label: const UiText('초대 링크 복사'),
                ),
                SelectableText(url, style: Theme.of(ctx).textTheme.bodySmall),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const UiText('닫기'),
              ),
            ],
          );
        },
      );
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: UiText('초대 링크를 확인할 수 없어요.')));
      }
    } finally {
      if (mounted) setState(() => _managing = null);
    }
  }

  Future<void> _edit([PrayerRoom? current]) async {
    if (_managing != null || (current != null && !current.mine)) return;
    final repository = widget.repository;
    setState(() => _managing = current?.id ?? '');
    try {
      final audience = current == null
          ? null
          : await repository.loadRoomAudience(current.id);
      if (!mounted) return;
      final room = await Navigator.of(context).push<PrayerRoom>(
        MaterialPageRoute(
          builder: (_) => _RoomEditorPage(
            repository: repository,
            room: current,
            audience: audience,
          ),
        ),
      );
      if (!mounted || room == null) return;
      setState(() {
        _filter = room.goalMinutes == null
            ? _RoomFilter.all
            : _RoomFilter.goals;
        _rooms = [room, ..._rooms.where((item) => item.id != room.id)];
      });
      await _load(refresh: true);
    } on Object catch (error) {
      if (mounted) _showRoomError(error, '기도방 정보를 불러오지 못했어요.');
    } finally {
      if (mounted) setState(() => _managing = null);
    }
  }

  Future<void> _delete(PrayerRoom room) async {
    if (!room.mine || _managing != null) return;
    setState(() => _managing = room.id);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const UiText('기도방을 삭제할까요?'),
          content: UiText(
            '{name} 방이 목록에서 사라지고 새로 참여할 수 없어요.',
            values: {'name': room.title},
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const UiText('취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const UiText('삭제'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      await widget.repository.deleteRoom(room.id);
      if (!mounted) return;
      setState(
        () => _rooms = _rooms.where((item) => item.id != room.id).toList(),
      );
      await _load(refresh: true);
    } on Object catch (error) {
      if (mounted) _showRoomError(error, '기도방을 삭제하지 못했어요.');
    } finally {
      if (mounted) setState(() => _managing = null);
    }
  }

  void _showRoomError(Object error, String fallback) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: UiErrorText(
          error is PrayerTopicFailure ? error.message : fallback,
        ),
      ),
    );
  }

  bool _waiting(PrayerRoom room) =>
      room.startsAt?.isAfter(DateTime.now()) == true;
  Future<void> _join(PrayerRoom room) async {
    if (_joining != null) return;
    final repository = widget.repository;
    setState(() => _joining = room.id);
    try {
      await enterPrayerRoom(context, room, repository, widget.store);
    } finally {
      if (mounted) {
        setState(() => _joining = null);
        await _load(refresh: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final rooms = _rooms
        .where((r) => r.endsAt == null || r.endsAt!.isAfter(now))
        .where(
          (room) => switch (_filter) {
            _RoomFilter.live => room.goalMinutes == null && room.live,
            _RoomFilter.goals => room.goalMinutes != null,
            _RoomFilter.all => true,
          },
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.focusRoomId == null)
          Row(
            children: [
              Expanded(child: uiHeading('기도방')),
              FilledButton.tonalIcon(
                onPressed: _managing == null ? _edit : null,
                icon: const Icon(Icons.add),
                label: const UiText('기도방 만들기'),
              ),
            ],
          ),
        if (widget.focusRoomId == null)
          Wrap(
            spacing: 8,
            children: [
              for (final filter in _RoomFilter.values)
                ChoiceChip(
                  selected: _filter == filter,
                  label: UiText(filter.label),
                  onSelected: (_) => setState(() => _filter = filter),
                ),
            ],
          ),
        if (_loading && _rooms.isEmpty)
          const LinearProgressIndicator()
        else if (_error case final error?)
          ListTile(
            title: UiErrorText(error),
            trailing: TextButton(
              onPressed: _load,
              child: const UiText('다시 시도'),
            ),
          )
        else if (rooms.isEmpty)
          Paper(
            child: uiNote(switch (_filter) {
              _RoomFilter.live => '지금 기도 중인 방이 없어요.',
              _RoomFilter.goals => '목표 시간이 설정된 기도방이 없어요.',
              _RoomFilter.all => '아직 열려 있거나 예정된 기도방이 없어요.',
            }),
          ),
        for (final room in rooms)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                borderRadius: BorderRadius.circular(26),
                border: Border.all(
                  color: Theme.of(context).colorScheme.outlineVariant
                      .withValues(alpha: .55),
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x090f4332),
                    blurRadius: 18,
                    offset: Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            colors: room.goalMinutes == null
                                ? const [Color(0xffc0f1dc), Color(0xff96dbce)]
                                : const [Color(0xffffe8c4), Color(0xfff6c2ac)],
                          ),
                        ),
                        child: Icon(
                          room.goalMinutes == null
                              ? Icons.graphic_eq_rounded
                              : Icons.timelapse_rounded,
                          color: const Color(0xff193e34),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: heading(room.title)),
                      if (room.live && room.goalMinutes == null)
                        const _LiveBadge(),
                      if (room.mine)
                        PopupMenuButton<String>(
                          tooltip: AppCopy.text(context, '기도방 관리'),
                          enabled: _managing == null,
                          onSelected: (action) =>
                              action == 'edit' ? _edit(room) : _delete(room),
                          itemBuilder: (_) => const [
                            PopupMenuItem(
                              value: 'edit',
                              child: UiText('기도방 수정'),
                            ),
                            PopupMenuItem(
                              value: 'delete',
                              child: UiText('기도방 삭제'),
                            ),
                          ],
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (room.goalMinutes case final minutes?)
                    UiText('목표 {minutes}분', values: {'minutes': minutes}),
                  if (widget.repository case final ApiPrayerTopicRepository api
                      when room.open)
                    TextButton.icon(
                      onPressed: () =>
                          _showLiveParticipants(context, api, room),
                      icon: const Icon(Icons.people_outline),
                      label: UiText(
                        '참여자 {count}명',
                        values: {'count': room.activeCount},
                      ),
                    )
                  else
                    UiText(
                      room.open
                          ? '참여자 {count}명'
                          : room.endsAt?.isAfter(DateTime.now()) == false
                          ? '종료됨'
                          : '시작 예정',
                      values: {'count': room.activeCount},
                    ),
                  if (room.startsAt case final start? when !room.open)
                    UiText(
                      '시작 {time}',
                      values: {'time': _timeLabel(context, start)},
                    ),
                  if (room.endsAt case final end?)
                    UiText(
                      '종료 {time}',
                      values: {'time': _timeLabel(context, end)},
                    ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (room.open || _waiting(room))
                        FilledButton(
                          onPressed: _joining == null
                              ? () => _join(room)
                              : null,
                          child: UiText(
                            _joining == room.id
                                ? '참여 중'
                                : _waiting(room)
                                ? '미리 입장하기'
                                : '지금 입장하기',
                          ),
                        ),
                      if (widget.repository
                          case final ApiPrayerTopicRepository api
                          when room.mine &&
                              !room.restricted &&
                              const bool.fromEnvironment(
                                'INVITES_ENABLED',
                                defaultValue: true,
                              ))
                        OutlinedButton.icon(
                          onPressed: _managing == null
                              ? () => _link(room, api)
                              : null,
                          icon: const Icon(Icons.qr_code),
                          label: const UiText('QR 초대'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class RoomCountdown extends StatefulWidget {
  const RoomCountdown(this.room, {super.key, this.repository});
  final PrayerFeedRepository? repository;
  final PrayerRoom room;
  @override
  State<RoomCountdown> createState() => _CountdownState();
}

class _CountdownState extends State<RoomCountdown> {
  late final Timer ticker;
  int get left =>
      (widget.room.startsAt!.difference(DateTime.now()).inMilliseconds / 1000)
          .ceil()
          .clamp(0, 99999999);
  @override
  void initState() {
    super.initState();
    ticker = Timer.periodic(const Duration(milliseconds: 250), (t) {
      if (left == 0 && ModalRoute.of(context)?.isCurrent == true) {
        t.cancel();
        Navigator.pop(context, true);
      } else if (left != last) {
        setState(() => last = left);
      }
    });
  }

  int last = -1;
  @override
  void dispose() {
    ticker.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final seconds = left;
    return Scaffold(
      backgroundColor: const Color(0xff103c32),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        title: Text(widget.room.title),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.spa_outlined,
                color: Color(0xffc6ebae),
                size: 44,
              ),
              const SizedBox(height: 24),
              const UiText(
                '기도 시작까지',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 24),
              SizedBox.square(
                dimension: 188,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CircularProgressIndicator(
                      value: (seconds % 60 == 0 ? 60 : seconds % 60) / 60,
                      strokeCap: StrokeCap.round,
                      color: const Color(0xffc6ebae),
                      backgroundColor: Colors.white12,
                    ),
                    Center(
                      child: Text(
                        clockLabel(seconds),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 54,
                          fontWeight: FontWeight.w700,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 32),
              const UiText(
                '시간이 되면 자동으로 기도가 시작돼요.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70, fontSize: 16),
              ),
              if (widget.repository case final ApiPrayerTopicRepository api)
                _WaitingList(api, widget.room.id),
            ],
          ),
        ),
      ),
    );
  }
}

class _WaitingList extends StatefulWidget {
  const _WaitingList(this.api, this.roomId);
  final ApiPrayerTopicRepository api;
  final String roomId;
  @override
  State<_WaitingList> createState() => _WaitingListState();
}

class _WaitingListState extends State<_WaitingList>
    with WidgetsBindingObserver {
  static const greetings = {'WAVE': '👋', 'SMILE': '😊', 'HEART': '💛'};
  final session = newFeedRequestId();
  late final Timer poll;
  List<WaitingMember>? members;
  String? greeting;
  bool loading = false, failed = false, closed = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    poll = Timer.periodic(const Duration(seconds: 5), (_) => refresh());
    unawaited(refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(refresh());
  }

  Future<void> refresh() async {
    if (loading || closed) return;
    loading = true;
    final sent = greeting;
    try {
      final data = await widget.api.waitingRoom(widget.roomId, session, sent);
      if (!closed) {
        setState(() {
          members = data;
          failed = false;
        });
      }
    } catch (_) {
      if (!closed) {
        setState(() {
          failed = true;
          members = null;
        });
      }
    } finally {
      loading = false;
      if (closed) {
        await leave();
      } else if (sent != greeting) {
        unawaited(refresh());
      }
    }
  }

  Future<void> leave() async {
    try {
      await widget.api.leaveWaiting(widget.roomId, session);
    } catch (_) {
      // Server leases expire when a browser loses connectivity.
    }
  }

  @override
  void dispose() {
    closed = true;
    poll.cancel();
    WidgetsBinding.instance.removeObserver(this);
    if (!loading) unawaited(leave());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final people = members;
    return Container(
      margin: const EdgeInsets.only(top: 24),
      padding: const EdgeInsets.all(16),
      constraints: const BoxConstraints(maxWidth: 460),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: .07),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Icon(Icons.people_outline, color: Colors.white70, size: 21),
              const SizedBox(width: 8),
              Expanded(
                child: UiText(
                  '함께 기다리는 사람',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (people != null)
                Text(
                  '${people.length}',
                  style: const TextStyle(
                    color: Color(0xffc6ebae),
                    fontWeight: FontWeight.bold,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (failed)
            TextButton(
              onPressed: refresh,
              child: const UiText(
                '다시 시도',
                style: TextStyle(color: Colors.white),
              ),
            )
          else if (people == null)
            const LinearProgressIndicator()
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 165),
              child: ListView.builder(
                shrinkWrap: true,
                primary: false,
                itemCount: people.length,
                itemBuilder: (context, i) {
                  final person = people[i];
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      radius: 15,
                      backgroundColor: const Color(0xffc1e9d6),
                      child: Text(
                        person.userName.characters.firstOrNull?.toUpperCase() ??
                            '•',
                        style: const TextStyle(color: Color(0xff103c32)),
                      ),
                    ),
                    title: Text(
                      '@${person.userName}',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: person.mine
                            ? const Color(0xffc6ebae)
                            : Colors.white,
                        fontSize: 15,
                      ),
                    ),
                    trailing: Text(
                      greetings[person.greeting] ?? '',
                      style: const TextStyle(fontSize: 22),
                    ),
                  );
                },
              ),
            ),
          const Divider(color: Colors.white12),
          const UiText('반갑게 인사해 보세요', style: TextStyle(color: Colors.white70)),
          Wrap(
            spacing: 8,
            children: [
              for (final g in greetings.entries)
                IconButton(
                  isSelected: greeting == g.key,
                  style: IconButton.styleFrom(
                    backgroundColor: greeting == g.key
                        ? Colors.white24
                        : Colors.transparent,
                  ),
                  onPressed: () {
                    setState(() => greeting = greeting == g.key ? null : g.key);
                    unawaited(refresh());
                  },
                  icon: Text(g.value, style: const TextStyle(fontSize: 26)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

Widget restoreRoomTimer(
  PrayerStore store,
  ApiPrayerTopicRepository api,
  PrayerTimerDraft draft,
) {
  final future = api.loadRoom(draft.roomId!);
  return FutureBuilder<PrayerRoom>(
    future: future,
    builder: (context, state) {
      final room = state.data;
      if (room != null && room.open) {
        return _RoomTimer(
          room: room,
          session: draft.session!,
          repository: api,
          store: store,
          restored: draft,
        );
      }
      if (state.connectionState != ConnectionState.done) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      return TimerPage(
        store: store,
        title: draft.entry.title,
        kind: draft.entry.kind,
        restoredTimer: draft,
        roomId: draft.roomId,
        roomSession: draft.session,
      );
    },
  );
}

class _RoomTimer extends StatefulWidget {
  const _RoomTimer({
    required this.room,
    required this.session,
    this.restored,
    required this.repository,
    required this.store,
  });
  final PrayerRoom room;
  final String session;
  final PrayerTimerDraft? restored;
  final PrayerFeedRepository repository;
  final PrayerStore store;

  @override
  State<_RoomTimer> createState() => _RoomTimerState();
}

class _RoomTimerState extends State<_RoomTimer> with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _send(true);
      unawaited(_loadRoster());
    }
  }

  late final Timer _heartbeat;
  late final Timer _rosterPoll;
  Timer? _noticeTimer;
  Set<String>? _knownPeople;
  ({String userName, int count})? _joinNotice;
  late int _activeCount = widget.room.activeCount;
  DateTime? _liveRoomStartedAt;
  bool _loadingRoster = false;
  bool _inviting = false;
  bool _disposed = false;
  Future<void> _pending = Future.value();

  bool get _isLiveRoom => widget.room.goalMinutes == null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.restored != null) _send(true);
    if (_isLiveRoom) {
      final scheduled = widget.room.startsAt;
      _liveRoomStartedAt =
          widget.room.liveStartedAt ??
          (scheduled != null && !scheduled.isAfter(DateTime.now())
              ? scheduled
              : null);
    }
    unawaited(_loadRoster());
    _heartbeat = Timer.periodic(
      const Duration(seconds: 35),
      (_) => _send(true),
    );
    _rosterPoll = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _loadRoster(),
    );
  }

  Future<void> _loadRoster() async {
    final repository = widget.repository;
    if (_loadingRoster || repository is! ApiPrayerTopicRepository) return;
    _loadingRoster = true;
    try {
      final roster = await repository.loadLiveRoomParticipants(widget.room.id);
      if (!mounted) return;
      final previous = _knownPeople;
      _knownPeople = roster.people.length == roster.activeCount
          ? roster.people.map((person) => person.id).toSet()
          : null;
      final arrived = previous == null
          ? <LiveRoomMember>[]
          : roster.people
                .where(
                  (person) => !person.mine && !previous.contains(person.id),
                )
                .toList();
      DateTime? syncedStart = _liveRoomStartedAt;
      if (_isLiveRoom && roster.liveStartedAt != null) {
        if (roster.serverNow != null) {
          final elapsed = roster.serverNow!.difference(roster.liveStartedAt!);
          syncedStart = DateTime.now().subtract(
            elapsed.isNegative ? Duration.zero : elapsed,
          );
        } else {
          syncedStart = roster.liveStartedAt;
        }
      }
      setState(() {
        _activeCount = roster.activeCount;
        _liveRoomStartedAt = syncedStart;
      });
      if (arrived.isNotEmpty && ModalRoute.of(context)?.isCurrent == true) {
        _noticeTimer?.cancel();
        setState(
          () => _joinNotice = (
            userName: arrived.first.userName,
            count: arrived.length,
          ),
        );
        _noticeTimer = Timer(const Duration(seconds: 3), _dismissJoinNotice);
      }
    } on Object {
      // Keep the most recently confirmed count while reconnecting.
    } finally {
      _loadingRoster = false;
    }
  }

  void _dismissJoinNotice() {
    _noticeTimer?.cancel();
    if (mounted) setState(() => _joinNotice = null);
  }

  Future<void> _invite(ApiPrayerTopicRepository repository) async {
    if (_inviting) return;
    setState(() => _inviting = true);
    try {
      final people = await pickCommunityMembers(
        context,
        repository,
        {},
        followingOnly: true,
      );
      if (!mounted || people == null || people.isEmpty) return;
      final invited = await repository.inviteToLiveRoom(
        widget.room.id,
        people.keys,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: invited == 0
              ? const UiText('이미 참여했거나 초대한 친구예요.')
              : UiText('{count}명에게 기도방 초대를 보냈어요.', values: {'count': invited}),
        ),
      );
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: UiErrorText(
              error is PrayerTopicFailure ? error.message : '기도방 초대를 보내지 못했어요.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _inviting = false);
    }
  }

  void _send(bool active) {
    final repository = widget.repository;
    final room = widget.room.id;
    final session = widget.session;
    _pending = _pending.then((_) async {
      if (active && _disposed) return;
      try {
        await repository.setRoomPresence(room, session, active);
      } on Object {
        // The next heartbeat can reconnect, and leases expire on the server.
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _disposed = true;
    _heartbeat.cancel();
    _rosterPoll.cancel();
    _noticeTimer?.cancel();
    _send(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final repository = widget.repository;
    final timer = TimerPage(
      store: widget.store,
      title: widget.room.title,
      kind: '기도방',
      onSaved: () {
        _heartbeat.cancel();
        _send(false);
      },
      roomGoalMinutes: widget.room.goalMinutes,
      restoredTimer: widget.restored,
      roomId: widget.room.id,
      roomSession: widget.session,
      isLiveRoom: _isLiveRoom,
      liveRoomStartedAt: _isLiveRoom ? _liveRoomStartedAt : null,
      roomActions: [
        if (repository is ApiPrayerTopicRepository) ...[
          IconButton(
            tooltip: AppCopy.text(context, '참여자 {count}명', {
              'count': _activeCount,
            }),
            onPressed: () =>
                _showLiveParticipants(context, repository, widget.room),
            icon: Badge.count(
              count: _activeCount,
              child: const Icon(Icons.people_outline),
            ),
          ),
          if (!widget.room.restricted || widget.room.mine)
            IconButton(
              tooltip: AppCopy.text(context, '기도방 친구 초대'),
              onPressed: _inviting ? null : () => _invite(repository),
              icon: const Icon(Icons.person_add_alt_1_outlined),
            ),
        ],
      ],
    );
    final notice = _joinNotice;
    return Stack(
      fit: StackFit.expand,
      children: [
        timer,
        if (notice != null)
          PositionedDirectional(
            top: MediaQuery.paddingOf(context).top + kToolbarHeight + 8,
            start: 12,
            end: 12,
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 340),
                child: Material(
                  elevation: 3,
                  color: const Color(0xFF243F36),
                  borderRadius: BorderRadius.circular(14),
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(
                      start: 12,
                      end: 4,
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.person_add_alt_1_outlined,
                          color: Colors.white,
                          size: 19,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Semantics(
                            liveRegion: true,
                            child: UiText(
                              notice.count == 1
                                  ? '@{userName} 님이 들어왔어요.'
                                  : '@{userName} 님 외 {count}명이 들어왔어요.',
                              values: {
                                'userName': notice.userName,
                                'count': notice.count - 1,
                              },
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white),
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: _dismissJoinNotice,
                          style: TextButton.styleFrom(
                            foregroundColor: Colors.white,
                          ),
                          child: const Text('OK'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _LiveBadge extends StatelessWidget {
  const _LiveBadge();

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0xFFFFE7E7),
      borderRadius: BorderRadius.circular(14),
    ),
    child: const Padding(
      padding: EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 5,
        children: [
          Icon(Icons.circle, color: Color(0xFFAD2529), size: 7),
          Text(
            'LIVE',
            style: TextStyle(
              color: Color(0xFFAD2529),
              fontWeight: FontWeight.w800,
              fontSize: 12,
            ),
          ),
        ],
      ),
    ),
  );
}

void _showLiveParticipants(
  BuildContext context,
  ApiPrayerTopicRepository repository,
  PrayerRoom room,
) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _LiveParticipantsSheet(repository: repository, room: room),
  );
}

class _LiveParticipantsSheet extends StatefulWidget {
  const _LiveParticipantsSheet({required this.repository, required this.room});
  final ApiPrayerTopicRepository repository;
  final PrayerRoom room;

  @override
  State<_LiveParticipantsSheet> createState() => _LiveParticipantsSheetState();
}

class _LiveParticipantsSheetState extends State<_LiveParticipantsSheet> {
  late final Timer _poll;
  LiveRoomParticipants? _participants;
  bool _loading = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    _poll = Timer.periodic(const Duration(seconds: 12), (_) => _load());
  }

  Future<void> _load() async {
    if (_loading) return;
    _loading = true;
    try {
      final people = await widget.repository.loadLiveRoomParticipants(
        widget.room.id,
      );
      if (mounted) {
        setState(() {
          _participants = people;
          _failed = false;
        });
      }
    } on Object {
      if (mounted) {
        setState(() {
          _participants = null;
          _failed = true;
        });
      }
    } finally {
      _loading = false;
    }
  }

  @override
  void dispose() {
    _poll.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = _participants;
    return FractionallySizedBox(
      heightFactor: .72,
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            ListTile(
              title: UiText(
                '참여자 {count}명',
                values: {'count': data?.activeCount ?? widget.room.activeCount},
              ),
              subtitle: Text(widget.room.title),
              trailing: IconButton(
                onPressed: () => Navigator.of(context).pop(),
                tooltip: AppCopy.text(context, '닫기'),
                icon: const Icon(Icons.close),
              ),
            ),
            if (_failed)
              ListTile(
                title: const UiErrorText('참여자 목록을 불러오지 못했어요.'),
                trailing: TextButton(
                  onPressed: _load,
                  child: const UiText('다시 시도'),
                ),
              )
            else if (data == null)
              const LinearProgressIndicator()
            else if (data.people.isEmpty)
              const ListTile(title: UiText('현재 참여 중인 사람이 없어요.'))
            else
              Expanded(
                child: ListView.builder(
                  itemCount: data.people.length,
                  itemBuilder: (context, index) {
                    final person = data.people[index];
                    final version = person.avatarVersion;
                    return ListTile(
                      leading: FeedAvatar(
                        repository: widget.repository,
                        memberId: person.id,
                        version: version,
                        onTap: version == null
                            ? null
                            : () => showMemberPhoto(
                                context,
                                widget.repository,
                                person.id,
                                person.userName,
                                version,
                              ),
                      ),
                      title: Text('@${person.userName}'),
                      subtitle: person.name == null ? null : Text(person.name!),
                    );
                  },
                ),
              ),
            if (data != null && data.activeCount > data.people.length)
              Padding(
                padding: const EdgeInsets.all(12),
                child: UiText(
                  '외 {count}명 참여 중',
                  values: {'count': data.activeCount - data.people.length},
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _RoomEditorPage extends StatefulWidget {
  const _RoomEditorPage({required this.repository, this.room, this.audience});
  final PrayerRoom? room;
  final RoomAudience? audience;
  final PrayerFeedRepository repository;

  @override
  State<_RoomEditorPage> createState() => _RoomEditorPageState();
}

class _RoomEditorPageState extends State<_RoomEditorPage> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.room?.title);
  late final _goal = TextEditingController(
    text: (widget.room?.goalMinutes ?? 30).toString(),
  );
  final _requestId = newFeedRequestId();
  late bool _goalRoom = widget.room?.goalMinutes != null;
  bool _saving = false;
  late DateTime? _start = widget.room?.startsAt?.toLocal();
  late DateTime? _end = widget.room?.endsAt?.toLocal();
  late CommunitySelection _people = {...?widget.audience?.guests};
  late final _groups = <String>{...?widget.audience?.groupIds};
  late Future<List<FeedGroup>> _availableGroups = widget.repository
      .loadGroups();
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _goal.dispose();
    super.dispose();
  }

  Future<void> _pickTime({required bool start}) async {
    final now = DateTime.now();
    final current = start ? _start : _end;
    final latest = DateTime(now.year + 1, now.month, now.day);
    final initial =
        current == null ||
            current.isBefore(DateUtils.dateOnly(now)) ||
            current.isAfter(latest)
        ? now
        : current;
    final day = await showDatePicker(
      context: context,
      initialDate: DateUtils.dateOnly(initial),
      firstDate: DateUtils.dateOnly(now),
      lastDate: latest,
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (time == null || !mounted) return;
    final value = DateTime(
      day.year,
      day.month,
      day.day,
      time.hour,
      time.minute,
    );
    setState(() {
      if (start) {
        _start = value;
      } else {
        _end = value;
      }
    });
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final end = _end;
    final start = _start;
    final originalEnd = widget.room?.endsAt;
    if (end != null &&
        ((!end.isAfter(DateTime.now()) &&
                (originalEnd == null || !end.isAtSameMomentAs(originalEnd))) ||
            (start != null && !end.isAfter(start)))) {
      setState(() => _error = '종료 시간은 지금과 시작 시간보다 뒤로 설정해 주세요.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final room = await widget.repository.saveRoom(
        roomId: widget.room?.id,
        requestId: _requestId,
        title: _title.text.trim(),
        goalMinutes: _goalRoom ? int.parse(_goal.text.trim()) : null,
        startsAt: _start,
        endsAt: _end,
        guestIds: _people.keys.toList(),
        groupIds: _groups.toList(),
      );
      if (mounted) Navigator.pop(context, room);
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = error is PrayerTopicFailure
              ? error.message
              : '기도방을 저장하지 못했어요.';
        });
      }
    }
  }

  Widget _schedule(String label, DateTime? value, {required bool start}) =>
      ListTile(
        leading: const Icon(Icons.schedule),
        title: UiText(label),
        subtitle: Text(
          value == null
              ? (start ? '지금 시작' : '종료 시간 없음')
              : _timeLabel(context, value),
        ),
        onTap: _saving ? null : () => _pickTime(start: start),
        trailing: value == null
            ? null
            : IconButton(
                tooltip: AppCopy.text(context, '{label} 해제', {
                  'label': AppCopy.text(context, label),
                }),
                icon: const Icon(Icons.clear),
                onPressed: _saving
                    ? null
                    : () => setState(() {
                        if (start) {
                          _start = null;
                        } else {
                          _end = null;
                        }
                      }),
              ),
      );

  @override
  Widget build(BuildContext context) => DetailScaffold(
    title: widget.room == null ? '기도방 만들기' : '기도방 수정',
    child: Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          TextFormField(
            controller: _title,
            enabled: !_saving,
            maxLength: 80,
            decoration: InputDecoration(
              labelText: AppCopy.text(context, '기도방 이름'),
            ),
            validator: (value) => (value ?? '').trim().isEmpty
                ? AppCopy.text(context, '기도방 이름을 입력해 주세요.')
                : null,
          ),
          SwitchListTile(
            value: _goalRoom,
            onChanged: _saving
                ? null
                : (value) => setState(() => _goalRoom = value),
            title: const UiText('목표 시간 설정'),
          ),
          if (_goalRoom)
            TextFormField(
              controller: _goal,
              enabled: !_saving,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: AppCopy.text(context, '목표 시간 (분)'),
              ),
              validator: (value) {
                final minutes = int.tryParse(value?.trim() ?? '');
                return minutes == null || minutes < 1 || minutes > 1440
                    ? AppCopy.text(context, '1~1440분을 입력해 주세요.')
                    : null;
              },
            ),
          _schedule('시작 시간', _start, start: true),
          _schedule('종료 시간', _end, start: false),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.person_add_alt),
            title: Text(selectedPeopleLabel(_people)),
            onTap: _saving
                ? null
                : () async {
                    final result = await pickCommunityMembers(
                      context,
                      widget.repository,
                      _people,
                    );
                    if (mounted && result != null) {
                      setState(() => _people = result);
                    }
                  },
          ),
          FutureBuilder<List<FeedGroup>>(
            future: _availableGroups,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return TextButton(
                  onPressed: () => setState(
                    () => _availableGroups = widget.repository.loadGroups(),
                  ),
                  child: const UiText('모임 다시 불러오기'),
                );
              }
              final groups = snapshot.data;
              if (groups == null) return const LinearProgressIndicator();
              final missing = _groups.difference(
                groups.map((group) => group.id).toSet(),
              );
              if (groups.isEmpty && missing.isEmpty) {
                return const SizedBox.shrink();
              }
              return ExpansionTile(
                title: Text(
                  _groups.isEmpty ? '모임 추가' : '모임 ${_groups.length}개 선택',
                ),
                children: [
                  if (missing.isNotEmpty)
                    TextButton(
                      onPressed: _saving
                          ? null
                          : () => setState(() => _groups.removeAll(missing)),
                      child: const UiText('참여 중이 아닌 모임 선택 해제'),
                    ),
                  for (final group in groups)
                    CheckboxListTile(
                      title: Text(group.name),
                      value: _groups.contains(group.id),
                      onChanged: _saving
                          ? null
                          : (value) => setState(() {
                              if (value == true && _groups.length < 20) {
                                _groups.add(group.id);
                              } else if (value == false) {
                                _groups.remove(group.id);
                              }
                            }),
                    ),
                ],
              );
            },
          ),
          uiNote(
            _groups.isEmpty && _people.isEmpty
                ? '로그인한 누구나 참여할 수 있어요.'
                : '선택한 친구와 모임 멤버가 참여할 수 있어요.',
          ),
          if (_error case final error?) UiErrorText(error),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(
              _saving ? '저장 중' : (widget.room == null ? '기도방 만들기' : '변경사항 저장'),
            ),
          ),
        ],
      ),
    ),
  );
}

String _timeLabel(BuildContext context, DateTime value) {
  final local = value.toLocal();
  return '${local.year}.${local.month}.${local.day} ${TimeOfDay.fromDateTime(local).format(context)}';
}
