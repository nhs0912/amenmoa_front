import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/localization/app_language.dart';
import '../prayer_topics/data/prayer_topic_repository.dart';
import 'prayer_feed.dart';
import 'profile_photo.dart';

class _Item {
  _Item(this.id, this.file);
  String? id;
  final XFile? file;
  bool failed = false;
}

class PhotoDraft extends ChangeNotifier {
  PhotoDraft(this.topic)
    : _items = [
        for (final id in topic?.photoIds ?? const <String>[]) _Item(id, null),
      ];
  final FeedTopic? topic;
  final List<_Item> _items;
  bool _disposed = false;
  int active = -1;
  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void add(List<XFile> files) {
    if (_disposed) return;
    if (files.length + _items.length > 10) {
      throw const PrayerTopicFailure('사진은 최대 10장까지 선택할 수 있어요.');
    }
    _items.addAll(files.map((f) => _Item(null, f)));
    notifyListeners();
  }

  void remove(int i) {
    _items.removeAt(i);
    notifyListeners();
  }

  void move(int a, int b) {
    _items.insert(b, _items.removeAt(a));
    notifyListeners();
  }

  Future<List<String>> upload(PrayerFeedRepository repository) async {
    final ids = <String>[];
    for (final item in _items) {
      if (_disposed) break;
      if (item.id == null) {
        active = ids.length;
        item.failed = false;
        notifyListeners();
        try {
          final data = await preparePhoto(item.file!);
          if (data.length > 10485760) {
            throw const PrayerTopicFailure('10MB 이하의 사진을 선택해 주세요.');
          }
          item.id = await repository.uploadTopicPhoto(data);
        } catch (_) {
          item.failed = true;
          rethrow;
        } finally {
          active = -1;
          if (!_disposed) notifyListeners();
        }
      }
      ids.add(item.id!);
    }
    return ids;
  }
}

