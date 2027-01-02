import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../app/localization/app_language.dart';

import 'prayer_feed.dart';

Future<bool> confirmUnfollow(BuildContext context, String name) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: const UiText('팔로우 취소'),
        content: UiText('{name}님의 팔로우를 취소할까요?', values: {'name': name}),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const UiText('닫기'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const UiText('팔로우 취소'),
          ),
        ],
      ),
    ) ==
    true;

class FeedFollowButton extends StatelessWidget {
  const FeedFollowButton({
    super.key,
    this.compact = false,
    required this.following,
    required this.onPressed,
  });

  final bool compact;
  final bool following;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    if (compact) {
      final colors = Theme.of(context).colorScheme;
      return TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: following ? colors.onSurfaceVariant : colors.primary,
          minimumSize: const Size(48, 30),
          visualDensity: VisualDensity.standard,
          tapTargetSize: MaterialTapTargetSize.padded,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          textStyle: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        child: UiText(following ? '팔로우 취소' : '팔로우'),
      );
    }
    const forest = Color(0xFF163F34);
    return TextButton.icon(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: following ? forest : Colors.white,
        backgroundColor: following ? const Color(0xFFE7EFE3) : forest,
        side: following ? const BorderSide(color: Color(0xFFCFDDC9)) : null,
        minimumSize: const Size(0, 36),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
      icon: Icon(
        following ? Icons.person_outline : Icons.person_add_alt_1,
        size: 16,
      ),
      label: UiText(following ? '팔로우 취소' : '팔로우'),
    );
  }
}

class FeedConnectionButton extends StatelessWidget {
  const FeedConnectionButton({
    super.key,
    required this.list,
    required this.count,
    required this.onPressed,
  });

  final ConnectionList list;
  final int count;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final followers = list == ConnectionList.followers;
    return TextButton.icon(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        backgroundColor: followers
            ? colors.primaryContainer
            : colors.secondaryContainer,
        foregroundColor: followers
            ? colors.onPrimaryContainer
            : colors.onSecondaryContainer,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      icon: Icon(
        followers ? Icons.people_outline : Icons.person_add_alt_outlined,
        size: 18,
      ),
      label: UiText(
        followers ? '팔로워 {count}' : '팔로잉 {count}',
        values: {'count': count},
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
    );
  }
}

String relativeFeedTime(DateTime postedAt, DateTime now) {
  final age = now.difference(postedAt);
  if (age.inMinutes < 1) return '방금 전';
  if (age.inHours < 1) return '${age.inMinutes}분 전';
  if (age.inDays < 1) return '${age.inHours}시간 전';
  if (age.inDays < 7) return '${age.inDays}일 전';
  if (age.inDays < 30) return '${age.inDays ~/ 7}주 전';
  if (age.inDays < 60) return '한 달 전';
  if (age.inDays < 365) return '${age.inDays ~/ 30}개월 전';
  return '${age.inDays ~/ 365}년 전';
}

String _englishRelativeTime(DateTime date, DateTime now) {
  final age = now.difference(date);
  if (age.inMinutes < 1) return 'Just now';
  if (age.inHours < 1) return '${age.inMinutes}m ago';
  if (age.inDays < 1) return '${age.inHours}h ago';
  if (age.inDays < 7) return '${age.inDays}d ago';
  if (age.inDays < 30) return '${age.inDays ~/ 7}w ago';
  if (age.inDays < 365) return '${age.inDays ~/ 30}mo ago';
  return '${age.inDays ~/ 365}y ago';
}

String _japaneseRelativeTime(DateTime date, DateTime now) {
  final age = now.difference(date);
  if (age.inMinutes < 1) return 'たった今';
  if (age.inHours < 1) return '${age.inMinutes}分前';
  if (age.inDays < 1) return '${age.inHours}時間前';
  if (age.inDays < 7) return '${age.inDays}日前';
  if (age.inDays < 30) return '${age.inDays ~/ 7}週間前';
  if (age.inDays < 365) return '${age.inDays ~/ 30}か月前';
  return '${age.inDays ~/ 365}年前';
}

