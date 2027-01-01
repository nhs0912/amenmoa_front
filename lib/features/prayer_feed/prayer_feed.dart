import 'dart:math';
import 'dart:typed_data';

String feedTagLabel(String tag) => tag.startsWith('@') ? tag : '#$tag';

enum FeedSource {
  all('전체'),
  following('팔로잉'),
  groups('모임'),
  mine('내 기도'),
  saved('저장한 기도'),
  reposted('리포스트'),
  liked('하트 누른 기도');

  const FeedSource(this.label);
  final String label;
}

enum FeedNameDisplay {
  userName('userName'),
  name('Name'),
  both('Name과 userName');

  const FeedNameDisplay(this.label);
  final String label;

  String format(String userName, String? name, {bool markUserName = false}) {
    if (name == null ||
        name.trim().isEmpty ||
        this == FeedNameDisplay.userName) {
      return markUserName ? '@$userName' : userName;
    }
    return this == FeedNameDisplay.name ? name : '$name · @$userName';
  }
}

enum FeedVisibility {
  private('나만 보기', 'PRIVATE'),
  followers('나를 팔로우한 친구', 'FOLLOWERS'),
  friends('지정한 친구만 보기', 'FRIENDS'),
  group('모임 멤버', 'GROUP'),
  public('전체 공개', 'PUBLIC');

  const FeedVisibility(this.label, this.apiValue);
  final String label, apiValue;
}

class FeedTopic {
  FeedTopic.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      author = json['author'] as String,
      authorId = json['authorId'] as String?,
      authorName = json['authorName'] as String?,
      authorAvatarVersion = json['authorAvatarVersion'] as String?,
      authorFollowed = json['authorFollowed'] as bool? ?? false,
      mine = json['mine'] as bool,
      latestAnswerId = json['latestAnswerId'] as String?,
      shareToken = json['shareToken'] as String?,
      guestCount = json['guestCount'] as int? ?? 0,
      guestSeconds = json['guestSeconds'] as int? ?? 0,
      readerCount = json['readerCount'] as int? ?? 0,
      canDelete = json['canDelete'] as bool? ?? json['mine'] as bool,
      reported = json['reported'] as bool? ?? false,
      title = json['title'] as String,
      body = json['body'] as String,
      visibility = FeedVisibility.values.firstWhere(
        (value) => value.apiValue == json['visibility'],
      ),
      groupName = json['groupName'] as String?,
      groupId = json['groupId'] as String?,
      createdAt = DateTime.parse(json['createdAt'] as String),
      tagMembers = {
        for (final e in (json['tagMembers'] as Map? ?? {}).entries)
          e.key as String: (
            id: e.value['id'] as String,
            version: e.value['avatarVersion'] as String?,
          ),
      },
      photoIds = List<String>.from(json['photoIds'] as List? ?? const []),
      tags = List<String>.from(json['tags'] as List? ?? const []),
      recipients = {
        for (final entry in (json['recipients'] as Map? ?? const {}).entries)
          entry.key.toString(): entry.value.toString(),
      },
      hideLikeCount = json['hideLikeCount'] as bool? ?? false,
      hideShareCount = json['hideShareCount'] as bool? ?? false,
      commentsEnabled = json['commentsEnabled'] as bool? ?? true,
      repostedBy = json['repostedBy'] as String?,
      interactions = FeedInteractions.fromJson(json);

  FeedTopic.withInteractions(
    FeedTopic topic,
    this.interactions, {
    bool? authorFollowed,
    int? readerCount,
  }) : readerCount = readerCount ?? topic.readerCount,
       latestAnswerId = topic.latestAnswerId,
       shareToken = topic.shareToken,
       guestCount = topic.guestCount,
       guestSeconds = topic.guestSeconds,
       id = topic.id,
       author = topic.author,
       authorId = topic.authorId,
       authorName = topic.authorName,
       authorAvatarVersion = topic.authorAvatarVersion,
       authorFollowed = authorFollowed ?? topic.authorFollowed,
       mine = topic.mine,
       canDelete = topic.canDelete,
       reported = topic.reported,
       title = topic.title,
       body = topic.body,
       visibility = topic.visibility,
       groupName = topic.groupName,
       groupId = topic.groupId,
       createdAt = topic.createdAt,
       tagMembers = topic.tagMembers,
       photoIds = topic.photoIds,
       tags = topic.tags,
       recipients = topic.recipients,
       hideLikeCount = topic.hideLikeCount,
       hideShareCount = topic.hideShareCount,
       commentsEnabled = topic.commentsEnabled,
       repostedBy = topic.repostedBy;

