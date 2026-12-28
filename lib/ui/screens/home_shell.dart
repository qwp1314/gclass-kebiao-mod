import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../application/app_controller.dart';
import '../../models/app_config.dart';
import '../../models/course.dart';
import '../../models/exam.dart';
import '../widgets/aurora_background.dart';
import '../widgets/course_detail_sheet.dart';
import '../widgets/course_editor_sheet.dart';
import '../widgets/course_fly_overlay.dart';
import '../widgets/exam_editor_sheet.dart';
import 'exam_screen.dart';
import 'onboarding_screen.dart';
import 'settings_screen.dart';
import 'today_screen.dart';
import 'week_screen.dart';
import 'webview_sync_screen.dart';

class HomeShell extends StatefulWidget {
  final AppController controller;

  const HomeShell({super.key, required this.controller});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tabIndex = 0; // 0 = 单日 (Default Home), 1 = 周课表, 2 = 考试安排
  final GlobalKey<WeekScreenState> _weekKey = GlobalKey<WeekScreenState>();
  // 设置按钮的 key：打开设置时取其中心作圆形扩散原点。
  final GlobalKey _settingsButtonKey = GlobalKey();
  bool _settingsOpen = false; // 防快速连点叠两层设置页
  String? _flyingCourseId;
  Color? _todayAccentColor;
  Color? _examAccentColor;

  static const _defaultAuroraStops = [
    Color(0xFF10B981),
    Color(0xFF3B82F6),
    Color(0xFF8B5CF6),
  ];

  Future<void> _openSyncWithOnboarding({bool forceModal = false}) async {
    final data = widget.controller.data;
    if (!data.hasAnyCourses || forceModal) {
      final result = await showSyncOnboardingModal(
        context,
        initialCampusId: data.campusId,
        initialReminderEnabled: data.reminderEnabled,
        initialReminderMinutes: data.reminderMinutesBefore,
      );
      if (result == null || !mounted) return;
      await widget.controller.completeOnboarding(
        campusId: result.campusId,
        reminderEnabled: result.reminderEnabled,
        reminderMinutesBefore: result.reminderMinutesBefore,
      );
      if (!mounted || !result.startSyncImmediately) return;
    }
    await _openSync(isRefresh: widget.controller.data.hasAnyCourses);
  }

  Future<void> _openSync({required bool isRefresh}) async {
    final parserScript = await widget.controller.getParserScript();
    if (!mounted) return;

    final payload = await Navigator.of(context).push<SyncPayload>(
      MaterialPageRoute(
        builder: (_) => WebViewSyncScreen(
          config: widget.controller.config,
          parserScript: parserScript,
          isRefreshMode: isRefresh,
        ),
      ),
    );

    if (payload == null || !mounted) return;
    final mergeResult = await widget.controller.applySyncPayload(payload);
    if (!mounted) return;

    final syncedData = widget.controller.data;
    final parts = <String>['同步完成：${mergeResult.syncedCount} 条排课'];
    parts.add(
      '${syncedData.semesterName} · 共 ${syncedData.totalWeeks} 周 · '
      '${AppRemoteConfig.campusDisplayName(syncedData.campusId)}作息',
    );
    if (mergeResult.preservedManualCount > 0) {
      parts.add('已保留 ${mergeResult.preservedManualCount} 门手动课');
    }
    if (mergeResult.preservedEditedCount > 0) {
      parts.add('保留 ${mergeResult.preservedEditedCount} 处微调');
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(parts.join('，'))),
    );

    if (mergeResult.conflicts.isNotEmpty) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('检测到时间冲突提醒'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('已保留你手动添加的课程，以下课程与教务同步课存在时段重叠：'),
              const SizedBox(height: 10),
              ...mergeResult.conflicts.take(4).map(
                    (c) => Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        '• 「${c.manualCourse.name}」与「${c.syncedCourse.name}」（第 ${c.overlappingWeeks.join(",")} 周）',
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  ),
            ],
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('知道了'),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _openAddCourse() async {
    final created = await showModalBottomSheet<CourseItem>(
      context: context,
      isScrollControlled: true,
      builder: (_) => CourseEditorSheet(
        defaultDayOfWeek: DateTime.now().weekday,
        totalWeeks: widget.controller.data.totalWeeks,
      ),
    );
    if (created == null || !mounted) return;
    await _afterCourseCreated(created);
  }

