import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../app/web_app_features.dart';
import '../../prayer_feed/prayer_feed.dart';
import '../../prayer_feed/prayer_notification.dart';
import '../domain/prayer_topic.dart';

class PrayerTopicFailure implements Exception {
  const PrayerTopicFailure(this.message, {this.code});
  final String message;
  final String? code;
  @override
  String toString() => message;
}

abstract interface class PrayerTopicRepository {
  bool get isAvailable;
  Future<List<PrayerTopic>> loadTopics();
  Future<List<PrayerPerson>> loadFriends();
  Future<List<PrayerPerson>> searchMembers(String query);
  Future<PrayerTopic> createTopic(
    PrayerTopic topic, {
    required String requestId,
  });
}

abstract interface class PrayerSharedTopicRepository {
  Future<List<PrayerTopic>> loadSharedTopics();
}

abstract interface class PrayerFriendshipRepository {
  Future<List<PrayerPerson>> loadFriendRequests();
  Future<void> requestFriend(String userId);
  Future<void> acceptFriend(String requesterId);
}

abstract interface class PrayerMemberRepository {
  Future<PrayerPerson> loadMyProfile();
  Future<PrayerPerson> updateMyName(String name);
}

class UnavailablePrayerTopicRepository implements PrayerTopicRepository {
  const UnavailablePrayerTopicRepository();
  static const message = '로그인 후 기도제목을 저장하고 친구와 함께 기도할 수 있어요.';
  static const _failure = PrayerTopicFailure(message);
  @override
  bool get isAvailable => false;
  @override
  Future<List<PrayerTopic>> loadTopics() async => throw _failure;
  @override
  Future<List<PrayerPerson>> loadFriends() async => throw _failure;
  @override
  Future<List<PrayerPerson>> searchMembers(String query) async =>
      throw _failure;
  @override
  Future<PrayerTopic> createTopic(
    PrayerTopic topic, {
    required String requestId,
  }) async => throw _failure;
}

/// Domain data goes through amenmoa-back. Supabase only supplies the login token.
typedef WaitingMember = ({
  String id,
  String userName,
  bool mine,
  String? greeting,
});

