import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/app_config.dart';
import '../../models/course.dart';
import '../../models/timetable_state.dart';
import '../theme/app_theme.dart';
import '../widgets/tactile_tap.dart';
import '../widgets/week_drag_logic.dart';

class WeekScreen extends StatefulWidget {
  final TimetableData data;
  final AppRemoteConfig config;
  final void Function(CourseItem course) onCourseTap;

  /// 长按拖拽调课：只改当周（week 为被拖周），不影响其他周。
  final Future<void> Function(
          CourseItem course, int week, int dayOfWeek, int startPeriod)
      onCourseMoved;
  final VoidCallback onSyncTap;
  final String? hiddenFlyingCourseId;

  const WeekScreen({
    super.key,
    required this.data,
    required this.config,
    required this.onCourseTap,
    required this.onCourseMoved,
    required this.onSyncTap,
    this.hiddenFlyingCourseId,
  });

  @override
  State<WeekScreen> createState() => WeekScreenState();
}

class WeekScreenState extends State<WeekScreen> with TickerProviderStateMixin {
  late PageController _pageController;
  final ScrollController _gridScrollController = ScrollController();
  final GlobalKey _gridCanvasKey = GlobalKey();
  late int _selectedWeek;
  int _renderedDayCount = 5;

  /// 当前页整表一体缩放的实际倍率（非展开时 1.0），供外部矩形换算。
  double _renderedWholeScale = 1.0;
  bool _renderedWholeMode = false;
  String? _pulsingCourseId;

  // ---- 长按拖拽改课（velocity-drag 风格）----
  CourseItem? _dragCourse;
  int _dragDayCount = 5;
  int _dragMaxPeriod = 10;
  double _dragColWidth = 0;
  Offset _dragCenter = Offset.zero; // 浮动卡中心（全局坐标）
  Offset _dragVelocity = Offset.zero; // 平滑后的拖拽速度 px/s
  WeekDragTarget? _dragTarget;
  bool _dragConflict = false;
  bool _dragSettling = false;
  OverlayEntry? _dragOverlay;
  Timer? _velocityDecayTimer;
  DateTime? _lastMoveAt;
  Offset _lastFingerPos = Offset.zero;
  late final AnimationController _settleController;

  /// 课名文字浮现进度 0→1：文字本身高斯模糊（sigma 12→0）加淡入，
  /// 不是整卡毛玻璃，卡面始终实色、周围课表清晰。
  late final AnimationController _textRevealController;

  /// 长按放大进度 0→1：浮动卡从原卡尺寸 spring 放大到目标尺寸。
  late final AnimationController _growController;

  /// 长按瞬间原卡尺寸：浮动卡从这个尺寸/位置平滑放大，
  /// 在原本基础上变大，不突然跳出一个大卡。
  double _dragOriginWidth = 0;
  double _dragOriginHeight = 0;

  /// 周末没课（5 列）时拖拽自动展开到周一~周日（方案 A 整表一体缩放）：
  /// 网格按 7 列布局渲染，整体 Transform scale 从 7/5（五列填满、
  /// 周末在画面外被裁掉）平滑缩到 1.0（七列全显），不逐列伸缩。
  late final AnimationController _expandController;
  bool _dragExpandedWeekend = false;

  static const double _rowHeight = 60.0;
  static const double _timeColWidth = 38.0;
  static const _weekdays = ['', '一', '二', '三', '四', '五', '六', '日'];

  int get _currentRealWeek => widget.data.clampedWeekForDate(DateTime.now());

