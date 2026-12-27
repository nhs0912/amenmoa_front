import 'package:material_ui/material_ui.dart';

import '../../../app/localization/app_language.dart';
import '../../prayer_topics/data/prayer_topic_repository.dart';

class DevicePage extends StatefulWidget {
  const DevicePage({
    super.key,
    this.reviewId,
    required this.api,
    required this.onExit,
    required this.onAll,
  });
  final String? reviewId;
  final ApiPrayerTopicRepository api;
  final Future<void> Function() onExit, onAll;
  @override
  State<DevicePage> createState() => _DevicePageState();
}

class _DevicePageState extends State<DevicePage> {
  late Future<List<Map<String, dynamic>>> data = widget.api.devices();
  bool busy = false;

  @override
  void initState() {
    super.initState();
    final id = widget.reviewId;
    if (id == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      try {
        final rows = await data;
        if (!mounted) return;
        for (final row in rows) {
          if (row['id'] == id &&
              row['revoked'] == null &&
              row['current'] != true) {
            await remove(row);
            return;
          }
        }
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: UiText('종료할 수 있는 로그인 기록이 없어요.')),
        );
      } on Exception {
        // The existing FutureBuilder displays the retry control.
      }
    });
  }

  Future<void> reload() async {
    setState(() => data = widget.api.devices());
    try {
      await data;
    } on Exception {
      return;
    }
  }

  String stamp(dynamic ms) =>
      DateTime.fromMillisecondsSinceEpoch(ms as int)
          .toString()
          .substring(0, 16);
  Future<void> remove(Map<String, dynamic>? row) async {
    if (busy) return;
    final label = row == null ? '전체 로그아웃' : '기기 삭제';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: UiText(label),
        content: row == null
            ? const UiText('현재 기기를 포함해 모든 기기에서 로그아웃할까요?')
            : Text(
                "${row['device']} · ${stamp(row['registered'])}\n${AppCopy.text(c, '이 기기에서 로그아웃할까요?')}",
              ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const UiText('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: UiText(label),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => busy = true);
    try {
      if (row == null) {
        await widget.onAll();
      } else if (row['current'] == true) {
        await widget.onExit();
      } else {
        await widget.api.revokeDevice(row['id'] as String);
        if (mounted) await reload();
      }
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: UiText('로그아웃하지 못했어요. 다시 시도해 주세요.')),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: Scaffold(
      appBar: AppBar(
        title: const UiText('로그인 기기 및 이력'),
        bottom: const TabBar(
          tabs: [
            Tab(child: UiText('로그인 기기')),
            Tab(child: UiText('로그인 이력')),
          ],
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Column(
              children: [
                Expanded(
                  child: FutureBuilder<List<Map<String, dynamic>>>(
                    future: data,
                    builder: (context, state) {
                      if (state.hasError) {
                        return Center(
                          child: TextButton(
                            onPressed: reload,
                            child: const UiText('다시 시도'),
                          ),
                        );
                      }
                      if (!state.hasData) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      return TabBarView(
                        children: [
                          for (final history in [false, true])
                            RefreshIndicator(
                              onRefresh: reload,
                              child: ListView(
                                physics: const AlwaysScrollableScrollPhysics(),
                                padding: const EdgeInsets.all(16),
                                children: [
                                  UiText(
                                    history
                                        ? '최근 100건의 첫 접속 기록입니다.'
                                        : '앱과 브라우저별로 표시됩니다. 시간은 마지막 접속 기준입니다.',
                                  ),
                                  for (final row in state.data!)
                                    if (history || row['revoked'] == null)
                                      Card(
                                        child: ListTile(
                                          leading: Icon(
                                            row['current'] == true
                                                ? Icons.verified_user_outlined
                                                : Icons.devices,
                                          ),
                                          title: Text(row['device'] as String),
                                          subtitle: Text(
                                            [
                                              if (row['current'] == true)
                                                AppCopy.text(context, '현재 기기'),
                                              stamp(
                                                row[history
                                                    ? 'registered'
                                                    : 'lastSeen'],
                                              ),
                                              if (row['revoked'] != null)
                                                "${AppCopy.text(context, '로그아웃')} · ${stamp(row['revoked'])}",
                                            ].join('\n'),
                                          ),
                                          trailing: history
                                              ? null
                                              : IconButton(
                                                  tooltip: AppCopy.text(
                                                    context,
                                                    '기기 삭제',
                                                  ),
                                                  onPressed: busy
                                                      ? null
                                                      : () => remove(row),
                                                  icon: const Icon(
                                                    Icons.logout,
                                                  ),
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
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: busy ? null : () => remove(null),
                      icon: const Icon(Icons.logout),
                      label: const UiText('전체 로그아웃'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