class PhotoStrip extends StatelessWidget {
  const PhotoStrip(this.draft, this.repository, this.busy, {super.key});
  final PhotoDraft draft;
  final PrayerFeedRepository repository;
  final bool busy;
  Future<void> pick(BuildContext context) async {
    try {
      FocusManager.instance.primaryFocus?.unfocus();
      final files = await openFiles(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'Photos',
            extensions: ['jpg', 'jpeg', 'png', 'webp'],
            mimeTypes: ['image/jpeg', 'image/png', 'image/webp'],
            uniformTypeIdentifiers: ['public.image'],
          ),
        ],
      );
      for (final file in files) {
        if (await file.length() > 10485760) {
          throw const PrayerTopicFailure('10MB 이하의 사진을 선택해 주세요.');
        }
      }
      if (context.mounted && !busy) draft.add(files);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppCopy.text(
                context,
                e is PrayerTopicFailure ? e.message : '사진을 읽지 못했어요.',
              ),
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: draft,
    builder: (context, _) {
      final items = draft._items;
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(
          children: [
            Row(
              children: [
                FilledButton.tonalIcon(
                  onPressed: busy || items.length >= 10
                      ? null
                      : () => pick(context),
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  label: Text(AppCopy.text(context, '사진 추가')),
                ),
                const Spacer(),
                Text(
                  draft.active >= 0
                      ? '${draft.active + 1} / ${items.length}'
                      : '${items.length} / 10',
                ),
              ],
            ),
            if (items.length > 1 && !busy)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    AppCopy.text(context, '사진을 길게 눌러 순서를 바꿀 수 있어요.'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ),
            if (draft.active >= 0)
              LinearProgressIndicator(value: draft.active / items.length),
            if (items.isNotEmpty)
              SizedBox(
                height: 106,
                child: ReorderableListView.builder(
                  scrollDirection: Axis.horizontal,
                  buildDefaultDragHandles: false,
                  itemCount: items.length,
                  onReorderItem: (a, b) {
                    if (!busy) draft.move(a, b);
                  },
                  itemBuilder: (context, i) {
                    final item = items[i];
                    return ReorderableDelayedDragStartListener(
                      key: ObjectKey(item),
                      enabled: !busy,
                      index: i,
                      child: Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: SizedBox(
                            width: 100,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                _ImageTile(
                                  load: () =>
                                      item.file?.readAsBytes() ??
                                      repository.topicPhoto(
                                        draft.topic!.id,
                                        item.id!,
                                        'THUMB',
                                      ),
                                  thumb: true,
                                ),
                                Positioned(
                                  left: 6,
                                  top: 6,
                                  child: _Badge('${i + 1}'),
                                ),
                                Positioned(
                                  right: 0,
                                  top: 0,
                                  child: IconButton.filled(
                                    tooltip: AppCopy.text(context, '사진 삭제'),
                                    style: IconButton.styleFrom(
                                      backgroundColor: Colors.black54,
                                      foregroundColor: Colors.white,
                                    ),
                                    onPressed: busy
                                        ? null
                                        : () => draft.remove(i),
                                    icon: const Icon(Icons.close, size: 18),
                                  ),
                                ),
                                if (item.failed)
                                  const Align(
                                    alignment: Alignment.bottomCenter,
                                    child: Icon(Icons.error, color: Colors.red),
                                  ),
                                if (draft.active == i)
                                  const Center(
                                    child: CircularProgressIndicator(
                                      color: Colors.white,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      );
    },
  );
}

class _Badge extends StatelessWidget {
  const _Badge(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.black54,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.bold,
        ),
      ),
    ),
  );
}

class _ImageTile extends StatefulWidget {
  const _ImageTile({required this.load, this.thumb = false, super.key});
  final Future<Uint8List> Function() load;
  final bool thumb;
  @override
  State<_ImageTile> createState() => _ImageTileState();
}

class _ImageTileState extends State<_ImageTile> {
  late Future<Uint8List> bytes = widget.load();
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    child: FutureBuilder(
      future: bytes,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: IconButton(
              tooltip: AppCopy.text(context, '다시 시도'),
              onPressed: () => setState(() => bytes = widget.load()),
              icon: const Icon(Icons.refresh),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        return Image.memory(
          snapshot.data!,
          cacheWidth: widget.thumb ? 240 : null,
          fit: widget.thumb ? BoxFit.cover : BoxFit.contain,
          errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined),
        );
      },
    ),
  );
}

class TopicGallery extends StatefulWidget {
  const TopicGallery(this.repository, this.topic, {super.key});
  final PrayerFeedRepository repository;
  final FeedTopic topic;
  @override
  State<TopicGallery> createState() => _TopicGalleryState();
}

class _TopicGalleryState extends State<TopicGallery> {
  int current = 0;
  @override
  Widget build(BuildContext context) {
    final topic = widget.topic;
    final ids = topic.photoIds;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 440),
            child: AspectRatio(
              aspectRatio: 1.18,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    PageView.builder(
                      itemCount: ids.length,
                      onPageChanged: (i) => setState(() => current = i),
                      itemBuilder: (context, i) => Semantics(
                        button: true,
                        label:
                            '${AppCopy.text(context, "기도 사진")} ${i + 1} / ${ids.length}',
                        child: GestureDetector(
                          onTap: () =>
                              openGallery(context, widget.repository, topic, i),
                          child: _ImageTile(
                            key: ValueKey(ids[i]),
                            load: () => widget.repository.topicPhoto(
                              topic.id,
                              ids[i],
                              'FEED',
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (ids.length > 1)
                      Positioned(
                        right: 12,
                        top: 12,
                        child: IgnorePointer(
                          child: _Badge('${current + 1} / ${ids.length}'),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (ids.length > 1)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (int i = 0; i < ids.length; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    margin: const EdgeInsets.symmetric(
                      horizontal: 2,
                      vertical: 8,
                    ),
                    height: 6,
                    width: current == i ? 16 : 6,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(6),
                      color: current == i
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