String localizedFeedTime(BuildContext context, DateTime date) {
  final now = DateTime.now();
  return switch (AppCopy.languageOf(context)) {
    'en' => _englishRelativeTime(date, now),
    'ja' => _japaneseRelativeTime(date, now),
    _ => relativeFeedTime(date, now),
  };
}

class FeedTimestamp extends StatefulWidget {
  const FeedTimestamp(this.date, {super.key});
  final DateTime date;

  @override
  State<FeedTimestamp> createState() => _FeedTimestampState();
}

class _FeedTimestampState extends State<FeedTimestamp> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final date = widget.date.toLocal();
    final minutes = date.minute.toString().padLeft(2, '0');
    final hours = date.hour.toString().padLeft(2, '0');
    return TextButton(
      onPressed: () => setState(() => _expanded = !_expanded),
      style: TextButton.styleFrom(
        alignment: Alignment.centerLeft,
        minimumSize: const Size(0, 28),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        foregroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
        textStyle: Theme.of(context).textTheme.labelMedium
            ?.copyWith(fontSize: 12.5, fontWeight: FontWeight.w500),
      ),
      child: Text(
        _expanded
            ? (!AppCopy.isKorean(context)
                  ? '${MaterialLocalizations.of(context).formatMediumDate(date)} $hours:$minutes'
                  : '${date.year}년 ${date.month}월 ${date.day}일 $hours:$minutes')
            : localizedFeedTime(context, date),
      ),
    );
  }
}

class FeedAvatar extends StatelessWidget {
  const FeedAvatar({
    super.key,
    required this.repository,
    required this.memberId,
    required this.version,
    this.onTap,
    this.size = 36,
  });

  final PrayerFeedRepository repository;
  final String? memberId, version;
  final VoidCallback? onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final fallback = ColoredBox(
      color: colors.secondaryContainer,
      child: Icon(
        Icons.person_outline,
        color: colors.onSecondaryContainer,
        size: size * .52,
      ),
    );
    final id = memberId;
    final revision = version;
    final photo = id == null || revision == null
        ? fallback
        : FutureBuilder<Uint8List>(
            future: repository.loadMemberAvatar(
              id,
              revision,
              size: size >= 56 ? AvatarSize.profile : AvatarSize.small,
            ),
            builder: (context, snapshot) =>
                snapshot.connectionState == ConnectionState.done &&
                    snapshot.hasData
                ? Image.memory(
                    snapshot.data!,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => fallback,
                  )
                : fallback,
          );
    final avatar = Material(
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: photo,
      ),
    );
    return SizedBox.square(
      dimension: size,
      child: size < 36 || onTap == null
          ? avatar
          : DecoratedBox(
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topRight,
                  end: Alignment.bottomLeft,
                  colors: [
                    Color(0xFFF3B89D),
                    Color(0xFFD8DDAA),
                    Color(0xFF448671),
                  ],
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(1.6),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: colors.surfaceContainerLowest,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(1.6),
                    child: avatar,
                  ),
                ),
              ),
            ),
    );
  }
}

class FeedTag extends StatelessWidget {
  const FeedTag(this.repository, this.topic, this.tag, {super.key});
  final PrayerFeedRepository repository;
  final FeedTopic topic;
  final String tag;
  @override
  Widget build(BuildContext context) {
    final member = topic.tagMembers[tag];
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(32),
        color: colors.secondaryContainer.withValues(alpha: .55),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(member == null ? 10 : 4, 4, 10, 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (member != null) ...[
              FeedAvatar(
                repository: repository,
                memberId: member.id,
                version: member.version,
                size: 22,
              ),
              const SizedBox(width: 5),
            ],
            Flexible(
              child: Text(
                feedTagLabel(tag),
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.onSecondaryContainer,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
