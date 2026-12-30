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

  Future<void> position(BuildContext context, int index) async {
    final result = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                AppCopy.text(context, '사진 순서 변경'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  for (int i = 0; i < draft._items.length; i++)
                    ChoiceChip(
                      showCheckmark: false,
                      selected: i == index,
                      label: Text('${i + 1}'),
                      onSelected: (_) => Navigator.pop(context, i),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (result != null && context.mounted && result != index) {
      draft.move(index, result);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: draft,
    builder: (context, _) {
      final items = draft._items;
      final c = Theme.of(context).colorScheme;
      final add = AppCopy.text(context, '사진 추가');
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Material(
              color: c.secondaryContainer.withValues(alpha: .45),
              borderRadius: BorderRadius.circular(20),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: busy || items.length == 10 ? null : () => pick(context),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [c.primary, c.tertiary],
                          ),
                        ),
                        child: Icon(
                          Icons.add_photo_alternate_outlined,
                          color: c.onPrimary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          add,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                      Text(
                        '${items.length} / 10',
                        style: TextStyle(
                          color: c.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (items.length < 10)
                        const Icon(Icons.chevron_right_rounded),
                    ],
                  ),
                ),
              ),
            ),
            if (items.isNotEmpty) ...[
              const SizedBox(height: 8),
              if (draft.active >= 0)
                LinearProgressIndicator(
                  value: (draft.active + 1) / items.length,
                ),
              LayoutBuilder(
                builder: (context, box) {
                  final cols = (box.maxWidth / 100).floor().clamp(2, 5);
                  final width = (box.maxWidth - (cols - 1) * 6) / cols;
                  Widget image(_Item item) => _ImageTile(
                    load: () =>
                        item.file?.readAsBytes() ??
                        repository.topicPhoto(
                          draft.topic!.id,
                          item.id!,
                          'THUMB',
                        ),
                    thumb: true,
                  );
                  Widget tile(int i) {
                    final item = items[i];
                    return DragTarget<_Item>(
                      key: ObjectKey(item),
                      onWillAcceptWithDetails: (d) =>
                          !busy && items.contains(d.data) && item != d.data,
                      onAcceptWithDetails: (d) =>
                          draft.move(items.indexOf(d.data), i),
                      builder: (context, over, _) {
                        final radius = BorderRadius.circular(15);
                        return LongPressDraggable<_Item>(
                          data: item,
                          maxSimultaneousDrags: busy ? 0 : 1,
                          feedback: Material(
                            elevation: 10,
                            borderRadius: radius,
                            clipBehavior: Clip.antiAlias,
                            child: SizedBox.square(
                              dimension: width,
                              child: image(item),
                            ),
                          ),
                          childWhenDragging: DecoratedBox(
                            decoration: BoxDecoration(
                              color: c.secondaryContainer,
                              borderRadius: radius,
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: radius,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                GestureDetector(
                                  onTap: busy || items.length < 2
                                      ? null
                                      : () => position(context, i),
                                  child: image(item),
                                ),
                                Positioned(
                                  left: 6,
                                  top: 7,
                                  child: IgnorePointer(
                                    child: _Badge('${i + 1}'),
                                  ),
                                ),
                                Positioned(
                                  right: 0,
                                  top: 0,
                                  child: IconButton(
                                    tooltip: AppCopy.text(context, '사진 삭제'),
                                    onPressed: busy
                                        ? null
                                        : () => draft.remove(i),
                                    icon: const CircleAvatar(
                                      radius: 13,
                                      backgroundColor: Colors.black54,
                                      child: Icon(
                                        Icons.close,
                                        size: 16,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                                if (i == 0)
                                  Positioned(
                                    left: 6,
                                    bottom: 6,
                                    child: IgnorePointer(
                                      child: _Badge(
                                        AppCopy.text(context, '대표 사진'),
                                      ),
                                    ),
                                  ),
                                if (item.failed)
                                  const Center(
                                    child: Icon(Icons.error, color: Colors.red),
                                  ),
                                if (draft.active == i)
                                  const Center(
                                    child: CircularProgressIndicator(
                                      color: Colors.white,
                                    ),
                                  ),
                                if (over.isNotEmpty)
                                  IgnorePointer(
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        borderRadius: radius,
                                        border: Border.all(
                                          width: 4,
                                          color: c.primary,
                                        ),
                                        color: c.primary.withValues(alpha: .25),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    );
                  }

                  return Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (int i = 0; i < items.length; i++)
                        SizedBox.square(
                          key: ObjectKey(items[i]),
                          dimension: width,
                          child: tile(i),
                        ),
                      if (items.length < 10)
                        SizedBox.square(
                          dimension: width,
                          child: IconButton.filledTonal(
                            style: IconButton.styleFrom(
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(15),
                              ),
                            ),
                            tooltip: add,
                            onPressed: busy ? null : () => pick(context),
                            icon: const Icon(Icons.add_rounded, size: 30),
                          ),
                        ),
                    ],
                  );
                },
              ),
              if (items.length > 1)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    AppCopy.text(context, '길게 눌러 옮기거나 탭해서 순서를 선택하세요.'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
            ],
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
