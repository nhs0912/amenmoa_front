import 'package:material_ui/material_ui.dart';

import '../../app/localization/app_language.dart';
import '../prayer_topics/data/prayer_topic_repository.dart';

final safetyRevision = ValueNotifier(0);

enum SafetyAction {
  block('blocks', '사용자 차단', '서로의 글과 프로필이 숨겨지고 팔로우가 해제돼요. 설정에서 차단을 해제할 수 있어요.'),
  hide('hidden', '기도문 숨기기', '내 피드에서만 숨겨요. 설정에서 다시 표시할 수 있어요.'),
  report('reports', '기도문 신고', '이 기도문을 신고할까요? 같은 계정의 신고는 한 번만 반영돼요.');

  const SafetyAction(this.path, this.label, this.message);
  final String path, label, message;
}

Future<bool> confirmSafety(
  BuildContext context,
  ApiPrayerTopicRepository api,
  SafetyAction action,
  String id,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: UiText(action.label),
      content: UiText(action.message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const UiText('취소'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: UiText(action.label),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return false;
  try {
    await api.setSafety(action.path, id);
    safetyRevision.value++;
    if (context.mounted && action == SafetyAction.report) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: UiText('신고가 접수됐어요.')));
    }
    return true;
  } on Object {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: UiText('처리하지 못했어요. 다시 시도해 주세요.')));
    }
    return false;
  }
}

class MemberSafetyPage extends StatefulWidget {
  const MemberSafetyPage({super.key, required this.api});
  final ApiPrayerTopicRepository api;
  @override
  State<MemberSafetyPage> createState() => _MemberSafetyPageState();
}

class _MemberSafetyPageState extends State<MemberSafetyPage> {
  late Future<Map<String, dynamic>> data = widget.api.safetyList();
  bool busy = false;
  void reload() => setState(() => data = widget.api.safetyList());
  Future<void> restore(bool blocked, String id) async {
    setState(() => busy = true);
    try {
      await widget.api.setSafety(
        blocked ? 'blocks' : 'hidden',
        id,
        remove: true,
      );
      safetyRevision.value++;
      if (mounted) reload();
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: UiText('처리하지 못했어요. 다시 시도해 주세요.')),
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
        title: const UiText('차단 및 숨기기'),
        bottom: const TabBar(
          tabs: [
            Tab(child: UiText('차단한 사용자')),
            Tab(child: UiText('숨긴 기도문')),
          ],
        ),
      ),
      body: FutureBuilder<Map<String, dynamic>>(
        future: data,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: TextButton(
                onPressed: reload,
                child: const UiText('다시 시도'),
              ),
            );
          }
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          Widget list(bool blocked) {
            final rows =
                (snapshot.data![blocked ? 'blocked' : 'hidden'] as List)
                    .cast<Map<String, dynamic>>();
            if (rows.isEmpty) {
              return Center(
                child: UiText(blocked ? '차단한 사용자가 없어요.' : '숨긴 기도문이 없어요.'),
              );
            }
            return ListView.builder(
              itemCount: rows.length,
              itemBuilder: (context, index) {
                final row = rows[index];
                return ListTile(
                  leading: Icon(
                    blocked
                        ? Icons.person_outline
                        : Icons.visibility_off_outlined,
                  ),
                  title: Text(
                    row['label'] as String? ?? '—',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: TextButton(
                    onPressed: busy
                        ? null
                        : () => restore(blocked, row['id'] as String),
                    child: UiText(blocked ? '차단 해제' : '다시 표시'),
                  ),
                );
              },
            );
          }

          return TabBarView(children: [list(true), list(false)]);
        },
      ),
    ),
  );
}
