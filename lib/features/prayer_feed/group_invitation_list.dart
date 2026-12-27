import 'package:material_ui/material_ui.dart';

import '../../app/localization/app_language.dart';
import '../experience/experience.dart';
import '../prayer_topics/data/prayer_topic_repository.dart';
import 'prayer_feed.dart';

class GroupInvitationList extends StatefulWidget {
  const GroupInvitationList({
    super.key,
    required this.repository,
    this.onChanged,
    this.groupId,
  });

  final PrayerFeedRepository repository;
  final VoidCallback? onChanged;
  final String? groupId;

  @override
  State<GroupInvitationList> createState() => _GroupInvitationListState();
}

class _GroupInvitationListState extends State<GroupInvitationList> {
  late Future<List<GroupInvitation>> _invitations = _loadInvitations();

  Future<List<GroupInvitation>> _loadInvitations() {
    final repository = widget.repository;
    final groupId = widget.groupId;
    return groupId != null && repository is ApiPrayerTopicRepository
        ? repository.loadInvitationsForGroup(groupId)
        : repository.loadInvitations();
  }

  final _pending = <String>{};

  void _reload() {
    final next = _loadInvitations();
    setState(() {
      _invitations = next;
    });
  }

  Future<void> _decide(GroupInvitation invite, bool accept) async {
    setState(() => _pending.add(invite.id));
    try {
      await widget.repository.decideInvitation(invite.id, accept);
      if (!mounted) return;
      _reload();
      if (accept) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: UiText('가입을 요청했어요. 모임장이 승인하면 참여할 수 있어요.')),
        );
      }
      widget.onChanged?.call();
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: UiErrorText(
              error is PrayerTopicFailure ? error.message : '초대에 응답하지 못했어요.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _pending.remove(invite.id));
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<GroupInvitation>>(
    future: _invitations,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return TextButton(
          onPressed: _reload,
          child: const UiText('초대 다시 불러오기'),
        );
      }
      final invites = snapshot.data;
      if (invites == null) return const LinearProgressIndicator();
      if (invites.isEmpty) {
        return uiNote(
          widget.groupId == null
              ? '받은 모임 초대가 없어요.'
              : '이미 응답했거나 더 이상 사용할 수 없는 초대예요.',
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final invite in invites)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Paper(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    heading(invite.name),
                    UiText(
                      '@{name}님이 모임에 초대했어요.',
                      values: {'name': invite.inviter},
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        FilledButton.tonal(
                          onPressed: _pending.contains(invite.id)
                              ? null
                              : () => _decide(invite, true),
                          child: const UiText('가입 요청'),
                        ),
                        TextButton(
                          onPressed: _pending.contains(invite.id)
                              ? null
                              : () => _decide(invite, false),
                          child: const UiText('거절'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );
}
