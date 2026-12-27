import 'dart:async';

import 'package:material_ui/material_ui.dart';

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
        if (preferences != null) ...[
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const UiText('알림함 미리보기'),
            subtitle: const UiText('알림함에서 기도제목과 댓글 일부를 미리 보여드려요.'),
            value: preferences.notificationPreviews,
            onChanged: _busy
                ? null
                : (enabled) => _update(
                    preferences.copyWith(notificationPreviews: enabled),
                  ),
          ),
          const Divider(height: 1),
          DropdownButtonFormField<PushPreviewMode>(
            key: ValueKey(preferences.effectivePushPreviewMode),
            initialValue: preferences.effectivePushPreviewMode,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: AppCopy.text(context, '잠금 화면 알림 미리보기'),
            ),
            items: [
              for (final mode in PushPreviewMode.values)
                DropdownMenuItem(value: mode, child: UiText(mode.label)),
            ],
            onChanged: _busy
                ? null
                : (mode) {
                    if (mode == null) return;
                    unawaited(widget.repository.refreshExistingPushKeys());
                    unawaited(
                      _update(preferences.copyWith(pushPreviewMode: mode)),
                    );
                  },
          ),
          const Divider(height: 1),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const UiText('새 팔로워 알림 받기'),
            subtitle: const UiText('다른 사람이 나를 팔로우하면 알려드려요.'),
            value: preferences.followAlerts,
            onChanged: _busy
                ? null
                : (enabled) =>
                      _update(preferences.copyWith(followAlerts: enabled)),
          ),
          const Divider(height: 1),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const UiText('기도 시작 알림 보내기'),
            subtitle: const UiText(
              '다른 사람의 기도제목으로 타이머를 시작하면 작성자에게 내 userName을 알려드려요.',
            ),
            value: preferences.sharePrayerStart,
            onChanged: _busy
                ? null
                : (enabled) =>
                      _update(preferences.copyWith(sharePrayerStart: enabled)),
          ),
          const Divider(height: 1),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const UiText('내 기도제목에 새 하트'),
            subtitle: const UiText('누군가 내 기도제목에 하트를 누르면 알려드려요.'),
            value: preferences.heartAlerts,
            onChanged: _busy
                ? null
                : (enabled) =>
                      _update(preferences.copyWith(heartAlerts: enabled)),
          ),
          const Divider(height: 1),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const UiText('기도 시작 알림 받기'),
            subtitle: const UiText('다른 사람이 내 기도제목으로 기도를 시작하면 알려드려요.'),
            value: preferences.timerStartAlerts,
            onChanged: _busy
                ? null
                : (enabled) =>
                      _update(preferences.copyWith(timerStartAlerts: enabled)),
          ),
          const SizedBox(height: 16),
        ],
        const UiText('받을 푸시 알림', style: TextStyle(fontWeight: FontWeight.bold)),
        const UiText('푸시를 꺼도 앱의 알림함에서 소식을 볼 수 있어요.'),
        if (preferences != null) ...[
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const UiText('모임 초대 및 가입'),
            subtitle: const UiText('초대, 가입 요청과 처리 결과, 내보내기를 알려드려요.'),
            value: preferences.groupInvite,
            onChanged: _busy
                ? null
                : (enabled) =>
                      _update(preferences.copyWith(groupInvite: enabled)),
          ),
          const Divider(height: 1),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const UiText('댓글·답글'),
            subtitle: const UiText('내 기도제목의 댓글과 내 댓글의 답글을 알려드려요.'),
            value: preferences.comments,
            onChanged: _busy
                ? null
                : (enabled) => _update(preferences.copyWith(comments: enabled)),
          ),
          const Divider(height: 1),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const UiText('기도방 시작'),
            subtitle: const UiText('초대받았거나 참여 중인 모임의 기도방이 열리면 알려드려요.'),
            value: preferences.roomStart,
            onChanged: _busy
                ? null
                : (enabled) =>
                      _update(preferences.copyWith(roomStart: enabled)),
          ),
          const Divider(height: 1),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const UiText('라이브 기도방 초대'),
            subtitle: const UiText('진행 중인 기도방으로 초대받으면 푸시 알림을 보내드려요.'),
            value: preferences.roomInvite,
            onChanged: _busy
                ? null
                : (enabled) =>
                      _update(preferences.copyWith(roomInvite: enabled)),
          ),
          const Divider(height: 1),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const UiText('기도제목 태그'),
            subtitle: const UiText('기도제목, 내용 또는 태그에서 내 @userName을 언급하면 알려드려요.'),
            value: preferences.mentions,
            onChanged: _busy
                ? null
                : (enabled) => _update(preferences.copyWith(mentions: enabled)),
          ),
          const Divider(height: 1),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const UiText('태그된 기도 요약'),
            subtitle: const UiText(
              '오전 6시(한국 시간)에 전날 태그된 기도의 참여 인원과 시간을 알려드려요.',
            ),
            value: preferences.mentionDigest,
            onChanged: _busy
                ? null
                : (enabled) =>
                      _update(preferences.copyWith(mentionDigest: enabled)),
          ),
        ],
        if (_busy) const LinearProgressIndicator(),
        if (_error case final error?) ...[
          UiErrorText(error),
          if (preferences == null)
            TextButton(onPressed: _update, child: const UiText('다시 시도')),
        ],
      ],
    );
  }
}