  @override
  void initState() {
    super.initState();
    _selectedWeek = _currentRealWeek;
    _pageController = PageController(initialPage: _selectedWeek - 1);
    _settleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
    );
    _expandController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    )..addListener(_onExpandTick);
    _textRevealController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
      value: 0,
    )..addListener(() => _dragOverlay?.markNeedsBuild());
    _growController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 460),
      value: 0,
    )..addListener(() => _dragOverlay?.markNeedsBuild());
  }

  /// 展开/收缩到目标进度：约 500ms spring 曲线（easeOutBack 带轻微
  /// overshoot，整表缩放略过 1.0 再弹回），按剩余距离等比缩短时长，
  /// 中途反向（缩回时又拖起）不跳变。
  void _animateExpandTo(double target) {
    final distance = (target - _expandController.value).abs();
    if (distance < 0.001) return;
    _expandController.animateTo(
      target,
      duration: Duration(milliseconds: (500 * distance).round()),
      curve: Curves.easeOutBack,
    );
  }

  /// 当前整表缩放倍率：展开进度 0 时 7/5、1 时 1.0。
  double get _wholeScale => wholeGridScaleForProgress(_expandController.value);

  /// 展开/收缩动画每帧：整表缩放变了，落点判定按逆变换跟随实际
  /// 屏幕几何，手指不动时目标格也随缩放正确迁移，不跳格错位。
  void _onExpandTick() {
    if (_dragCourse == null || _dragSettling || !_dragExpandedWeekend) {
      return;
    }
    final box = _canvasBox;
    if (box != null && box.hasSize) {
      _dragColWidth = box.size.width / 7 * _wholeScale;
    }
    _updateDragTarget();
    _dragOverlay?.markNeedsBuild();
  }

  @override
  void dispose() {
    _velocityDecayTimer?.cancel();
    _dragOverlay?.remove();
    _textRevealController.dispose();
    _growController.dispose();
    _expandController.dispose();
    _settleController.dispose();
    _pageController.dispose();
    _gridScrollController.dispose();
    super.dispose();
  }

  /// Jumps the week grid to a week containing [course] and scrolls vertically
  /// so the course's target slot is comfortably visible in viewport.
  Future<void> focusWeekForCourse(CourseItem course) async {
    final targetWeek = course.weeks.contains(_selectedWeek)
        ? _selectedWeek
        : (course.weeks.contains(_currentRealWeek)
            ? _currentRealWeek
            : (course.weeks.isNotEmpty
                ? course.weeks.first
                : _currentRealWeek));
    final clamped = targetWeek.clamp(1, widget.data.totalWeeks);
    if (_selectedWeek != clamped) {
      setState(() => _selectedWeek = clamped);
      if (_pageController.hasClients) {
        _pageController.jumpToPage(clamped - 1);
      }
    }
    if (_gridScrollController.hasClients) {
      final desiredTop = ((course.startPeriod - 2).clamp(0, 9)) * _rowHeight;
      final maxExtent = _gridScrollController.position.maxScrollExtent;
      await _gridScrollController.animateTo(
        desiredTop.clamp(0.0, maxExtent),
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
      );
    }
  }

  /// Computes exact global screen Rect for [course]'s target cell in the grid.
  Rect? rectForCourseSlot(CourseItem course) {
    final box = _gridCanvasKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    final origin = box.localToGlobal(Offset.zero);
    // 整表一体缩放中：布局按 7 列，屏幕矩形 = 布局矩形乘当前倍率。
    final scale = _renderedWholeMode ? _renderedWholeScale : 1.0;
    final dayCount = _renderedWholeMode
        ? 7.0
        : (course.dayOfWeek >= 6 ? 7.0 : _renderedDayCount.toDouble());
    final colWidth = box.size.width / dayCount;
    final left = origin.dx + ((course.dayOfWeek - 1) * colWidth + 2.5) * scale;
    // 纵向有布局行高补偿（见网格渲染），视觉行高恒定，只剩内边距随缩放。
    final top = origin.dy + (course.startPeriod - 1) * _rowHeight + 3 * scale;
    final span = (course.endPeriod - course.startPeriod + 1).clamp(1, 11);
    final height = span * _rowHeight - 6 * scale;
    final width = (colWidth - 5) * scale;
    return Rect.fromLTWH(left, top, width, height);
  }

  void triggerLandPulse(String courseId) {
    if (!mounted) return;
    setState(() => _pulsingCourseId = courseId);
    Future<void>.delayed(const Duration(milliseconds: 520), () {
      if (mounted && _pulsingCourseId == courseId) {
        setState(() => _pulsingCourseId = null);
      }
    });
  }

  void _jumpToWeek(int week) {
    final target = week.clamp(1, widget.data.totalWeeks);
    HapticFeedback.selectionClick();
    setState(() => _selectedWeek = target);
    _pageController.animateToPage(
      target - 1,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  void _showWeekPicker() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '切换教学周',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: List.generate(widget.data.totalWeeks, (i) {
                    final wk = i + 1;
                    final isSelected = wk == _selectedWeek;
                    final isCurrent = wk == _currentRealWeek;
                    return ChoiceChip(
                      label: Text(isCurrent ? '第$wk周(本周)' : '第$wk周'),
                      selected: isSelected,
                      onSelected: (_) {
                        Navigator.of(ctx).pop();
                        _jumpToWeek(wk);
                      },
                    );
                  }),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showOverlapChooser(List<CourseItem> group) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '该时段有重叠课程',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(
                  '点选查看详情，若某门为重修免听可一键隐藏整门课',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                ...group.map(
                  (c) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      c.name,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      [
                        if (c.courseType.isNotEmpty) c.courseType,
                        c.location.isEmpty ? '地点待定' : c.location,
                        if (c.teacher.isNotEmpty) c.teacher,
                      ].join(' · '),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      widget.onCourseTap(c);
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Compute vertical offset of the coral current-time hairline if now is within bell hours.
  double? _currentTimeOffset(DateTime now, int maxPeriod) {
    final nowMin = now.hour * 60 + now.minute;
    final firstStart = widget.config.periodOf(1)?.startMinutes ?? 480;
    final lastEnd = widget.config.periodOf(maxPeriod)?.endMinutes ?? 1270;
    if (nowMin < firstStart || nowMin > lastEnd) return null;

    for (var p = 1; p <= maxPeriod; p++) {
      final b = widget.config.periodOf(p);
      if (b == null) continue;
      if (nowMin <= b.endMinutes) {
        if (nowMin <= b.startMinutes) {
          return (p - 1) * _rowHeight;
        }
        final frac =
            (nowMin - b.startMinutes) / (b.endMinutes - b.startMinutes);
        return (p - 1 + frac.clamp(0.0, 1.0)) * _rowHeight;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.data.hasAnyCourses) {
      return Center(
        child: FilledButton(
          onPressed: widget.onSyncTap,
          child: const Text('同步教务课表后查看周视图'),
        ),
      );
    }

    final isCurrent = _selectedWeek == _currentRealWeek;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 2, 12, 6),
          child: Row(
            children: [
              IconButton(
                icon: const Icon(Icons.chevron_left_rounded),
                onPressed: _selectedWeek > 1
                    ? () => _jumpToWeek(_selectedWeek - 1)
                    : null,
              ),
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: _showWeekPicker,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '第 $_selectedWeek 周',
                        style: const TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 6),
                      if (isCurrent)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.accentSoft(context),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '本周',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AppColors.accent(context),
                            ),
                          ),
                        ),
                      const Icon(Icons.arrow_drop_down_rounded, size: 20),
                    ],
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.chevron_right_rounded),
                onPressed: _selectedWeek < widget.data.totalWeeks
                    ? () => _jumpToWeek(_selectedWeek + 1)
                    : null,
              ),
              const Spacer(),
              if (!isCurrent)
                TextButton(
                  onPressed: () => _jumpToWeek(_currentRealWeek),
                  child: const Text('回本周'),
                ),
            ],
          ),
        ),
        Expanded(
          child: PageView.builder(
            controller: _pageController,
            physics: const BouncingScrollPhysics(),
            itemCount: widget.data.totalWeeks,
            onPageChanged: (idx) => setState(() => _selectedWeek = idx + 1),
            itemBuilder: (context, idx) =>
                RepaintBoundary(child: _buildWeekGrid(context, idx + 1)),
          ),
        ),
      ],
    );
  }

  Widget _buildWeekGrid(BuildContext context, int week) {
    // 只有当前页参与拖拽展开动画，其它周页面照常渲染。
    if (week != _selectedWeek) return _buildWeekGridInner(context, week);
    return AnimatedBuilder(
      animation: _expandController,
      builder: (_, __) => _buildWeekGridInner(context, week),
    );
  }

  Widget _buildWeekGridInner(BuildContext context, int week) {
    final scheme = Theme.of(context).colorScheme;
    final now = DateTime.now();

    // 当周例外套用后渲染：拖过的课在本周显示新时段，其它周原样。
    final visibleCourses = widget.data.effectiveCoursesForWeek(week).where((c) {
      if (widget.data.isCourseHiddenOrExempt(c)) return false;
      if (c.weeks.contains(week)) return true;
      return widget.data.showNonCurrentWeekInGrid;
    }).toList();

    final hasWeekend = visibleCourses.any((c) => c.dayOfWeek >= 6);
    final baseDayCount = hasWeekend ? 7 : 5;
    // 方案 A 整表一体缩放：5 列周拖拽展开（含松手缩回动画）期间，
    // 表头与网格一律按 7 列布局渲染，整体 Transform scale 从 7/5
    // 缩到 1.0，周末列从画面外随整表进入；不逐列伸缩/淡入。
    // 非拖拽时保持原 5 列渲染，画面与之前一致；本来 7 列不变。
    final wholeMode = week == _selectedWeek &&
        baseDayCount == 5 &&
        (_dragExpandedWeekend || _expandController.value > 0.001);
    final scale = wholeMode ? _wholeScale : 1.0;
    final renderDayCount = wholeMode ? 7 : baseDayCount;
    if (week == _selectedWeek) {
      _renderedDayCount = baseDayCount;
      _renderedWholeMode = wholeMode;
      _renderedWholeScale = scale;
    }
    final maxPeriod = visibleCourses.fold<int>(
      10,
      (prev, c) => c.endPeriod > prev ? c.endPeriod : prev,
    );

    // Group active courses by exact slot (dayOfWeek, startPeriod) so overlapping
    // courses render cleanly with a "+N" indicator instead of silently burying one.
    final activeInWeek = visibleCourses
        .where((c) =>
            c.weeks.contains(week) && c.id != widget.hiddenFlyingCourseId)
        .toList();
    final nonCurrentInWeek =
        visibleCourses.where((c) => !c.weeks.contains(week)).toList();

    final slotGroups = <String, List<CourseItem>>{};
    for (final c in activeInWeek) {
      final key = '${c.dayOfWeek}_${c.startPeriod}';
      slotGroups.putIfAbsent(key, () => []).add(c);
    }
    for (final group in slotGroups.values) {
      group.sort((a, b) {
        // Prioritize primary (初修) courses over retake courses
        if (a.isRetake != b.isRetake) return a.isRetake ? 1 : -1;
        return a.name.compareTo(b.name);
      });
    }

    final mondayDate = widget.data.dateForWeekAndDay(week, 1);
    final todayColIndex = (week == widget.data.weekNumberForDate(now) &&
            now.weekday <= renderDayCount)
        ? now.weekday - 1
        : null;
    final nowY =
        todayColIndex != null ? _currentTimeOffset(now, maxPeriod) : null;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 8, 8),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final gridWidth = constraints.maxWidth - _timeColWidth;
              const headerHeight = 38.0;
              // 表头随整表一起缩放：7 列布局、左上锚点、右侧裁掉，
              // 与下方网格同一倍率，列始终对齐。
              return Row(
                children: [
                  SizedBox(
                    width: _timeColWidth,
                    height: headerHeight,
                    child: Center(
                      child: Text(
                        '${mondayDate.month}月',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: gridWidth,
                    height: headerHeight,
                    child: ClipRect(
                      child: Transform.scale(
                        scale: scale,
                        alignment: Alignment.topLeft,
                        child: SizedBox(
                          width: gridWidth,
                          // 布局高度除以倍率补偿，表头视觉高度恒定不跳。
                          height: headerHeight / scale,
                          child: Row(
                            children: List.generate(renderDayCount, (i) {
                              final dow = i + 1;
                              final date =
                                  widget.data.dateForWeekAndDay(week, dow);
                              final isToday = date.year == now.year &&
                                  date.month == now.month &&
                                  date.day == now.day;
                              return SizedBox(
                                width: gridWidth / renderDayCount,
                                child: Container(
                                  margin:
                                      const EdgeInsets.symmetric(horizontal: 2),
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 4),
                                  decoration: isToday
                                      ? BoxDecoration(
                                          color: scheme.primary,
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        )
                                      : null,
                                  child: Column(
                                    children: [
                                      Text(
                                        '周${_weekdays[dow]}',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: isToday
                                              ? FontWeight.w600
                                              : FontWeight.w500,
                                          color: isToday
                                              ? scheme.onPrimary
                                              : scheme.onSurface,
                                        ),
                                      ),
                                      Text(
                                        '${date.day}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: isToday
                                              ? scheme.onPrimary
                                                  .withValues(alpha: 0.8)
                                              : scheme.onSurfaceVariant,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.clip,
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            controller: week == _selectedWeek ? _gridScrollController : null,
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            padding: const EdgeInsets.fromLTRB(4, 0, 8, 24),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final gridWidth = constraints.maxWidth - _timeColWidth;
                // 布局列宽恒定（整表模式 7 列），缩放只靠 Transform，
                // 列与列之间不各自伸缩。
                final colWidth = gridWidth / renderDayCount;
                final totalHeight = maxPeriod * _rowHeight;
                // 布局行高除以倍率补偿：整表缩放只改变列宽与字号，
                // 视觉行高恒定，拖起/缩回瞬间与原 5 列画面严丝合缝不跳。
                final layoutRowHeight = _rowHeight / scale;

                return SizedBox(
                  height: totalHeight,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: _timeColWidth,
                        child: Column(
                          children: List.generate(maxPeriod, (i) {
                            final p = i + 1;
                            final bell = widget.config.periodOf(p);
                            return SizedBox(
                              height: _rowHeight,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    '$p',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                  if (bell != null)
                                    Text(
                                      bell.start,
                                      style: TextStyle(
                                        fontSize: 9,
                                        color: scheme.onSurfaceVariant
                                            .withValues(alpha: 0.7),
                                      ),
                                    ),
                                ],
                              ),
                            );
                          }),
                        ),
                      ),
                      SizedBox(
                        key: week == _selectedWeek ? _gridCanvasKey : null,
                        width: gridWidth,
                        height: totalHeight,
                        // 整表一体缩放：左上锚点，scale=7/5 时周末列在
                        // 画面外被裁掉，缩到 1.0 时七列全显。
                        child: ClipRect(
                          child: Transform.scale(
                            scale: scale,
                            alignment: Alignment.topLeft,
                            child: SizedBox(
                              width: gridWidth,
                              height: totalHeight / scale,
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  // Subtle horizontal period hairlines
                                  ...List.generate(maxPeriod, (i) {
                                    final isBreak = i == 4 || i == 8;
                                    return Positioned(
                                      top: i * layoutRowHeight,
                                      left: 0,
                                      right: 0,
                                      child: Divider(
                                        height: 1,
                                        thickness: isBreak ? 1.0 : 0.6,
                                        color: AppColors.hairline(context),
                                      ),
                                    );
                                  }),

                                  // Current-time coral hairline ONLY on today's column (underneath cards so text stays crisp)
                                  if (todayColIndex != null && nowY != null)
                                    Positioned(
                                      top: nowY / scale,
                                      left: (now.weekday - 1) * colWidth,
                                      width: colWidth,
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 6,
                                            height: 6,
                                            decoration: BoxDecoration(
                                              color: AppColors.accent(context),
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                          Expanded(
                                            child: Container(
                                              height: 1.5,
                                              color: AppColors.accent(context),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),

                                  // Non-current week ghost bubbles
                                  ...nonCurrentInWeek.map(
                                    (c) => _buildBubbleCard(
                                      context,
                                      primary: c,
                                      group: [c],
                                      colWidth: colWidth,
                                      isCurrentWeek: false,
                                      week: week,
                                      dayCount: baseDayCount,
                                      maxPeriod: maxPeriod,
                                      rowHeight: layoutRowHeight,
                                    ),
                                  ),

                                  // Active matte Morandi soft bubbles
                                  ...slotGroups.values.map(
                                    (group) => _buildBubbleCard(
                                      context,
                                      primary: group.first,
                                      group: group,
                                      colWidth: colWidth,
                                      isCurrentWeek: true,
                                      week: week,
                                      dayCount: baseDayCount,
                                      maxPeriod: maxPeriod,
                                      rowHeight: layoutRowHeight,
                                    ),
                                  ),

                                  // 拖拽目标格高亮（冲突时红色）
                                  if (_dragCourse != null &&
                                      week == _selectedWeek &&
                                      _dragTarget != null)
                                    _buildDragHighlight(
                                        colWidth, layoutRowHeight),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBubbleCard(
    BuildContext context, {
    required CourseItem primary,
    required List<CourseItem> group,
    required double colWidth,
    required bool isCurrentWeek,
    required int week,
    required int dayCount,
    required int maxPeriod,
    double rowHeight = _rowHeight,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = CoursePalette.of(primary.colorIndex);
    final top = (primary.startPeriod - 1) * rowHeight + 3;
    final span = (primary.endPeriod - primary.startPeriod + 1).clamp(1, 11);
    final height = span * rowHeight - 6;
    final left = (primary.dayOfWeek - 1) * colWidth + 2.5;
    final width = colWidth - 5;

    final bgColor = isCurrentWeek
        ? (isDark ? palette.bgDark : palette.bgLight)
        : AppColors.surfaceAlt(context);
    final fgColor = isCurrentWeek
        ? (isDark ? palette.fgDark : palette.fgLight)
        : Theme.of(context)
            .colorScheme
            .onSurfaceVariant
            .withValues(alpha: 0.55);

    final extraCount = group.length - 1;
    final shortRoom = primary.shortLocation;
    final isPulsing = _pulsingCourseId == primary.id;

    final bubbleWidget = Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(15),
        border:
            isPulsing ? Border.all(color: palette.accent, width: 1.6) : null,
      ),
      child: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                primary.name,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: fgColor,
                  height: 1.26,
                ),
                maxLines: span >= 3 ? 4 : 3,
                overflow: TextOverflow.ellipsis,
              ),
              if (shortRoom.isNotEmpty)
                Text(
                  shortRoom,
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w500,
                    color: fgColor.withValues(alpha: 0.78),
                    height: 1.2,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
          if (extraCount > 0)
            Positioned(
              right: 0,
              top: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: fgColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '+$extraCount',
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    color: fgColor,
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    final isDraggingThis = _dragCourse?.id == primary.id;
    // 只有当前周、当前页的课可长按拖拽；非本周幽灵卡不拖。
    // 已有拖拽进行时其它卡一律不可拖：否则第二根手指长按另一张卡，
    // 它的 move/end 会串到当前拖拽上，浮动卡跳位甚至提前落位保存。
    final canDrag = isCurrentWeek &&
        week == _selectedWeek &&
        !_dragSettling &&
        (_dragCourse == null || isDraggingThis);

    return Positioned(
      top: top,
      left: left,
      width: width,
      height: height,
      // 拖拽期间必须保持同一个 GestureDetector 挂载，只切换 child：
      // 若整棵换成占位组件，手势识别器会被销毁，后续 move/end
      // 永不触发，浮动卡卡住不动。settling 期间 canDrag 为 false，
      // 回调置空不会重复触发（end 已先于 settling 发生）。
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // 长按后才接管拖拽；普通点按与周次横滑、纵向滚动不受影响
        // （移动超限会取消长按，手势归还 PageView/ScrollView）。
        onLongPressStart: canDrag
            ? (d) => _startDrag(primary, d.globalPosition,
                dayCount: dayCount, maxPeriod: maxPeriod)
            : null,
        // move/end/cancel 再按课程 id 守一层：只认正在拖的这张卡，
        // 其它卡的手势事件绝不驱动当前拖拽。
        onLongPressMoveUpdate: canDrag
            ? (d) {
                if (_dragCourse?.id == primary.id) {
                  _updateDrag(d.globalPosition);
                }
              }
            : null,
        onLongPressEnd: canDrag
            ? (_) {
                if (_dragCourse?.id == primary.id) _endDrag();
              }
            : null,
        onLongPressCancel: canDrag
            ? () {
                if (_dragCourse?.id == primary.id) _cancelDrag();
              }
            : null,
        child: isDraggingThis
            ? _buildDragPlaceholder(context, palette)
            : TactileTap(
                pressedScale: 0.95,
                onTap: () {
                  if (extraCount > 0) {
                    _showOverlapChooser(group);
                  } else {
                    widget.onCourseTap(primary);
                  }
                },
                child: isPulsing
                    ? TweenAnimationBuilder<double>(
                        tween: Tween(begin: 1.09, end: 1.0),
                        duration: const Duration(milliseconds: 420),
                        curve: Curves.elasticOut,
                        builder: (_, s, child) =>
                            Transform.scale(scale: s, child: child),
                        child: bubbleWidget,
                      )
                    : bubbleWidget,
              ),
      ),
    );
  }

  /// 拖拽时原格留空位占位。
  Widget _buildDragPlaceholder(BuildContext context, CoursePalette palette) {
    return Container(
      decoration: BoxDecoration(
        color: palette.accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: palette.accent.withValues(alpha: 0.45),
          width: 1.2,
        ),
      ),
      child: Icon(
        Icons.drag_indicator_rounded,
        size: 18,
        color: palette.accent.withValues(alpha: 0.6),
      ),
    );
  }

  /// 拖拽目标格高亮，冲突时红色提示。位置按 7 列布局坐标，
  /// 随整表 Transform 一起缩放，与实际列始终对齐。
  Widget _buildDragHighlight(double colWidth, double rowHeight) {
    final target = _dragTarget!;
    final span =
        (_dragCourse!.endPeriod - _dragCourse!.startPeriod + 1).clamp(1, 11);
    final color =
        _dragConflict ? const Color(0xFFE5484D) : AppColors.accent(context);
    return Positioned(
      top: (target.startPeriod - 1) * rowHeight + 3,
      left: (target.dayOfWeek - 1) * colWidth + 2.5,
      width: math.max(0.0, colWidth - 5),
      height: span * rowHeight - 6,
      child: IgnorePointer(
        child: Container(
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: color, width: 1.6),
          ),
        ),
      ),
    );
  }

  // ---- 拖拽状态机 ----

  RenderBox? get _canvasBox =>
      _gridCanvasKey.currentContext?.findRenderObject() as RenderBox?;

  int get _dragSpan =>
      (_dragCourse!.endPeriod - _dragCourse!.startPeriod + 1).clamp(1, 11);

  /// 某格中心（全局坐标），吸附/回弹动画的终点。
  /// 整表一体缩放中：布局坐标（7 列）乘当前倍率换算到屏幕；
  /// [expandOverride] 用于吸附到周末时按展开完成（倍率 1.0）算终点，
  /// 与展开动画同步落位。
  Offset? _cellCenterGlobal(int day, int start, int span,
      {double? expandOverride}) {
    final box = _canvasBox;
    if (box == null || !box.hasSize) return null;
    final origin = box.localToGlobal(Offset.zero);
    final scale = expandOverride != null
        ? wholeGridScaleForProgress(expandOverride)
        : (_dragExpandedWeekend ? _wholeScale : 1.0);
    final colWidth =
        box.size.width / (_dragExpandedWeekend ? 7 : _dragDayCount);
    final layoutCenter = Offset(
      (day - 1) * colWidth + colWidth / 2,
      // 布局行高有倍率补偿，纵向中心除以倍率再乘回，视觉位置恒定。
      ((start - 1) * _rowHeight + span * _rowHeight / 2) / scale,
    );
    return origin + layoutCenter * scale;
  }

  void _startDrag(
    CourseItem course,
    Offset globalPosition, {
    required int dayCount,
    required int maxPeriod,
  }) {
    if (_dragCourse != null || _dragSettling) return;
    final box = _canvasBox;
    if (box == null || !box.hasSize) return;
    HapticFeedback.mediumImpact();
    _dragMaxPeriod = maxPeriod;
    _dragVelocity = Offset.zero;
    _lastMoveAt = DateTime.now();
    _lastFingerPos = globalPosition;
    // 浮动卡中心先按展开前的原格几何对齐，跟手时再按手指位移走，
    // 整表缩放切换渲染的瞬间卡片不跳位。
    _dragExpandedWeekend = false;
    _dragDayCount = dayCount;
    _dragColWidth = box.size.width / dayCount;
    _dragCenter = _cellCenterGlobal(
          course.dayOfWeek,
          course.startPeriod,
          (course.endPeriod - course.startPeriod + 1).clamp(1, 11),
        ) ??
        globalPosition;
    // 周末没课只有周一~周五：拖起即整表一体缩放展开到周一~周日，
    // 落点允许周六/周日（dayOfWeek 6/7）；本来 7 列行为不变。
    _dragExpandedWeekend = dayCount == 5;
    if (!_dragExpandedWeekend) {
      // 上次拖到周末保存后控制器停在 1，7 列下先归零，
      // 免得日后周末课被删、网格回 5 列时误判已展开。
      _expandController.value = 0;
    }
    _dragDayCount = _dragExpandedWeekend ? 7 : dayCount;
    _dragCourse = course;
    // 浮动卡初始尺寸与原卡一致（列宽-5、跨节高-6），再平滑放大。
    _dragOriginWidth = _dragColWidth - 5;
    _dragOriginHeight =
        (course.endPeriod - course.startPeriod + 1).clamp(1, 11) * _rowHeight -
            6;
    _textRevealController.value = 0;
    _growController.value = 0;
    _updateDragTarget();
    setState(() {});
    _dragOverlay = OverlayEntry(builder: (_) => _buildFloatingCard());
    Overlay.of(context).insert(_dragOverlay!);
    // 课名文字高斯模糊浮现：sigma 12→0 加淡入，约 600ms；
    // 同时从原卡尺寸 spring 放大，Q 弹不生硬。
    _textRevealController.forward(from: 0);
    _growController.forward(from: 0);
    if (_dragExpandedWeekend) {
      _animateExpandTo(1);
    }
    // 手指停住时速度衰减，拉伸慢慢恢复。
    _velocityDecayTimer?.cancel();
    _velocityDecayTimer = Timer.periodic(const Duration(milliseconds: 16), (_) {
      if (_dragCourse == null || _dragSettling) return;
      if (_dragVelocity.distance < 8) return;
      _dragVelocity *= 0.82;
      _dragOverlay?.markNeedsBuild();
    });
  }

  void _updateDrag(Offset globalPosition) {
    if (_dragCourse == null || _dragSettling) return;
    final now = DateTime.now();
    final dt = _lastMoveAt == null
        ? 0.016
        : now.difference(_lastMoveAt!).inMicroseconds / 1e6;
    _lastMoveAt = now;
    // 按手指位移走（保留按下时手指与卡中心的偏移，不跳位）。
    final delta = globalPosition - _lastFingerPos;
    _lastFingerPos = globalPosition;
    _dragCenter += delta;
    if (dt > 0.001) {
      // 速度平滑，避免单帧抖动让拉伸乱跳。
      _dragVelocity = Offset.lerp(_dragVelocity, delta / dt, 0.35)!;
    }
    _updateDragTarget();
    _dragOverlay?.markNeedsBuild();
  }

  /// 按浮动卡中心算落点与冲突；只在变化时 setState 刷高亮。
  void _updateDragTarget() {
    final box = _canvasBox;
    if (box == null || !box.hasSize || _dragCourse == null) return;
    // 整表一体缩放：手指屏幕坐标逆变换回 7 列布局坐标再判落点，
    // 动画中目标格随缩放后的实际屏幕几何走。
    final scale = _dragExpandedWeekend ? _wholeScale : 1.0;
    final local = (_dragCenter - box.localToGlobal(Offset.zero)) / scale;
    final target = weekDragTargetForCenter(
      localX: local.dx,
      localY: local.dy,
      colWidth: box.size.width / _dragDayCount,
      rowHeight: _rowHeight / scale,
      dayCount: _dragDayCount,
      maxPeriod: _dragMaxPeriod,
      span: _dragSpan,
    );
    final conflict = target != null &&
        weekDragHasConflict(
          // 冲突按当周实际显示位置算（套当周例外），只看当周有课的。
          courses: widget.data.effectiveCoursesForWeek(_selectedWeek),
          dragged: _dragCourse!,
          target: target,
          isHiddenOrExempt: widget.data.isCourseHiddenOrExempt,
          week: _selectedWeek,
        );
    if (target != _dragTarget || conflict != _dragConflict) {
      _dragTarget = target;
      _dragConflict = conflict;
      if (mounted) setState(() {});
    }
  }

  void _cancelDrag() {
    if (_dragCourse == null || _dragSettling) return;
    _settleDrag(save: false);
  }

  void _endDrag() {
    if (_dragCourse == null || _dragSettling) return;
    final course = _dragCourse!;
    final target = _dragTarget;
    final moved = target != null &&
        !_dragConflict &&
        (target.dayOfWeek != course.dayOfWeek ||
            target.startPeriod != course.startPeriod);
    // 冲突/拖出/超范围/原位：回弹不保存。
    _settleDrag(save: moved);
  }

  /// 松手惯性吸附：spring overshoot 落入目标格（或回弹原位），
  /// 落稳后才走微调保存路径。
  Future<void> _settleDrag({required bool save}) async {
    final course = _dragCourse!;
    final span = _dragSpan;
    final destDay = save ? _dragTarget!.dayOfWeek : course.dayOfWeek;
    final destStart = save ? _dragTarget!.startPeriod : course.startPeriod;
    // 拖到周六/周日：终点按展开完成算，展开动画与吸附同步走完；
    // 其它情况冻结展开进度，吸附落稳、浮动卡消失后再缩回 5 列。
    final keepWeekend = save && destDay >= 6 && _dragExpandedWeekend;
    final dest = _cellCenterGlobal(destDay, destStart, span,
        expandOverride: keepWeekend ? 1.0 : null);
    _dragSettling = true;
    _velocityDecayTimer?.cancel();
    if (_dragExpandedWeekend) {
      if (keepWeekend) {
        _animateExpandTo(1);
      } else {
        _expandController.stop();
      }
    }
    if (dest != null) {
      final from = _dragCenter;
      final curved =
          CurvedAnimation(parent: _settleController, curve: Curves.elasticOut);
      final anim = Tween<Offset>(begin: from, end: dest).animate(curved);
      void tick() {
        _dragCenter = anim.value;
        _dragVelocity *= 0.8;
        _dragOverlay?.markNeedsBuild();
      }

      anim.addListener(tick);
      _settleController.reset();
      try {
        await _settleController.forward();
      } finally {
        anim.removeListener(tick);
        // CurvedAnimation 会挂在 controller 上，不释放每次拖拽漏一个。
        curved.dispose();
      }
    }
    if (!mounted) return;
    var saved = false;
    if (save) {
      // 只改当周：写当周例外（拖回原时段则清除），不动课程本身，
      // 其它周原样；落盘+小组件+提醒由 controller 内含。
      try {
        await widget.onCourseMoved(course, _selectedWeek, destDay, destStart);
        saved = true;
      } catch (_) {
        // 保存失败不吞错到界面外：原位数据未变，清掉拖拽态即可。
      }
    }
    // 已拖到周末且保存成功：周末有课，网格保持 7 列不缩回；
    // 否则浮动卡消失后动画缩回 5 列。
    _clearDrag(keepWeekend: saved && destDay >= 6);
  }

  void _clearDrag({bool keepWeekend = false}) {
    _velocityDecayTimer?.cancel();
    _dragOverlay?.remove();
    _dragOverlay = null;
    _dragCourse = null;
    _dragTarget = null;
    _dragConflict = false;
    _dragSettling = false;
    _dragVelocity = Offset.zero;
    _textRevealController.value = 0;
    _growController.value = 0;
    if (_dragExpandedWeekend) {
      _dragExpandedWeekend = false;
      if (keepWeekend) {
        // 保存后周末有课、网格本就是 7 列，展开进度归零不影响显示，
        // 免得日后周末课没了、回 5 列时误判已展开。
        _expandController.value = 0;
      } else if (mounted) {
        // 浮动卡已消失，网格动画缩回周一~周五。
        _animateExpandTo(0);
      }
    }
    if (mounted) setState(() {});
  }

  /// 浮动聚焦卡：只显示课程名称、无下划线，字数均衡分行
  /// （不出现一行只有一个字）。长按时从原卡尺寸/位置 spring
  /// 平滑放大（Q 弹），不是突然出现大卡；课名文字本身高斯
  /// 模糊浮现（sigma 12→0 加淡入），卡面实色、不是整卡毛玻璃。
  /// 冲突只用红色边框提示、不加文字；放下吸附带 squash。
  Widget _buildFloatingCard() {
    final course = _dragCourse;
    if (course == null) return const SizedBox.shrink();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = CoursePalette.of(course.colorIndex);
    final span = _dragSpan;
    final targetWidth = math.min(200.0, math.max(_dragColWidth - 5, 118.0));
    final targetHeight = math.max(span * _rowHeight - 6, 96.0);
    // 起始尺寸与原卡一致；异常时回退目标尺寸，避免 0 尺寸闪烁。
    final originWidth = _dragOriginWidth > 0 ? _dragOriginWidth : targetWidth;
    final originHeight =
        _dragOriginHeight > 0 ? _dragOriginHeight : targetHeight;
    final stretch = weekDragStretch(_dragVelocity.dx, _dragVelocity.dy);
    // 文字浮现：easeOutCubic 让模糊先快后慢地散开、逐渐清晰。
    final reveal = Curves.easeOutCubic.transform(_textRevealController.value);
    final textSigma = 12 * (1 - reveal);
    // 放下吸附 squash：落位过程中横向鼓、纵向压，结束归零。
    final squash =
        _dragSettling ? math.sin(_settleController.value * math.pi) : 0.0;
    // 按目标卡宽算每行字数再均衡分行；长名放宽每行字数，
    // 保证最多 4 行、不溢出。
    final nameLength = course.name.trim().runes.length;
    final charsPerLine = math.max(
      ((targetWidth - 24) / 15).floor().clamp(3, 6),
      (nameLength / 4).ceil(),
    );
    final nameText =
        balancedCourseNameLines(course.name, maxCharsPerLine: charsPerLine)
            .join('\n');

    Widget nameWidget(double fontSize, Color color) {
      final text = Padding(
        // 给模糊留扩散空间，避免字边被裁掉。
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        // 放大过程中卡还窄时整段文字等比缩下，不逐字乱折行。
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            nameText,
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: FontWeight.w700,
              color: color,
              height: 1.25,
              decoration: TextDecoration.none,
            ),
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
        ),
      );
      if (textSigma < 0.1) return text;
      return Opacity(
        opacity: reveal.clamp(0.0, 1.0),
        child: ImageFiltered(
          imageFilter: ui.ImageFilter.blur(
            sigmaX: textSigma,
            sigmaY: textSigma,
          ),
          child: text,
        ),
      );
    }

    // 在原本基础上变大：进度 0 时尺寸/位置与原卡完全一致，
    // elasticOut spring 平滑放大到目标尺寸并带 Q 弹 overshoot。
    final grow = Curves.elasticOut.transform(_growController.value);
    final growClamped = grow.clamp(0.0, 1.0);
    final width = ui.lerpDouble(originWidth, targetWidth, grow)!;
    final height = ui.lerpDouble(originHeight, targetHeight, grow)!;
    final radius = ui.lerpDouble(15, 18, growClamped)!;
    // 浮动卡保持课程原色：卡面/字色始终 palette 原底色与原字色，
    // 不过渡到强调色；冲突时只加红色边框（见下方 border）。
    final cardColor = isDark ? palette.bgDark : palette.bgLight;
    final textColor = isDark ? palette.fgDark : palette.fgLight;
    return Positioned(
      left: _dragCenter.dx - width / 2,
      top: _dragCenter.dy - height / 2,
      width: width,
      height: height,
      child: IgnorePointer(
        child: Transform.scale(
          scaleX: stretch.scaleX * (1 + 0.08 * squash),
          scaleY: stretch.scaleY * (1 - 0.08 * squash),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.32 * growClamped),
                  blurRadius: 22,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius: BorderRadius.circular(radius),
                border: Border.all(
                  color: _dragConflict
                      ? const Color(0xFFE5484D)
                      : palette.accent.withValues(alpha: 0.45 * growClamped),
                  width: _dragConflict ? 2.2 : 1.2,
                ),
              ),
              child: Center(
                child: nameWidget(
                  ui.lerpDouble(11, 15, growClamped)!,
                  textColor,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
