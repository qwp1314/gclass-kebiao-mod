import 'package:flutter/material.dart';
import '../../models/app_config.dart';
import '../widgets/frosted_stepper.dart';
import '../widgets/rubber_segment.dart';

class OnboardingResult {
  final String campusId;
  final bool reminderEnabled;
  final int reminderMinutesBefore;
  final bool startSyncImmediately;

  const OnboardingResult({
    required this.campusId,
    required this.reminderEnabled,
    required this.reminderMinutesBefore,
    required this.startSyncImmediately,
  });
}

/// Pops up the 3-step frosted `<Stepper />` setup right over the current screen
/// (letting `<Aurora />` glow behind the frosted glass) when the user taps
/// sync on the initial empty screen or replays onboarding from settings.
Future<OnboardingResult?> showSyncOnboardingModal(
  BuildContext context, {
  String initialCampusId = AppRemoteConfig.campusXinghu,
  bool initialReminderEnabled = true,
  int initialReminderMinutes = 15,
}) {
  return showGeneralDialog<OnboardingResult>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭引导',
    barrierColor: Colors.black.withValues(alpha: 0.52),
    transitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (ctx, _, __) {
      return _SyncOnboardingDialog(
        initialCampusId: initialCampusId,
        initialReminderEnabled: initialReminderEnabled,
        initialReminderMinutes: initialReminderMinutes,
      );
    },
    transitionBuilder: (ctx, animation, _, child) {
      final reduceMotion = MediaQuery.of(ctx).disableAnimations;
      if (reduceMotion) return child;
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

class _SyncOnboardingDialog extends StatefulWidget {
  final String initialCampusId;
  final bool initialReminderEnabled;
  final int initialReminderMinutes;

  const _SyncOnboardingDialog({
    required this.initialCampusId,
    required this.initialReminderEnabled,
    required this.initialReminderMinutes,
  });

  @override
  State<_SyncOnboardingDialog> createState() => _SyncOnboardingDialogState();
}

class _SyncOnboardingDialogState extends State<_SyncOnboardingDialog> {
  late String _campusId;
  late bool _reminderEnabled;
  late int _reminderMinutes;

  @override
  void initState() {
    super.initState();
    _campusId = widget.initialCampusId;
    _reminderEnabled = widget.initialReminderEnabled;
    _reminderMinutes = widget.initialReminderMinutes;
  }

  void _finish({required bool syncNow}) {
    Navigator.of(context).pop(
      OnboardingResult(
        campusId: _campusId,
        reminderEnabled: _reminderEnabled,
        reminderMinutesBefore: _reminderMinutes,
        startSyncImmediately: syncNow,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SafeArea(
      child: Center(
        child: Material(
          type: MaterialType.transparency,
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '同步前快速设置',
                                style: TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                  letterSpacing: -0.2,
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                '3 步完成准备，之后离线秒开课表',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: Colors.white70,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: '关闭',
                          onPressed: () => Navigator.of(context).pop(),
                          style: IconButton.styleFrom(
                            backgroundColor:
                                Colors.white.withValues(alpha: 0.14),
                            foregroundColor: Colors.white,
                          ),
                          icon: const Icon(Icons.close_rounded, size: 19),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  FrostedStepper(
                    accentColor: const Color(0xFF3B82F6),
                    backButtonText: '上一步',
                    nextButtonText: '继续',
                    completeButtonText: '登录同步',
                    onFinalStepCompleted: () => _finish(syncNow: true),
                    steps: [
                      StepperStepData(
                        title: '校区',
                        child: _stepCampus(context),
                      ),
                      StepperStepData(
                        title: '提醒',
                        child: _stepReminder(context),
                      ),
                      StepperStepData(
                        title: '同步',
                        child: _stepReady(context),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: () => _finish(syncNow: true),
                    child: Text(
                      '跳过设置，直接去登录同步',
                      style: TextStyle(
                        fontSize: 13,
                        color: isDark
                            ? Colors.white70
                            : scheme.surface.withValues(alpha: 0.9),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _stepCampus(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '请选择你所在的校区',
          style: TextStyle(fontSize: 18.5, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        Text(
          '两个校区作息时间不同，选好后自动匹配上下课时间与提醒，之后随时可在设置里切换或自定义微调。',
          style: TextStyle(
            fontSize: 13,
            height: 1.5,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 14),
        _campusOptionCard(
          context,
          id: AppRemoteConfig.campusXinghu,
          title: '星湖校区',
          subtitle: '上午 08:00 起 · 下午 14:30 起 · 晚课 19:30 起',
        ),
        const SizedBox(height: 10),
        _campusOptionCard(
          context,
          id: AppRemoteConfig.campusDawang,
          title: '大旺校区',
          subtitle: '上午 08:15 起 · 下午 14:15 起 · 晚课 19:30 起',
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Icon(
              Icons.shield_outlined,
              size: 15,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '100% 本机离线解析，账号密码绝不上传第三方',
                style: TextStyle(
                  fontSize: 11.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _campusOptionCard(
    BuildContext context, {
    required String id,
    required String title,
    required String subtitle,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final selected = _campusId == id;
    return Material(
      color: selected
          ? const Color(0xFF3B82F6).withValues(alpha: 0.14)
          : scheme.surfaceContainerHighest.withValues(alpha: 0.35),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: () => setState(() => _campusId = id),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? const Color(0xFF3B82F6)
                  : scheme.outlineVariant.withValues(alpha: 0.4),
              width: selected ? 1.8 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                size: 20,
                color: selected
                    ? const Color(0xFF3B82F6)
                    : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _stepReminder(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '设置课前本地提醒',
          style: TextStyle(fontSize: 18.5, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        Text(
          '开课前自动推送教室与节次，无需联网，随时可在设置里修改。',
          style: TextStyle(
            fontSize: 13.5,
            height: 1.5,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 14),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text(
            '开启课前提醒',
            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
          ),
          value: _reminderEnabled,
          onChanged: (v) => setState(() => _reminderEnabled = v),
        ),
        if (_reminderEnabled) ...[
          const SizedBox(height: 6),
          Text(
            '提前提醒时长',
            style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          RubberSegment<int>(
            expand: true,
            height: 36,
            fontSize: 12.5,
            radius: 10,
            inset: 3,
            items: const [
              RubberSegmentItem(value: 10, label: '10分'),
              RubberSegmentItem(value: 15, label: '15分'),
              RubberSegmentItem(value: 20, label: '20分'),
              RubberSegmentItem(value: 30, label: '30分'),
            ],
            value: _reminderMinutes,
            onChanged: (m) => setState(() => _reminderMinutes = m),
          ),
        ],
      ],
    );
  }

  Widget _stepReady(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '一切准备就绪',
          style: TextStyle(fontSize: 18.5, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        Text(
          '点击右下角「登录同步」，登录一次学校统一身份认证即可后台自动导入本学期全部课程。',
          style: TextStyle(
            fontSize: 13.5,
            height: 1.55,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: scheme.primaryContainer.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.location_city_rounded,
                    size: 18,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '已选作息：${AppRemoteConfig.campusDisplayName(_campusId)}（${_campusId == AppRemoteConfig.campusDawang ? "08:15" : "08:00"} 上课）',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(
                    Icons.notifications_active_outlined,
                    size: 18,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _reminderEnabled
                          ? '已开启课前 $_reminderMinutes 分钟自动提醒'
                          : '课前提醒已关闭（后续可随时开启）',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
