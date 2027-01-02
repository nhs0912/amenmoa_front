import 'dart:async';

import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:material_ui/material_ui.dart';

import 'localization/app_language.dart';
import 'browser_history.dart';
import 'discovery.dart';
import 'native_links.dart';
import 'mobile_push.dart';
import '../features/prayer_feed/prayer_rooms.dart';
import 'web_app_features.dart';
import '../features/auth/presentation/brand_logo.dart';
import '../features/auth/presentation/device_page.dart';
import '../features/experience/experience.dart';
import '../features/prayer_feed/feed_connections_page.dart';
import '../features/prayer_feed/feed_search_page.dart';
import '../features/prayer_feed/home_feed_page.dart';
import '../features/prayer_feed/notifications_page.dart';
import '../features/prayer_feed/prayer_feed.dart';
import '../features/prayer_feed/topic_composer_page.dart';
import '../features/prayer_topics/data/prayer_topic_repository.dart';
import '../shared/widgets/content_frame.dart';
import '../shared/widgets/prayer_text_scale.dart';

class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    this.onExitToLogin,
    this.onAllDevices,
    this.userId,
    this.recordRepository,
    this.textScale,
    this.feedRepository,
    this.mobilePush,
    this.accountEmail,
    this.accountNickname,
    this.accountName,
    this.onEditNickname,
    this.socialButtons,
    this.contactEmailSetting,
    this.onRequestWithdrawal,
    this.onEditSpringPassword,
    this.signingOut = false,
  });
  final Future<void> Function()? onExitToLogin, onAllDevices;
  final String? userId;
  final PrayerRecordRepository? recordRepository;
  final ValueNotifier<double>? textScale;
  final PrayerFeedRepository? feedRepository;
  final MobilePushSource? mobilePush;
  final String? accountEmail;
  final String? accountNickname;
  final String? accountName;
  final Future<void> Function()? onEditNickname;
  final Widget? socialButtons;
  final Widget? contactEmailSetting;
  final Future<void> Function()? onRequestWithdrawal;
  final VoidCallback? onEditSpringPassword;
  final bool signingOut;
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  static const _destinations = [
    NavigationDestination(icon: Icon(Icons.home_outlined), label: '홈'),
    NavigationDestination(icon: Icon(Icons.groups_outlined), label: '함께'),
    NavigationDestination(
      icon: Icon(Icons.volunteer_activism_outlined),
      label: '기도',
    ),
    NavigationDestination(
      icon: Icon(Icons.calendar_month_outlined),
      label: '기록',
    ),
    NavigationDestination(icon: Icon(Icons.person_outline), label: '프로필'),
  ];

  late final PrayerStore store;
  int selected = 0;
  bool? _showRooms;
  bool _hasLive = false;
  int _gatheringGeneration = 0;
  int _recordsVisit = 0;
  int _feedVisit = 0;
  bool _composing = false;
  Future<void> _writeTopic() async {
    final repository = widget.feedRepository;
    if (_composing || repository == null) return;
    _composing = true;
    try {
      final posted = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => TopicComposerPage(repository: repository),
        ),
      );
      if (mounted && posted == true) {
        _feedVisit++;
        _select(0);
      }
    } finally {
      _composing = false;
    }
  }

  int _unreadNotifications = 0;
  Timer? _notificationPoll;
  StreamSubscription<MobilePushEvent>? _pushEvents;
  MobilePushSource? _push;
  int _tokenRead = 0;

  Future<void> _syncToken() async {
    final api = widget.feedRepository;
    if (api is! ApiPrayerTopicRepository ||
        widget.userId == null ||
        widget.signingOut) {
      return;
    }
    final read = ++_tokenRead;
    try {
      final token = await _push?.currentToken();
      if (!mounted ||
          read != _tokenRead ||
          widget.signingOut ||
          token == null ||
          token.isEmpty) {
        return;
      }
      await api.registerMobilePush(
        token,
        defaultTargetPlatform == TargetPlatform.iOS ? 'IOS' : 'ANDROID',
      );
    } on Object {
      // Retry registration at the next resume without blocking the inbox.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !widget.signingOut) {
      unawaited(_refreshNotifications());
      unawaited(_syncToken());
    }
  }

  int _notificationRefresh = 0;
  final _tabHistory = <int>[];
  BrowserHistory? _browserHistory;
  ModalRoute<dynamic>? _shellRoute;
  bool _headerVisible = true;
  bool _menuVisible = true;
  double _scrollTravel = 0;
  ({bool header, bool menu})? _pendingBars;
  @override
  void initState() {
    super.initState();
    final feed = widget.feedRepository;
    store = PrayerStore(
      readGoal: feed is ApiPrayerTopicRepository ? feed.loadActivityGoal : null,
      onOffsetChanged: feed is ApiPrayerTopicRepository
          ? (minutes, offset) =>
                feed.saveActivityGoal(minutes, offset, preserveMinutes: true)
          : null,
      onGoalHistoryLoaded: feed is ApiPrayerTopicRepository
          ? feed.importPrayerGoalHistory
          : null,
      onDailyGoalChanged: feed is ApiPrayerTopicRepository
          ? feed.saveActivityGoal
          : null,
      userId: widget.userId,
      recordRepository: widget.recordRepository,
    );
    store.addListener(_updateTextScale);
    if (kIsWeb) {
      setWebUpdateGuard(
        (urgent) =>
            mounted &&
            store.loaded &&
            _shellRoute?.isCurrent == true &&
            !widget.signingOut &&
            (urgent || selected == 0),
      );
    }
    if (widget.userId != null &&
        feed is ApiPrayerTopicRepository &&
        const bool.fromEnvironment('DISCOVERY_ENABLED')) {
      final visitor = pendingGrowthVisit();
      if (visitor != null) {
        unawaited(
          feed
              .recordConversion(visitor)
              .then((_) => clearGrowthVisit())
              .catchError((Object _) {}),
        );
      }
    }
    final intent =
        kIsWeb &&
            widget.userId != null &&
            const bool.fromEnvironment('DISCOVERY_ENABLED')
        ? discoveryIntent()
        : null;
    final reviewId = kIsWeb ? Uri.base.queryParameters['loginDevice'] : null;
    final showNotifications =
        kIsWeb &&
        Uri.base.queryParameters['notifications'] == '1' &&
        widget.feedRepository != null;
    final canOpenInvite =
        !kIsWeb && widget.userId != null && feed is ApiPrayerTopicRepository;
    final hasInvite =
        canOpenInvite && pendingLink.value?.kind == LinkKind.invite;
    final ready = store.load(
      onResumeTimer:
          reviewId != null || showNotifications || intent != null || hasInvite
          ? null
          : (draft) {
              if (!mounted || ModalRoute.of(context)?.isCurrent != true) {
                return;
              }
              final entry = draft.entry;
              store.beginTimer(entry.id);
              if (draft.roomId != null &&
                  draft.session != null &&
                  feed is ApiPrayerTopicRepository) {
                openPage(context, restoreRoomTimer(store, feed, draft));
                return;
              }
              openPage(
                context,
                TimerPage(
                  store: store,
                  title: entry.title,
                  kind: entry.kind,
                  body: draft.body,
                  topicId: entry.topicId,
                  topicAuthor: entry.topicAuthor,
                  restoredTimer: draft,
                  repository: widget.feedRepository,
                ),
              );
            },
    );
    if (canOpenInvite) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await ready;
        if (!mounted) return;
        pendingLink.addListener(_consumeInvite);
        _consumeInvite();
      });
    } else if (intent != null && feed is ApiPrayerTopicRepository) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await ready;
        if (mounted) await _openDiscovery(intent, feed);
      });
    } else if (reviewId != null &&
        feed is ApiPrayerTopicRepository &&
        widget.onExitToLogin != null &&
        widget.onAllDevices != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        openPage(
          context,
          DevicePage(
            api: feed,
            reviewId: reviewId,
            onExit: widget.onExitToLogin!,
            onAll: widget.onAllDevices!,
          ),
        );
      });
    } else if (showNotifications) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _openNotifications(
            notificationId: Uri.base.queryParameters['notification'],
          );
        }
      });
    }
    if (widget.feedRepository != null) {
      if (widget.feedRepository case final ApiPrayerTopicRepository api
          when kIsWeb) {
        unawaited(api.refreshExistingPushKeys());
      }
      unawaited(_refreshNotifications());
      if (kIsWeb) {
        _notificationPoll = Timer.periodic(
          const Duration(seconds: 30),
          (_) => _refreshNotifications(),
        );
      } else {
        WidgetsBinding.instance.addObserver(this);
        if (widget.mobilePush != null ||
            defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS) {
          _push = widget.mobilePush ?? PlatformMobilePush.instance;
          _pushEvents = _push!.events.listen((event) {
            if (!mounted || widget.signingOut) return;
            switch (event) {
              case MobilePushEvent.received:
                unawaited(_refreshNotifications());
              case MobilePushEvent.tokenChanged:
                unawaited(_syncToken());
              case MobilePushEvent.disabled:
                _tokenRead++;
                if (feed is ApiPrayerTopicRepository) {
                  unawaited(feed.unregisterMobilePush());
                }
            }
          });
          unawaited(_syncToken());
        }
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (kIsWeb) {
      _shellRoute = ModalRoute.of(context);
      _browserHistory = Navigator.of(context).widget.observers
          .whereType<BrowserHistory>()
          .firstOrNull;
    }
  }

  void _updateTextScale() {
    final scale = widget.textScale;
    if (scale == null || scale.value == store.textScale) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) scale.value = store.textScale;
    });
  }

  @override
  void dispose() {
    pendingLink.removeListener(_consumeInvite);
    if (_shellRoute case final route?) _browserHistory?.clearTabs(route);
    _notificationPoll?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_pushEvents?.cancel());
    store.removeListener(_updateTextScale);
    if (kIsWeb) setWebUpdateGuard(null);
    store.dispose();
    super.dispose();
  }

  Future<void> _checkLogins(ApiPrayerTopicRepository api) async {
    try {
      final rows = await api.devices();
      final current = rows.where((r) => r['current'] == true).firstOrNull;
      if (current == null) return;
      final prefs = await SharedPreferences.getInstance();
      final key = 'reviewed-login-${current['id']}';
      final seen = prefs.getInt(key) ?? int.parse(current['id'] as String);
      for (final row in rows.reversed) {
        final id = int.parse(row['id'] as String);
        if (id <= seen ||
            row['newLogin'] != true ||
            row['revoked'] != null ||
            (kIsWeb && Uri.base.queryParameters['loginDevice'] == row['id'])) {
          continue;
        }
        if (!mounted ||
            widget.onExitToLogin == null ||
            widget.onAllDevices == null) {
          return;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 15),
            content: const UiText('새 기기에서 로그인했어요.'),
            action: SnackBarAction(
              label: AppCopy.text(context, '기기 확인'),
              onPressed: () {
                if (!mounted) return;
                openPage(
                  context,
                  DevicePage(
                    api: api,
                    reviewId: row['id'] as String,
                    onExit: widget.onExitToLogin!,
                    onAll: widget.onAllDevices!,
                  ),
                );
              },
            ),
          ),
        );
        await prefs.setInt(key, id);
      }
    } on Exception {
      // Retry on the next notification refresh.
    }
  }

  Future<void> _refreshNotifications() async {
    final api = widget.feedRepository;
    if (api is ApiPrayerTopicRepository) {
      unawaited(_checkLogins(api));
    }
    final repository = widget.feedRepository;
    if (repository == null) return;
    final refresh = ++_notificationRefresh;
    try {
      final count = repository is ApiPrayerTopicRepository
          ? await repository.loadUnreadNotifications()
          : (await repository.loadInvitations()).length;
      if (mounted &&
          repository == widget.feedRepository &&
          refresh == _notificationRefresh &&
          _unreadNotifications != count) {
        setState(() => _unreadNotifications = count);
      }
    } on Object {
      // The inbox shows the error and allows a retry when opened.
    }
  }

  void _openNotifications({String? notificationId}) => openPage(
    context,
    NotificationsPage(
      initialNotificationId: notificationId,
      store: store,
      repository: widget.feedRepository,
      onRead: () => unawaited(_refreshNotifications()),
      onGroupChanged: () {
        if (!mounted) return;
        setState(() => _gatheringGeneration++);
        unawaited(_refreshNotifications());
      },
    ),
  );

  bool _openingInvite = false;
  Future<void> _consumeInvite() async {
    final link = pendingLink.value;
    final api = widget.feedRepository;
    if (_openingInvite ||
        link == null ||
        link.kind != LinkKind.invite ||
        api is! ApiPrayerTopicRepository) {
      return;
    }
    _openingInvite = true;
    pendingLink.value = null;
    try {
      await _openDiscovery('invite=${link.token}', api);
    } finally {
      _openingInvite = false;
      if (mounted && pendingLink.value != null) unawaited(_consumeInvite());
    }
  }

  Future<void> _openDiscovery(
    String intent,
    ApiPrayerTopicRepository api,
  ) async {
    try {
      if (intent == 'start') {
        clearDiscovery();
        openPage(context, SetupPage(store: store, repository: api));
        return;
      }
      final id = intent == 'create'
          ? null
          : await api.acceptRoomLink(intent.substring(7));
      if (!mounted) return;
      clearDiscovery();
      openPage(
        context,
        DetailScaffold(
          title: '기도방',
          child: PageBody(
            title: '기도방',
            children: [
              PrayerRoomDirectory(
                repository: api,
                store: store,
                focusRoomId: id,
                createOnOpen: id == null,
              ),
            ],
          ),
        ),
      );
    } on Object {
      clearDiscovery();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: UiText('초대 링크를 확인할 수 없어요.')));
      }
    }
  }

  void _select(int value, {bool remember = true}) {
    if (remember && selected != value) {
      _tabHistory.add(selected);
      if (_shellRoute case final route?) _browserHistory?.pushTab(route);
    }
    _pendingBars = null;
    _scrollTravel = 0;
    setState(() {
      selected = value;
      if (value == 3) _recordsVisit++;
      _headerVisible = true;
      _menuVisible = true;
    });
    if (value == 0 || value == 2 || value == 3) unawaited(store.refreshGoal());
    if (value == 2 || value == 3) unawaited(store.refreshRecords());
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth != 0 || notification.metrics.axis != Axis.vertical) {
      return false;
    }
    final metrics = notification.metrics;
    if (metrics.extentBefore <= 1) {
      _scrollTravel = 0;
      _showBars(header: true, menu: true);
      return false;
    }
    if (metrics.extentAfter <= 2) {
      _scrollTravel = 0;
      _showBars(header: false, menu: true);
      return false;
    }
    if (notification case ScrollUpdateNotification(:final scrollDelta?)) {
      if (scrollDelta == 0 || metrics.outOfRange) return false;
      _scrollTravel = _scrollTravel.sign == scrollDelta.sign
          ? _scrollTravel + scrollDelta
          : scrollDelta;
      if (_scrollTravel.abs() >= 16) {
        final readingDown = _scrollTravel > 0;
        _scrollTravel = 0;
        _showBars(header: !readingDown, menu: readingDown);
      }
    }
    return false;
  }

  void _showBars({required bool header, required bool menu}) {
    final alreadyScheduled = _pendingBars != null;
    if (!alreadyScheduled && header == _headerVisible && menu == _menuVisible) {
      return;
    }
    _pendingBars = (header: header, menu: menu);
    if (alreadyScheduled) return;
    // Scroll notifications can arrive during layout. Apply viewport changes
    // after that frame so the scrollable can finish updating its position.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final bars = _pendingBars;
      _pendingBars = null;
      if (!mounted || bars == null) return;
      setState(() {
        _headerVisible = bars.header;
        _menuVisible = bars.menu;
      });
    });
  }

  void _backToPreviousTab() {
    if (_tabHistory.isEmpty) return;
    if (_shellRoute case final route?) _browserHistory?.popTab(route);
    _select(_tabHistory.removeLast(), remember: false);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _tabHistory.isEmpty,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _backToPreviousTab();
    },
    child: ListenableBuilder(
      listenable: store,
      builder: (context, _) => PrayerTextScale(
        factor: store.textScale,
        child: Builder(builder: _buildScaffold),
      ),
    ),
  );

  Widget _buildScaffold(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final scaler = MediaQuery.textScalerOf(context);
    final menuLabelSize = scaler.scale(13);
    final availableLabelWidth = size.width / _destinations.length - 10;
    final labelPainter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: scaler,
      maxLines: 1,
    );
    final fitsAllLabels = _destinations.every((destination) {
      labelPainter.text = TextSpan(
        text: AppCopy.text(context, destination.label),
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      );
      labelPainter.layout(maxWidth: availableLabelWidth);
      return !labelPainter.didExceedMaxLines;
    });
    labelPainter.dispose();
    final expandedPhone =
        Theme.of(context).platform == TargetPlatform.iOS &&
        size.width >= 750 &&
        size.width < 1050 &&
        size.width >= size.height * 1.35 &&
        size.height < 700;
    final useRail =
        expandedPhone ||
        size.width > size.height && size.width >= 600 && size.height < 500;
    final page = switch (selected) {
      0 => HomeFeedPage(
        key: ValueKey(_feedVisit),
        store: store,
        repository: widget.feedRepository,
        onLiveChanged: (active) => _hasLive = active,
        onOpenConnections: () {
          _showRooms = false;
          _select(1);
        },
        onViewRecords: () {
          if (mounted) _select(3);
        },
      ),
      1 =>
        widget.feedRepository == null
            ? GroupsScreen(
                store: store,
                showRooms: _showRooms ?? false,
                onSegmentChanged: (rooms) => setState(() => _showRooms = rooms),
              )
            : FeedConnectionsPage(
                key: ValueKey(_gatheringGeneration),
                showRooms: _showRooms ?? _hasLive,
                onSegmentChanged: (rooms) => _showRooms = rooms,
                repository: widget.feedRepository!,
                store: store,
              ),
      2 => PrayerScreen(
        onViewRecords: () {
          if (mounted) _select(3);
        },
        store: store,
        repository: widget.feedRepository,
        onShareTopic: widget.feedRepository == null ? null : _writeTopic,
      ),
      3 => RecordsScreen(key: ValueKey(_recordsVisit), store: store),
      _ => ProfileScreen(
        store: store,
        onExitToLogin: widget.onExitToLogin,
        onAllDevices: widget.onAllDevices,
        accountEmail: widget.accountEmail,
        nickname: widget.accountNickname,
        accountName: widget.accountName,
        feedRepository: widget.feedRepository,
        onEditNickname: widget.onEditNickname,
        socialButtons: widget.socialButtons,
        contactEmailSetting: widget.contactEmailSetting,
        onRequestWithdrawal: widget.onRequestWithdrawal,
        onEditSpringPassword: widget.onEditSpringPassword,
        authenticated: widget.userId != null,
        signingOut: widget.signingOut,
      ),
    };

    final header = SizedBox(
      height: kToolbarHeight,
      child: SafeArea(
        top: false,
        bottom: false,
        child: AppBar(
          primary: false,
          titleSpacing: _tabHistory.isEmpty ? 12 : 0,
          automaticallyImplyLeading: false,
          leading: _tabHistory.isEmpty
              ? null
              : BackButton(onPressed: _backToPreviousTab),
          surfaceTintColor: Colors.transparent,
          title: Semantics(
            button: true,
            label: AppCopy.text(context, '홈'),
            child: InkWell(
              key: const ValueKey('brand-home'),
              borderRadius: BorderRadius.circular(10),
              onTap: () => _select(0),
              child: const SizedBox(
                height: 48,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    BrandLogo(size: 28),
                    SizedBox(width: 10),
                    Flexible(
                      child: UiText(
                        '아멘모아',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            if (widget.feedRepository != null)
              IconButton.filledTonal(
                key: const ValueKey('quick-compose'),
                tooltip: AppCopy.text(context, '기도제목 쓰기'),
                onPressed: _writeTopic,
                icon: const Icon(Icons.edit_square, size: 21),
              ),
            if (widget.feedRepository case final repository?)
              IconButton(
                tooltip: AppCopy.text(context, '검색'),
                icon: const Icon(Icons.search),
                onPressed: () async {
                  final created = await Navigator.of(context).push<bool>(
                    MaterialPageRoute(
                      builder: (_) =>
                          FeedSearchPage(repository: repository, store: store),
                    ),
                  );
                  if (mounted && created == true) {
                    setState(() => _gatheringGeneration++);
                    _showRooms = false;
                    _select(1);
                  }
                },
              ),
            IconButton(
              tooltip: AppCopy.text(context, '알림'),
              onPressed: _openNotifications,
              icon: Badge(
                isLabelVisible: _unreadNotifications > 0,
                label: Text(
                  _unreadNotifications > 99 ? '99+' : '$_unreadNotifications',
                ),
                child: const Icon(Icons.notifications_none),
              ),
            ),
          ],
        ),
      ),
    );
    final content = SafeArea(
      top: false,
      bottom: false,
      child: Row(
        children: [
          if (useRail)
            NavigationRail(
              minWidth: 72,
              scrollable: true,
              labelType: NavigationRailLabelType.selected,
              selectedIndex: selected,
              onDestinationSelected: _select,
              destinations: [
                for (final destination in _destinations)
                  NavigationRailDestination(
                    icon: destination.icon,
                    label: UiText(destination.label),
                  ),
              ],
            )
          else
            const SizedBox.shrink(),
          Expanded(
            child: NotificationListener<ScrollMetricsNotification>(
              onNotification: (notification) {
                if (notification.depth == 0 &&
                    notification.metrics.axis == Axis.vertical) {
                  final metrics = notification.metrics;
                  if (metrics.maxScrollExtent <= metrics.minScrollExtent ||
                      metrics.extentBefore <= 1) {
                    _showBars(header: true, menu: true);
                  } else if (metrics.extentAfter <= 2) {
                    _showBars(header: false, menu: true);
                  }
                }
                return false;
              },
              child: NotificationListener<ScrollNotification>(
                onNotification: _onScroll,
                child: expandedPhone ? page : ContentFrame(child: page),
              ),
            ),
          ),
        ],
      ),
    );

    return Scaffold(
      body: SafeArea(
        left: false,
        right: false,
        child: Column(
          children: [
            _SlidingBar(
              visible: _headerVisible,
              alignment: Alignment.bottomCenter,
              child: header,
            ),
            Expanded(child: content),
            if (!useRail)
              _SlidingBar(
                visible: _menuVisible,
                alignment: Alignment.topCenter,
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: Color(0xFFE7E2D7))),
                  ),
                  child: NavigationBar(
                    height: size.width < 600
                        ? (menuLabelSize > 15 ? 48 + menuLabelSize * 2 : 68)
                        : null,
                    labelBehavior: fitsAllLabels
                        ? NavigationDestinationLabelBehavior.alwaysShow
                        : NavigationDestinationLabelBehavior.onlyShowSelected,
                    selectedIndex: selected,
                    onDestinationSelected: _select,
                    destinations: [
                      for (final destination in _destinations)
                        NavigationDestination(
                          icon: destination.icon,
                          label: AppCopy.text(context, destination.label),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SlidingBar extends StatelessWidget {
  const _SlidingBar({
    required this.visible,
    required this.alignment,
    required this.child,
  });

  final bool visible;
  final Alignment alignment;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: visible ? 1.0 : 0.0),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 240),
    curve: Curves.easeInOutCubic,
    child: child,
    builder: (context, fraction, child) {
      if (fraction == 0) return const SizedBox.shrink();
      return ClipRect(
        child: Align(
          alignment: alignment,
          heightFactor: fraction,
          child: IgnorePointer(
            ignoring: !visible,
            child: ExcludeFocus(
              excluding: !visible,
              child: ExcludeSemantics(excluding: !visible, child: child),
            ),
          ),
        ),
      );
    },
  );
}