  final bool reported;
  final String id, author, title, body;
  final String? authorId, authorName, authorAvatarVersion;
  final bool authorFollowed, hideLikeCount, hideShareCount, commentsEnabled;
  final bool mine, canDelete;
  final String? latestAnswerId, shareToken;
  final int guestCount, guestSeconds;
  final int readerCount;
  final FeedVisibility visibility;
  final String? groupName, groupId, repostedBy;
  final DateTime createdAt;
  final Map<String, ({String id, String? version})> tagMembers;
  final List<String> photoIds;
  final List<String> tags;
  final Map<String, String> recipients;
  final FeedInteractions interactions;
}

class FeedInteractions {
  const FeedInteractions({
    this.reactionCounts = const {},
    this.followedHearts = const [],
    this.myReaction,
    this.commentCount = 0,
    this.repostCount = 0,
    this.reposted = false,
    this.saved = false,
    this.prayerParticipantCount = 0,
    this.prayerSeconds = 0,
  });

  FeedInteractions.fromJson(Map<String, dynamic> json)
    : reactionCounts = Map<String, int>.from(
        json['reactionCounts'] as Map? ?? const {},
      ),
      followedHearts = [
        for (final person in json['followedHearts'] as List? ?? const [])
          PrayerParticipant.fromJson(person as Map<String, dynamic>),
      ],
      myReaction = json['myReaction'] as String?,
      commentCount = json['commentCount'] as int? ?? 0,
      repostCount = json['repostCount'] as int? ?? 0,
      reposted = json['reposted'] as bool? ?? false,
      saved = json['saved'] as bool? ?? false,
      prayerParticipantCount = json['prayerParticipantCount'] as int? ?? 0,
      prayerSeconds = json['prayerSeconds'] as int? ?? 0;

  static const heart = 'HEART';
  final Map<String, int> reactionCounts;
  final List<PrayerParticipant> followedHearts;
  final String? myReaction;
  final int commentCount, repostCount;
  final int prayerParticipantCount, prayerSeconds;
  final bool reposted, saved;

  FeedInteractions withCommentChange(int delta) => FeedInteractions(
    reactionCounts: reactionCounts,
    followedHearts: followedHearts,
    myReaction: myReaction,
    commentCount: max(0, commentCount + delta),
    repostCount: repostCount,
    reposted: reposted,
    saved: saved,
    prayerParticipantCount: prayerParticipantCount,
    prayerSeconds: prayerSeconds,
  );
}

class PrayerAnswer {
  PrayerAnswer.fromJson(Map<String, dynamic> data)
    : id = data['id'] as String,
      body = data['body'] as String,
      photoIds = List<String>.from(data['photoIds'] as List? ?? const []),
      myReaction = data['myReaction'] as String?,
      reactionCounts = Map<String, int>.from(
        data['reactionCounts'] as Map? ?? const {},
      ),
      commentCount = data['commentCount'] as int? ?? 0,
      createdAt = DateTime.parse(data['createdAt'] as String).toLocal();

  final List<String> photoIds;
  final String? myReaction;
  final Map<String, int> reactionCounts;
  final int commentCount;
  final String id, body;
  final DateTime createdAt;
}

class FeedComment {
  FeedComment.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      author = json['author'] as String,
      authorId = json['authorId'] as String?,
      authorName = json['authorName'] as String?,
      authorAvatarVersion = json['authorAvatarVersion'] as String?,
      heartCount = json['heartCount'] as int? ?? 0,
      hearted = json['hearted'] as bool? ?? false,
      myReaction =
          json['myReaction'] as String? ??
          (json['hearted'] == true ? 'HEART' : null),
      reactionCounts = Map<String, int>.from(
        json['reactionCounts'] as Map? ?? const {},
      ),
      mine = json['mine'] as bool,
      body = json['body'] as String,
      parentId = json['parentId'] as String?,
      parentAuthor = json['parentAuthor'] as String?,
      createdAt = DateTime.parse(json['createdAt'] as String);

  final String id, author, body;
  final String? authorId, authorName, authorAvatarVersion;
  final String? parentId, parentAuthor;
  final int heartCount;
  final bool hearted;
  final String? myReaction;
  final Map<String, int> reactionCounts;
  final bool mine;
  final DateTime createdAt;
}

class GroupMember {
  GroupMember.fromJson(Map<String, dynamic> json)
    : avatarVersion = json['avatarVersion'] as String?,
      id = json['id'] as String,
      nickname = json['nickname'] as String?,
      name = json['name'] as String?,
      owner = json['owner'] == true,
      mine = json['mine'] == true;

  final String id;
  final String? nickname, name;
  final bool owner, mine;
  final String? avatarVersion;
}

class FeedGroup {
  FeedGroup.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      name = json['name'] as String,
      public = json['public'] == true,
      canDelete = json['canDelete'] == true,
      pending = json['pending'] == true,
      joined = json['joined'] as bool? ?? true,
      inviteCode = json['inviteCode'] as String?;

