import 'package:flutter/services.dart' show rootBundle;
import 'package:amenmoa_front/features/prayer_feed/feed_presentation.dart';

import 'dart:convert';
import 'dart:typed_data';

import 'package:amenmoa_front/features/prayer_feed/prayer_feed.dart';
import 'package:amenmoa_front/features/prayer_feed/topic_composer_page.dart';
import 'package:amenmoa_front/features/prayer_feed/topic_photos.dart';
import 'package:amenmoa_front/features/prayer_topics/data/prayer_topic_repository.dart';
import 'package:amenmoa_front/app/theme/app_theme.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() => runApp(
  MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.light,
    darkTheme: AppTheme.dark,
    home: const Preview(),
  ),
);

class Preview extends StatefulWidget {
  const Preview({super.key});
  @override
  State<Preview> createState() => _PreviewState();
}

class _PreviewState extends State<Preview> {
  final photos = <String, Uint8List>{};
  FeedTopic? result;
  late final api = ApiPrayerTopicRepository(
    baseUri: Uri.parse('https://preview.invalid'),
    accessToken: () async => 'demo',
    isSignedIn: () => true,
    httpClient: MockClient((req) async {
      final path = req.url.pathSegments;
      if (path.last == 'following') {
        return http.Response(
          '[{"nickname":"grace","id":"77","avatarVersion":"demo"}]',
          200,
        );
      }
      if (path.last == 'avatar') {
        return http.Response.bytes(
          (await rootBundle.load('assets/design/prayer-forest.jpg')).buffer
              .asUint8List(),
          200,
        );
      }
      if (path.last == 'photos' && req.method == 'POST') {
        final id = '${photos.length + 1}';
        photos[id] = req.bodyBytes;
        return http.Response(jsonEncode({'id': id}), 200);
      }
      if (req.method == 'GET' && photos.containsKey(path.last)) {
        return http.Response.bytes(photos[path.last]!, 200);
      }
      if (path.last == 'prayer-feed' && req.method == 'POST') {
        final data =
            jsonDecode(utf8.decode(req.bodyBytes)) as Map<String, dynamic>;
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              ...data,
              'tagMembers': {
                '@grace': {'id': '77', 'avatarVersion': 'demo'},
              },
              'id': '1',
              'mine': true,
              'author': 'preview',
              'createdAt': DateTime.now().toIso8601String(),
            }),
          ),
          201,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      return http.Response('{"items":[]}', 200);
    }),
  );
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('아멘모아 · 사진 테스트')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            '이 화면에서 작성한 글과 사진은 서버로 전송되지 않아요. 새로고침하면 사라져요. 태그에 @grace 를 입력해 보세요.',
          ),
          const SizedBox(height: 20),
          if (result case final topic?) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      topic.title,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    Text(topic.body),
                    Wrap(
                      children: [
                        for (final tag in topic.tags) FeedTag(api, topic, tag),
                      ],
                    ),
                    if (topic.photoIds.isNotEmpty)
                      TopicGallery(api, topic, key: ObjectKey(topic)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
          FilledButton.icon(
            onPressed: () {
              setState(() {
                result = null;
                photos.clear();
              });
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => TopicComposerPage(
                    repository: api,
                    onPublished: (t) => setState(() => result = t),
                  ),
                ),
              );
            },
            icon: const Icon(Icons.add_photo_alternate_outlined),
            label: Text(result == null ? '사진과 함께 기도제목 쓰기' : '다시 테스트하기'),
          ),
        ],
      ),
    ),
  );
}