  Future<void> _afterCourseCreated(CourseItem created) async {
    final screenSize = MediaQuery.of(context).size;
    // 1. Hide target cell while bubble is in flight & switch to Week Grid
    setState(() {
      _flyingCourseId = created.id;
      _tabIndex = 1;
    });
    await widget.controller.upsertCourse(created);

    // 2. Wait briefly for WeekScreen to mount, jump to course's week & scroll slot into view
    await Future<void>.delayed(const Duration(milliseconds: 90));
    if (!mounted) return;
    await _weekKey.currentState?.focusWeekForCourse(created);
    await Future<void>.delayed(const Duration(milliseconds: 40));
    if (!mounted) return;

    final targetRect = _weekKey.currentState?.rectForCourseSlot(created);
    if (targetRect != null) {
      final startRect = Rect.fromLTWH(
        16,
        screenSize.height * 0.44,
        screenSize.width - 32,
        screenSize.height * 0.44,
      );
      await playCourseFlyToGridAnimation(
        context: context,
        course: created,
        startRect: startRect,
        targetRect: targetRect,
      );
    }

    if (!mounted) return;
    setState(() => _flyingCourseId = null);
    _weekKey.currentState?.triggerLandPulse(created.id);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已添加课程「${created.name}」')),
    );
  }

  Future<void> _openAddEntry() async {
    if (_tabIndex != 2) {
      await _openAddCourse();
      return;
    }
    final result = await showModalBottomSheet<ExamEditorResult>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ExamEditorSheet(
        initialColorIndex: widget.controller.resolveExamColorIndex(''),
      ),
    );
    final created = result?.exam;
    if (created == null || !mounted) return;
    await widget.controller.upsertExam(created);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已添加考试「${created.subject}」')),
    );
  }

  Future<void> _openEditExam(ExamItem exam) async {
    final result = await showModalBottomSheet<ExamEditorResult>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ExamEditorSheet(existing: exam),
    );
    if (result == null || !mounted) return;
    if (result.deleted) {
      await widget.controller.deleteExam(exam.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已删除考试「${exam.subject}」')),
      );
      return;
    }
    final edited = result.exam;
    if (edited == null) return;
    await widget.controller.upsertExam(edited);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已保存考试「${edited.subject}」')),
    );
  }

  void _openCourseDetail(CourseItem course) {
    showModalBottomSheet<void>(
      context: context,
      builder: (_) => CourseDetailSheet(
        course: course,
        config: widget.controller.config,
        onEdit: () async {
          // 详情里可能是当周例外位置；编辑是全局修改，必须以原课程
          // 时段为基准，否则保存会把当周时段误写成所有周。
          final original = widget.controller.data.courses
                  .where((c) => c.id == course.id)
                  .firstOrNull ??
              course;
          final edited = await showModalBottomSheet<CourseItem>(
            context: context,
            isScrollControlled: true,
            builder: (_) => CourseEditorSheet(
              existing: original,
              totalWeeks: widget.controller.data.totalWeeks,
            ),
          );
          if (edited != null) {
            await widget.controller.upsertCourse(edited);
          }
        },
        onExemptWholeCourse: () async {
          await widget.controller.exemptCourseByName(course.name);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('已将「${course.name}」设为免听，全周隐藏且刷新后保持生效'),
              ),
            );
          }
        },
        onHideOrDelete: () async {
          await widget.controller.hideOrDeleteCourse(course);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  course.source == CourseSource.manual
                      ? '已删除「${course.name}」'
                      : '已隐藏「${course.name}」（可在设置中恢复）',
                ),
              ),
            );
          }
        },
      ),
    );
  }

  void _openSettings() {
    if (_settingsOpen) return;
    _settingsOpen = true;
    // 设置页入场：以设置按钮中心为原点圆形扩散，520ms easeOutCubic；
    // 退出反向收缩 380ms。按钮坐标取不到时回退到右上角。
    // 不影响返回手势与数据回调（仍是普通 push 路由）。
    final screenSize = MediaQuery.of(context).size;
    var origin = Offset(screenSize.width, 0);
    final buttonBox =
        _settingsButtonKey.currentContext?.findRenderObject() as RenderBox?;
    if (buttonBox != null && buttonBox.hasSize) {
      origin = buttonBox.localToGlobal(buttonBox.size.center(Offset.zero));
    }
    // 原点存屏幕比例，旋转/尺寸变化后扩散与收缩仍对准按钮大致位置。
    final originFraction = Offset(
      screenSize.width == 0 ? 1 : origin.dx / screenSize.width,
      screenSize.height == 0 ? 0 : origin.dy / screenSize.height,
    );
    Navigator.of(context)
        .push(
          PageRouteBuilder(
            transitionDuration: const Duration(milliseconds: 520),
            reverseTransitionDuration: const Duration(milliseconds: 380),
            pageBuilder: (_, __, ___) => ListenableBuilder(
              listenable: widget.controller,
              builder: (_, __) => SettingsScreen(
                data: widget.controller.data,
                config: widget.controller.config,
                onReminderToggled: (v) =>
                    widget.controller.updateReminderSettings(enabled: v),
                onCalendarReminderToggled: (v) =>
                    widget.controller.toggleCalendarReminder(v),
                onReminderMinutesChanged: (m) =>
                    widget.controller.updateReminderSettings(minutesBefore: m),
                onLiveWindowToggled: (v) =>
                    widget.controller.updateLiveWindowSettings(enabled: v),
                onLiveWindowLeadChanged: (m) => widget.controller
                    .updateLiveWindowSettings(leadMinutes: m),
                onSendTestReminder: () =>
                    widget.controller.sendTestNotification(),
                onSendCalendarTestReminder: () =>
                    widget.controller.sendCalendarTestNotification(),
                onShowNonCurrentWeekChanged: (v) =>
                    widget.controller.setShowNonCurrentWeek(v),
                onStartMondayChanged: (d) =>
                    widget.controller.setSemesterStartMonday(d),
                onCampusChanged: (campusId) async {
                  await widget.controller.setCampus(campusId);
                  if (mounted) {
                    final name = AppRemoteConfig.campusDisplayName(campusId);
                    final firstStart =
                        widget.controller.config.periodOf(1)?.start ?? '08:00';
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content:
                            Text('已切换为$name作息（$firstStart 上课），并同步更新提醒与小组件'),
                      ),
                    );
                  }
                },
                onCustomBellScheduleChanged: (custom) async {
                  await widget.controller.setCustomBellSchedule(custom);
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          custom == null
                              ? '已恢复${AppRemoteConfig.campusDisplayName(widget.controller.data.campusId)}默认作息并同步提醒'
                              : '已保存自定义作息时间表，并同步更新提醒与小组件',
                        ),
                      ),
                    );
                  }
                },
                onUnexemptCourse: (name) async {
                  await widget.controller.unexemptCourseByName(name);
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('已恢复「$name」显示')),
                    );
                  }
                },
                onRestoreHiddenCourses: () async {
                  await widget.controller.restoreHiddenCourses();
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('已恢复所有隐藏的教务课程')),
                    );
                  }
                },
                onCheckRemoteConfig: () async {
                  final updated = await widget.controller.refreshRemoteConfig();
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          updated
                              ? '已更新到最新规则版本 ${widget.controller.config.configVersion}'
                              : '当前已是最新规则或网络不可用',
                        ),
                      ),
                    );
                  }
                },
                onResync: () => _openSync(isRefresh: true),
                onReplayOnboarding: () =>
                    _openSyncWithOnboarding(forceModal: true),
                onClearData: () => widget.controller.clearAllData(),
              ),
            ),
            transitionsBuilder: (_, animation, __, child) {
              return AnimatedBuilder(
                animation: animation,
                builder: (_, __) {
                  // 手算曲线，避免每次 build 新建 CurvedAnimation 不释放。
                  final reversing = animation.status == AnimationStatus.reverse;
                  final fraction = reversing
                      ? Curves.easeInCubic.transform(animation.value)
                      : Curves.easeOutCubic.transform(animation.value);
                  return ClipPath(
                    clipper: _CircularRevealClipper(
                      centerFraction: originFraction,
                      fraction: fraction,
                    ),
                    child: child,
                  );
                },
              );
            },
          ),
        )
        .whenComplete(() => _settingsOpen = false);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        if (!widget.controller.isReady) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        final data = widget.controller.data;
        final config = widget.controller.config;
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final activeAccent =
            _tabIndex == 2 ? _examAccentColor : _todayAccentColor;

        return Stack(
          children: [
            Positioned.fill(
              child: ColoredBox(
                color: Theme.of(context).scaffoldBackgroundColor,
              ),
            ),
            Positioned.fill(
              child: AuroraBackground(
                colorStops: activeAccent != null
                    ? AuroraBackground.paletteFromAccent(activeAccent)
                    : _defaultAuroraStops,
                amplitude: 1.0,
                blend: 0.5,
                heightFraction: 0.45,
                speed: 1.0,
                glow: 0.6,
                opacity: isDark ? 0.90 : 0.72,
                lightMode: !isDark,
              ),
            ),
            Scaffold(
              backgroundColor: Colors.transparent,
              appBar: AppBar(
                title: Text(
                  config.shortName,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 18,
                  ),
                ),
                actions: [
                  IconButton(
                    tooltip: '刷新课表',
                    icon: const Icon(Icons.refresh_rounded),
                    onPressed: () => _openSyncWithOnboarding(),
                  ),
                  IconButton(
                    tooltip: _tabIndex == 2 ? '添加考试' : '添加课程',
                    icon: const Icon(Icons.add_rounded),
                    onPressed: _openAddEntry,
                  ),
                  IconButton(
                    key: _settingsButtonKey,
                    tooltip: '设置',
                    icon: const Icon(Icons.tune_rounded),
                    onPressed: _openSettings,
                  ),
                ],
              ),
              body: _SlidingTabs(
                index: _tabIndex,
                children: [
                  RepaintBoundary(
                    child: TodayScreen(
                      key: const ValueKey('tab_today'),
                      data: data,
                      config: config,
                      onSyncTap: () => _openSyncWithOnboarding(),
                      onAddManualTap: _openAddCourse,
                      onCourseTap: _openCourseDetail,
                      onHeroAccentChanged: (accent) {
                        if (_todayAccentColor != accent) {
                          setState(() => _todayAccentColor = accent);
                        }
                      },
                    ),
                  ),
                  RepaintBoundary(
                    child: WeekScreen(
                      key: _weekKey,
                      data: data,
                      config: config,
                      onCourseTap: _openCourseDetail,
                      // 拖拽调课只改当周：写当周例外，其它周不受影响
                      onCourseMoved: (course, week, day, start) async {
                        final messenger = ScaffoldMessenger.of(context);
                        final hasOverride =
                            await widget.controller.moveCourseInWeek(
                          courseId: course.id,
                          week: week,
                          dayOfWeek: day,
                          startPeriod: start,
                        );
                        if (mounted) {
                          messenger.showSnackBar(
                            SnackBar(
                              content: Text(
                                hasOverride
                                    ? '已将「${course.name}」在第$week周移到周${'一二三四五六日'[day - 1]}第$start节'
                                    : '已将「${course.name}」恢复第$week周原时段',
                              ),
                            ),
                          );
                        }
                      },
                      onSyncTap: () => _openSyncWithOnboarding(),
                      hiddenFlyingCourseId: _flyingCourseId,
                    ),
                  ),
                  RepaintBoundary(
                    child: ExamScreen(
                      key: const ValueKey('tab_exam'),
                      data: data,
                      onExamTap: _openEditExam,
                      onHeroAccentChanged: (accent) {
                        if (_examAccentColor != accent) {
                          setState(() => _examAccentColor = accent);
                        }
                      },
                    ),
                  ),
                ],
              ),
              bottomNavigationBar: NavigationBar(
                selectedIndex: _tabIndex,
                onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.today_outlined),
                    selectedIcon: Icon(Icons.today_rounded),
                    label: '单日',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.calendar_view_week_outlined),
                    selectedIcon: Icon(Icons.calendar_view_week_rounded),
                    label: '周课表',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.assignment_outlined),
                    selectedIcon: Icon(Icons.assignment_rounded),
                    label: '考试安排',
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// 圆形扩散裁剪：以 [center] 为圆心，半径从 0 扩到覆盖全屏
/// （圆心到最远角的距离），[fraction] 为 0..1 进度。
class _CircularRevealClipper extends CustomClipper<Path> {
  /// 圆心按屏幕比例存，旋转/尺寸变化时仍对准按钮大致位置。
  final Offset centerFraction;
  final double fraction;

