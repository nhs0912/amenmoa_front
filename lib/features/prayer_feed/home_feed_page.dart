import 'dart:async';

import 'package:flutter/material.dart';

import '../../shared/widgets/content_frame.dart';
import '../experience/experience.dart';
import '../prayer_topics/data/prayer_topic_repository.dart';
import 'prayer_feed.dart';
import 'topic_composer_page.dart';

class HomeFeedPage extends StatefulWidget {
  const HomeFeedPage({
    super.key,
    required this.store,
    required this.repository,
    this.nickname,
    required this.onOpenConnections,
  });

  final PrayerStore store;
  final PrayerFeedRepository? repository;
  final String? nickname;
  final VoidCallback onOpenConnections;

  @override
  State<HomeFeedPage> createState() => _HomeFeedPageState();
}

class _HomeFeedPageState extends State<HomeFeedPage>
    with WidgetsBindingObserver {
  FeedSource _source = FeedSource.all;
  List<FeedTopic> _topics = [];
  String? _nextBefore;
  String? _error;
  bool _loading = false;
  int _loadGeneration = 0;
  late final Timer _clock;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _clock = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
    unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clock.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_load());
  }

  Future<void> _load({bool more = false}) async {
    final repository = widget.repository;
    if (repository == null) {
      if (mounted) setState(() {});
      return;
    }
    final generation = ++_loadGeneration;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await repository.loadFeed(
        _source,
        before: more ? _nextBefore : null,
      );
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _topics = more ? [..._topics, ...result.items] : result.items;
        _nextBefore = result.nextBefore;
      });
    } on Object catch (error) {
      if (!mounted || generation != _loadGeneration) return;
      setState(
        () => _error = error is PrayerTopicFailure
            ? error.message
            : '기도 피드를 불러오지 못했어요.',
      );
    } finally {
      if (mounted && generation == _loadGeneration) {
        setState(() => _loading = false);
      }
    }
  }

  void _select(FeedSource source) {
    if (source == _source) return;
    setState(() {
      _source = source;
      _topics = [];
      _nextBefore = null;
    });
    unawaited(_load());
  }

  Future<void> _compose() async {
    final posted = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => TopicComposerPage(repository: widget.repository!),
      ),
    );
    if (!mounted || posted != true) return;
    if (_source == FeedSource.all) {
      await _load();
    } else {
      _select(FeedSource.all);
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final gutter = pageGutter(constraints.maxWidth);
      final topics = _topics;
      final hasFeed = widget.repository != null;
      return RefreshIndicator(
        onRefresh: _load,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(gutter, 16, gutter, 12),
              sliver: SliverList.list(
                children: [
                  _PrayerSummary(
                    store: widget.store,
                    nickname: widget.nickname,
                  ),
                  if (widget.store.error case final message?)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(message),
                    ),
                  const SizedBox(height: 24),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '기도 피드',
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: forest,
                            ),
                      ),
                      if (hasFeed)
                        FilledButton.tonalIcon(
                          onPressed: _compose,
                          icon: const Icon(Icons.edit_outlined),
                          label: const Text('기도제목 쓰기'),
                        ),
                    ],
                  ),
                  if (hasFeed) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final (source, label) in [
                          (FeedSource.all, '전체'),
                          (FeedSource.following, '팔로잉'),
                          (FeedSource.groups, '모임'),
                          (FeedSource.mine, '나의 글'),
                        ])
                          ChoiceChip(
                            label: Text(label),
                            selected: _source == source,
                            onSelected: (_) => _select(source),
                          ),
                        IconButton(
                          tooltip: '피드 새로고침',
                          onPressed: _loading ? null : _load,
                          icon: const Icon(Icons.refresh),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 8),
                  if (_loading && topics.isEmpty)
                    const LinearProgressIndicator(),
                  if (!hasFeed)
                    const Paper(child: Text('로그인하면 나와 친구, 모임의 기도제목을 볼 수 있어요.'))
                  else if (!_loading && topics.isEmpty && _error == null)
                    Paper(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          heading('아직 기도제목이 없어요'),
                          const SizedBox(height: 6),
                          note(
                            _source == FeedSource.mine
                                ? '첫 기도제목을 기록해 보세요.'
                                : '친구를 팔로우하거나 모임에 가입하면 공유한 기도제목이 여기에 모여요.',
                          ),
                          if (_source != FeedSource.mine)
                            TextButton(
                              onPressed: widget.onOpenConnections,
                              child: const Text('친구와 모임'),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: gutter),
              sliver: SliverList.builder(
                itemCount: topics.length,
                itemBuilder: (context, index) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _TopicCard(topic: topics[index], store: widget.store),
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 24),
              sliver: SliverList.list(
                children: [
                  if (_error case final message?) ...[
                    Text(
                      message,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                    TextButton(onPressed: _load, child: const Text('다시 불러오기')),
                  ] else if (_nextBefore != null)
                    OutlinedButton(
                      onPressed: _loading ? null : () => _load(more: true),
                      child: Text(_loading ? '불러오는 중' : '이전 기도제목 더 보기'),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _PrayerSummary extends StatelessWidget {
  const _PrayerSummary({required this.store, this.nickname});
  final PrayerStore store;
  final String? nickname;

  @override
  Widget build(BuildContext context) {
    final seconds = store.todaySeconds;
    final goal = store.dailyPrayerGoalMinutes;
    final progress = goal > 0 ? seconds / (goal * 60) : 0.0;
    return Paper(
      color: sage,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                '오늘 내가 모은 기도',
                style: TextStyle(color: forest, fontWeight: FontWeight.w700),
              ),
              if (nickname case final name?) note('$name님'),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            durationLabel(seconds),
            style: Theme.of(context).textTheme.headlineMedium
                ?.copyWith(color: forest, fontWeight: FontWeight.w800),
          ),
          if (goal > 0) ...[
            const SizedBox(height: 12),
            LinearProgressIndicator(
              value: progress.clamp(0.0, 1.0),
              minHeight: 8,
              borderRadius: BorderRadius.circular(8),
              semanticsLabel: '하루 기도 목표',
              semanticsValue: '${(progress * 100).floor()}%',
            ),
            const SizedBox(height: 6),
            note('목표 $goal분 · ${(progress * 100).floor()}%'),
          ],
          const SizedBox(height: 6),
          TextButton.icon(
            onPressed: () => openPage(context, SetupPage(store: store)),
            icon: const Icon(Icons.play_circle_outline),
            label: const Text('기도 시작'),
          ),
        ],
      ),
    );
  }
}

class _TopicCard extends StatelessWidget {
  const _TopicCard({required this.topic, required this.store});
  final FeedTopic topic;
  final PrayerStore store;

  @override
  Widget build(BuildContext context) {
    final date = store.prayerDate(topic.createdAt);
    final label =
        topic.groupName ?? (topic.mine ? topic.visibility.label : '팔로잉');
    return Paper(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                backgroundColor: sage,
                foregroundColor: forest,
                child: Icon(
                  topic.groupName == null
                      ? Icons.person_outline
                      : Icons.groups_outlined,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      topic.mine ? '${topic.author} · 나' : topic.author,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    note('$label · ${date.year}.${date.month}.${date.day}'),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          heading(topic.title),
          if (topic.body.isNotEmpty) ...[
            const SizedBox(height: 6),
            SelectableText(topic.body, style: const TextStyle(height: 1.6)),
          ],
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: () => openPage(
              context,
              TimerPage(
                store: store,
                title: topic.title,
                kind: topic.groupName == null ? '개인 기도' : '모임 기도',
              ),
            ),
            icon: const Icon(Icons.volunteer_activism_outlined),
            label: const Text('이 제목으로 기도하기'),
          ),
        ],
      ),
    );
  }
}
