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

enum _ProfileAction { block, report }

class ProfileSafetyMenu extends StatelessWidget {
  const ProfileSafetyMenu({
    super.key,
    required this.api,
    required this.memberId,
    required this.userName,
  });

  final ApiPrayerTopicRepository api;
  final String memberId, userName;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return PopupMenuButton<_ProfileAction>(
      tooltip: AppCopy.text(context, '프로필 옵션'),
      icon: const Icon(Icons.more_horiz, size: 26),
      position: PopupMenuPosition.under,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      color: colors.surfaceContainerHigh,
      elevation: 6,
      constraints: const BoxConstraints(minWidth: 196, maxWidth: 280),
      itemBuilder: (_) => [
        const PopupMenuItem(
          value: _ProfileAction.block,
          child: Row(
            children: [
              Icon(Icons.block_outlined, size: 22),
              SizedBox(width: 14),
              Flexible(child: UiText('사용자 차단')),
            ],
          ),
        ),
        PopupMenuItem(
          value: _ProfileAction.report,
          child: Row(
            children: [
              Icon(
                Icons.report_gmailerrorred_outlined,
                color: colors.error,
                size: 24,
              ),
              const SizedBox(width: 12),
              Flexible(
                child: UiText('사용자 신고', style: TextStyle(color: colors.error)),
              ),
            ],
          ),
        ),
      ],
      onSelected: (action) async {
        if (action == _ProfileAction.block) {
          final done = await confirmSafety(
            context,
            api,
            SafetyAction.block,
            memberId,
          );
          if (done && context.mounted) Navigator.of(context).maybePop();
          return;
        }
        final reason = await showModalBottomSheet<String>(
          context: context,
          useSafeArea: true,
          showDragHandle: true,
          isScrollControlled: true,
          builder: (_) => _ReportSheet(userName: userName),
        );
        if (reason == null || !context.mounted) return;
        try {
          await api.reportMember(memberId, reason);
          if (context.mounted) {
            ScaffoldMessenger.of(context)
                .showSnackBar(const SnackBar(content: UiText('신고가 접수됐어요.')));
          }
        } on Object {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: UiText('처리하지 못했어요. 다시 시도해 주세요.')),
            );
          }
        }
      },
    );
  }
}

class _ReportSheet extends StatefulWidget {
  const _ReportSheet({required this.userName});
  final String userName;

  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  static const reasons = {
    'SPAM': '스팸 또는 광고',
    'HARASSMENT': '괴롭힘 또는 혐오 표현',
    'IMPERSONATION': '다른 사람 사칭',
    'INAPPROPRIATE': '부적절한 콘텐츠',
    'OTHER': '기타',
  };
  String? selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: UiText(
                    '사용자 신고',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: AppCopy.text(context, '닫기'),
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            Text(
              '@${widget.userName}',
              style: theme.textTheme.titleMedium?.copyWith(
                color: colors.primary,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 12),
            const UiText('신고 사유를 선택해 주세요.'),
            const SizedBox(height: 8),
            RadioGroup<String>(
              groupValue: selected,
              onChanged: (value) => setState(() => selected = value),
              child: Column(
                children: [
                  for (final reason in reasons.entries)
                    RadioListTile<String>(
                      value: reason.key,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      selected: selected == reason.key,
                      selectedTileColor: colors.secondaryContainer,
                      controlAffinity: ListTileControlAffinity.trailing,
                      title: UiText(reason.value),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            UiText(
              '신고한 사람의 정보는 상대방에게 공개되지 않아요.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: selected == null
                  ? null
                  : () => Navigator.pop(context, selected),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 48),
                backgroundColor: colors.error,
                foregroundColor: colors.onError,
              ),
              child: const UiText('신고 보내기'),
            ),
          ],
        ),
      ),
    );
  }
}