  final String id, name;
  final bool public, joined, canDelete, pending;
  final String? inviteCode;
}

class GroupRequest {
  GroupRequest.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      groupId = json['groupId'] as String,
      groupName = json['groupName'] as String,
      nickname = json['nickname'] as String?,
      status = json['status'] as String,
      updatedAt = DateTime.parse(json['updatedAt'] as String).toLocal();

  final String id, groupId, groupName, status;
  final String? nickname;
  final DateTime updatedAt;
}

class GroupInvitation {
  GroupInvitation.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      name = json['name'] as String,
      inviter = json['inviter'] as String;

  final String id, name, inviter;
}

class GroupAnnouncement {
  GroupAnnouncement.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      body = json['body'] as String,
      createdAt = DateTime.parse(json['createdAt'] as String);

  final String id, body;
  final DateTime createdAt;
}

class PrayerRoom {
  PrayerRoom.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      title = json['title'] as String,
      goalMinutes = json['goalMinutes'] as int?,
      startsAt = DateTime.tryParse(json['startsAt'] as String? ?? ''),
      endsAt = DateTime.tryParse(json['endsAt'] as String? ?? ''),
      liveStartedAt = DateTime.tryParse(json['liveStartedAt'] as String? ?? ''),
      activeCount = json['activeCount'] as int,
      open = json['open'] as bool,
      restricted = json['restricted'] == true,
      mine = json['mine'] == true;

  final String id, title;
  final int? goalMinutes;
  final DateTime? startsAt, endsAt, liveStartedAt;
  final int activeCount;
  final bool open, mine, restricted;

  bool get live => open && activeCount > 0;
}

typedef LiveRoomMember = ({
  String? avatarVersion,
  String id,
  String userName,
  String? name,
  bool mine,
});
typedef LiveRoomParticipants = ({
  int activeCount,
  List<LiveRoomMember> people,
  DateTime? liveStartedAt,
  DateTime? serverNow,
});

typedef RoomAudience = ({Map<String, String> guests, List<String> groupIds});

class FollowedPerson {
  FollowedPerson.fromJson(Map<String, dynamic> json)
    : avatarVersion = json['avatarVersion'] as String?,
      id = json['id'] as String,
      nickname = json['nickname'] as String;

  final String id, nickname;
  final String? avatarVersion;
}

typedef FeedPage = ({List<FeedTopic> items, String? nextBefore});
typedef FeedCommentPage = ({List<FeedComment> items, String? nextBefore});

class PrayerParticipant {
  PrayerParticipant.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String?,
      userName = json['nickname'] as String,
      name = json['name'] as String?,
      avatarVersion = json['avatarVersion'] as String?,
      mine = json['mine'] == true,
      followed = json['followed'] == true;

  final String? id, name, avatarVersion;
  final String userName;
  final bool mine, followed;
}

class FeedMember {
  FeedMember.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      userName = json['userName'] as String,
      name = json['name'] as String?,
      avatarVersion = json['avatarVersion'] as String?,
      mine = json['mine'] as bool,
      followed = json['followed'] as bool,
      followers = json['followers'] as int,
      following = json['following'] as int,
      privateProfile = json['privateProfile'] == true,
      calendarAvailable = json['calendarAvailable'] == true,
      topicCount = json['topicCount'] as int?;

  final String id, userName;
  final String? name, avatarVersion;
  final bool mine, followed, privateProfile, calendarAvailable;
  final int followers, following;
  final int? topicCount;
}

typedef PrayerCalendarDay = ({int seconds, int? goalMinutes});

typedef PrayerCalendarData = ({
  Map<DateTime, PrayerCalendarDay> daily,
  Map<DateTime, int> goalHistory,
  DateTime today,
  int currentStreak,
  int longestStreak,
});

enum AvatarSize { small, profile, full }

enum ConnectionList {
  followers('팔로워'),
  following('팔로잉');

  const ConnectionList(this.label);
  final String label;
}

typedef PrayerParticipantPage = ({
  List<PrayerParticipant> items,
  String? nextBefore,
});
typedef FeedConnectionPage = ({List<FeedMember> items, String? nextBefore});

abstract interface class PrayerFeedRepository {
  Future<String> uploadTopicPhoto(Uint8List bytes);
  Future<Uint8List> topicPhoto(String topic, String id, String size);

  Future<void> startTopicTimer(String topicId, String sessionId);