  const _CircularRevealClipper({
    required this.centerFraction,
    required this.fraction,
  });

  @override
  Path getClip(Size size) {
    final center = Offset(
      centerFraction.dx * size.width,
      centerFraction.dy * size.height,
    );
    final corners = [
      Offset.zero,
      Offset(size.width, 0),
      Offset(0, size.height),
      Offset(size.width, size.height),
    ];
    final maxRadius =
        corners.map((c) => (c - center).distance).reduce(math.max);
    return Path()
      ..addOval(
        Rect.fromCircle(center: center, radius: maxRadius * fraction),
      );
  }

  @override
  bool shouldReclip(_CircularRevealClipper oldClipper) =>
      oldClipper.centerFraction != centerFraction ||
      oldClipper.fraction != fraction;
}

/// 两页并排等宽，整条卷轴一起平移；不压暗、不缩放、不叠页，
/// 所以不会出现两层文字叠着、页面被挤窄或中间露缝的问题。
class _SlidingTabs extends StatefulWidget {
  final int index;
  final List<Widget> children;

  const _SlidingTabs({
    required this.index,
    required this.children,
  });

  @override
  State<_SlidingTabs> createState() => _SlidingTabsState();
}

class _SlidingTabsState extends State<_SlidingTabs>
    with SingleTickerProviderStateMixin {
  static const _curve = Cubic(0.16, 1.0, 0.3, 1.0); // easeOutExpo 手感

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  int _from = 0;

  @override
  void initState() {
    super.initState();
    _from = widget.index;
    _controller.value = 1;
  }

  @override
  void didUpdateWidget(covariant _SlidingTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index != oldWidget.index) {
      _from = oldWidget.index;
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        final n = widget.children.length;
        return ClipRect(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final t = _curve.transform(_controller.value.clamp(0.0, 1.0));
              // 起点页 -> 目标页，按缓动平移整条卷轴
              final pos = _from + (widget.index - _from) * t;
              // 两页各自按 (i - pos) * width 定位，而不是把一条 2×width 的 Row
              // 整体平移：Row 的尺寸只有一屏宽，第二页的坐标会落在 Row 之外，
              // 绘制看得见但命中测试整片失效（切页后按钮点不动）。
              return Stack(
                children: [
                  for (var i = 0; i < n; i++)
                    Positioned(
                      left: (i - pos) * width,
                      top: 0,
                      width: width,
                      height: height,
                      child: TickerMode(
                        enabled: i == widget.index,
                        child: widget.children[i],
                      ),
                    ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}
