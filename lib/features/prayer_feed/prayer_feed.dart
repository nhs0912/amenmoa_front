import 'dart:math';

enum FeedSource { all, following, groups, mine }

enum FeedVisibility {
  private('나만 보기', 'PRIVATE'),
  followers('나를 팔로우한 친구', 'FOLLOWERS'),
  group('모임 멤버', 'GROUP');

  const FeedVisibility(this.label, this.apiValue);
  final String label, apiValue;
}

class FeedTopic {
  FeedTopic.fromJson(Map<String, dynamic> json)
    : author = json['author'] as String,
      mine = json['mine'] as bool,
      title = json['title'] as String,
      body = json['body'] as String,
      visibility = FeedVisibility.values.firstWhere(
        (value) => value.apiValue == json['visibility'],
      ),
      groupName = json['groupName'] as String?,
      createdAt = DateTime.parse(json['createdAt'] as String);

  final String author, title, body;
  final bool mine;
  final FeedVisibility visibility;
  final String? groupName;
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

abstract interface class PrayerFeedRepository {
  Future<FeedPage> loadFeed(FeedSource source, {String? before});
  Future<void> publishTopic({
    required String requestId,
    required String title,
    required String body,
    required FeedVisibility visibility,
    String? groupId,
  });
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