  Future<FeedPage> loadFeed(FeedSource source, {String? before});
  Future<FeedPage> loadGroupFeed(String id, {String? before});
  Future<FeedMember> loadMember(String? id);
  Future<List<FeedMember>> searchFeedMembers(String query);
  Future<FeedPage> loadMemberTopics(String id, {String? before});
  Future<Uint8List> loadMemberAvatar(
    String id,
    String version, {
    AvatarSize size = AvatarSize.small,
  });
  Future<FeedMember> setMyAvatar(Uint8List? png);
  Future<FeedMember> setFollowing(String id, bool enabled);
  Future<FeedConnectionPage> loadConnections(
    String id,
    ConnectionList list, {
    String? before,
  });
  Future<FeedTopic> loadTopic(String topicId);
  Future<FeedInteractions> loadTopicInteractions(String topicId);
  Future<PrayerParticipantPage> loadPrayerParticipants(
    String topicId, {
    String? before,
  });
  Future<PrayerParticipantPage> loadHeartMembers(
    String topicId, {
    String? answerId,
    String? reaction,
    bool shares = false,
    String? commentId,
    String? before,
    String? query,
  });
  Future<FeedTopic> publishTopic({
    required String requestId,
    required String title,
    required String body,
    required FeedVisibility visibility,
    String? groupId,
    List<String>? recipientIds,
    List<String> tags = const [],
    List<String>? photoIds,
  });
  Future<void> editTopic(
    String topicId, {
    required String title,
    required String body,
    required List<String> tags,
    List<String>? photoIds,
    FeedVisibility? visibility,
    String? groupId,
    List<String>? recipientIds,
  });
  Future<FeedTopic> updateTopicSettings(
    String topicId, {
    FeedVisibility? visibility,
    String? groupId,
    List<String>? recipientIds,
    bool? hideLikeCount,
    bool? hideShareCount,
    bool? commentsEnabled,
  });
  Future<void> deleteGroup(String id, String confirmation);
  Future<void> deleteTopic(String topicId);
  Future<FeedInteractions> setReaction(String topicId, String? type);
  Future<FeedInteractions> setRepost(String topicId, bool enabled);
  Future<FeedInteractions> setBookmark(String topicId, bool enabled);
  Future<List<PrayerAnswer>> loadAnswers(
    String topicId, {
    String? before,
    String? focus,
  });
  Future<PrayerAnswer> updateAnswer(
    String topicId,
    String answerId,
    String body, {
    List<String>? photoIds,
  });
  Future<PrayerAnswer> publishAnswer(
    String topicId,
    String requestId,
    String body, {
    List<String>? photoIds,
  });
  Future<PrayerAnswer> reactToAnswer(
    String topicId,
    String answerId,
    String? reaction,
  );
  Future<FeedCommentPage> loadComments(
    String topicId, {
    String? before,
    String? answerId,
  });
  Future<FeedComment> addComment(
    String topicId, {
    required String requestId,
    required String body,
    String? answerId,
    String? parentId,
  });
  Future<void> deleteComment(String topicId, String commentId);
  Future<FeedComment> setCommentReaction(
    String topicId,
    String commentId,
    String? code,
  );
  Future<FeedComment> setCommentHeart(
    String topicId,
    String commentId,
    bool enabled,
  );
  Future<List<FollowedPerson>> loadFollowing();
  Future<void> follow(String nickname);
  Future<void> unfollow(String id);
  Future<List<FeedGroup>> loadGroups();
  Future<void> createGroup(
    String requestId,
    String name, {
    bool public = false,
    List<String> inviteeIds = const [],
  });
  Future<List<FeedGroup>> discoverGroups();
  Future<void> joinPublicGroup(String id);
  Future<void> setGroupVisibility(String id, bool public);
  Future<List<GroupInvitation>> loadInvitations();
  Future<void> decideInvitation(String id, bool accept);
  Future<List<GroupAnnouncement>> loadAnnouncements(String groupId);
  Future<void> postAnnouncement(String groupId, String requestId, String body);
  Future<List<PrayerRoom>> loadRooms();
  Future<RoomAudience> loadRoomAudience(String roomId);
  Future<void> deleteRoom(String roomId);
  Future<PrayerRoom> saveRoom({
    String? roomId,
    required String requestId,
    required String title,
    int? goalMinutes,
    DateTime? startsAt,
    DateTime? endsAt,
    List<String> guestIds = const [],
    List<String> groupIds = const [],
  });
  Future<void> setRoomPresence(String id, String session, bool active);
  Future<List<GroupRequest>> loadGroupRequests({required bool received});
  Future<void> decideGroupRequest(GroupRequest request, bool approve);
  Future<void> removeGroupMember(String groupId, String memberId);
  Future<void> joinGroup(String code);
  Future<void> leaveGroup(String id);
  Future<List<GroupMember>> loadGroupMembers(String id);
  Future<void> transferGroupOwner(String id, String memberId);
}

String newFeedRequestId() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes
      .map((value) => value.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}
