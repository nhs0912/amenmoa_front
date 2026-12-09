import 'dart:math';

enum FeedSource { all, following, groups, mine, saved, reposted }

enum FeedVisibility {
  private('나만 보기', 'PRIVATE'),
  followers('나를 팔로우한 친구', 'FOLLOWERS'),
  group('모임 멤버', 'GROUP');

  const FeedVisibility(this.label, this.apiValue);
  final String label, apiValue;
}

class FeedTopic {
  FeedTopic.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      author = json['author'] as String,
      mine = json['mine'] as bool,
      title = json['title'] as String,
      body = json['body'] as String,
      visibility = FeedVisibility.values.firstWhere(
        (value) => value.apiValue == json['visibility'],
      ),
      groupName = json['groupName'] as String?,
      createdAt = DateTime.parse(json['createdAt'] as String),
      tags = List<String>.from(json['tags'] as List? ?? const []),
      repostedBy = json['repostedBy'] as String?,
      interactions = FeedInteractions.fromJson(json);

  FeedTopic.withInteractions(FeedTopic topic, this.interactions)
    : id = topic.id,
      author = topic.author,
      mine = topic.mine,
      title = topic.title,
      body = topic.body,
      visibility = topic.visibility,
      groupName = topic.groupName,
      createdAt = topic.createdAt,
      tags = topic.tags,
      repostedBy = topic.repostedBy;

  final String id, author, title, body;
  final bool mine;
  final FeedVisibility visibility;
  final String? groupName, repostedBy;
  final DateTime createdAt;
  final List<String> tags;
  final FeedInteractions interactions;
}

class FeedInteractions {
  const FeedInteractions({
    this.reactionCounts = const {},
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
      myReaction = json['myReaction'] as String?,
      commentCount = json['commentCount'] as int? ?? 0,
      repostCount = json['repostCount'] as int? ?? 0,
      reposted = json['reposted'] as bool? ?? false,
      saved = json['saved'] as bool? ?? false,
      prayerParticipantCount = json['prayerParticipantCount'] as int? ?? 0,
      prayerSeconds = json['prayerSeconds'] as int? ?? 0;

  static const heart = 'HEART';
  final Map<String, int> reactionCounts;
  final String? myReaction;
  final int commentCount, repostCount;
  final int prayerParticipantCount, prayerSeconds;
  final bool reposted, saved;

  FeedInteractions withCommentChange(int delta) => FeedInteractions(
    reactionCounts: reactionCounts,
    myReaction: myReaction,
    commentCount: max(0, commentCount + delta),
    repostCount: repostCount,
    reposted: reposted,
    saved: saved,
    prayerParticipantCount: prayerParticipantCount,
    prayerSeconds: prayerSeconds,
  );
}

class FeedComment {
  FeedComment.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      author = json['author'] as String,
      mine = json['mine'] as bool,
      body = json['body'] as String,
      createdAt = DateTime.parse(json['createdAt'] as String);

  final String id, author, body;
  final bool mine;
  final DateTime createdAt;
}

class FeedGroup {
  FeedGroup.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      name = json['name'] as String,
      inviteCode = json['inviteCode'] as String?;

  final String id, name;
  final String? inviteCode;
}

class FollowedPerson {
  FollowedPerson.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      nickname = json['nickname'] as String;

  final String id, nickname;
}

typedef FeedPage = ({List<FeedTopic> items, String? nextBefore});
typedef FeedCommentPage = ({List<FeedComment> items, String? nextBefore});
typedef PrayerParticipantPage = ({List<String> names, String? nextBefore});

abstract interface class PrayerFeedRepository {
  Future<FeedPage> loadFeed(FeedSource source, {String? before});
  Future<FeedInteractions> loadTopicInteractions(String topicId);
  Future<PrayerParticipantPage> loadPrayerParticipants(
    String topicId, {
    String? before,
  });
  Future<void> publishTopic({
    required String requestId,
    required String title,
    required String body,
    required FeedVisibility visibility,
    String? groupId,
    List<String> tags = const [],
  });
  Future<FeedInteractions> setReaction(String topicId, String? type);
  Future<FeedInteractions> setRepost(String topicId, bool enabled);
  Future<FeedInteractions> setBookmark(String topicId, bool enabled);
  Future<FeedCommentPage> loadComments(String topicId, {String? before});
  Future<FeedComment> addComment(
    String topicId, {
    required String requestId,
    required String body,
  });
  Future<void> deleteComment(String topicId, String commentId);
  Future<List<FollowedPerson>> loadFollowing();
  Future<void> follow(String nickname);
  Future<void> unfollow(String id);
  Future<List<FeedGroup>> loadGroups();
  Future<void> createGroup(String requestId, String name);
  Future<void> joinGroup(String code);
  Future<void> leaveGroup(String id);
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
