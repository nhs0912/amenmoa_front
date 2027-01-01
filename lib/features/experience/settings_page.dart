part of 'experience.dart';

class _SettingsPage extends StatefulWidget {
  const _SettingsPage({
    required this.store,
    this.onSignOut,
    this.onAllDevices,
    this.notificationRepository,
    this.privacySetting,
    this.contactEmailSetting,
    this.socialButtons,
    this.onEditSpringPassword,
    this.onRequestWithdrawal,
  });

  final PrayerStore store;
  final ApiPrayerTopicRepository? notificationRepository;
  final Future<void> Function()? onSignOut, onAllDevices;
  final Widget? privacySetting;
  final Widget? contactEmailSetting;
  final Widget? socialButtons;
  final VoidCallback? onEditSpringPassword;
  final Future<void> Function()? onRequestWithdrawal;

  @override
  State<_SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<_SettingsPage> {
  bool _signingOut = false;
  bool _requestingWithdrawal = false;

  static const _customGoal = 0;
  late bool _customGoalSelected =
      widget.store.prayerTimerUsesCustomGoal ||
      !prayerTimerGoals.contains(widget.store.prayerTimerGoalMinutes);
  late final _goalInput = TextEditingController(
    text: '${widget.store.prayerTimerGoalMinutes}',
  );

  @override
  void dispose() {
    _goalInput.dispose();
    super.dispose();
  }

  Future<void> _savePrayerTimerGoal() async {
    final minutes = int.tryParse(_goalInput.text);
    if (minutes == null || minutes < 1 || minutes > 180) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: UiText('1분부터 180분까지 입력해 주세요.')));
      return;
    }
    FocusScope.of(context).unfocus();
    widget.store.quickMinutes = null;
    widget.store.prayerTimerGoalMinutes = minutes;
    widget.store.prayerTimerUsesCustomGoal = true;
    await widget.store.save();
    if (!mounted) return;
    final error = widget.store.error;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: UiText(
          error ?? '기도 타이머 목표를 {minutes}분으로 설정했어요.',
          values: {'minutes': minutes},
        ),
      ),
    );
  }

  bool _regionBusy = false;
  String? _sharedRegion;

  Future<void> _shareRegion(ApiPrayerTopicRepository repository) async {
    setState(() => _regionBusy = true);
    try {
      final previous = await repository.adminRegion();
      if (!mounted) return;
      setState(() => _sharedRegion = previous);
      var value = previous.isEmpty ? widget.store.currentRegion : previous;
      final choice = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: const UiText('관리자에게 지역 공유'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const UiText(
                '공유를 누르면 입력한 지역이 계정에 저장되고 관리자에게 표시됩니다. 상세 주소는 입력하지 마세요.',
              ),
              TextFormField(
                initialValue: value,
                maxLength: 40,
                decoration: const InputDecoration(
                  hint: UiText('예: 서울, 부산, 도쿄'),
                ),
                onChanged: (text) => value = text,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const UiText('취소'),
            ),
            if (previous.isNotEmpty)
              TextButton(
                onPressed: () => Navigator.pop(context, ''),
                child: const UiText('지역 공유 해제'),
              ),
            FilledButton(
              onPressed: () {
                if (value.trim().isNotEmpty) {
                  Navigator.pop(context, value.trim());
                }
              },
              child: const UiText('지역 공유'),
            ),
          ],
        ),
      );
      if (choice == null || !mounted) return;
      final result = await repository.adminRegion(save: choice);
      if (mounted) setState(() => _sharedRegion = result);
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: UiText('지역 설정을 확인하지 못했어요. 다시 시도해 주세요.')),
        );
      }
    } finally {
      if (mounted) setState(() => _regionBusy = false);
    }
  }

  Future<void> _editRegion() async {
    var region = widget.store.currentRegion;
    final saved = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const UiText('현재 지역'),
        content: TextFormField(
          initialValue: region,
          maxLength: 40,
          autofocus: true,
          decoration: const InputDecoration(hint: UiText('예: 서울, 부산, 도쿄')),
          onChanged: (value) => region = value,
          onFieldSubmitted: (value) => Navigator.pop(context, value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const UiText('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, region.trim()),
            child: const UiText('저장'),
          ),
        ],
      ),
    );
    if (!mounted || saved == null) return;
    widget.store.currentRegion = saved;
    await widget.store.save();
  }

  Future<void> _signOut() async {
    final signOut = widget.onSignOut;
    if (_signingOut || signOut == null) return;
    setState(() => _signingOut = true);
    try {
      await signOut();
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  Future<void> _confirmWithdrawal() async {
    final withdraw = widget.onRequestWithdrawal;
    if (_signingOut || _requestingWithdrawal || withdraw == null) return;
    setState(() => _requestingWithdrawal = true);
    try {
      await withdraw();
    } on AuthFailure catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: UiErrorText(error.message)));
      }
    } finally {
      if (mounted) setState(() => _requestingWithdrawal = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.store,
    builder: (context, _) => PrayerTextScale(
      factor: widget.store.textScale,
      child: DetailScaffold(
        title: '설정',
        child: _SettingsScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: pageGutter(MediaQuery.sizeOf(context).width),
            vertical: 16,
          ),
          children: [
            if (canInstallWebApp())
              _SettingsSection(
                title: '홈 화면에 추가',
                children: [
                  OutlinedButton.icon(
                    onPressed: installWebApp,
                    icon: const Icon(Icons.add_to_home_screen),
                    label: const UiText('아멘모아 앱 설치'),
                  ),
                ],
              ),
            if (widget.notificationRepository != null ||
                widget.socialButtons != null ||
                widget.onEditSpringPassword != null)
              _SettingsSection(
                title: '로그인 및 보안',
                children: [
                  if (widget.notificationRepository case final safetyApi?)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.block),
                      title: const UiText('차단 및 숨기기'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) => MemberSafetyPage(api: safetyApi),
                        ),
                      ),
                    ),
                  if (widget.notificationRepository case final api?
                      when widget.onSignOut != null &&
                          widget.onAllDevices != null)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.devices),
                      title: const UiText('로그인 기기 및 이력'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) => DevicePage(
                            api: api,
                            onExit: widget.onSignOut!,
                            onAll: widget.onAllDevices!,
                          ),
                        ),
                      ),
                    ),
                  ?widget.socialButtons,
                  if (widget.onEditSpringPassword case final editPassword?)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.lock_outline),
                      title: const UiText('이메일 로그인 비밀번호'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _signingOut || _requestingWithdrawal
                          ? null
                          : editPassword,
                    ),
                ],
              ),
            if (widget.privacySetting != null ||
                widget.contactEmailSetting != null)
              _SettingsSection(
                title: '계정과 공개 범위',
                children: [?widget.privacySetting, ?widget.contactEmailSetting],
              ),
            _SettingsSection(
              title: '화면과 언어',
              children: [
                const AppLanguagePicker(),
                DropdownButtonFormField<FeedNameDisplay>(
                  isExpanded: true,
                  initialValue: widget.store.feedNameDisplay,
                  decoration: InputDecoration(
                    labelText: AppCopy.text(context, '피드에 표시할 이름'),
                  ),
                  items: [
                    for (final display in FeedNameDisplay.values)
                      DropdownMenuItem(
                        value: display,
                        child: UiText(
                          display.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (display) {
                    if (display == null) return;
                    widget.store.feedNameDisplay = display;
                    unawaited(widget.store.save());
                  },
                ),
                uiHeading('글씨 크기'),
                ResponsiveSegments<double>(
                  segments: const [
                    ButtonSegment(value: 1, label: UiText('기본')),
                    ButtonSegment(value: 1.2, label: UiText('크게')),
                    ButtonSegment(value: 1.4, label: UiText('더 크게')),
                  ],
                  selected: {widget.store.textScale},
                  onSelectionChanged: (v) {
                    widget.store.textScale = v.first;
                    unawaited(widget.store.save());
                  },
                ),
                ValueListenableBuilder<ThemeMode>(
                  valueListenable: AppTheme.mode,
                  builder: (context, mode, _) =>
                      DropdownButtonFormField<ThemeMode>(
                        key: ValueKey(mode),
                        initialValue: mode,
                        isExpanded: true,
                        decoration: InputDecoration(
                          prefixIcon: const ThemeToggleButton(),
                          labelText: AppCopy.text(context, '화면 테마'),
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: ThemeMode.system,
                            child: UiText('기기 설정 따르기'),
                          ),
                          DropdownMenuItem(
                            value: ThemeMode.light,
                            child: UiText('라이트 모드'),
                          ),
                          DropdownMenuItem(
                            value: ThemeMode.dark,
                            child: UiText('다크 모드'),
                          ),
                        ],
                        onChanged: AppTheme.select,
                      ),
                ),
              ],
            ),
            if (webAppRelease().isEmpty &&
                const String.fromEnvironment('AMENMOA_VERSION').isNotEmpty)
              const ListTile(
                title: UiText('앱 버전'),
                trailing: Text(String.fromEnvironment('AMENMOA_VERSION')),
              ),
            const FeedbackButton(),
            if (webAppRelease().isNotEmpty)
              _SettingsSection(
                title: '앱 버전',
                children: const [AppVersionSetting()],
              ),
            if (widget.notificationRepository case final repository?)
              _SettingsSection(
                title: '알림',
                children: [
                  if (kIsWeb) WebPushSetting(repository: repository),
                  NotificationPreferencesSetting(repository: repository),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.flag_outlined),
                    title: const UiText('기도 목표 알림과 캘린더 공유'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => openPage(
                      context,
                      PrayerActivitySettingsPage(
                        repository: repository,
                        store: widget.store,
                      ),
                    ),
                  ),
                ],
              ),
            _SettingsSection(
              title: '지역과 하루 집계',
              children: [
                DropdownButtonFormField<PrayerDayBasis>(
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: AppCopy.text(context, '지역 기준'),
                  ),
                  initialValue: widget.store.prayerDayBasis,
                  items: [
                    for (final basis in PrayerDayBasis.values)
                      DropdownMenuItem(
                        value: basis,
                        child: UiText(basis.label),
                      ),
                  ],
                  onChanged: (basis) {
                    if (basis == null) return;
                    widget.store.prayerDayBasis = basis;
                    unawaited(widget.store.save());
                    unawaited(widget.store.syncActivityGoal(offsetOnly: true));
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const UiText('현재 지역'),
                  subtitle: Text(
                    widget.store.currentRegion.isEmpty
                        ? '직접 입력 · 이 기기에만 저장'
                        : widget.store.currentRegion,
                  ),
                  trailing: const Icon(Icons.edit_location_alt_outlined),
                  onTap: _editRegion,
                ),
                if (widget.notificationRepository case final repository?)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const UiText('관리자에게 지역 공유'),
                    subtitle: _sharedRegion == null
                        ? const UiText('선택 사항 · 공유 상태 확인 및 변경')
                        : _sharedRegion!.isEmpty
                        ? const UiText('지역 미공유')
                        : Text(_sharedRegion!),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _regionBusy ? null : () => _shareRegion(repository),
                  ),
                DropdownButtonFormField<int>(
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: AppCopy.text(context, '하루 기도 목표'),
                  ),
                  key: ValueKey(widget.store.dailyPrayerGoalMinutes),
                  initialValue: widget.store.dailyPrayerGoalMinutes,
                  items: [
                    for (final minutes in dailyPrayerGoals)
                      DropdownMenuItem(
                        value: minutes,
                        child: UiText(
                          minutes == 0 ? '설정 안 함' : '{minutes}분',
                          values: {'minutes': minutes},
                        ),
                      ),
                  ],
                  onChanged: (minutes) {
                    if (minutes == null) return;
                    unawaited(widget.store.setDailyPrayerGoal(minutes));
                  },
                ),
              ],
            ),
            _SettingsSection(
              title: '기도 타이머',
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: ResponsiveSegments<PrayerTimerMode>(
                    segments: const [
                      ButtonSegment(
                        value: PrayerTimerMode.countUp,
                        label: UiText('경과 시간'),
                      ),
                      ButtonSegment(
                        value: PrayerTimerMode.countDown,
                        label: UiText('남은 시간'),
                      ),
                    ],
                    selected: {widget.store.prayerTimerMode},
                    onSelectionChanged: (value) {
                      widget.store.quickMinutes = null;
                      widget.store.prayerTimerMode = value.first;
                      unawaited(widget.store.save());
                    },
                  ),
                ),
                if (widget.store.prayerTimerMode ==
                    PrayerTimerMode.countDown) ...[
                  DropdownButtonFormField<int>(
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: AppCopy.text(context, '목표 시간'),
                    ),
                    initialValue: _customGoalSelected
                        ? _customGoal
                        : widget.store.prayerTimerGoalMinutes,
                    items: [
                      for (final minutes in prayerTimerGoals)
                        DropdownMenuItem(
                          value: minutes,
                          child: UiText(
                            '{minutes}분',
                            values: {'minutes': minutes},
                          ),
                        ),
                      const DropdownMenuItem(
                        value: _customGoal,
                        child: UiText('직접 입력'),
                      ),
                    ],
                    onChanged: (minutes) {
                      if (minutes == null) return;
                      setState(
                        () => _customGoalSelected = minutes == _customGoal,
                      );
                      if (_customGoalSelected) return;
                      _goalInput.text = '$minutes';
                      widget.store.quickMinutes = null;
                      widget.store.prayerTimerGoalMinutes = minutes;
                      widget.store.prayerTimerUsesCustomGoal = false;
                      unawaited(widget.store.save());
                    },
                  ),
                  if (_customGoalSelected) ...[
                    TextFormField(
                      controller: _goalInput,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.done,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(
                        labelText: AppCopy.text(context, '직접 목표 시간 입력'),
                        suffixText: AppCopy.text(context, '분'),
                        helperText: AppCopy.text(
                          context,
                          '1분부터 180분까지 입력할 수 있어요.',
                        ),
                      ),
                      onFieldSubmitted: (_) => _savePrayerTimerGoal(),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton(
                        onPressed: _savePrayerTimerGoal,
                        child: const UiText('목표 시간 저장'),
                      ),
                    ),
                  ],
                ],
                if (PrayerLiveActivity.supportsPlatform)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const UiText('잠금 화면에 기도 타이머 표시'),
                    subtitle: UiText(
                      PrayerLiveActivity.supportsActions
                          ? '알림을 허용하면 잠금 화면과 알림창에서 사용할 수 있어요.'
                          : 'iOS 16.2 이상에서 사용할 수 있어요.',
                    ),
                    value: widget.store.prayerLiveActivity,
                    onChanged: (enabled) {
                      setState(() => widget.store.prayerLiveActivity = enabled);
                      unawaited(widget.store.save());
                    },
                  ),
                if (PrayerLiveActivity.supportsActions &&
                    widget.store.prayerLiveActivity)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const UiText('Android 실시간 알림'),
                    subtitle: const UiText(
                      'Android 16 이상에서 지원해요. 끄면 큰 타이머 카드로 표시돼요.',
                    ),
                    value: widget.store.androidLiveUpdates,
                    onChanged: (enabled) {
                      setState(() => widget.store.androidLiveUpdates = enabled);
                      unawaited(widget.store.save());
                    },
                  ),
              ],
            ),
            if (widget.onSignOut != null)
              _SettingsSection(
                title: '계정 관리',
                children: [
                  OutlinedButton.icon(
                    onPressed: _signingOut || _requestingWithdrawal
                        ? null
                        : _signOut,
                    icon: const Icon(Icons.logout),
                    label: UiText(_signingOut ? '로그아웃 중' : '로그아웃'),
                  ),
                  if (widget.onRequestWithdrawal != null)
                    TextButton(
                      onPressed: _signingOut || _requestingWithdrawal
                          ? null
                          : _confirmWithdrawal,
                      style: TextButton.styleFrom(
                        foregroundColor: Theme.of(context).colorScheme.error,
                      ),
                      child: UiText(_requestingWithdrawal ? '처리 중' : '회원 탈퇴'),
                    ),
                ],
              ),
          ],
        ),
      ),
    ),
  );
}

