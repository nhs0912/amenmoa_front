enum PrayerNotificationKind {
  groupRequest('GROUP_REQUEST', '새 모임 가입 요청이 있어요'),
  groupApproved('GROUP_APPROVED', '모임 가입이 승인됐어요'),
  groupRejected('GROUP_REJECTED', '모임 가입 요청이 거절됐어요'),
  groupRemoved('GROUP_REMOVED', '모임에서 내보내졌어요'),
  groupInvite('GROUP_INVITE', '새 모임 초대'),
  tagComment('TAG_COMMENT', '태그된 기도제목에 새 댓글이 달렸어요'),
  tagReaction('TAG_REACTION', '태그된 기도제목에 새 반응이 있어요'),
  comment('COMMENT', '내 기도제목에 새 댓글'),
  reply('REPLY', '내 댓글에 새 답글'),
  roomStart('ROOM_START', '기도방 시작'),
  roomInvite('ROOM_INVITE', '라이브 기도방 초대'),
  mention('MENTION', '기도제목에 나를 태그했어요'),
  mentionDigest('MENTION_DIGEST', '어제 나를 위한 기도'),
  follow('FOLLOW', '새 팔로워가 생겼어요'),
  topicTimerStart('TOPIC_TIMER_START', '누군가 내 기도제목으로 기도를 시작했어요'),
  topicTimerFinish('TOPIC_TIMER_FINISH', '친구가 내 기도제목으로 기도를 마쳤어요'),
  answerReminder('ANSWER_REMINDER', '그동안의 기도를 돌아볼까요?'),
  prayerAnswer('PRAYER_ANSWER', '함께 기도한 제목에 응답이 왔어요'),
  topicHeart('TOPIC_HEART', '내 기도제목에 새 하트'),
  prayerGoal('PRAYER_GOAL', '기도 목표 달성');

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
      read = json['read'] as bool,
      previewEnabled = json['previewEnabled'] as bool? ?? true,
      preview = json['preview'] as String?,
      answerId = json['answerId'] as String?,
      commentId = json['commentId'] as String?,
      durationSeconds = json['durationSeconds'] as int?;

  PrayerNotification._read(PrayerNotification source)
    : id = source.id,
      targetId = source.targetId,
      title = source.title,
      createdAt = source.createdAt,
      kind = source.kind,
      previewEnabled = source.previewEnabled,
      preview = source.preview,
      answerId = source.answerId,
      commentId = source.commentId,
      durationSeconds = source.durationSeconds,
      read = true;

  final String id, targetId, title;
  final DateTime createdAt;
  final PrayerNotificationKind kind;
  final bool read, previewEnabled;
  final String? preview, commentId, answerId;
  final int? durationSeconds;
  PrayerNotification markRead() => read ? this : PrayerNotification._read(this);
}

typedef PrayerNotificationPage = ({
  List<PrayerNotification> items,
  String? nextBefore,
});

enum PushPreviewMode {
  full('FULL', '전체 내용 표시'),
  title('TITLE', '제목만 표시'),
  hidden('HIDDEN', '내용 숨기기');

  const PushPreviewMode(this.code, this.label);
  final String code, label;
}

class PrayerNotificationPreferences {
  const PrayerNotificationPreferences({
    required this.groupInvite,
    required this.comments,
    required this.roomStart,
    this.roomInvite = true,
    this.mentions = true,
    this.mentionDigest = true,
    this.followAlerts = true,
    this.sharePrayerStart = true,
    this.notificationPreviews = true,
    this.pushPreviews = true,
    this.pushPreviewMode,
    this.timerStartAlerts = true,
    this.heartAlerts = true,
  });

  PrayerNotificationPreferences.fromJson(Map<String, dynamic> data)
    : groupInvite = data['groupInvite'] as bool,
      comments = data['comments'] as bool,
      roomStart = data['roomStart'] as bool,
      roomInvite = data['roomInvite'] as bool? ?? true,
      mentions = data['mentions'] as bool? ?? true,
      mentionDigest = data['mentionDigest'] as bool? ?? true,
      followAlerts = data['followAlerts'] as bool? ?? true,
      sharePrayerStart = data['sharePrayerStart'] as bool? ?? true,
      notificationPreviews = data['notificationPreviews'] as bool? ?? true,
      pushPreviews = data['pushPreviews'] as bool? ?? true,
      pushPreviewMode = PushPreviewMode.values
          .where((mode) => mode.code == data['pushPreviewMode'])
          .firstOrNull,
      timerStartAlerts = data['timerStartAlerts'] as bool? ?? true,
      heartAlerts = data['heartAlerts'] as bool? ?? true;

  final PushPreviewMode? pushPreviewMode;
  PushPreviewMode get effectivePushPreviewMode =>
      pushPreviewMode ??
      (pushPreviews ? PushPreviewMode.full : PushPreviewMode.hidden);

  final bool groupInvite,
      comments,
      roomStart,
      roomInvite,
      mentions,
      mentionDigest;
  final bool followAlerts,
      sharePrayerStart,
      notificationPreviews,
      pushPreviews,
      heartAlerts,
      timerStartAlerts;

  PrayerNotificationPreferences copyWith({
    bool? groupInvite,
    bool? comments,
    bool? roomStart,
    bool? roomInvite,
    bool? mentions,
    bool? mentionDigest,
    bool? followAlerts,
    bool? sharePrayerStart,
    bool? notificationPreviews,
    bool? pushPreviews,
    PushPreviewMode? pushPreviewMode,
    bool? heartAlerts,
    bool? timerStartAlerts,
  }) => PrayerNotificationPreferences(
    groupInvite: groupInvite ?? this.groupInvite,
    comments: comments ?? this.comments,
    roomStart: roomStart ?? this.roomStart,
    roomInvite: roomInvite ?? this.roomInvite,
    mentions: mentions ?? this.mentions,
    mentionDigest: mentionDigest ?? this.mentionDigest,
    followAlerts: followAlerts ?? this.followAlerts,
    sharePrayerStart: sharePrayerStart ?? this.sharePrayerStart,
    notificationPreviews: notificationPreviews ?? this.notificationPreviews,
    pushPreviews: pushPreviewMode != null
        ? pushPreviewMode != PushPreviewMode.hidden
        : pushPreviews ?? this.pushPreviews,
    pushPreviewMode:
        pushPreviewMode ?? (pushPreviews == null ? this.pushPreviewMode : null),
    heartAlerts: heartAlerts ?? this.heartAlerts,
    timerStartAlerts: timerStartAlerts ?? this.timerStartAlerts,
  );

  Map<String, Object> toJson() => {
    'groupInvite': groupInvite,
    'comments': comments,
    'roomStart': roomStart,
    'roomInvite': roomInvite,
    'mentions': mentions,
    'mentionDigest': mentionDigest,
    'followAlerts': followAlerts,
    'sharePrayerStart': sharePrayerStart,
    'notificationPreviews': notificationPreviews,
    'pushPreviews': pushPreviews,
    if (pushPreviewMode case final mode?) 'pushPreviewMode': mode.code,
    'heartAlerts': heartAlerts,
    'timerStartAlerts': timerStartAlerts,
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
