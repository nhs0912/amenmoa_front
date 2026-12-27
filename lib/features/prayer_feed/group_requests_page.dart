import 'package:material_ui/material_ui.dart';

import '../../app/localization/app_language.dart';
import '../experience/experience.dart';
import 'prayer_feed.dart';

class GroupRequestsPage extends StatefulWidget {
  const GroupRequestsPage({
    super.key,
    required this.repository,
    required this.received,
  });
  final PrayerFeedRepository repository;
  final bool received;

  @override
  State<GroupRequestsPage> createState() => _GroupRequestsPageState();
}

class _GroupRequestsPageState extends State<GroupRequestsPage> {
  late bool received = widget.received;
  late Future<List<GroupRequest>> entries = _fetch();
  bool busy = false;

  Future<List<GroupRequest>> _fetch() =>
      widget.repository.loadGroupRequests(received: received);

  void _reload() {
    final next = _fetch();
    setState(() {
      entries = next;
    });
  }

  Future<void> _decide(GroupRequest request, bool approve) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await widget.repository.decideGroupRequest(request, approve);
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: UiText('요청을 처리하지 못했어요.')));
      }
    } finally {
      if (mounted) {
        busy = false;
        _reload();
      }
    }
  }

  Widget _entry(GroupRequest request) {
    final colors = Theme.of(context).colorScheme;
    final (label, icon, color) = switch (request.status) {
      'APPROVED' => ('가입 승인', Icons.check_circle_outline, colors.primary),
      'REJECTED' => ('가입 거절', Icons.cancel_outlined, colors.error),
      'REMOVED' => ('모임에서 내보냄', Icons.person_remove_outlined, colors.error),
      'LEFT' => ('모임 나감', Icons.logout, colors.onSurfaceVariant),
      _ => ('승인 대기 중', Icons.schedule, colors.onSurfaceVariant),
    };
    final local = MaterialLocalizations.of(context);
    return Paper(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            request.groupName,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (received && request.nickname != null)
            Text('@${request.nickname}'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, color: color, size: 18),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      AppCopy.text(context, label),
                      style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              Text(
                '${local.formatShortDate(request.updatedAt)} · ${local.formatTimeOfDay(TimeOfDay.fromDateTime(request.updatedAt))}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          if (received && request.status == 'PENDING') ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              children: [
                FilledButton(
                  onPressed: busy ? null : () => _decide(request, true),
                  child: const UiText('승인'),
                ),
                OutlinedButton(
                  onPressed: busy ? null : () => _decide(request, false),
                  child: const UiText('거절'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => DetailScaffold(
    title: '모임 가입 요청',
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  children: [
                    for (final incoming in [true, false])
                      ChoiceChip(
                        label: UiText(incoming ? '받은 요청' : '내 신청 내역'),
                        selected: incoming == received,
                        onSelected: busy
                            ? null
                            : (_) {
                                received = incoming;
                                _reload();
                              },
                      ),
                  ],
                ),
              ),
              IconButton(
                onPressed: busy ? null : _reload,
                tooltip: AppCopy.text(context, '다시 불러오기'),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
        ),
        Expanded(
          child: FutureBuilder<List<GroupRequest>>(
            future: entries,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return Center(
                  child: TextButton(
                    onPressed: _reload,
                    child: const UiText('다시 불러오기'),
                  ),
                );
              }
              final rows = snapshot.requireData;
              if (rows.isEmpty) {
                return Center(
                  child: UiText(received ? '받은 가입 요청이 없어요.' : '신청한 모임이 없어요.'),
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: rows.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (_, index) => _entry(rows[index]),
              );
            },
          ),
        ),
      ],
    ),
  );
}
