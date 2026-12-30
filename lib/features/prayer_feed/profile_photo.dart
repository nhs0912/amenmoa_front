import 'dart:async';

import '../../app/localization/app_language.dart';

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../prayer_topics/data/prayer_topic_repository.dart';
import 'feed_presentation.dart';
import 'prayer_feed.dart';

Future<Uint8List?> pickProfilePhoto() async {
  final image = await openFile(
    acceptedTypeGroups: const [
      XTypeGroup(
        label: '이미지',
        extensions: ['png', 'jpg', 'jpeg', 'webp'],
        mimeTypes: ['image/png', 'image/jpeg', 'image/webp'],
        uniformTypeIdentifiers: ['public.image'],
      ),
    ],
  );
  if (image == null) return null;
  return preparePhoto(image);
}

Future<Uint8List> preparePhoto(XFile image) async {
  if (await image.length() > 10 * 1024 * 1024) {
    throw const PrayerTopicFailure('10MB 이하의 사진을 선택해 주세요.');
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(
    await image.readAsBytes(),
  );
  final codec = await ui.instantiateImageCodecWithSize(
    buffer,
    getTargetSize: (width, height) => width >= height
        ? ui.TargetImageSize(width: width > 2048 ? 2048 : width)
        : ui.TargetImageSize(height: height > 2048 ? 2048 : height),
  );
  try {
    final frame = await codec.getNextFrame();
    try {
      final data = await frame.image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw const PrayerTopicFailure('사진을 읽지 못했어요.');
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } finally {
      frame.image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

Future<void> showProfilePhoto(
  BuildContext context,
  PrayerFeedRepository repository,
  FeedMember member, {
  VoidCallback? onChange,
}) async {
  final version = member.avatarVersion;
  if (version == null) return;
  await showMemberPhoto(
    context,
    repository,
    member.id,
    member.userName,
    version,
    onChange: member.mine ? onChange : null,
  );
}

Future<void> showMemberPhoto(
  BuildContext context,
  PrayerFeedRepository repository,
  String memberId,
  String userName,
  String version, {
  VoidCallback? onChange,
}) async {
  await showGeneralDialog<void>(
    context: context,
    barrierLabel: AppCopy.text(context, '닫기'),
    barrierColor: Colors.black,
    barrierDismissible: true,
    transitionDuration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 220),
    transitionBuilder: (_, animation, _, child) => FadeTransition(
      opacity: animation,
      child: ScaleTransition(
        scale: animation.drive(
          Tween(
            begin: .96,
            end: 1.0,
          ).chain(CurveTween(curve: Curves.easeOutCubic)),
        ),
        child: child,
      ),
    ),
    pageBuilder: (_, _, _) => _PhotoViewer(
      userName: userName,
      load: () =>
          repository.loadMemberAvatar(memberId, version, size: AvatarSize.full),
      onChange: onChange,
    ),
  );
}

Future<void> openGallery(
  BuildContext context,
  PrayerFeedRepository repository,
  FeedTopic topic,
  int index, {
  List<String>? photoIds,
}) {
  final ids = photoIds ?? topic.photoIds;
  // Keep originals scoped to this dialog, not the account or the feed.
  final cache = <int, Future<Uint8List>>{};
  Future<Uint8List> fetch(int i) => cache.putIfAbsent(
    i,
    () => repository.topicPhoto(topic.id, ids[i], 'FULL'),
  );
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black,
    builder: (_) => StatefulBuilder(
      builder: (context, refresh) {
        final page = index;
        return _PhotoViewer(
          userName: '${page + 1} / ${ids.length}',
          page: page,
          count: ids.length,
          onSlide: (delta) {
            final next = page + delta;
            if (next >= 0 && next < ids.length) {
              refresh(() => index = next);
            }
          },
          load: () async {
            cache.removeWhere((i, _) => (i - page).abs() > 1);
            final request = fetch(page);
            try {
              final bytes = await request;
              if (context.mounted && index == page) {
                for (final i in [page + 1, page - 1]) {
                  if (i < 0 || i >= ids.length) continue;
                  final adjacent = fetch(i);
                  adjacent.then<void>(
                    (data) {
                      if (context.mounted && cache[i] == adjacent) {
                        precacheImage(
                          MemoryImage(data),
                          context,
                          onError: (_, _) {},
                        );
                      }
                    },
                    onError: (Object error) {
                      if (cache[i] == adjacent) cache.remove(i);
                    },
                  );
                }
              }
              return bytes;
            } catch (_) {
              if (cache[page] == request) cache.remove(page);
              rethrow;
            }
          },
        );
      },
    ),
  );
}

class _PhotoViewer extends StatefulWidget {
  final int page, count;
  final ValueChanged<int>? onSlide;
  const _PhotoViewer({
    this.onSlide,
    this.page = 0,
    this.count = 1,
    required this.userName,
    required this.load,
    this.onChange,
  });
  final String userName;
  final Future<Uint8List> Function() load;
  final VoidCallback? onChange;

  @override
  State<_PhotoViewer> createState() => _PhotoViewerState();
}

mixin GalleryControls<T extends StatefulWidget> on State<T> {
  Timer? _hide;
  bool controlsVisible = true;
  void reveal() {
    _hide?.cancel();
    if (!controlsVisible) setState(() => controlsVisible = true);
    _hide = Timer(const Duration(seconds: 2), () {
      if (mounted && !MediaQuery.accessibleNavigationOf(context)) {
        setState(() => controlsVisible = false);
      }
    });
  }

  @override
  void initState() {
    super.initState();
    reveal();
  }

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }
}

class _PhotoViewerState extends State<_PhotoViewer>
    with SingleTickerProviderStateMixin, GalleryControls {
  late Future<Uint8List> _photo = widget.load();
  final _transform = TransformationController();
  late final AnimationController _zoom =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 200),
      )..addListener(
        () => _transform.value = _tween.transform(
          Curves.easeOutCubic.transform(_zoom.value),
        ),
      );
  final _tween = Matrix4Tween();
  Offset _tap = Offset.zero;
  double? _drag;
  double _dx = 0;
  bool get _zoomed => _transform.value.getMaxScaleOnAxis() > 1.01;

  double direction = 1;
  @override
  void didUpdateWidget(_PhotoViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.page == oldWidget.page) return;
    reveal();
    direction = widget.page > oldWidget.page ? 1 : -1;
    _zoom.stop();
    _transform.value = Matrix4.identity();
    _photo = widget.load();
  }

  @override
  void dispose() {
    _zoom.dispose();
    _transform.dispose();
    super.dispose();
  }

  void _toggle(Offset focus) {
    final end = Matrix4.identity();
    if (!_zoomed) {
      end
        ..translateByDouble(-focus.dx, -focus.dy, 0, 1)
        ..scaleByDouble(2, 2, 1, 1);
    }
    _zoom.stop();
    if (MediaQuery.disableAnimationsOf(context)) {
      _transform.value = end;
      return;
    }
    _tween
      ..begin = _transform.value
      ..end = end;
    _zoom.forward(from: 0);
  }

  Widget _retry() => Center(
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const UiText('사진을 읽지 못했어요.', style: TextStyle(color: Colors.white70)),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            onPressed: () => setState(() {
              _zoom.stop();
              _transform.value = Matrix4.identity();
              _photo = widget.load();
            }),
            icon: const Icon(Icons.refresh_rounded),
            label: const UiText('다시 시도'),
          ),
        ],
      ),
    ),
  );

  Widget _header(Uint8List? bytes) => Row(
    children: [
      if (bytes != null) ...[
        Container(
          width: 40,
          height: 40,
          padding: const EdgeInsets.all(2),
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: SweepGradient(
              colors: [Color(0xFF58E2BE), Color(0xFFFADE91), Color(0xFF58E2BE)],
            ),
          ),
          child: CircleAvatar(
            backgroundColor: const Color(0xFF111817),
            child: ClipOval(
              child: Image.memory(
                bytes,
                width: 32,
                height: 32,
                fit: BoxFit.cover,
                cacheWidth: 96,
                gaplessPlayback: true,
                excludeFromSemantics: true,
                errorBuilder: (_, _, _) => const Icon(Icons.person_outline),
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
      ],
      Expanded(
        child: Text(
          widget.onSlide == null ? '@${widget.userName}' : widget.userName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      IconButton.filled(
        tooltip: AppCopy.text(context, '닫기'),
        style: IconButton.styleFrom(
          backgroundColor: Colors.white12,
          foregroundColor: Colors.white,
        ),
        onPressed: () => Navigator.pop(context),
        icon: const Icon(Icons.close_rounded),
      ),
    ],
  );

  Widget _image(Uint8List bytes) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: widget.onSlide == null ? null : reveal,
    onDoubleTapDown: (event) => _tap = event.localPosition,
    onDoubleTap: () => _toggle(_tap),
    child: InteractiveViewer(
      transformationController: _transform,
      onInteractionStart: (details) {
        _zoom.stop();
        _dx = 0;
        _drag = !_zoomed && details.pointerCount == 1 ? 0 : null;
      },
      onInteractionUpdate: (details) {
        if (_zoomed || details.pointerCount != 1 || details.scale != 1) {
          _drag = null;
        } else if (_drag != null) {
          _dx += details.focalPointDelta.dx;
          _drag = _drag! + details.focalPointDelta.dy;
        }
      },
      onInteractionEnd: (_) {
        if (_drag != null && !_zoomed) {
          if (_dx.abs() > 60 && _dx.abs() > _drag!.abs()) {
            widget.onSlide?.call(_dx < 0 ? 1 : -1);
          } else if (_drag! > 72) {
            Navigator.pop(context);
          }
        }
        _drag = null;
      },
      child: AnimatedSwitcher(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 220),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: Offset(
                child.key == ObjectKey(bytes)
                    ? direction * .22
                    : -direction * .22,
                0,
              ),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        ),
        child: Center(
          key: ObjectKey(bytes),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: Image.memory(
              bytes,
              fit: BoxFit.contain,
              filterQuality: FilterQuality.medium,
              semanticLabel: AppCopy.text(
                context,
                widget.onSlide == null ? '프로필 사진' : '기도 사진',
              ),
              errorBuilder: (_, _, _) => _retry(),
            ),
          ),
        ),
      ),
    ),
  );

  void _change() {
    Navigator.pop(context);
    widget.onChange!();
  }

  Widget _controls(Size size, {bool compact = false}) => Flex(
    direction: compact ? Axis.vertical : Axis.horizontal,
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      if (widget.onChange != null) ...[
        if (compact)
          IconButton.filled(
            style: IconButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: const Color(0xFF132822),
            ),
            onPressed: _change,
            tooltip: AppCopy.text(context, '프로필 사진 변경'),
            icon: const Icon(Icons.photo_camera_outlined),
          )
        else
          Flexible(
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: const Color(0xFF132822),
                minimumSize: const Size(156, 44),
                shape: const StadiumBorder(),
              ),
              onPressed: _change,
              icon: const Icon(Icons.photo_camera_outlined, size: 19),
              label: const UiText('프로필 사진 변경'),
            ),
          ),
        const SizedBox.square(dimension: 8),
      ],
      ValueListenableBuilder(
        valueListenable: _transform,
        builder: (context, _, _) => IconButton.filled(
          style: IconButton.styleFrom(
            backgroundColor: Colors.white12,
            foregroundColor: Colors.white,
          ),
          tooltip: AppCopy.text(context, _zoomed ? '원래 크기로' : '사진 확대'),
          onPressed: () => _toggle(size.center(Offset.zero)),
          icon: Icon(_zoomed ? Icons.zoom_out_rounded : Icons.zoom_in_rounded),
        ),
      ),
    ],
  );

  Widget _pageDots() => Align(
    alignment: Alignment.bottomCenter,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Material(
        color: Colors.black54,
        borderRadius: BorderRadius.circular(24),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < widget.count; i++)
              Semantics(
                selected: i == widget.page,
                label: '${i + 1} / ${widget.count}',
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => widget.onSlide!(i - widget.page),
                  child: SizedBox(
                    width: 36,
                    height: 44,
                    child: Icon(
                      Icons.circle,
                      size: i == widget.page ? 12 : 8,
                      color: i == widget.page ? Colors.white : Colors.white54,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );

  Widget _content(AsyncSnapshot<Uint8List> snapshot) {
    final bytes = snapshot.data;
    if (snapshot.hasError) return _retry();
    if (bytes == null) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        final compact = box.maxHeight < 400 && box.maxWidth > 480;
        final area = compact
            ? Size(box.maxWidth - 64, box.maxHeight)
            : Size(box.maxWidth, box.maxHeight - 64);
        return Stack(
          children: [
            Positioned.fill(
              right: compact ? 64 : 0,
              bottom: compact ? 0 : 64,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _image(bytes),
                  if (widget.count > 1 && controlsVisible && !_zoomed)
                    _pageDots(),
                ],
              ),
            ),
            if (compact)
              Align(
                alignment: Alignment.centerRight,
                child: _controls(area, compact: true),
              )
            else
              Align(alignment: Alignment.bottomCenter, child: _controls(area)),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xFF0B100F),
    child: FutureBuilder<Uint8List>(
      future: _photo,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        return Stack(
          fit: StackFit.expand,
          children: [
            if (bytes != null)
              ExcludeSemantics(
                child: ImageFiltered(
                  imageFilter: ui.ImageFilter.blur(
                    sigmaX: 42,
                    sigmaY: 42,
                    tileMode: ui.TileMode.clamp,
                  ),
                  child: Image.memory(
                    bytes,
                    cacheWidth: 96,
                    gaplessPlayback: true,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
              ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xD0080D0C),
                    Color(0x85080D0C),
                    Color(0xED080D0C),
                  ],
                ),
              ),
            ),
            SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 900),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    child: Column(
                      children: [
                        _header(bytes),
                        const SizedBox(height: 8),
                        Expanded(child: _content(snapshot)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}

class ProfilePhotoButton extends StatefulWidget {
  const ProfilePhotoButton({
    super.key,
    required this.repository,
    this.size = 56,
  });

  final PrayerFeedRepository repository;
  final double size;

  @override
  State<ProfilePhotoButton> createState() => _ProfilePhotoButtonState();
}

class _ProfilePhotoButtonState extends State<ProfilePhotoButton> {
  late Future<FeedMember> _member = widget.repository.loadMember(null);
  bool _uploading = false;

  Future<void> _upload() async {
    setState(() => _uploading = true);
    try {
      final photo = await pickProfilePhoto();
      if (!mounted || photo == null) return;
      final member = await widget.repository.setMyAvatar(photo);
      if (mounted) setState(() => _member = Future.value(member));
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: UiErrorText(
            error is PrayerTopicFailure ? error.message : '프로필 사진을 저장하지 못했어요.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<FeedMember>(
    future: _member,
    builder: (context, snapshot) {
      final member = snapshot.data;
      final hasPhoto = member != null && member.avatarVersion != null;
      return Stack(
        alignment: Alignment.bottomRight,
        children: [
          Tooltip(
            message: AppCopy.text(context, hasPhoto ? '프로필 사진' : '프로필 사진 변경'),
            child: FeedAvatar(
              repository: widget.repository,
              memberId: member?.id,
              version: member?.avatarVersion,
              size: widget.size,
              onTap: hasPhoto
                  ? () => showProfilePhoto(
                      context,
                      widget.repository,
                      member,
                      onChange: _uploading ? null : _upload,
                    )
                  : _uploading
                  ? null
                  : _upload,
            ),
          ),
          if (hasPhoto || _uploading)
            Positioned(
              right: 0,
              bottom: 0,
              child: IconButton.filled(
                style: IconButton.styleFrom(
                  fixedSize: const Size.square(28),
                  minimumSize: const Size.square(28),
                  padding: EdgeInsets.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                tooltip: AppCopy.text(context, '프로필 사진 변경'),
                onPressed: _uploading ? null : _upload,
                icon: _uploading
                    ? const SizedBox.square(
                        dimension: 12,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.photo_camera_outlined, size: 16),
              ),
            ),
        ],
      );
    },
  );
}

List<Widget> photoArrows(
  BuildContext context,
  int index,
  int count,
  ValueChanged<int> navigate,
) => [
  for (final delta in [-1, 1])
    if (index + delta >= 0 && index + delta < count)
      Align(
        alignment: delta < 0 ? Alignment.centerLeft : Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: IconButton(
            tooltip: AppCopy.text(context, delta < 0 ? '이전 사진' : '다음 사진'),
            onPressed: () => navigate(delta),
            icon: DecoratedBox(
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0xEDFFFFFF),
                boxShadow: [
                  BoxShadow(
                    blurRadius: 9,
                    color: Colors.black26,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: Icon(
                  delta < 0
                      ? Icons.chevron_left_rounded
                      : Icons.chevron_right_rounded,
                  color: Color(0xFF173F35),
                  size: 24,
                ),
              ),
            ),
          ),
        ),
      ),
];
