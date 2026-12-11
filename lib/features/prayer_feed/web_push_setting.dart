import 'package:flutter/material.dart';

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

class _WebPushSettingState extends State<WebPushSetting> {
  String? _key;
  String _endpoint = '';
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (!const {
      'install',
      'denied',
      'unsupported',
    }.contains(browserPushStatus())) {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      final key = await widget.repository.loadPushKey();
      final endpoint = await currentBrowserPush();
      if (mounted) {
        setState(() {
          _key = key;
          _endpoint = endpoint;
        });
      }
    } on Object {
      if (mounted) setState(() => _error = '알림 설정을 불러오지 못했어요.');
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
    try {
      if (_endpoint.isEmpty) {
        final endpoint = await subscribeBrowserPush(key);
        try {
          await widget.repository.savePushSubscription(endpoint);
        } on Object {
          await stopBrowserPush();
          rethrow;
        }
        if (mounted) setState(() => _endpoint = endpoint);
      } else {
        await widget.repository.removePushSubscription(_endpoint);
        await stopBrowserPush();
        if (mounted) setState(() => _endpoint = '');
      }
    } on Object {
      if (mounted) setState(() => _error = '브라우저 알림 권한을 확인하고 다시 시도해 주세요.');
    } finally {
      if (mounted) setState(() => _busy = false);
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
          uiHeading('이 기기의 모임 초대 알림'),
          if (status == 'install') ...[
            const UiText('홈 화면에 추가한 아멘모아를 열어 알림을 켜세요.'),
            OutlinedButton(
              onPressed: installWebApp,
              child: const UiText('홈 화면에 추가'),
            ),
          ] else if (status == 'unsupported')
            const UiText('이 브라우저에서는 웹 알림을 받을 수 없어요.')
          else if (status == 'denied')
            const UiText('브라우저 설정에서 이 사이트의 알림을 허용해 주세요.')
          else ...[
            const UiText('앱을 닫아도 새 모임 초대를 받을 수 있어요.'),
            if (_error case final error?) UiText(error),
            OutlinedButton(
              onPressed: _busy
                  ? null
                  : (_key == null || status == 'loading' ? _load : _toggle),
              child: UiText(
                _busy
                    ? '처리 중'
                    : _key == null || status == 'loading'
                    ? '다시 시도'
                    : _endpoint.isEmpty
                    ? '알림 켜기'
                    : '알림 끄기',
              ),
            ),
          ],
        ],
      ),
    );
  }
}
