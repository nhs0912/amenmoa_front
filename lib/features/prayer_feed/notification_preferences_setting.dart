import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/localization/app_language.dart';
import '../prayer_topics/data/prayer_topic_repository.dart';
import 'prayer_notification.dart';

class NotificationPreferencesSetting extends StatefulWidget {
  const NotificationPreferencesSetting({super.key, required this.repository});

  final ApiPrayerTopicRepository repository;

  @override
  State<NotificationPreferencesSetting> createState() =>
      _NotificationPreferencesSettingState();
}

class _NotificationPreferencesSettingState
    extends State<NotificationPreferencesSetting> {
  PrayerNotificationPreferences? _preferences;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_update());
  }

  Future<void> _update([PrayerNotificationPreferences? preferences]) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = preferences == null
          ? await widget.repository.loadNotificationPreferences()
          : await widget.repository.saveNotificationPreferences(preferences);
      if (mounted) setState(() => _preferences = result);
    } on Object {
      if (mounted) {
        setState(
          () => _error = preferences == null
              ? '알림 설정을 불러오지 못했어요.'
              : '알림 설정을 저장하지 못했어요.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final preferences = _preferences;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const UiText('받을 푸시 알림', style: TextStyle(fontWeight: FontWeight.bold)),
        const UiText('푸시를 꺼도 앱의 알림함에서 소식을 볼 수 있어요.'),
        if (preferences != null) ...[
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const UiText('모임 초대'),
            subtitle: const UiText('새 모임에 초대받았을 때 알려드려요.'),
            value: preferences.groupInvite,
            onChanged: _busy
                ? null
                : (enabled) => _update(
                    PrayerNotificationPreferences(
                      groupInvite: enabled,
                      comments: preferences.comments,
                      roomStart: preferences.roomStart,
                    ),
                  ),
          ),
          const Divider(height: 1),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const UiText('댓글·답글'),
            subtitle: const UiText('내 기도제목의 댓글과 내 댓글의 답글을 알려드려요.'),
            value: preferences.comments,
            onChanged: _busy
                ? null
                : (enabled) => _update(
                    PrayerNotificationPreferences(
                      groupInvite: preferences.groupInvite,
                      comments: enabled,
                      roomStart: preferences.roomStart,
                    ),
                  ),
          ),
          const Divider(height: 1),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const UiText('기도방 시작'),
            subtitle: const UiText('초대받았거나 참여 중인 모임의 기도방이 열리면 알려드려요.'),
            value: preferences.roomStart,
            onChanged: _busy
                ? null
                : (enabled) => _update(
                    PrayerNotificationPreferences(
                      groupInvite: preferences.groupInvite,
                      comments: preferences.comments,
                      roomStart: enabled,
                    ),
                  ),
          ),
        ],
        if (_busy) const LinearProgressIndicator(),
        if (_error case final error?) ...[
          UiText(error),
          if (preferences == null)
            TextButton(onPressed: _update, child: const UiText('다시 시도')),
        ],
      ],
    );
  }
}
