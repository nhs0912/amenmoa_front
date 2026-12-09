import 'dart:async';

import 'package:flutter/material.dart';

import '../features/auth/presentation/brand_logo.dart';
import '../features/experience/experience.dart';
import '../features/prayer_feed/feed_connections_page.dart';
import '../features/prayer_feed/home_feed_page.dart';
import '../features/prayer_feed/prayer_feed.dart';
import '../features/prayer_feed/topic_composer_page.dart';
import '../shared/widgets/content_frame.dart';

class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    this.onExitToLogin,
    this.userId,
    this.recordRepository,
    this.feedRepository,
    this.accountEmail,
    this.accountNickname,
    this.onEditNickname,
    this.onEditSpringPassword,
    this.signingOut = false,
  });
  final Future<void> Function()? onExitToLogin;
  final String? userId;
  final PrayerRecordRepository? recordRepository;
  final PrayerFeedRepository? feedRepository;
  final String? accountEmail;
  final String? accountNickname;
  final VoidCallback? onEditNickname;
  final VoidCallback? onEditSpringPassword;
  final bool signingOut;
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  static const _destinations = [
    NavigationDestination(icon: Icon(Icons.home_outlined), label: '홈'),
    NavigationDestination(icon: Icon(Icons.groups_outlined), label: '모임'),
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
  @override
  void initState() {
    super.initState();
    store = PrayerStore(
      userId: widget.userId,
      recordRepository: widget.recordRepository,
    );
    unawaited(store.load());
  }

  @override
  void dispose() {
    store.dispose();
    super.dispose();
  }

  void _select(int value) {
    setState(() => selected = value);
    if (value == 3) unawaited(store.refreshRecords());
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(
          MediaQuery.textScalerOf(context).scale(1) * store.textScale,
        ),
      ),
      child: Builder(builder: _buildScaffold),
    ),
  );

  Widget _buildScaffold(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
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
        store: store,
        repository: widget.feedRepository,
        nickname: widget.accountNickname,
        onOpenConnections: () => _select(1),
      ),
      1 =>
        widget.feedRepository == null
            ? GroupsScreen(store: store)
            : FeedConnectionsPage(
                repository: widget.feedRepository!,
                store: store,
              ),
      2 => PrayerScreen(
        store: store,
        onShareTopic: widget.feedRepository == null
            ? null
            : () async {
                final posted = await Navigator.of(context).push<bool>(
                  MaterialPageRoute(
                    builder: (_) =>
                        TopicComposerPage(repository: widget.feedRepository!),
                  ),
                );
                if (mounted && posted == true) _select(0);
              },
      ),
      3 => RecordsScreen(store: store),
      _ => ProfileScreen(
        store: store,
        onExitToLogin: widget.onExitToLogin,
        accountEmail: widget.accountEmail,
        nickname: widget.accountNickname,
        onEditNickname: widget.onEditNickname,
        onEditSpringPassword: widget.onEditSpringPassword,
        authenticated: widget.userId != null,
        signingOut: widget.signingOut,
      ),
    };

    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            BrandLogo(size: 28),
            SizedBox(width: 10),
            Flexible(
              child: Text(
                '아멘모아',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: '알림',
            onPressed: () => openPage(context, const NotificationsPage()),
            icon: const Icon(Icons.notifications_none),
          ),
        ],
      ),
      body: SafeArea(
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
                      label: Text(destination.label),
                    ),
                ],
              )
            else
              const SizedBox.shrink(),
            Expanded(child: expandedPhone ? page : ContentFrame(child: page)),
          ],
        ),
      ),
      bottomNavigationBar: useRail
          ? null
          : NavigationBar(
              height: size.width < 600 ? 68 : null,
              selectedIndex: selected,
              onDestinationSelected: _select,
              destinations: _destinations,
            ),
    );
  }
}
