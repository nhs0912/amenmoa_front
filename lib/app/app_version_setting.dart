import 'dart:async';

import 'package:flutter/material.dart';

import 'localization/app_language.dart';
import 'web_app_features.dart';

class AppVersionSetting extends StatefulWidget {
  const AppVersionSetting({super.key});

  @override
  State<AppVersionSetting> createState() => _AppVersionSettingState();
}

class _AppVersionSettingState extends State<AppVersionSetting> {
  String? _latestRelease;
  bool _requiredUpdate = false;
  bool _checking = true;
  bool _checkFailed = false;
  bool _updating = false;

  String get _currentRelease => webAppRelease();
  String get _appVersion => webAppVersion();

  bool get _hasUpdate =>
      _latestRelease != null &&
      _currentRelease.isNotEmpty &&
      !_latestRelease!.startsWith(_currentRelease);

  @override
  void initState() {
    super.initState();
    unawaited(_checkForUpdates());
  }

  Future<void> _checkForUpdates() async {
    if (_checking && _latestRelease != null) return;
    setState(() {
      _checking = true;
      _checkFailed = false;
    });
    try {
      final latest = await checkWebAppRelease().timeout(
        const Duration(seconds: 8),
      );
      if (!mounted) return;
      setState(() {
        _latestRelease = latest.isEmpty ? null : latest;
        _requiredUpdate = latest.isNotEmpty && webAppReleaseRequired();
        _checkFailed = latest.isEmpty;
      });
    } catch (_) {
      if (mounted) setState(() => _checkFailed = true);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  void _applyUpdate() {
    if (_updating) return;
    setState(() => _updating = true);
    if (applyLatestWebAppRelease()) return;
    setState(() => _updating = false);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: UiText('기도 중에는 업데이트를 잠시 미뤄 주세요.')));
  }

  @override
  Widget build(BuildContext context) {
    final current = _currentRelease;
    final status = _checking
        ? '업데이트 확인 중'
        : _isRequiredUpdate
        ? '긴급 업데이트가 필요해요.'
        : _hasUpdate
        ? '새 업데이트가 있어요.'
        : _checkFailed
        ? '업데이트 정보를 확인하지 못했어요.'
        : '최신 버전이에요.';

    return Column(
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(
            _isRequiredUpdate
                ? Icons.warning_amber_rounded
                : Icons.system_update_alt,
            color: _isRequiredUpdate ? const Color(0xFFB3261E) : null,
          ),
          title: Row(
            children: [
              Expanded(
                child: Text(
                  current.isEmpty
                      ? '—'
                      : 'v${_appVersion.isEmpty ? '—' : _appVersion} · $current',
                  style: Theme.of(context).textTheme.titleSmall,
                  textAlign: TextAlign.end,
                ),
              ),
            ],
          ),
          subtitle: UiText(status),
          trailing: _hasUpdate
              ? FilledButton(
                  onPressed: _updating ? null : _applyUpdate,
                  child: UiText(
                    _updating
                        ? '업데이트 중'
                        : _isRequiredUpdate
                        ? '긴급 업데이트'
                        : '지금 업데이트',
                  ),
                )
              : _checking
              ? const SizedBox.square(
                  dimension: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : _checkFailed
              ? IconButton(
                  tooltip: AppCopy.text(context, '다시 확인'),
                  onPressed: _checkForUpdates,
                  icon: const Icon(Icons.refresh),
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.check_circle, color: Color(0xFF277153)),
                    IconButton(
                      tooltip: AppCopy.text(context, '업데이트 확인'),
                      onPressed: _checkForUpdates,
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                ),
        ),
        if (_updating) const LinearProgressIndicator(minHeight: 2),
      ],
    );
  }

  bool get _isRequiredUpdate => _hasUpdate && _requiredUpdate;
}
