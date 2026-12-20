import 'dart:async';

import 'package:material_ui/material_ui.dart';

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
  bool _checking = false;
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
    if (_checking || _updating) return;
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
      if (mounted) {
        setState(() {
          _latestRelease = null;
          _requiredUpdate = false;
          _checkFailed = true;
        });
      }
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
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = _checking
        ? '업데이트 확인 중'
        : _isRequiredUpdate
        ? '긴급 업데이트가 필요해요.'
        : _hasUpdate
        ? '새 업데이트가 있어요.'
        : _checkFailed
        ? '업데이트 정보를 확인하지 못했어요.'
        : '최신 버전이에요.';
    final statusIcon = _isRequiredUpdate
        ? Icons.warning_amber_rounded
        : _hasUpdate
        ? Icons.download_rounded
        : _checkFailed
        ? Icons.info_outline_rounded
        : Icons.check_circle_outline_rounded;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: colors.primaryContainer,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(
                Icons.system_update_alt,
                color: colors.onPrimaryContainer,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  UiText('현재 버전', style: theme.textTheme.labelMedium),
                  Text(
                    _appVersion.isEmpty ? _currentRelease : 'v$_appVersion',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (_appVersion.isNotEmpty)
                    UiText(
                      '빌드 {id}',
                      values: {'id': _currentRelease},
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        const Divider(height: 1),
        const SizedBox(height: 14),
        Semantics(
          liveRegion: true,
          child: Row(
            children: [
              if (_checking)
                const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                Icon(
                  statusIcon,
                  size: 20,
                  color: _isRequiredUpdate ? colors.error : colors.primary,
                ),
              const SizedBox(width: 8),
              Expanded(
                child: UiText(
                  _updating ? '업데이트 중' : status,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_hasUpdate && !_checking) ...[
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _updating ? null : _applyUpdate,
            style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
            icon: const Icon(Icons.arrow_downward_rounded),
            label: UiText(_isRequiredUpdate ? '긴급 업데이트' : '지금 업데이트'),
          ),
        ] else if (!_checking) ...[
          const SizedBox(height: 8),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: _checkForUpdates,
              icon: const Icon(Icons.refresh_rounded),
              label: UiText(_checkFailed ? '다시 확인' : '업데이트 확인'),
            ),
          ),
        ],
        if (_updating) const LinearProgressIndicator(minHeight: 3),
      ],
    );
  }

  bool get _isRequiredUpdate => _hasUpdate && _requiredUpdate;
}
