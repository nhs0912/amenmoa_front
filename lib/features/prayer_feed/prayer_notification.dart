enum PrayerNotificationKind {
  groupInvite('GROUP_INVITE', '새 모임 초대'),
  comment('COMMENT', '내 기도제목에 새 댓글'),
  reply('REPLY', '내 댓글에 새 답글'),
  roomStart('ROOM_START', '기도방 시작'),
  mention('MENTION', '기도제목에 나를 태그했어요'),
  mentionDigest('MENTION_DIGEST', '어제 나를 위한 기도');

  const PrayerNotificationKind(this.code, this.label);
  final String code, label;

  static PrayerNotificationKind? fromCode(Object? code) =>
      values.where((kind) => kind.code == code).firstOrNull;
}

class PrayerNotification {
  PrayerNotification.fromJson(Map<String, dynamic> json, {required this.kind})
    : id = json['id'] as String,
      targetId = json['targetId'] as String,
      title = json['title'] as String,
      createdAt = DateTime.parse(json['createdAt'] as String),
      read = json['read'] as bool;

  PrayerNotification._read(PrayerNotification source)
    : id = source.id,
      targetId = source.targetId,
      title = source.title,
      createdAt = source.createdAt,
      kind = source.kind,
      read = true;

  final String id, targetId, title;
  final DateTime createdAt;
  final PrayerNotificationKind kind;
  final bool read;
  PrayerNotification markRead() => read ? this : PrayerNotification._read(this);
}

typedef PrayerNotificationPage = ({
  List<PrayerNotification> items,
  String? nextBefore,
});

class PrayerNotificationPreferences {
  const PrayerNotificationPreferences({
    required this.groupInvite,
    required this.comments,
    required this.roomStart,
    this.mentions = true,
    this.mentionDigest = true,
  });

  PrayerNotificationPreferences.fromJson(Map<String, dynamic> data)
    : groupInvite = data['groupInvite'] as bool,
      comments = data['comments'] as bool,
      roomStart = data['roomStart'] as bool,
      mentions = data['mentions'] as bool? ?? true,
      mentionDigest = data['mentionDigest'] as bool? ?? true;

  final bool groupInvite, comments, roomStart, mentions, mentionDigest;

  PrayerNotificationPreferences copyWith({
    bool? groupInvite,
    bool? comments,
    bool? roomStart,
    bool? mentions,
    bool? mentionDigest,
  }) => PrayerNotificationPreferences(
    groupInvite: groupInvite ?? this.groupInvite,
    comments: comments ?? this.comments,
    roomStart: roomStart ?? this.roomStart,
    mentions: mentions ?? this.mentions,
    mentionDigest: mentionDigest ?? this.mentionDigest,
  );

  Map<String, bool> toJson() => {
    'groupInvite': groupInvite,
    'comments': comments,
    'roomStart': roomStart,
    'mentions': mentions,
    'mentionDigest': mentionDigest,
  };
}

class PrayerMentionDigest {
  PrayerMentionDigest.fromJson(Map<String, dynamic> json)
    : day = DateTime.parse(json['day'] as String),
      topics = [
        for (final topic in json['topics'] as List)
          (
            id: topic['topicId'] as String,
            title: topic['title'] as String,
            participants: topic['participants'] as int,
            seconds: topic['seconds'] as int,
          ),
      ];

  final DateTime day;
  final List<({String id, String title, int participants, int seconds})> topics;
}
