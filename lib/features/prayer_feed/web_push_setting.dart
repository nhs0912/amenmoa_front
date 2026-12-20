import 'dart:async';

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:material_ui/material_ui.dart';

import 'prayer_notification.dart';

import '../../app/localization/app_language.dart';
import '../../app/web_app_features.dart';
import '../experience/experience.dart';
import '../prayer_topics/data/prayer_topic_repository.dart';

class WebPushSetting extends StatefulWidget {
  const WebPushSetting({super.key, required this.repository});
  final ApiPrayerTopicRepository repository;

  @override
  State<WebPushSetting> createState() => _WebPushSettingState();
}

class _WebPushSettingState extends State<WebPushSetting>
    with WidgetsBindingObserver {
  String? _key;
  String _endpoint = '';
  String? _error;
  bool _registered = false;
  bool _previewReady = false;
  bool? _previewsEnabled;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  Future<void> _refresh() async {
    if (_busy) return;
    if (const {
      'install',
      'denied',
      'unsupported',
    }.contains(browserPushStatus())) {
      setState(() {});
      return;
    }
    setState(() {
      _key = null;
      _error = null;
      _busy = true;
    });
    var failure = '알림 서버에 연결하지 못했어요. 잠시 후 다시 시도해 주세요.';
    try {
      final key = await widget.repository.loadPushKey();
      failure = '브라우저에서 알림 기능을 준비하지 못했어요. 앱을 다시 열고 시도해 주세요.';
      final endpoint = await currentBrowserPush(key);
      failure = '이 기기의 알림 등록을 확인하지 못했어요. 다시 시도해 주세요.';
      var status = (registered: false, previewReady: false);
      if (endpoint.isNotEmpty) {
        status = await widget.repository.pushSubscriptionStatus(endpoint);
        if (status.registered && !status.previewReady) {
          await widget.repository.refreshExistingPushKeys();
          status = await widget.repository.pushSubscriptionStatus(endpoint);
        }
      }
      final previewsEnabled = status.registered
          ? (await widget.repository.loadNotificationPreferences()).pushPreviews
          : null;
      if (mounted) {
        setState(() {
          _previewsEnabled = previewsEnabled;
          _key = key;
          _endpoint = endpoint;
          _registered = status.registered;
          _previewReady = status.previewReady;
        });
      }
    } on Object {
      if (mounted) setState(() => _error = failure);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggle() async {
    final key = _key;
    if (key == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    var failure = '알림 등록을 저장하지 못했어요. 다시 시도해 주세요.';
    try {
      if (_registered) {
        failure = '이 기기의 알림을 끄지 못했어요. 다시 시도해 주세요.';
        await widget.repository.removePushSubscription(_endpoint);
        if (mounted) setState(() => _registered = false);
        await stopBrowserPush();
        if (mounted) setState(() => _endpoint = '');
        return;
      }
      if (_endpoint.isEmpty) {
        final result = await subscribeBrowserPush(key);
        if (!mounted) return;
        if (result.error != null || result.endpoint.isEmpty) {
          setState(() {
            _error = switch (result.error) {
              'dismissed' => '알림을 받으려면 권한 창에서 허용을 선택해 주세요.',
              'denied' => null,
              'worker' => '브라우저에서 알림 기능을 준비하지 못했어요. 앱을 다시 열고 시도해 주세요.',
              'key' => '알림 서버 설정을 확인하지 못했어요. 다시 시도해 주세요.',
              _ => '기기에서 알림 구독을 만들지 못했어요. 앱을 다시 열고 시도해 주세요.',
            };
            if (result.error == 'key' || result.error == 'worker') _key = null;
          });
          return;
        }
        setState(() => _endpoint = result.endpoint);
      }
      await widget.repository.savePushSubscription(_endpoint);
      if (mounted) setState(() => _registered = true);
      final status = await widget.repository.pushSubscriptionStatus(_endpoint);
      if (mounted) setState(() => _previewReady = status.previewReady);
    } on Object {
      if (mounted) setState(() => _error = failure);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _enablePreviews() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final preferences = await widget.repository.loadNotificationPreferences();
      await widget.repository.saveNotificationPreferences(
        preferences.copyWith(pushPreviewMode: PushPreviewMode.full),
      );
      if (mounted) {
        _busy = false;
        await _refresh();
      }
    } on Object {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '알림 설정을 저장하지 못했어요.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = browserPushStatus();
    return Paper(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          uiHeading('이 기기의 웹 푸시'),
          if (status == 'install') ...[
            const UiText('홈 화면에 추가한 아멘모아를 열어 알림을 켜세요.'),
            OutlinedButton(
              onPressed: installWebApp,
              child: const UiText('홈 화면에 추가'),
            ),
          ] else if (status == 'unsupported')
            const UiText('이 브라우저에서는 웹 알림을 받을 수 없어요.')
          else if (status == 'denied')
            UiText(
              defaultTargetPlatform == TargetPlatform.iOS
                  ? '기기의 설정 → 알림 → 아멘모아에서 알림을 허용해 주세요.'
                  : '브라우저 설정에서 이 사이트의 알림을 허용해 주세요.',
            )
          else ...[
            UiText(_registered ? '이 기기에 알림이 켜져 있어요.' : '앱을 닫아도 알림을 받을 수 있어요.'),
            if (_registered && _previewsEnabled == true && _previewReady)
              const UiText('잠금 화면 미리보기 연결됨'),
            if (_registered && _previewsEnabled == false)
              TextButton.icon(
                onPressed: _busy ? null : _enablePreviews,
                icon: const Icon(Icons.preview_outlined),
                label: const UiText('잠금 화면 미리보기 켜기'),
              ),
            if (_registered && !_previewReady)
              TextButton.icon(
                onPressed: _busy ? null : _refresh,
                icon: const Icon(Icons.refresh),
                label: const UiText('상세 알림 연결 다시 확인'),
              ),
            if (_error case final error?) UiErrorText(error),
            OutlinedButton(
              onPressed: _busy ? null : (_key == null ? _refresh : _toggle),
              child: UiText(
                _busy
                    ? '처리 중'
                    : _key == null
                    ? '다시 시도'
                    : _registered
                    ? '알림 끄기'
                    : '알림 켜기',
              ),
            ),
          ],
        ],
      ),
    );
  }
}
