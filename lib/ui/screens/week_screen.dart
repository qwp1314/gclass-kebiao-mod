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
import '../widgets/wheel_haptics.dart';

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

class WeekScreenState extends State<WeekScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late PageController _pageController;
  // 每周一个滚动控制器 + 记录偏移：左右滑切周时各周竖直滚动
  // 位置各自保留，切回来不跳回顶部。单控制器只挂当前页时，
  // 切页 detach/attach 会新建 ScrollPosition 从 0 开始。
  final Map<int, ScrollController> _gridControllers = {};
  static final Map<String, double> _charWidthCache = {};
  final Map<int, double> _gridOffsets = {};

  ScrollController _controllerForWeek(int week) {
    return _gridControllers.putIfAbsent(week, () {
      final c = ScrollController(initialScrollOffset: _gridOffsets[week] ?? 0);
      c.addListener(() {
        if (c.hasClients) _gridOffsets[week] = c.offset;
      });
      return c;
    });
  }

  final GlobalKey _gridCanvasKey = GlobalKey();
  late int _selectedWeek;
  int _renderedDayCount = 5;

  /// 当前页整表一体缩放的实际倍率（非展开时 1.0），供外部矩形换算。
  double _renderedWholeScale = 1.0;
  bool _renderedWholeMode = false;
  String? _pulsingCourseId;

  // ---- 长按拖拽改课（velocity-drag 风格）----
  CourseItem? _dragCourse;

  /// 拖起那一刻的周次：冲突判定与保存全程用它，不用当时的
  /// _selectedWeek——松手吸附期间切周不能把例外写到别的周。
  int _dragWeek = 1;
  int _dragDayCount = 5;
  int _dragMaxPeriod = 10;
  double _dragColWidth = 0;
  Offset _dragCenter = Offset.zero; // 浮动卡中心（全局坐标）
  Offset _dragVelocity = Offset.zero; // 平滑后的拖拽速度 px/s
  WeekDragTarget? _dragTarget;
  bool _dragConflict = false;
  bool _dragSettling = false;
  OverlayEntry? _dragOverlay;

  /// 拖拽+吸附期间的全屏透明 barrier：挡住第二根手指点切周按钮、
  /// 周次选择器、其它卡和底部 tab。否则吸附 380ms 内切周会把例外
  /// 写错周，切 tab 会让 TickerMode 冻结吸附动画、保存不发生、
  /// 浮动卡糊在单日页上。主手指的长按识别器在 barrier 插入前已
  /// 接管该 pointer，move/end 不受影响。
  OverlayEntry? _dragBarrier;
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
    WidgetsBinding.instance.addObserver(this);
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

  /// 拖拽中途旋转/尺寸变化：浮动卡中心是全局坐标、落点是旧几何算的，
  /// 不重算的话松手会保存到手指早已不在的那一格。等新尺寸布局完成
  /// （下一帧）按当前中心与新网格几何重算落点与列宽。
  @override
  void didChangeMetrics() {
    if (_dragCourse == null || _dragSettling || !mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _dragCourse == null || _dragSettling) return;
      final box = _canvasBox;
      if (box != null && box.hasSize) {
        _dragColWidth = box.size.width /
            _dragDayCount *
            (_dragExpandedWeekend ? _wholeScale : 1.0);
      }
      _updateDragTarget();
      _dragOverlay?.markNeedsBuild();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _velocityDecayTimer?.cancel();
    _dragBarrier?.remove();
    _dragBarrier = null;
    _dragOverlay?.remove();
    _dragOverlay = null;
    _textRevealController.dispose();
    _growController.dispose();
    _expandController.dispose();
    _settleController.dispose();
    _pageController.dispose();
    for (final c in _gridControllers.values) {
      c.dispose();
    }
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
    final desiredTop = ((course.startPeriod - 2).clamp(0, 9)) * _rowHeight;
    _gridOffsets[clamped] = desiredTop;
    // 切周后目标页可能下一帧才挂上控制器，等一帧再滚。
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final controller = _controllerForWeek(clamped);
    if (controller.hasClients) {
      final maxExtent = controller.position.maxScrollExtent;
      await controller.animateTo(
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
    showModalBottomSheet<int>(
      context: context,
      backgroundColor: Colors.transparent,
      elevation: 0,
      barrierColor: Colors.black.withValues(alpha: 0.22),
      builder: (ctx) {
        return _WeekWheelSheet(
          totalWeeks: widget.data.totalWeeks,
          initialWeek: _selectedWeek,
          currentWeek: _currentRealWeek,
        );
      },
    ).then((picked) {
      if (!mounted || picked == null || picked == _selectedWeek) return;
      _jumpToWeek(picked);
    });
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
            // 预建相邻周页面，左右滑时不在滑动中途现建整页网格，
            // 避免滑动观感卡顿。
            allowImplicitScrolling: true,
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
    // 所有页统一返回 AnimatedBuilder，树结构不能随 _selectedWeek 变化：
    // 原来未选中页返回 Column、选中页返回 AnimatedBuilder，滑动过半时
    // onPageChanged 的 setState 会让正在滑入/滑出的两页 widget 类型改变，
    // 整棵子树被销毁重建，造成滑动中途掉帧/一闪。
    // 未选中页把内容放进 child，展开动画期间不必跟着每帧重建。
    if (week == _selectedWeek) {
      return AnimatedBuilder(
        animation: _expandController,
        builder: (_, __) => _buildWeekGridInner(context, week),
      );
    }
    return AnimatedBuilder(
      animation: _expandController,
      builder: (_, child) => child!,
      child: _buildWeekGridInner(context, week),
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
                    // 星期栏不进整表 Transform：列宽按视觉宽度排、
                    // 超出部分裁掉，字号高度全程恒定。之前在
                    // Transform 里靠除以倍率补偿，字号/行高取整
                    // 会让星期栏上下跳动。
                    child: ClipRect(
                      child: Stack(
                        clipBehavior: Clip.hardEdge,
                        children: List.generate(renderDayCount, (i) {
                          final dow = i + 1;
                          final date = widget.data.dateForWeekAndDay(week, dow);
                          final isToday = date.year == now.year &&
                              date.month == now.month &&
                              date.day == now.day;
                          return Positioned(
                            left: i * gridWidth / renderDayCount * scale,
                            width: gridWidth / renderDayCount * scale,
                            height: headerHeight,
                            child: Container(
                              margin: const EdgeInsets.symmetric(horizontal: 2),
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              decoration: isToday
                                  ? BoxDecoration(
                                      color: scheme.primary,
                                      borderRadius: BorderRadius.circular(10),
                                    )
                                  : null,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    '周${_weekdays[dow]}',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      height: 1.15,
                                      fontWeight: isToday
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                      color: isToday
                                          ? scheme.onPrimary
                                          : scheme.onSurface,
                                    ),
                                    maxLines: 1,
                                    softWrap: false,
                                  ),
                                  Text(
                                    '${date.day}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      height: 1.15,
                                      color: isToday
                                          ? scheme.onPrimary
                                              .withValues(alpha: 0.8)
                                          : scheme.onSurfaceVariant,
                                    ),
                                    maxLines: 1,
                                    softWrap: false,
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
                ],
              );
            },
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            key: PageStorageKey<String>('week-grid-$week'),
            controller: _controllerForWeek(week),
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
                                      gridScale: scale,
                                      baseColWidth: gridWidth / baseDayCount,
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
                                      gridScale: scale,
                                      baseColWidth: gridWidth / baseDayCount,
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
    double gridScale = 1.0,
    double? baseColWidth,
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

    // 整表缩放时文字平滑调整：视觉字号随视觉列宽连续变化，
    // 布局字号再除以缩放倍率抵消 Transform，拖起瞬间不跳大、
    // 展开过程连续变小。换行按视觉宽度算每行字数，字数变化时
    // 每字在宽/窄排版位置之间平滑滑过去，不突然重排；文字始终裁在卡内。
    final scale = gridScale <= 0 ? 1.0 : gridScale;
    final visualColWidth = colWidth * scale;
    final baseCol = baseColWidth ?? visualColWidth;
    final nameVisualFont = smoothCardVisualFontSize(
        baseFontSize: 11,
        visualColWidth: visualColWidth,
        baseColWidth: baseCol);
    final roomVisualFont = smoothCardVisualFontSize(
        baseFontSize: 9.5,
        visualColWidth: visualColWidth,
        baseColWidth: baseCol);
    final nameFont = nameVisualFont / scale;
    final roomFont = roomVisualFont / scale;
    final maxNameLines = span >= 3 ? 4 : 3;
    // 卡内可用布局宽度：卡宽减左右内边距（6/scale 两侧）。
    final innerLayoutWidth = math.max(0.0, width - 12 / scale);
    // 逐字平滑移动：宽排版（五列）与窄排版（七列）各算一份
    // 每字格子位置，展开进度驱动每个字滑向新位置（带错峰），
    // 不再两种排版交叉淡入、位置突然重排。
    var perWide = ((baseCol - 17) / 11).round().clamp(2, 8);
    final narrowCol = baseCol * 5 / 7;
    final narrowFont = smoothCardVisualFontSize(
        baseFontSize: 11, visualColWidth: narrowCol, baseColWidth: baseCol);
    var perNarrow = ((narrowCol - 17) / narrowFont).round().clamp(2, 8);
    // 窄排版行数不能超上限，否则长课名展开中途回退整段省略号会跳变；
    // 每行字数至少够把课名塞进 maxNameLines 行，超宽靠等比缩。
    final nameLen = primary.name.trim().runes.length;
    final minPer = (nameLen / maxNameLines).ceil();
    if (perNarrow < minPer) perNarrow = minPer;
    if (perWide < minPer) perWide = minPer;
    final expandP = baseCol <= 0
        ? 0.0
        : ((baseCol - visualColWidth) / (baseCol * 2 / 7)).clamp(0.0, 1.0);
    final wideLines =
        balancedCourseNameLines(primary.name, maxCharsPerLine: perWide);
    final narrowLines =
        balancedCourseNameLines(primary.name, maxCharsPerLine: perNarrow);
    Widget nameWidget() {
      final chars =
          primary.name.trim().runes.map((r) => String.fromCharCode(r)).toList();
      final style = TextStyle(
        fontSize: nameFont,
        fontWeight: FontWeight.w600,
        color: fgColor,
        height: 1.26,
        decoration: TextDecoration.none,
      );
      // 静止状态（非缩放中）整段一个 Text：逐字渲染每卡十几个
      // Text 组件，左右滑/竖直滚时整页重绘明显卡顿。逐字只在
      // 展开/缩回动画期间用，起终点位置与整段排版一致不跳。
      // 行数超上限的长课名也回退整段省略号，不逐字硬塞出框。
      if (chars.isEmpty ||
          expandP <= 0.001 ||
          expandP >= 0.999 ||
          wideLines.length > maxNameLines ||
          narrowLines.length > maxNameLines) {
        return SizedBox(
          width: innerLayoutWidth,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              (expandP < 0.5 ? wideLines : narrowLines).join('\n'),
              style: style,
              maxLines: maxNameLines,
              overflow: TextOverflow.ellipsis,
              softWrap: false,
            ),
          ),
        );
      }
      final wideCells =
          balancedCharCells(primary.name, maxCharsPerLine: perWide);
      final narrowCells =
          balancedCharCells(primary.name, maxCharsPerLine: perNarrow);
      // 每字实际宽度（中英文混排也不散架），行内 x 按字宽累加。
      final widths = chars.map((ch) {
        final key = '$ch@${(nameFont * 4).round()}';
        return _charWidthCache.putIfAbsent(key, () {
          final tp = TextPainter(
            text: TextSpan(text: ch, style: style),
            textDirection: TextDirection.ltr,
          )..layout();
          return tp.width;
        });
      }).toList();
      double xOf(List<(int, int)> cells, int i) {
        var x = 0.0;
        for (var j = 0; j < i; j++) {
          if (cells[j].$2 == cells[i].$2) x += widths[j];
        }
        return x;
      }

      // 内容自然宽度取两种排版最宽一行，超卡内宽时 FittedBox
      // 整块等比缩进去（只缩不放），末字不裁、出框不发生。
      double rowWidth(List<(int, int)> cells) {
        var m = 0.0;
        for (var i = 0; i < chars.length; i++) {
          final right = xOf(cells, i) + widths[i];
          if (right > m) m = right;
        }
        return m;
      }

      final contentWidth =
          math.max(rowWidth(wideCells), rowWidth(narrowCells)) * 1.02;
      final lineHeight = nameFont * 1.26;
      final heightNow = lineHeight *
          (wideLines.length +
              (narrowLines.length - wideLines.length) * expandP);
      final n = chars.length;
      return SizedBox(
        width: innerLayoutWidth,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: contentWidth,
            height: heightNow,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                for (var i = 0; i < n; i++)
                  Positioned(
                    left: () {
                      final pp = charMoveProgress(expandP, i, n);
                      return xOf(wideCells, i) +
                          (xOf(narrowCells, i) - xOf(wideCells, i)) * pp;
                    }(),
                    top: () {
                      final pp = charMoveProgress(expandP, i, n);
                      return (wideCells[i].$2 +
                              (narrowCells[i].$2 - wideCells[i].$2) * pp) *
                          lineHeight;
                    }(),
                    child: Text(chars[i], style: style, softWrap: false),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    final extraCount = group.length - 1;
    final shortRoom = primary.shortLocation;
    final isPulsing = _pulsingCourseId == primary.id;

    final bubbleContent = Container(
      // 整表缩放时布局行高按倍率补偿变矮，竖直内边距同步按比例缩，
      // 免得 1 节课的卡片内容溢出（视觉内边距恒定）。
      padding: EdgeInsets.symmetric(
          horizontal: 6 / scale, vertical: 7 * rowHeight / _rowHeight),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(15 / scale),
        border:
            isPulsing ? Border.all(color: palette.accent, width: 1.6) : null,
      ),
      child: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              ClipRect(child: nameWidget()),
              if (shortRoom.isNotEmpty)
                Text(
                  shortRoom,
                  style: TextStyle(
                    fontSize: roomFont,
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

    // 每卡独立重绘边界：滑动时整页不逐卡重绘。
    final bubbleWidget = RepaintBoundary(child: bubbleContent);

    final isDraggingThis = _dragCourse?.id == primary.id;
    // 只有当前周、当前页的课可长按拖拽；非本周幽灵卡不拖。
    // 已有拖拽进行时其它卡一律不可拖：否则第二根手指长按另一张卡，
    // 它的 move/end 会串到当前拖拽上，浮动卡跳位甚至提前落位保存。
    final canDrag = isCurrentWeek &&
        week == _selectedWeek &&
        !_dragSettling &&
        (_dragCourse == null || isDraggingThis);

    return Positioned(
      // 必须带 key：拖拽中途 Stack 里插入新卡（加课飞入动画结束、
      // 当前时间线出现）时，无 key 元素按顺序复用，长按识别器会
      // 串到别的卡上，后续 move/end 丢失、拖拽与 barrier 卡死。
      key: ValueKey(
          'bubble-$week-${isCurrentWeek ? 1 : 0}-${primary.dayOfWeek}-${primary.startPeriod}-${primary.id}'),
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
                week: week, dayCount: dayCount, maxPeriod: maxPeriod)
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

  /// 拖拽时原格留虚线空位占位。
  Widget _buildDragPlaceholder(BuildContext context, CoursePalette palette) {
    return CustomPaint(
      painter: _DashedRoundedRectPainter(
        color: palette.accent.withValues(alpha: 0.55),
      ),
      child: Container(
        decoration: BoxDecoration(
          color: palette.accent.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(15),
        ),
        child: Icon(
          Icons.drag_indicator_rounded,
          size: 18,
          color: palette.accent.withValues(alpha: 0.6),
        ),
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
      key: const ValueKey('drag-highlight'),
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
    required int week,
    required int dayCount,
    required int maxPeriod,
  }) {
    if (_dragCourse != null || _dragSettling) return;
    final box = _canvasBox;
    if (box == null || !box.hasSize) return;
    HapticFeedback.mediumImpact();
    _dragWeek = week;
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
    // barrier 先插入、浮动卡在其上：第二指点不到界面任何按钮，
    // 拖拽与吸附期间周次/tab 都切不了，保存周次与动画不被打断。
    _dragBarrier = OverlayEntry(
      builder: (_) => const ModalBarrier(
        dismissible: false,
        color: Colors.transparent,
      ),
    );
    Overlay.of(context).insert(_dragBarrier!);
    // 用 overlay 自己的 context 取主题：拖拽中途系统切换深浅色时
    // 浮动卡跟随新主题，不停留在旧配色。
    _dragOverlay = OverlayEntry(builder: (ctx) => _buildFloatingCard(ctx));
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
          // 冲突按拖起那一周的实际显示位置算（套当周例外）。
          courses: widget.data.effectiveCoursesForWeek(_dragWeek),
          dragged: _dragCourse!,
          target: target,
          isHiddenOrExempt: widget.data.isCourseHiddenOrExempt,
          week: _dragWeek,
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
        // 兜底：ticker 被 mute（切 tab 已被 barrier 挡住，但退后台
        // 同样会冻结）时 forward 永不返回，保存不能跟着卡死；
        // 超时就先落盘清状态，动画恢复后自行播完无副作用。
        await _settleController.forward().timeout(
              const Duration(milliseconds: 900),
              onTimeout: () {},
            );
      } catch (_) {
        // 吸附中途页面被 dispose 时 ticker 被取消、forward 抛错：
        // 不能让异常吞掉保存与清状态，落盘照常走完。
      } finally {
        anim.removeListener(tick);
        // CurvedAnimation 会挂在 controller 上，不释放每次拖拽漏一个。
        curved.dispose();
      }
    }
    // 不因 !mounted 提前返回：页面已移除时保存仍要落盘，
    // _clearDrag 内部已对控制器/setState 做 mounted 守卫。
    // 唯一周末课拖回工作日：保存后网格从 7 列变 5 列，若不预置展开
    // 进度，保存通知重建的瞬间整表瞬间跳变（与拖到周末保持 7 列
    // 不对称）。先把展开进度置 1 并标记展开，保存后重建仍是 7 列
    // 布局，随后 _clearDrag 动画缩回 5 列；保存失败时网格仍是
    // 7 列，缩回动画不产生视觉变化。
    if (save &&
        destDay < 6 &&
        course.dayOfWeek >= 6 &&
        !_dragExpandedWeekend &&
        _dragDayCount == 7) {
      final otherWeekendVisible = widget.data
          .effectiveCoursesForWeek(_dragWeek)
          .any((c) =>
              c.id != course.id &&
              c.dayOfWeek >= 6 &&
              !widget.data.isCourseHiddenOrExempt(c) &&
              (c.weeks.contains(_dragWeek) ||
                  widget.data.showNonCurrentWeekInGrid));
      if (!otherWeekendVisible) {
        _dragExpandedWeekend = true;
        if (mounted) _expandController.value = 1;
      }
    }
    var saved = false;
    if (save) {
      // 只改当周：写当周例外（拖回原时段则清除），不动课程本身，
      // 其它周原样；落盘+小组件+提醒由 controller 内含。
      try {
        await widget.onCourseMoved(course, _dragWeek, destDay, destStart);
        saved = true;
      } catch (_) {
        // 保存失败不能静默：卡片已吸附到目标格又跳回原位，
        // 不提示用户只会以为拖拽没生效。原位数据未变，清拖拽态。
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('保存失败，已恢复原时段')),
          );
        }
      }
    }
    // 已拖到周末且保存成功：周末有课，网格保持 7 列不缩回；
    // 否则浮动卡消失后动画缩回 5 列。
    _clearDrag(keepWeekend: saved && destDay >= 6);
  }

  void _clearDrag({bool keepWeekend = false}) {
    _velocityDecayTimer?.cancel();
    _dragBarrier?.remove();
    _dragBarrier = null;
    _dragOverlay?.remove();
    _dragOverlay = null;
    _dragCourse = null;
    _dragTarget = null;
    _dragConflict = false;
    _dragSettling = false;
    _dragVelocity = Offset.zero;
    // 保存等待期间页面可能已被 dispose（控制器已释放），
    // 此时只清字段，不能再碰控制器。
    if (mounted) {
      _textRevealController.value = 0;
      _growController.value = 0;
    }
    if (_dragExpandedWeekend) {
      _dragExpandedWeekend = false;
      if (keepWeekend) {
        // 保存后周末有课、网格本就是 7 列，展开进度归零不影响显示，
        // 免得日后周末课没了、回 5 列时误判已展开。
        if (mounted) _expandController.value = 0;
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
  Widget _buildFloatingCard(BuildContext overlayContext) {
    final course = _dragCourse;
    if (course == null) return const SizedBox.shrink();
    final isDark = Theme.of(overlayContext).brightness == Brightness.dark;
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

/// 虚线圆角边框（原格占位）：沿圆角矩形路径按 dash/gap 切段描边。
class _DashedRoundedRectPainter extends CustomPainter {
  final Color color;

  const _DashedRoundedRectPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    const radius = 15.0;
    const dash = 5.0;
    const gap = 4.0;
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(
        Offset.zero & size,
        const Radius.circular(radius),
      ));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = math.min(distance + dash, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance = end + gap;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedRoundedRectPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// 选周滚轮底栏：上下滚动吸附，每过一周一声棘轮轻响 + 轻触感。
/// 弹层本身做成小组件同款「液态磨砂玻璃」：乳白→淡天蓝的半透明渐变 +
/// 顶部高光 + 双层白色描边（不模糊背后的界面）。
class _WeekWheelSheet extends StatefulWidget {
  final int totalWeeks;
  final int initialWeek;
  final int currentWeek;

  const _WeekWheelSheet({
    required this.totalWeeks,
    required this.initialWeek,
    required this.currentWeek,
  });

  @override
  State<_WeekWheelSheet> createState() => _WeekWheelSheetState();
}

class _WeekWheelSheetState extends State<_WeekWheelSheet> {
  static const double _itemExtent = 44;
  static const double _wheelHeight = 220;

  /// 滚轮循环滚动：把全部周数重复拼成很多圈，首尾相接可以一直滚。
  static const int _loopCycles = 80;

  late final FixedExtentScrollController _controller;
  late final ValueNotifier<int> _selectedIndex;
  bool _confirmPressed = false;
  bool _confirming = false;

  int get _itemCount => widget.totalWeeks * _loopCycles;

  /// 第 [index] 个滚轮位置对应的教学周（1 起）。
  int _weekAt(int index) => index % widget.totalWeeks + 1;

  @override
  void initState() {
    super.initState();
    final initialWeek = widget.initialWeek.clamp(1, widget.totalWeeks);
    // 从最中间那一圈开始，向上向下都能无限循环滚。
    final startIndex =
        (_loopCycles ~/ 2) * widget.totalWeeks + (initialWeek - 1);
    _controller = FixedExtentScrollController(initialItem: startIndex);
    _selectedIndex = ValueNotifier<int>(startIndex);
  }

  @override
  void dispose() {
    _selectedIndex.dispose();
    _controller.dispose();
    super.dispose();
  }

  /// 滚轮每停到新的一项：只通知滚轮区域刷新 + 轻微震动（静音，无声音）。
  /// 用 [ValueNotifier] 而不是 setState，避免换周时重建整个弹层外壳。
  void _onSelected(int index) {
    if (index == _selectedIndex.value) return;
    _selectedIndex.value = index;
    WheelHaptics.tick();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final glassText = isDark ? Colors.white : const Color(0xFF16202B);
    final glassSub = isDark ? const Color(0xFF98A1AD) : const Color(0xFF667085);
    final glassAccent =
        isDark ? const Color(0xFF7DD3FC) : const Color(0xFF0B69D4);
    // 弹层玻璃配色（浅色：乳白→淡天蓝；深色：灰→深灰），取色自小组件 9-patch 底图
    final glassA = isDark ? const Color(0x9E4C4C4C) : const Color(0xC7F8FBFE);
    final glassB = isDark ? const Color(0x8F282828) : const Color(0x8FEAF3FC);
    final glassStroke =
        isDark ? const Color(0x42FFFFFF) : const Color(0xD9FFFFFF);
    final glassInner =
        isDark ? const Color(0x24FFFFFF) : const Color(0x8CFFFFFF);
    final glassHi = isDark ? const Color(0x2EFFFFFF) : const Color(0x9EFFFFFF);
    final bandAlpha = isDark ? 0.12 : 0.08;
    final bandBorderAlpha = isDark ? 0.36 : 0.28;

    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      // 磨砂玻璃：只对弹层自身覆盖的区域做背景模糊，不整屏虚化。
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [glassA, glassB],
            ),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
            border: Border.all(color: glassStroke),
          ),
          child: Stack(
            children: [
              // 顶部白色高光
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: 120,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [glassHi, Colors.transparent],
                      ),
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(26),
                      ),
                    ),
                  ),
                ),
              ),
              // 内描边
              Positioned.fill(
                child: IgnorePointer(
                  child: Padding(
                    padding: const EdgeInsets.all(1),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(25)),
                        border: Border.all(color: glassInner),
                      ),
                    ),
                  ),
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.only(top: 10, bottom: 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 38,
                        height: 4,
                        decoration: BoxDecoration(
                          color: glassSub.withValues(alpha: 0.4),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Row(
                          children: [
                            Text(
                              '切换教学周',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                color: glassText,
                              ),
                            ),
                            const Spacer(),
                            // 确认：放在原「共 N 周」位置的纯文字按钮，无背景板，
                            // 按下轻微缩小回弹，松手才返回选中的周。
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTapDown: (_) =>
                                  setState(() => _confirmPressed = true),
                              onTapUp: (_) {
                                setState(() => _confirmPressed = false);
                                if (_confirming) return;
                                _confirming = true;
                                WheelHaptics.tick();
                                // 直接用当前停在中间的那一周，不再等吸附动画，
                                // 避免惯性未停时点确认出现停顿或偏一格。
                                Navigator.of(context).pop(
                                  _weekAt(_selectedIndex.value),
                                );
                              },
                              onTapCancel: () =>
                                  setState(() => _confirmPressed = false),
                              child: AnimatedScale(
                                scale: _confirmPressed ? 0.9 : 1.0,
                                duration: const Duration(milliseconds: 90),
                                curve: Curves.easeOut,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 2,
                                    vertical: 6,
                                  ),
                                  child: Text(
                                    '确认',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: glassAccent,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(
                        height: _wheelHeight,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            // 中间选中高亮带
                            IgnorePointer(
                              child: Container(
                                margin:
                                    const EdgeInsets.symmetric(horizontal: 16),
                                height: _itemExtent,
                                decoration: BoxDecoration(
                                  color:
                                      glassAccent.withValues(alpha: bandAlpha),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: glassAccent.withValues(
                                        alpha: bandBorderAlpha),
                                  ),
                                ),
                              ),
                            ),
                            // 滚轮本体：固定行高 44，松手吸附到最近一周。
                            // 用 ValueListenableBuilder 只刷新滚轮本身，
                            // 换周时玻璃外壳和头部不参与重建。
                            ValueListenableBuilder<int>(
                              valueListenable: _selectedIndex,
                              builder: (context, centerIndex, _) {
                                return ListWheelScrollView.useDelegate(
                                  controller: _controller,
                                  itemExtent: _itemExtent,
                                  physics: const FixedExtentScrollPhysics(),
                                  perspective: 0.0035,
                                  diameterRatio: 1.25,
                                  squeeze: 1.0,
                                  overAndUnderCenterOpacity: 0.38,
                                  onSelectedItemChanged: _onSelected,
                                  childDelegate: ListWheelChildBuilderDelegate(
                                    childCount: _itemCount,
                                    builder: (context, index) {
                                      final wk = _weekAt(index);
                                      // 按 index 而不是周数判中心：
                                      // 循环滚轮同一周有多个副本，只有中间那个高亮。
                                      final isCenter = index == centerIndex;
                                      return Center(
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              '第 $wk 周',
                                              style: TextStyle(
                                                fontSize: isCenter ? 20 : 17,
                                                fontWeight: isCenter
                                                    ? FontWeight.w700
                                                    : FontWeight.w600,
                                                color: isCenter
                                                    ? glassText
                                                    : glassSub,
                                              ),
                                            ),
                                            if (wk == widget.currentWeek) ...[
                                              const SizedBox(width: 8),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 6,
                                                  vertical: 1.5,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: glassAccent.withValues(
                                                    alpha: 0.14,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(5),
                                                ),
                                                child: Text(
                                                  '本周',
                                                  style: TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w600,
                                                    color: glassAccent,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      );
                                    },
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
