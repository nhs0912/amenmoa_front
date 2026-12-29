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
  FeedMember member,
) async {
  final version = member.avatarVersion;
  if (version == null) return;
  final photo = repository.loadMemberAvatar(
    member.id,
    version,
    size: AvatarSize.full,
  );
  await showDialog<void>(
    context: context,
    builder: (context) => Dialog(
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: const UiText('프로필 사진'),
              trailing: IconButton(
                tooltip: AppCopy.text(context, '닫기'),
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close),
              ),
            ),
            Flexible(
              child: AspectRatio(
                aspectRatio: 1,
                child: FutureBuilder<Uint8List>(
                  future: photo,
                  builder: (context, snapshot) {
                    const error = Center(child: UiText('사진을 읽지 못했어요.'));
                    if (snapshot.hasError) return error;
                    final bytes = snapshot.data;
                    if (bytes == null) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    return InteractiveViewer(
                      child: Image.memory(
                        bytes,
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => error,
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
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
                  ? () => showProfilePhoto(context, widget.repository, member)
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
