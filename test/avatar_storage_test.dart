import 'dart:typed_data';

import 'package:amenmoa_front/features/prayer_feed/prayer_feed.dart';
import 'package:amenmoa_front/features/prayer_topics/data/prayer_topic_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test(
    'avatar upload uses binary and full photos never reuse thumbnails',
    () async {
      final calls = <String>[];
      final png = Uint8List.fromList([137, 80, 78, 71]);
      final api = ApiPrayerTopicRepository(
        baseUri: Uri.parse('https://example.org'),
        accessToken: () async => 'test',
        isSignedIn: () => true,
        httpClient: MockClient((req) async {
          expect(req.headers['Authorization'], 'Bearer test');
          if (req.method == 'PUT') {
            expect(req.url.path, '/api/v1/prayer-feed/members/me/avatar/photo');
            expect(req.bodyBytes, png);
            expect(req.headers['Content-Type'], 'image/png');
            return http.Response(
              '{"id":"1","userName":"sample","mine":true,"followed":false,"followers":0,"following":0,"avatarVersion":"v1"}',
              200,
            );
          }
          calls.add(req.url.queryParameters['size']!);
          return http.Response.bytes([1], 200);
        }),
      );
      final member = await api.setMyAvatar(png);
      for (final size in [
        AvatarSize.small,
        AvatarSize.small,
        AvatarSize.profile,
        AvatarSize.full,
        AvatarSize.full,
      ]) {
        await api.loadMemberAvatar(
          member.id,
          member.avatarVersion!,
          size: size,
        );
      }
      expect(calls, ['SMALL', 'PROFILE', 'FULL', 'FULL']);
    },
  );
}