class ApiPrayerTopicRepository
    implements
        PrayerTopicRepository,
        PrayerSharedTopicRepository,
        PrayerFriendshipRepository,
        PrayerMemberRepository,
        PrayerFeedRepository {
  ApiPrayerTopicRepository({
    required this.baseUri,
    required this.accessToken,
    required this.isSignedIn,
    http.Client? httpClient,
  }) : _client = httpClient ?? http.Client();

  final Uri baseUri;
  final Future<String?> Function() accessToken;
  final bool Function() isSignedIn;
  final http.Client _client;
  final _avatars = <(String, String, AvatarSize), Future<Uint8List>>{};

  @override
  bool get isAvailable => isSignedIn();

  Future<List<Map<String, dynamic>>> devices() async =>
      (await _request('GET', 'v1/me/devices') as List)
          .cast<Map<String, dynamic>>();

  Future<void> revokeDevice(String? id) async {
    await _request(
      'DELETE',
      id == null ? 'v1/me/devices' : 'v1/me/devices/$id',
    );
  }

  static final Future<String?> _installation = _loadInstallation();
  static Future<String?> _loadInstallation() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      const key = 'login-installation';
      final existing = prefs.getString(key);
      if (existing != null) return existing;
      final id = newFeedRequestId();
      await prefs.setString(key, id);
      return id;
    } catch (_) {
      return null;
    }
  }

  Future<bool> watchDevice() async {
    try {
      return await _request('GET', 'v1/me/devices/watch') as bool;
    } on PrayerTopicFailure catch (error) {
      if (error.code == 'SESSION_REVOKED') return false;
      rethrow;
    }
  }

  Future<dynamic> _request(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    bool image = false,
  }) async {
    if (!isAvailable) throw const PrayerTopicFailure('로그인 후 다시 시도해 주세요.');
    try {
      final token = await accessToken();
      if (token == null || token.isEmpty) {
        throw const PrayerTopicFailure('로그인 시간이 만료됐어요. 다시 로그인해 주세요.');
      }
      final prefix = baseUri.path.replaceFirst(RegExp(r'/$'), '');
      final uri = baseUri.replace(
        path: '$prefix/api/$path',
        queryParameters: query,
      );
      final request = http.Request(method, uri)
        ..headers['Authorization'] = 'Bearer $token'
        ..headers['Accept'] = image
            ? 'image/png, image/jpeg, application/json'
            : 'application/json';
      if (path == 'v1/me/devices/watch') {
        final installation = await _installation;
        if (installation != null) {
          request.headers['X-Installation'] = installation;
        }
      }
      if (body is Uint8List) {
        request.headers['Content-Type'] = 'image/png';
        request.bodyBytes = body;
      } else if (body != null) {
        request.headers['Content-Type'] = 'application/json';
        request.body = jsonEncode(body);
      }
      final streamed = await _client
          .send(request)
          .timeout(Duration(seconds: body is Uint8List ? 100 : 20));
      final response = await http.Response.fromStream(streamed)
          .timeout(const Duration(seconds: 20));
      if (image && response.statusCode == 200) return response.bodyBytes;
      dynamic data;
      try {
        data = response.body.isEmpty
            ? null
            : jsonDecode(utf8.decode(response.bodyBytes));
      } on FormatException {
        throw const PrayerTopicFailure('서버 응답을 확인하지 못했어요. API 연결 주소를 확인해 주세요.');
      }
      if (response.statusCode == 401) {
        if (data is Map && data['code'] == 'SESSION_REVOKED') {
          throw const PrayerTopicFailure(
            '로그인이 해제됐어요. 다시 로그인해 주세요.',
            code: 'SESSION_REVOKED',
          );
        }
        throw const PrayerTopicFailure('로그인 시간이 만료됐어요. 다시 로그인해 주세요.');
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final message = data is Map ? data['message'] : null;
        final code = data is Map ? data['code'] : null;
        throw PrayerTopicFailure(
          message is String ? message : '요청을 처리하지 못했어요. 잠시 후 다시 시도해 주세요.',
          code: code is String ? code : null,
        );
      }
      return data;
    } on PrayerTopicFailure {
      rethrow;
    } on TimeoutException {
      throw const PrayerTopicFailure(
        '서버 응답이 늦어지고 있어요. 다시 저장해도 같은 요청은 중복으로 추가되지 않아요.',
      );
    } catch (_) {
      throw const PrayerTopicFailure(
        '서버에 연결하지 못했어요. amenmoa-back 실행과 네트워크 연결을 확인해 주세요.',
      );
    }
  }

  List<PrayerPerson> _people(dynamic rows) => (rows as List)
      .map((row) => PrayerPerson.fromJson(Map<String, dynamic>.from(row)))
      .toList();

  @override
  Future<List<PrayerTopic>> loadTopics() async {
    final rows = await _request('GET', 'prayer-topics');
    return (rows as List)
        .map((row) => PrayerTopic.fromJson(Map<String, dynamic>.from(row)))
        .toList();
  }

  @override
  Future<List<PrayerTopic>> loadSharedTopics() async {
    final rows = await _request('GET', 'prayer-topics/shared');
    return (rows as List)
        .map((row) => PrayerTopic.fromJson(Map<String, dynamic>.from(row)))
        .toList();
  }

  @override
  Future<List<PrayerPerson>> loadFriends() async =>
      _people(await _request('GET', 'friends'));

  @override
  Future<List<PrayerPerson>> searchMembers(String query) async {
    if (query.trim().isEmpty) return [];
    return _people(
      await _request('GET', 'members', query: {'query': query.trim()}),
    );
  }

  @override
  Future<PrayerTopic> createTopic(
    PrayerTopic topic, {
    required String requestId,
  }) async => PrayerTopic.fromJson(
    Map<String, dynamic>.from(
      await _request(
        'POST',
        'prayer-topics',
        body: {'requestId': requestId, 'topic': topic.toJson()},
      ),
    ),
  );

  @override
  Future<List<PrayerPerson>> loadFriendRequests() async =>
      _people(await _request('GET', 'friends/requests'));

  @override
  Future<void> requestFriend(String userId) async =>
      _request('POST', 'friends/requests', body: {'userId': userId});

  @override
  Future<void> acceptFriend(String requesterId) async => _request(
    'POST',
    'friends/requests/${Uri.encodeComponent(requesterId)}/accept',
  );

  @override
  Future<PrayerPerson> loadMyProfile() async => PrayerPerson.fromJson(
    Map<String, dynamic>.from(await _request('GET', 'me')),
  );

  @override
  Future<PrayerPerson> updateMyName(String name) async => PrayerPerson.fromJson(
    Map<String, dynamic>.from(
      await _request('PATCH', 'me', body: {'name': name.trim()}),
    ),
  );

  Future<Map<String, dynamic>> safetyList() async =>
      await _request('GET', '$_feed/safety') as Map<String, dynamic>;

  Future<void> reportMember(String id, String reason) async {
    await _request(
      'PUT',
      '$_feed/members/$id/report',
      body: {'reason': reason},
    );
  }

  Future<void> setSafety(String path, String id, {bool remove = false}) async {
    await _request(
      remove ? 'DELETE' : 'PUT',
      '$_feed/$path/${Uri.encodeComponent(id)}',
    );
    if (path == 'blocks') _avatars.clear();
  }

  @override
  Future<String> uploadTopicPhoto(Uint8List bytes) async =>
      (await _request('POST', '$_feed/photos', body: bytes) as Map)['id']
          as String;
  @override
  Future<Uint8List> topicPhoto(String topic, String id, String size) async =>
      await _request(
        'GET',
        '$_feed/$topic/photos/$id',
        query: {'size': size},
        image: true,
      ) as Uint8List;

  static const _feed = 'v1/prayer-feed';

  @override
  Future<FeedPage> loadFeed(FeedSource source, {String? before}) =>
      _loadTopicPage(_feed, before: before, source: source);

  @override
  Future<FeedPage> loadGroupFeed(String id, {String? before}) => _loadTopicPage(
    '$_feed/groups/${Uri.encodeComponent(id)}/topics',
    before: before,
  );

  Future<FeedPage> _loadTopicPage(
    String path, {
    String? before,
    FeedSource? source,
  }) async {
    final page = await _request(
      'GET',
      path,
      query: {'source': ?source?.name.toUpperCase(), 'before': ?before},
    ) as Map<String, dynamic>;
    return (
      items: (page['items'] as List)
          .map((row) => FeedTopic.fromJson(row as Map<String, dynamic>))
          .toList(),
      nextBefore: page['nextBefore'] as String?,
    );
  }

  @override
  Future<FeedTopic> publishTopic({
    required String requestId,
    required String title,
    required String body,
    required FeedVisibility visibility,
    String? groupId,
    List<String>? recipientIds,
    List<String> tags = const [],
    List<String>? photoIds,
  }) async {
    final data = await _request(
      'POST',
      _feed,
      body: {
        'requestId': requestId,
        'title': title,
        'body': body,
        'visibility': visibility.apiValue,
        'groupId': ?groupId,
        if (recipientIds != null)
          'recipientIds': recipientIds.map(int.parse).toList(),
        'tags': tags,
        'photoIds': ?photoIds,
      },
    );
    return FeedTopic.fromJson(data as Map<String, dynamic>);
  }

  @override
  Future<void> startTopicTimer(String topicId, String sessionId) async {
    await _request(
      'PUT',
      '$_feed/${Uri.encodeComponent(topicId)}/timer-starts/${Uri.encodeComponent(sessionId)}',
    );
  }

  @override
  Future<void> editTopic(
    String topicId, {
    required String title,
    required String body,
    required List<String> tags,
    List<String>? photoIds,
    FeedVisibility? visibility,
    String? groupId,
    List<String>? recipientIds,
  }) async {
    await _request(
      'PUT',
      '$_feed/${Uri.encodeComponent(topicId)}',
      body: {
        'title': title,
        'body': body,
        'tags': tags,
        'photoIds': ?photoIds,
        'visibility': ?visibility?.apiValue,
        'groupId': ?groupId,
        if (recipientIds != null)
          'recipientIds': recipientIds.map(int.parse).toList(),
      },
    );
  }

  @override
  Future<FeedTopic> updateTopicSettings(
    String topicId, {
    FeedVisibility? visibility,
    String? groupId,
    List<String>? recipientIds,
    bool? hideLikeCount,
    bool? hideShareCount,
    bool? commentsEnabled,
  }) async => FeedTopic.fromJson(
    await _request(
      'PUT',
      '$_feed/${Uri.encodeComponent(topicId)}/settings',
      body: {
        'visibility': ?visibility?.apiValue,
        'groupId': ?groupId,
        if (recipientIds != null)
          'recipientIds': recipientIds.map(int.parse).toList(),
        'hideLikeCount': ?hideLikeCount,
        'hideShareCount': ?hideShareCount,
        'commentsEnabled': ?commentsEnabled,
      },
    ) as Map<String, dynamic>,
  );

  @override
  Future<void> deleteGroup(String id, String confirmation) async => _request(
    'DELETE',
    '$_feed/groups/${Uri.encodeComponent(id)}',
    body: {'confirmation': confirmation},
  );

  @override
  Future<void> deleteTopic(String topicId) async {
    await _request('DELETE', '$_feed/${Uri.encodeComponent(topicId)}');
  }

  Future<String?> externalShare(String id, bool enable) async {
    final result = await _request(
      enable ? 'PUT' : 'DELETE',
      '$_feed/${Uri.encodeComponent(id)}/external-share',
    ) as Map<String, dynamic>;
    return result['token'] as String?;
  }

  Future<FeedInteractions> _updateInteraction(
    String topicId,
    String action,
    bool enabled, {
    Object? body,
  }) async => FeedInteractions.fromJson(
    await _request(
      enabled ? 'PUT' : 'DELETE',
      '$_feed/${Uri.encodeComponent(topicId)}/$action',
      body: body,
    ) as Map<String, dynamic>,
  );

  @override
  Future<FeedInteractions> setReaction(String topicId, String? type) =>
      _updateInteraction(
        topicId,
        'reaction',
        type != null,
        body: type == null ? null : {'type': type},
      );

  @override
  Future<FeedInteractions> setRepost(String topicId, bool enabled) =>
      _updateInteraction(topicId, 'repost', enabled);

  @override
  Future<FeedInteractions> setBookmark(String topicId, bool enabled) =>
      _updateInteraction(topicId, 'bookmark', enabled);

  @override
  Future<FeedTopic> loadTopic(String topicId) async => FeedTopic.fromJson(
    await _request('PUT', '$_feed/${Uri.encodeComponent(topicId)}/open')
        as Map<String, dynamic>,
  );

  @override
  Future<FeedInteractions> loadTopicInteractions(String topicId) async =>
      FeedInteractions.fromJson(
        await _request('GET', '$_feed/${Uri.encodeComponent(topicId)}')
            as Map<String, dynamic>,
      );

  @override
  Future<PrayerParticipantPage> loadPrayerParticipants(
    String topicId, {
    String? before,
  }) => _loadTopicPeople(topicId, 'prayer-participants', {'before': ?before});

  @override
  Future<PrayerParticipantPage> loadHeartMembers(
    String topicId, {
    String? answerId,
    String? reaction,
    bool shares = false,
    String? commentId,
    String? before,
    String? query,
  }) => _loadTopicPeople(topicId, shares ? 'reposts' : 'hearts', {
    'answer': ?answerId,
    'reaction': ?reaction,
    'before': ?before,
    'comment': ?commentId,
    'q': ?query,
  });

  Future<PrayerParticipantPage> _loadTopicPeople(
    String topicId,
    String resource,
    Map<String, String> query,
  ) async {
    final page = await _request(
      'GET',
      '$_feed/${Uri.encodeComponent(topicId)}/$resource',
      query: query,
    ) as Map<String, dynamic>;
    return (
      items: (page['items'] as List)
          .map((row) => PrayerParticipant.fromJson(row as Map<String, dynamic>))
          .toList(),
      nextBefore: page['nextBefore'] as String?,
    );
  }

  @override
  Future<FeedMember> loadMember(String? id) async => FeedMember.fromJson(
    await _request('GET', '$_feed/members/${Uri.encodeComponent(id ?? 'me')}')
        as Map<String, dynamic>,
  );

  Future<PrayerNotificationPage> loadNotifications({String? before}) async {
    final page = await _request(
      'GET',
      '$_feed/notifications',
      query: {'before': ?before},
    ) as Map<String, dynamic>;
    final items = <PrayerNotification>[];
    for (final row in (page['items'] as List).cast<Map<String, dynamic>>()) {
      if (PrayerNotificationKind.fromCode(row['kind']) case final kind?) {
        items.add(PrayerNotification.fromJson(row, kind: kind));
      }
    }
    return (items: items, nextBefore: page['nextBefore'] as String?);
  }

  Future<PrayerNotification> loadNotification(String id) async {
    final row = await _request(
      'GET',
      '$_feed/notifications/${Uri.encodeComponent(id)}',
    ) as Map<String, dynamic>;
    final kind = PrayerNotificationKind.fromCode(row['kind']);
    if (kind == null) throw StateError('Unknown notification type');
    return PrayerNotification.fromJson(row, kind: kind);
  }

  Future<PrayerMentionDigest> loadMentionDigest(String id) async =>
      PrayerMentionDigest.fromJson(
        await _request(
          'GET',
          '$_feed/notifications/mention-digests/${Uri.encodeComponent(id)}',
        ) as Map<String, dynamic>,
      );

  String? _registeredPushToken;
  Future<void> _pushWrite = Future.value();

  Future<void> registerMobilePush(String token, String platform) {
    return _pushWrite = _pushWrite
        .then((_) async {
          if (_registeredPushToken == token || !isAvailable) return;
          final id = await _installation;
          if (id == null) return;
          await _request(
            'PUT',
            '$_feed/notifications/device-token',
            body: {'platform': platform, 'token': token, 'deviceId': id},
          );
          _registeredPushToken = token;
        })
        .catchError((Object _) {});
  }

  Future<void> unregisterMobilePush() {
    return _pushWrite = _pushWrite
        .then((_) async {
          final token = _registeredPushToken;
          if (token == null || !isAvailable) return;
          final id = await _installation;
          if (id == null) return;
          await _request(
            'DELETE',
            '$_feed/notifications/device-token',
            body: {'token': token, 'deviceId': id},
          );
          _registeredPushToken = null;
        })
        .catchError((Object _) {});
  }

  Future<int> loadUnreadNotifications() async {
    final data = await _request('GET', '$_feed/notifications/unread') as Map;
    return data['unreadCount'] as int;
  }

  Future<void> markNotificationRead(String id) async {
    await _request(
      'PUT',
      '$_feed/notifications/${Uri.encodeComponent(id)}/read',
    );
  }

  Future<void> markAllNotificationsRead() async {
    await _request('PUT', '$_feed/notifications/read');
  }

  Future<PrayerNotificationPreferences> loadNotificationPreferences() async =>
      PrayerNotificationPreferences.fromJson(
        await _request('GET', '$_feed/notifications/preferences')
            as Map<String, dynamic>,
      );

  Future<PrayerNotificationPreferences> saveNotificationPreferences(
    PrayerNotificationPreferences preferences,
  ) async => PrayerNotificationPreferences.fromJson(
    await _request(
      'PUT',
      '$_feed/notifications/preferences',
      body: preferences.toJson(),
    ) as Map<String, dynamic>,
  );

  Future<PrayerRoom> loadRoom(String id) async => PrayerRoom.fromJson(
    await _request('GET', '$_feed/rooms/${Uri.encodeComponent(id)}')
        as Map<String, dynamic>,
  );

  Future<List<GroupInvitation>> loadInvitationsForGroup(String id) async =>
      (await _request('GET', '$_feed/group-invitations', query: {'group': id})
              as List)
          .map((row) => GroupInvitation.fromJson(row as Map<String, dynamic>))
          .toList();

  Future<String> loadPushKey() async {
    final data = await _request('GET', '$_feed/notifications/push-key') as Map;
    return data['publicKey'] as String;
  }

  Future<({bool registered, bool previewReady})> pushSubscriptionStatus(
    String endpoint,
  ) async {
    final data = await _request(
      'POST',
      '$_feed/notifications/subscription/status',
      body: {'endpoint': endpoint},
    ) as Map;
    return (
      registered: data['registered'] as bool,
      previewReady: data['previewReady'] as bool? ?? false,
    );
  }

  Future<void> savePushSubscription(String endpoint) async {
    Map<String, String> details = const {};
    try {
      details = await browserPushDetails();
    } on Object {
      // A browser without subscription keys can still receive general alerts.
    }
    await _request(
      'PUT',
      '$_feed/notifications/subscription',
      body: details['endpoint'] == endpoint ? details : {'endpoint': endpoint},
    );
  }

  Future<void> refreshExistingPushKeys() async {
    try {
      final details = await browserPushDetails();
      if (details.isEmpty) return;
      await _request(
        'PUT',
        '$_feed/notifications/subscription/keys',
        body: details,
      );
    } on Object {
      // Existing subscriptions still receive general alerts if keys cannot be refreshed.
    }
  }

  Future<void> removePushSubscription(String endpoint) async {
    await _request(
      'DELETE',
      '$_feed/notifications/subscription',
      body: {'endpoint': endpoint},
    );
  }

  Future<FeedMember> setProfilePrivacy(bool privateProfile) async =>
      FeedMember.fromJson(
        await _request(
          'PUT',
          '$_feed/members/me/privacy',
          body: {'privateProfile': privateProfile},
        ) as Map<String, dynamic>,
      );

  Future<List<FeedMember>> loadRecommendedMembers() async =>
      (await _request('GET', '$_feed/members/recommended') as List)
          .map((member) => FeedMember.fromJson(member as Map<String, dynamic>))
          .toList();

  @override
  Future<List<FeedMember>> searchFeedMembers(String query) async =>
      (await _request('GET', '$_feed/members/search', query: {'query': query})
              as List)
          .map((member) => FeedMember.fromJson(member as Map<String, dynamic>))
          .toList();

  @override
  Future<FeedPage> loadMemberTopics(String id, {String? before}) =>
      _loadTopicPage(
        '$_feed/members/${Uri.encodeComponent(id)}/topics',
        before: before,
      );

  @override
  Future<Uint8List> loadMemberAvatar(
    String id,
    String version, {
    AvatarSize size = AvatarSize.small,
  }) {
    final key = (id, version, size);
    Future<Uint8List> fetch() async => await _request(
      'GET',
      '$_feed/members/${Uri.encodeComponent(id)}/avatar',
      query: {'version': version, 'size': size.name.toUpperCase()},
      image: true,
    ) as Uint8List;
    if (size == AvatarSize.full) return fetch();
    final cached = _avatars.remove(key);
    if (_avatars.length >= 96) _avatars.remove(_avatars.keys.first);
    return _avatars[key] =
        cached ??
        fetch().catchError((Object error) {
          _avatars.remove(key);
          throw error;
        });
  }

  @override
  Future<FeedMember> setMyAvatar(Uint8List? png) async => FeedMember.fromJson(
    await _request(
      png == null ? 'DELETE' : 'PUT',
      png == null
          ? '$_feed/members/me/avatar'
          : '$_feed/members/me/avatar/photo',
      body: png,
    ) as Map<String, dynamic>,
  );

  @override
  Future<FeedMember> setFollowing(String id, bool enabled) async =>
      FeedMember.fromJson(
        await _request(
          enabled ? 'PUT' : 'DELETE',
          '$_feed/members/${Uri.encodeComponent(id)}/follow',
        ) as Map<String, dynamic>,
      );

  @override
  Future<FeedConnectionPage> loadConnections(
    String id,
    ConnectionList list, {
    String? before,
  }) async {
    final page = await _request(
      'GET',
      '$_feed/members/${Uri.encodeComponent(id)}/connections',
      query: {'list': list.name.toUpperCase(), 'before': ?before},
    ) as Map<String, dynamic>;
    return (
      items: (page['items'] as List)
          .map((row) => FeedMember.fromJson(row as Map<String, dynamic>))
          .toList(),
      nextBefore: page['nextBefore'] as String?,
    );
  }

  Future<String> adminRegion({String? save}) async {
    final data = await _request(
      save == null ? 'GET' : 'PUT',
      '$_feed/me/admin-region',
      body: save == null ? null : {'region': save},
    ) as Map<String, dynamic>;
    return data['region'] as String;
  }

  Future<({Set<String> recipients, bool shareCalendar})>
  loadActivitySharing() async {
    final data = await _request(
      'GET',
      '$_feed/activity/sharing',
    ) as Map<String, dynamic>;
    return (
      recipients: (data['recipients'] as List).cast<String>().toSet(),
      shareCalendar: data['shareCalendar'] as bool,
    );
  }

  Future<void> saveActivitySharing({
    required Set<String> recipients,
    required bool shareCalendar,
    required int minutes,
    required int offsetMinutes,
  }) async {
    await _request(
      'PUT',
      '$_feed/activity/sharing',
      body: {
        'recipients': recipients.toList(),
        'shareCalendar': shareCalendar,
        'goal': {
          'minutes': minutes,
          'offsetMinutes': offsetMinutes,
          'preserveMinutes': true,
        },
      },
    );
  }

  Future<({int minutes, Map<String, int> history})> loadActivityGoal() async {
    final data =
        await _request('GET', '$_feed/activity/goal') as Map<String, dynamic>;
    return (
      minutes: data['minutes'] as int,
      history: Map<String, int>.from(data['history'] as Map),
    );
  }

  Future<void> saveActivityGoal(
    int minutes,
    int offsetMinutes, {
    bool preserveMinutes = false,
  }) async {
    await _request(
      'PUT',
      '$_feed/activity/goal',
      body: {
        'minutes': minutes,
        'offsetMinutes': offsetMinutes,
        if (preserveMinutes) 'preserveMinutes': true,
      },
    );
  }

  Future<void> importPrayerGoalHistory(Map<String, int> history) async {
    await _request('PUT', '$_feed/activity/goal-history', body: history);
  }

  Future<PrayerCalendarData> loadSharedPrayerCalendar(String memberId) async {
    final data = await _request(
      'GET',
      '$_feed/members/${Uri.encodeComponent(memberId)}/prayer-calendar',
    ) as Map<String, dynamic>;
    final daily = data['daily'] as Map<String, dynamic>?;
    final history = data['goalHistory'] as Map<String, dynamic>? ?? const {};
    DateTime date(String day) => DateTime.parse('${day}T00:00:00Z');
    final now = DateTime.now();
    return (
      daily: daily == null
          ? {
              for (final day in (data['days'] as List).cast<String>())
                date(day): (seconds: 0, goalMinutes: null),
            }
          : {
              for (final entry in daily.entries)
                date(entry.key): (
                  seconds: (entry.value as Map)['seconds'] as int,
                  goalMinutes: (entry.value as Map)['goalMinutes'] as int?,
                ),
            },
      goalHistory: {
        for (final entry in history.entries)
          date(entry.key): entry.value as int,
      },
      today: data['today'] is String
          ? date(data['today'] as String)
          : DateTime.utc(now.year, now.month, now.day),
      currentStreak: data['currentStreak'] as int,
      longestStreak: data['longestStreak'] as int,
    );
  }

  Future<void> updateIdentity(String userName, String name) async {
    await _request(
      'PUT',
      'v1/me/profile',
      body: {'userName': userName, 'name': name},
    );
  }

  Future<bool?> checkUserName(String userName) async {
    final result = await _request(
      'POST',
      'v1/users/nickname-availability',
      body: {'nickname': userName},
    ) as Map<String, dynamic>;
    return result['available'] as bool?;
  }

  @override
  Future<List<PrayerAnswer>> loadAnswers(
    String topicId, {
    String? before,
    String? focus,
  }) async {
    final rows = await _request(
      'GET',
      '$_feed/${Uri.encodeComponent(topicId)}/answers',
      query: {'before': ?before, 'focus': ?focus},
    ) as List;
    return rows
        .map((row) => PrayerAnswer.fromJson(row as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<PrayerAnswer> updateAnswer(
    String topicId,
    String answerId,
    String body, {
    List<String>? photoIds,
  }) async => PrayerAnswer.fromJson(
    await _request(
      'PUT',
      '$_feed/${Uri.encodeComponent(topicId)}/answers/${Uri.encodeComponent(answerId)}',
      body: {'body': body, 'photoIds': ?photoIds},
    ) as Map<String, dynamic>,
  );

  @override
  Future<PrayerAnswer> publishAnswer(
    String topicId,
    String requestId,
    String body, {
    List<String>? photoIds,
  }) async => PrayerAnswer.fromJson(
    await _request(
      'POST',
      '$_feed/${Uri.encodeComponent(topicId)}/answers',
      body: {'requestId': requestId, 'body': body, 'photoIds': ?photoIds},
    ) as Map<String, dynamic>,
  );

  @override
  Future<PrayerAnswer> reactToAnswer(
    String topicId,
    String answerId,
    String? reaction,
  ) async {
    final path =
        '$_feed/${Uri.encodeComponent(topicId)}/answers/${Uri.encodeComponent(answerId)}/reaction';
    return PrayerAnswer.fromJson(
      (reaction == null
              ? await _request('DELETE', path)
              : await _request('PUT', '$path/${Uri.encodeComponent(reaction)}'))
          as Map<String, dynamic>,
    );
  }

  @override
  Future<FeedCommentPage> loadComments(
    String topicId, {
    String? before,
    String? answerId,
  }) async {
    final page = await _request(
      'GET',
      '$_feed/${Uri.encodeComponent(topicId)}/comments',
      query: {'before': ?before, 'answerId': ?answerId},
    ) as Map<String, dynamic>;
    return (
      items: (page['items'] as List)
          .map((row) => FeedComment.fromJson(row as Map<String, dynamic>))
          .toList(),
      nextBefore: page['nextBefore'] as String?,
    );
  }

  @override
  Future<FeedComment> addComment(
    String topicId, {
    required String requestId,
    required String body,
    String? answerId,
    String? parentId,
  }) async => FeedComment.fromJson(
    await _request(
      'POST',
      '$_feed/${Uri.encodeComponent(topicId)}/comments',
      query: answerId == null ? null : {'answerId': answerId},
      body: {'requestId': requestId, 'body': body, 'parentId': ?parentId},
    ) as Map<String, dynamic>,
  );

  @override
  Future<void> deleteComment(String topicId, String commentId) async =>
      _request(
        'DELETE',
        '$_feed/${Uri.encodeComponent(topicId)}/comments/'
            '${Uri.encodeComponent(commentId)}',
      );

  @override
  Future<FeedComment> setCommentReaction(
    String topicId,
    String commentId,
    String? code,
  ) async {
    final path =
        '$_feed/${Uri.encodeComponent(topicId)}/comments/${Uri.encodeComponent(commentId)}/reaction';
    return FeedComment.fromJson(
      (code == null
              ? await _request('DELETE', path)
              : await _request('PUT', '$path/${Uri.encodeComponent(code)}'))
          as Map<String, dynamic>,
    );
  }

  @override
  Future<FeedComment> setCommentHeart(
    String topicId,
    String commentId,
    bool enabled,
  ) async => FeedComment.fromJson(
    await _request(
      enabled ? 'PUT' : 'DELETE',
      '$_feed/${Uri.encodeComponent(topicId)}/comments/${Uri.encodeComponent(commentId)}/heart',
    ) as Map<String, dynamic>,
  );

  @override
  Future<List<FollowedPerson>> loadFollowing() async =>
      (await _request('GET', '$_feed/following') as List)
          .map((row) => FollowedPerson.fromJson(row as Map<String, dynamic>))
          .toList();

  @override
  Future<void> follow(String nickname) async =>
      _request('POST', '$_feed/following', body: {'nickname': nickname});

  @override
  Future<void> unfollow(String id) async =>
      _request('DELETE', '$_feed/following/$id');

  @override
  Future<List<FeedGroup>> loadGroups() async =>
      (await _request('GET', '$_feed/groups') as List)
          .map((row) => FeedGroup.fromJson(row as Map<String, dynamic>))
          .toList();

  @override
  Future<void> createGroup(
    String requestId,
    String name, {
    bool public = false,
    List<String> inviteeIds = const [],
  }) async => _request(
    'POST',
    '$_feed/groups',
    body: {
      'requestId': requestId,
      'name': name,
      'public': public,
      'inviteeIds': inviteeIds,
    },
  );

  @override
  Future<List<FeedGroup>> discoverGroups() async =>
      (await _request('GET', '$_feed/groups/discover') as List)
          .map((row) => FeedGroup.fromJson(row as Map<String, dynamic>))
          .toList();

  @override
  Future<void> joinPublicGroup(String id) async =>
      _request('POST', '$_feed/groups/${Uri.encodeComponent(id)}/membership');

  @override
  Future<void> setGroupVisibility(String id, bool public) async => _request(
    'PUT',
    '$_feed/groups/${Uri.encodeComponent(id)}/visibility',
    body: {'public': public},
  );

  @override
  Future<List<GroupInvitation>> loadInvitations() async =>
      (await _request('GET', '$_feed/group-invitations') as List)
          .map((row) => GroupInvitation.fromJson(row as Map<String, dynamic>))
          .toList();

  @override
  Future<void> decideInvitation(String id, bool accept) async => _request(
    'PUT',
    '$_feed/group-invitations/${Uri.encodeComponent(id)}',
    body: {'accept': accept},
  );

  @override
  Future<List<GroupAnnouncement>> loadAnnouncements(String groupId) async =>
      (await _request(
            'GET',
            '$_feed/groups/${Uri.encodeComponent(groupId)}/announcements',
          ) as List)
          .map((row) => GroupAnnouncement.fromJson(row as Map<String, dynamic>))
          .toList();

  @override
  Future<void> postAnnouncement(
    String groupId,
    String requestId,
    String body,
  ) async => _request(
    'POST',
    '$_feed/groups/${Uri.encodeComponent(groupId)}/announcements',
    body: {'requestId': requestId, 'body': body},
  );

  @override
  Future<List<PrayerRoom>> loadRooms() async =>
      (await _request('GET', '$_feed/rooms') as List)
          .map((row) => PrayerRoom.fromJson(row as Map<String, dynamic>))
          .toList();

  Future<List<WaitingMember>> waitingRoom(
    String id,
    String session,
    String? greeting,
  ) async {
    final rows = await _request(
      'PUT',
      '$_feed/rooms/${Uri.encodeComponent(id)}/waiting/$session',
      body: {'greeting': greeting},
    ) as List;
    return [
      for (final row in rows.cast<Map<String, dynamic>>())
        (
          id: row['id'] as String,
          userName: row['userName'] as String,
          mine: row['mine'] == true,
          greeting: row['greeting'] as String?,
        ),
    ];
  }

  Future<void> leaveWaiting(String id, String session) async {
    await _request(
      'DELETE',
      '$_feed/rooms/${Uri.encodeComponent(id)}/waiting/$session',
    );
  }

  Future<LiveRoomParticipants> loadLiveRoomParticipants(String roomId) async {
    final data = await _request(
      'GET',
      '$_feed/rooms/${Uri.encodeComponent(roomId)}/participants',
    ) as Map<String, dynamic>;
    return (
      activeCount: data['activeCount'] as int,
      people: [
        for (final member
            in (data['people'] as List).cast<Map<String, dynamic>>())
          (
            id: member['id'] as String,
            userName: member['userName'] as String,
            name: member['name'] as String?,
            avatarVersion: member['avatarVersion'] as String?,
            mine: member['mine'] == true,
          ),
      ],
      liveStartedAt: DateTime.tryParse(data['liveStartedAt'] as String? ?? ''),
      serverNow: DateTime.tryParse(data['serverNow'] as String? ?? ''),
    );
  }

  Future<void> recordConversion(String visitor) async {
    await _request(
      'POST',
      'v1/discovery/conversion',
      body: {'visitor': visitor},
    );
  }

  Future<String> createRoomLink(String room) async {
    final data = await _request(
      'POST',
      '$_feed/rooms/${Uri.encodeComponent(room)}/link',
    ) as Map<String, dynamic>;
    return data['url'] as String;
  }

  Future<void> revokeRoomLink(String room) async {
    await _request('DELETE', '$_feed/rooms/${Uri.encodeComponent(room)}/link');
  }

  Future<String> acceptRoomLink(String token) async {
    final data = await _request(
      'POST',
      '$_feed/accept-link',
      body: {'token': token},
    ) as Map<String, dynamic>;
    return data['roomId'] as String;
  }

  Future<int> inviteToLiveRoom(
    String roomId,
    Iterable<String> accountIds,
  ) async {
    final data = await _request(
      'POST',
      '$_feed/rooms/${Uri.encodeComponent(roomId)}/live-invites',
      body: {'accountIds': accountIds.toList()},
    ) as Map<String, dynamic>;
    return data['invited'] as int;
  }

  @override
  Future<RoomAudience> loadRoomAudience(String roomId) async {
    final result = await _request(
      'GET',
      '$_feed/rooms/${Uri.encodeComponent(roomId)}/audience',
    ) as Map<String, dynamic>;
    return (
      guests: Map<String, String>.from(result['guests'] as Map),
      groupIds: List<String>.from(result['groupIds'] as List),
    );
  }

  @override
  Future<void> deleteRoom(String roomId) async =>
      _request('DELETE', '$_feed/rooms/${Uri.encodeComponent(roomId)}');

  @override
  Future<PrayerRoom> saveRoom({
    String? roomId,
    required String requestId,
    required String title,
    int? goalMinutes,
    DateTime? startsAt,
    DateTime? endsAt,
    List<String> guestIds = const [],
    List<String> groupIds = const [],
  }) async => PrayerRoom.fromJson(
    await _request(
      roomId == null ? 'POST' : 'PUT',
      roomId == null
          ? '$_feed/rooms'
          : '$_feed/rooms/${Uri.encodeComponent(roomId)}',
      body: {
        'requestId': requestId,
        'title': title,
        'goalMinutes': ?goalMinutes,
        'startsAt': ?startsAt?.toUtc().toIso8601String(),
        'endsAt': ?endsAt?.toUtc().toIso8601String(),
        'guestIds': guestIds,
        'groupIds': groupIds,
      },
    ) as Map<String, dynamic>,
  );

  @override
  Future<void> setRoomPresence(
    String id,
    String session,
    bool active,
  ) async => _request(
    active ? 'PUT' : 'DELETE',
    '$_feed/rooms/${Uri.encodeComponent(id)}/presence/${Uri.encodeComponent(session)}',
  );

  @override
  Future<List<GroupRequest>> loadGroupRequests({required bool received}) async {
    final rows = await _request(
      'GET',
      '$_feed/group-requests',
      query: {'received': received.toString()},
    ) as List;
    return rows
        .map((row) => GroupRequest.fromJson(row as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> decideGroupRequest(GroupRequest request, bool approve) async =>
      _request(
        'PUT',
        '$_feed/groups/${request.groupId}/requests/${request.id}',
        body: {'approve': approve},
      );

  @override
  Future<void> removeGroupMember(String groupId, String memberId) async =>
      _request('DELETE', '$_feed/groups/$groupId/members/$memberId');

  @override
  Future<void> joinGroup(String code) async =>
      _request('POST', '$_feed/groups/join', body: {'inviteCode': code});

  @override
  Future<void> leaveGroup(String id) async =>
      _request('DELETE', '$_feed/groups/$id/membership');

  @override
  Future<List<GroupMember>> loadGroupMembers(String id) async {
    final data = await _request('GET', '$_feed/groups/$id/members') as List;
    return data
        .map((member) => GroupMember.fromJson(member as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> transferGroupOwner(String id, String memberId) async =>
      _request('PUT', '$_feed/groups/$id/owner/$memberId');

  void dispose() => _client.close();
}