// Keep asynchronous sections mounted even when scrolled offscreen. Recreating
// the notification preferences replaces a tall section with a loading indicator.
class _SettingsScrollView extends StatelessWidget {
  const _SettingsScrollView({required this.padding, required this.children});

  final EdgeInsets padding;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: padding,
    physics: const _SettingsPhysics(),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}

class _SettingsPhysics extends ScrollPhysics {
  const _SettingsPhysics({super.parent});

  @override
  _SettingsPhysics applyTo(ScrollPhysics? ancestor) =>
      _SettingsPhysics(parent: buildParent(ancestor));

  @override
  double adjustPositionForNewDimensions({
    required ScrollMetrics oldPosition,
    required ScrollMetrics newPosition,
    required bool isScrolling,
    required double velocity,
  }) {
    // A late first response above the account buttons can still increase height.
    if (!isScrolling &&
        oldPosition.maxScrollExtent > 0 &&
        oldPosition.extentAfter == 0 &&
        !oldPosition.outOfRange &&
        oldPosition.viewportDimension == newPosition.viewportDimension &&
        newPosition.maxScrollExtent > oldPosition.maxScrollExtent) {
      return newPosition.maxScrollExtent;
    }
    return super.adjustPositionForNewDimensions(
      oldPosition: oldPosition,
      newPosition: newPosition,
      isScrolling: isScrolling,
      velocity: velocity,
    );
  }
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 10),
          child: uiHeading(title),
        ),
        Paper(
          child: ListTileTheme(
            data: const ListTileThemeData(contentPadding: EdgeInsets.zero),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 14,
              children: children,
            ),
          ),
        ),
      ],
    ),
  );
}
