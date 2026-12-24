import 'dart:async';
import 'dart:ui' show ImageFilter, TileMode;
import 'package:flutter/material.dart';
import '../../models/app_config.dart';
import '../../models/course.dart';
import '../../models/timetable_state.dart';
import '../theme/app_theme.dart';
import '../widgets/rubber_segment.dart';
import '../widgets/tactile_tap.dart';

class TodayScreen extends StatefulWidget {
  final TimetableData data;
  final AppRemoteConfig config;
  final VoidCallback onSyncTap;
  final VoidCallback onAddManualTap;
  final void Function(CourseItem course) onCourseTap;
  final ValueChanged<Color?>? onHeroAccentChanged;

  const TodayScreen({
    super.key,
    required this.data,
    required this.config,
    required this.onSyncTap,
    required this.onAddManualTap,
    required this.onCourseTap,
    this.onHeroAccentChanged,
  });

  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen> {
  Timer? _clockTimer;
  DateTime _now = DateTime.now();
  int? _manualDayOffset;
  Color? _lastNotifiedAccent;
  bool _hasNotifiedAccent = false;

  static const _weekdays = ['', '周一', '周二', '周三', '周四', '周五', '周六', '周日'];

  void _syncHeroAccent(Color? accent) {
    final cb = widget.onHeroAccentChanged;
    if (cb == null) return;
    if (_hasNotifiedAccent && accent == _lastNotifiedAccent) return;
    _hasNotifiedAccent = true;
    _lastNotifiedAccent = accent;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) cb(accent);
    });
  }

  @override
  void initState() {
    super.initState();
    _clockTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    super.dispose();
  }

  DayScheduleView _resolveView() {
    if (_manualDayOffset == null) {
      return widget.data.resolvePrimaryDay(_now, widget.config);
    }
    final base = DateTime(_now.year, _now.month, _now.day)
        .add(Duration(days: _manualDayOffset!));
    return DayScheduleView(
      date: base,
      weekNumber: widget.data.weekNumberForDate(base),
      isTomorrowPreview: _manualDayOffset == 1,
      courses: widget.data.coursesForDate(base),
    );
  }

  String _formatCountdown(int diffMinutes) {
    if (diffMinutes <= 0) return '即将开始';
    final h = diffMinutes ~/ 60;
    final m = diffMinutes % 60;
    if (h == 0) return '$m 分钟后';
    if (m == 0) return '$h 小时后';
    return '$h 小时 $m 分钟后';
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.data.hasAnyCourses) {
      _syncHeroAccent(null);
      return _buildEmptyOnboarding(context);
    }

    final view = _resolveView();
    final scheme = Theme.of(context).colorScheme;
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final nowMin = _now.hour * 60 + _now.minute;
    final showingTomorrow = view.isTomorrowPreview;
    final dow = _weekdays[view.date.weekday];
    final weekLabel =
        view.weekNumber >= 1 && view.weekNumber <= widget.data.totalWeeks
            ? '第 ${view.weekNumber} 周'
            : (view.weekNumber < 1 ? '未开学' : '已结课');

    return ListView(
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 96),
      children: [
        // Top header matching V1 layout + Today/Tomorrow SegmentedButton
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    showingTomorrow ? '明日课表预告' : '今日课程',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                        ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$weekLabel · $dow · ${view.date.month}月${view.date.day}日',
                    style: TextStyle(
                      fontSize: 13,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            RubberSegment<int>(
              items: const [
                RubberSegmentItem(value: 0, label: '今天'),
                RubberSegmentItem(value: 1, label: '明天'),
              ],
              value: showingTomorrow ? 1 : 0,
              height: 36,
              fontSize: 13,
              radius: 11,
              inset: 3,
              onChanged: (val) => setState(() => _manualDayOffset = val),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // 今日/明日两页的课程数不同，两页高度本来就不一样。
        // 外面这层 AnimatedSize 让高度跟着切页动画一起过渡，
        // 否则切完那一刻父级突然按新页重新算高度，下面的内容会“跳”一下。
        AnimatedSize(
          duration:
              reduceMotion ? Duration.zero : const Duration(milliseconds: 450),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          clipBehavior: Clip.none,
          child: AnimatedSwitcher(
            // 今日/明日两页高度不同：默认布局是居中 Stack，新页面会按更高的那一页居中，
            // 切换瞬间整块内容先往下掉再回位，看起来像“下沉又弹回”。改成顶部对齐。
            layoutBuilder: (currentChild, previousChildren) => Stack(
              alignment: Alignment.topCenter,
              children: <Widget>[
                ...previousChildren,
                if (currentChild != null) currentChild,
              ],
            ),
            // 切页过渡时长：定在 450ms
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 450),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, anim) {
              final faded = FadeTransition(
                opacity: anim,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: Offset(showingTomorrow ? 0.04 : -0.04, 0),
                    end: Offset.zero,
                  ).animate(anim),
                  child: child,
                ),
              );
              if (reduceMotion) {
                return faded;
              }
              // 高斯模糊过渡：进入页 sigma 12→0，离开页 0→12（anim.value 走向相反），
              // 两页都虚化后交叉淡入淡出，避免两页文字叠在一起发糊。
              // 注意：这层包裹必须始终存在。早期版本在过渡末尾（sigma < 0.8 时）
              // 直接返回子节点，导致子树换了父节点类型而被整棵重建，卡片里的
              // 进度条等「入场动画」会从 0 再播一遍（看起来就是播两次）。
              // 所以这里固定返回 ImageFiltered，只让 sigma 收到 0。
              return AnimatedBuilder(
                animation: anim,
                child: faded,
                builder: (context, inner) {
                  final sigma = (1 - anim.value) * 12.0;
                  return ImageFiltered(
                    imageFilter: ImageFilter.blur(
                      sigmaX: sigma,
                      sigmaY: sigma,
                      tileMode: TileMode.decal,
                    ),
                    child: inner,
                  );
                },
              );
            },
            child: Column(
              key: ValueKey(
                  '${view.date.toIso8601String()}_${view.courses.length}'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildHeroCard(context, view, nowMin),
                const SizedBox(height: 18),
                if (view.courses.isNotEmpty) ...[
                  Row(
                    children: [
                      Text(
                        showingTomorrow
                            ? '明天共 ${view.courses.length} 门课'
                            : '今天共 ${view.courses.length} 门课',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const Spacer(),
                      if (widget.data.lastSyncedAt != null)
                        Text(
                          '离线已缓存',
                          style: TextStyle(
                            fontSize: 11,
                            color:
                                scheme.onSurfaceVariant.withValues(alpha: 0.8),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ...List.generate(
                    view.courses.length,
                    (idx) => _buildTimelineCard(
                      context,
                      view.courses[idx],
                      index: idx,
                      isTomorrow: showingTomorrow,
                      nowMin: nowMin,
                      reduceMotion: reduceMotion,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),

        if (widget.data.unslottedCourses.isNotEmpty) ...[
          const SizedBox(height: 14),
          _buildUnslottedSection(context),
        ],
      ],
    );
  }

  Widget _buildHeroCard(
    BuildContext context,
    DayScheduleView view,
    int nowMin,
  ) {
    final scheme = Theme.of(context).colorScheme;

    if (view.courses.isEmpty) {
      _syncHeroAccent(null);
      return Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              scheme.primaryContainer,
              scheme.secondaryContainer.withValues(alpha: 0.75),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(22),
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: scheme.surface.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(
                Icons.wb_sunny_outlined,
                color: scheme.primary,
                size: 26,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    view.isTomorrowPreview ? '明天也没有排课' : '今天没有排课',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: scheme.onPrimaryContainer,
                        ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '好好安排自习、实训或休息时间吧',
                    style: TextStyle(
                      fontSize: 13,
                      color: scheme.onPrimaryContainer.withValues(alpha: 0.8),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    CourseItem? focusCourse;
    var isOngoing = false;
    var allFinishedToday = false;

    if (view.isTomorrowPreview) {
      focusCourse = view.courses.first;
    } else {
      for (final c in view.courses) {
        final sMin = widget.config.periodOf(c.startPeriod)?.startMinutes ?? 480;
        final eMin = widget.config.periodOf(c.endPeriod)?.endMinutes ?? 580;
        if (nowMin >= sMin && nowMin < eMin) {
          focusCourse = c;
          isOngoing = true;
          break;
        }
        if (nowMin < sMin) {
          focusCourse = c;
          break;
        }
      }
      if (focusCourse == null) {
        allFinishedToday = true;
      }
    }

    if (allFinishedToday) {
      _syncHeroAccent(null);
      return Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Row(
          children: [
            Icon(
              Icons.check_circle_outline_rounded,
              color: scheme.primary,
              size: 30,
            ),
            const SizedBox(width: 14),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '今日课程已全部结束',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  SizedBox(height: 3),
                  Text(
                    '右上角可切到「明天」提前查看早课',
                    style: TextStyle(fontSize: 13),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final c = focusCourse!;
    final startBell = widget.config.periodOf(c.startPeriod);
    final endBell = widget.config.periodOf(c.endPeriod);
    final sMin = startBell?.startMinutes ?? 480;
    final eMin = endBell?.endMinutes ?? 580;

    final badgeText = view.isTomorrowPreview
        ? '明日第一节 · ${startBell?.start ?? ''}'
        : isOngoing
            ? '正在上课 · 还剩 ${eMin - nowMin} 分钟下课'
            : '下一节课 · ${_formatCountdown(sMin - nowMin)}';

    final periodLabel = c.startPeriod == c.endPeriod
        ? '第${c.startPeriod}节'
        : '${c.startPeriod}-${c.endPeriod}节';

    final progress = isOngoing && eMin > sMin
        ? ((nowMin - sMin) / (eMin - sMin)).clamp(0.0, 1.0)
        : null;

    final palette = CoursePalette.of(c.colorIndex);
    _syncHeroAccent(palette.accent);
    final hsl = HSLColor.fromColor(palette.accent);
    final deepStart = hsl
        .withLightness((hsl.lightness * 0.42).clamp(0.14, 0.28))
        .withSaturation((hsl.saturation * 0.85).clamp(0.35, 0.85))
        .toColor();
    final midTone =
        hsl.withLightness((hsl.lightness * 0.74).clamp(0.28, 0.46)).toColor();
    final brightEnd = hsl
        .withHue((hsl.hue + 14) % 360)
        .withLightness((hsl.lightness * 0.96).clamp(0.42, 0.56))
        .toColor();
    final edgeTop = Color.lerp(deepStart, Colors.black, 0.16)!;
    final edgeBottom = Color.lerp(deepStart, Colors.black, 0.26)!;

    return TactileTap(
      onTap: () => widget.onCourseTap(c),
      pressedScale: 0.982,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 360),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [deepStart, midTone, brightEnd],
            stops: const [0.0, 0.52, 1.0],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.14),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(color: edgeTop, offset: const Offset(0, 1)),
            BoxShadow(color: edgeBottom, offset: const Offset(0, 2)),
            BoxShadow(
              color: palette.accent.withValues(alpha: 0.28),
              blurRadius: 20,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                badgeText,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              c.name,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.w800,
                height: 1.2,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const Icon(
                  Icons.location_on_rounded,
                  size: 16,
                  color: Colors.white70,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    c.location.isEmpty ? '教室待定' : c.location,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                const Icon(
                  Icons.schedule_rounded,
                  size: 15,
                  color: Colors.white70,
                ),
                const SizedBox(width: 5),
                Text(
                  '${widget.config.timeRangeLabel(c.startPeriod, c.endPeriod)} · $periodLabel',
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
                if (c.teacher.isNotEmpty) ...[
                  const SizedBox(width: 10),
                  Text(
                    c.teacher,
                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                ],
              ],
            ),
            // 进度条区域始终占位：正在上课时显示进度，其它时候留空白，
            // 这样「今日 / 明日」大卡的卡片高度完全一致，切换时下方内容不会跳动
            const SizedBox(height: 14),
            SizedBox(
              height: 5,
              child: progress == null
                  ? const SizedBox.shrink()
                  : ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: progress),
                        duration: const Duration(milliseconds: 350),
                        curve: Curves.easeOutCubic,
                        builder: (_, val, __) => LinearProgressIndicator(
                          value: val,
                          minHeight: 5,
                          backgroundColor: Colors.white24,
                          valueColor:
                              const AlwaysStoppedAnimation<Color>(Colors.white),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  /// V1 card layout (left time + colored pill + distinct vertical accent bar per course name)
  Widget _buildTimelineCard(
    BuildContext context,
    CourseItem course, {
    required int index,
    required bool isTomorrow,
    required int nowMin,
    required bool reduceMotion,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    final palette = CoursePalette.of(course.colorIndex);
    final startBell = widget.config.periodOf(course.startPeriod);
    final endBell = widget.config.periodOf(course.endPeriod);
    final sMin = startBell?.startMinutes ?? 480;
    final eMin = endBell?.endMinutes ?? 580;

    final isPast = !isTomorrow && nowMin >= eMin;
    final isOngoing = !isTomorrow && nowMin >= sMin && nowMin < eMin;

    final periodLabel = course.startPeriod == course.endPeriod
        ? '第${course.startPeriod}节'
        : '${course.startPeriod}-${course.endPeriod}节';

    final card = Opacity(
      opacity: isPast ? 0.52 : 1.0,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TactileTap(
          pressedScale: 0.978,
          onTap: () => widget.onCourseTap(course),
          child: Container(
            decoration: BoxDecoration(
              color: Theme.of(context).cardTheme.color,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: isOngoing
                    ? palette.accent
                    : (isDark
                        ? palette.accent.withValues(alpha: 0.22)
                        : palette.accent.withValues(alpha: 0.16)),
                width: isOngoing ? 1.6 : 1,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 54,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          startBell?.start ?? '--:--',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          endBell?.end ?? '--:--',
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: isDark ? palette.bgDark : palette.bgLight,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            periodLabel,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: isDark ? palette.fgDark : palette.fgLight,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    width: 4,
                    height: 58,
                    margin: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: palette.accent,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                course.name,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (course.source == CourseSource.manual)
                              _badge(
                                '手动',
                                scheme.tertiaryContainer,
                                scheme.onTertiaryContainer,
                              )
                            else if (course.isRetake)
                              _badge(
                                '重修',
                                isDark ? palette.bgDark : palette.bgLight,
                                isDark ? palette.fgDark : palette.fgLight,
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Icon(
                              Icons.location_on_outlined,
                              size: 14,
                              color: scheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                course.location.isEmpty
                                    ? '地点待定'
                                    : course.location,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: scheme.onSurfaceVariant,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        if (course.teacher.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            course.teacher,
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant
                                  .withValues(alpha: 0.85),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    return RepaintBoundary(child: card);
  }

  Widget _badge(String text, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 10, color: fg, fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget _buildUnslottedSection(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: ExpansionTile(
        shape: const Border(),
        title: Text(
          '无固定时间 / 网课（${widget.data.unslottedCourses.length}）',
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        children: widget.data.unslottedCourses.map((u) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        u.name,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (u.timeLocation.isNotEmpty)
                        Text(
                          u.timeLocation,
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                if (u.credits.isNotEmpty)
                  Text(
                    '${u.credits}学分',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildEmptyOnboarding(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Icon(
                Icons.calendar_today_rounded,
                size: 36,
                color: scheme.primary,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              '一秒打开今日课表',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
            const SizedBox(height: 10),
            Text(
              '首次登录学校统一身份认证即可自动同步整学期课表与校历。\n所有数据只保存在本机，不上传账号密码，之后离线秒开。',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                height: 1.5,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 26),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: widget.onSyncTap,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 15),
                ),
                icon: const Icon(Icons.login_rounded),
                label: const Text('一键登录并同步教务课表'),
              ),
            ),
            const SizedBox(height: 12),
            TextButton.icon(
              onPressed: widget.onAddManualTap,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('先手动添加课程'),
            ),
          ],
        ),
      ),
    );
  }
}
