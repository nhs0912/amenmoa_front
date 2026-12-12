import '../../app/localization/app_language.dart';

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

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
  if (await image.length() > 8 * 1024 * 1024) {
    throw const PrayerTopicFailure('8MB 이하의 사진을 선택해 주세요.');
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(
    await image.readAsBytes(),
  );
  final codec = await ui.instantiateImageCodecWithSize(
    buffer,
    getTargetSize: (width, height) => width >= height
        ? ui.TargetImageSize(width: width > 192 ? 192 : width)
        : ui.TargetImageSize(height: height > 192 ? 192 : height),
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
      final onTap = _uploading ? null : _upload;
      return Semantics(
        container: true,
        button: true,
        enabled: !_uploading,
        excludeSemantics: true,
        label: _uploading ? '프로필 사진 저장 중' : '프로필 사진 변경',
        onTap: onTap,
        child: Tooltip(
          message: '프로필 사진 변경',
          child: Stack(
            alignment: Alignment.bottomRight,
            children: [
              FeedAvatar(
                repository: widget.repository,
                memberId: member?.id,
                version: member?.avatarVersion,
                size: widget.size,
                onTap: onTap,
              ),
              Positioned(
                right: 0,
                bottom: 0,
                child: IgnorePointer(
                  child: CircleAvatar(
                    radius: 10,
                    backgroundColor: Theme.of(context).colorScheme.primary,
                    foregroundColor: Theme.of(context).colorScheme.onPrimary,
                    child: _uploading
                        ? const SizedBox.square(
                            dimension: 11,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.photo_camera_outlined, size: 12),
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
