import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/exam.dart';
import '../../models/timetable_state.dart';
import '../theme/app_theme.dart';
import '../widgets/tactile_tap.dart';

class ExamScreen extends StatefulWidget {
  final TimetableData data;
  final void Function(ExamItem exam) onExamTap;
  final ValueChanged<Color?>? onHeroAccentChanged;

  const ExamScreen({
    super.key,
    required this.data,
    required this.onExamTap,
    this.onHeroAccentChanged,
  });

  @override
  State<ExamScreen> createState() => _ExamScreenState();
}

class _ExamScreenState extends State<ExamScreen>
    with SingleTickerProviderStateMixin {
  static const _weekdays = ['', '周一', '周二', '周三', '周四', '周五', '周六', '周日'];
  static const _lightPill = Color(0xFFD6E4FF);
  static const _lightAccent = Color(0xFF1E5AA8);
  static const _darkPill = Color(0xFF1B3A55);
  static const _darkAccent = Color(0xFF7DD3FC);

  Timer? _clockTimer;
  DateTime _now = DateTime.now();
  int _filter = 0; // 0 待考 / 1 已结束 / 2 全部
  int? _prevFilter;
  int _slideDir = 1; // 向右切 tab 时列表整体向左平移
  late final AnimationController _filterAnim;
  Color? _lastNotifiedAccent;
  bool _hasNotifiedAccent = false;

  @override
  void initState() {
    super.initState();
    _filterAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
      value: 1.0,
    );
    _filterAnim.addStatusListener((status) {
      if (status == AnimationStatus.completed && _prevFilter != null) {
        setState(() => _prevFilter = null);
      }
    });
    _clockTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      // 三页常驻 _SlidingTabs：不可见时不空转重建（TickerMode 只停动画不停 Timer）。
      if (mounted && TickerMode.of(context)) {
        setState(() => _now = DateTime.now());
      }
    });
  }

  @override
  void dispose() {
    _filterAnim.dispose();
    _clockTimer?.cancel();
    super.dispose();
  }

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

  String _dateLabel(String date, {bool showYear = false}) {
    final parts = date.split('-');
    if (parts.length != 3) return date;
    final y = int.tryParse(parts[0]) ?? 0;
    final m = int.tryParse(parts[1]) ?? 1;
    final d = int.tryParse(parts[2]) ?? 1;
    final md =
        '${m.toString().padLeft(2, '0')}月${d.toString().padLeft(2, '0')}日';
    return showYear && y > 0 ? '$y年$md' : md;
  }

  String _weekdayLabel(String date) {
    final parts = date.split('-');
    if (parts.length != 3) return '';
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return '';
    return _weekdays[DateTime(y, m, d).weekday];
  }

  List<Color> _heroGradient(CoursePalette palette) {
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
    return [deepStart, midTone, brightEnd];
  }

  List<ExamItem> _sorted(List<ExamItem> list, {required bool ascending}) {
    final next = [...list]..sort((a, b) {
        final byDate = a.date.compareTo(b.date);
        if (byDate != 0) return ascending ? byDate : -byDate;
        final byTime = a.startTime.compareTo(b.startTime);
        return ascending ? byTime : -byTime;
      });
    return next;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final today = DateTime(_now.year, _now.month, _now.day);

    final all = widget.data.visibleExams;
    final upcoming = _sorted(
      all.where((e) => !e.isEndedAt(_now)).toList(),
      ascending: true,
    );
    final past = _sorted(
      all.where((e) => e.isEndedAt(_now)).toList(),
      ascending: false,
    );
    final ExamItem? nearest = upcoming.isNotEmpty ? upcoming.first : null;
    _syncHeroAccent(
      nearest != null ? CoursePalette.of(nearest.colorIndex).accent : null,
    );

    final allSorted = _sorted(all, ascending: true);
    final selected = _examsForFilter(_filter, upcoming, past, allSorted);

    final children = <Widget>[
      const Padding(
        padding: EdgeInsets.only(top: 4, bottom: 12),
        child: Text(
          '考试安排',
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.5,
          ),
        ),
      ),
    ];

    if (all.isEmpty) {
      children.add(_buildEmptyCard(context));
      children.add(const SizedBox(height: 8));
      children.add(_buildFootNote(context));
      return ListView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
        children: children,
      );
    }

    if (nearest != null) {
      children.add(_buildHero(context, nearest, today));
    } else {
      children.add(_buildAllEndedCard(context));
    }

    children.add(const SizedBox(height: 12));
    children.add(_buildFilterBar(context, isDark));
    children.add(const SizedBox(height: 2));
    children.add(
      AnimatedSize(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: ClipRect(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              return AnimatedBuilder(
                animation: _filterAnim,
                builder: (context, _) {
                  final raw = _filterAnim.value.clamp(0.0, 1.0);
                  final t = Curves.easeOutCubic.transform(raw);
                  final dir = _slideDir;
                  final prev = _prevFilter;
                  final sliding = prev != null && raw < 1.0;
                  return Stack(
                    alignment: Alignment.topLeft,
                    clipBehavior: Clip.none,
                    children: <Widget>[
                      if (sliding)
                        Transform.translate(
                          offset: Offset(-dir * width * t, 0),
                          child: SizedBox(
                            width: width,
                            child: _buildFilterResult(
                              context,
                              _examsForFilter(prev, upcoming, past, allSorted),
                              prev,
                              today,
                            ),
                          ),
                        ),
                      Transform.translate(
                        offset: Offset(
                          sliding ? dir * width * (1 - t) : 0,
                          0,
                        ),
                        child: SizedBox(
                          width: width,
                          child: _buildFilterResult(
                            context,
                            selected,
                            _filter,
                            today,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ),
    );
    children.add(_buildFootNote(context));

    return ListView(
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
      children: children,
    );
  }

  Widget _buildEmptyCard(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 30),
      decoration: BoxDecoration(
        color: theme.cardTheme.color ?? scheme.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.07)
              : Colors.black.withValues(alpha: 0.05),
        ),
      ),
      child: Column(
        children: [
          Icon(
            Icons.assignment_outlined,
            size: 38,
            color: scheme.primary,
          ),
          const SizedBox(height: 12),
          Text(
            '暂无考试安排',
            style: theme.textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            '点右上角「+」添加考试，或刷新同步教务考试安排',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _buildAllEndedCard(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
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
            size: 28,
          ),
          const SizedBox(width: 14),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '所有考试均已结束',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                SizedBox(height: 3),
                Text(
                  '可以在「已结束」里回看考试记录',
                  style: TextStyle(fontSize: 12.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHero(BuildContext context, ExamItem exam, DateTime today) {
    final palette = CoursePalette.of(exam.colorIndex);
    final gradient = _heroGradient(palette);
    final edgeTop = Color.lerp(gradient.first, Colors.black, 0.16)!;
    final edgeBottom = Color.lerp(gradient.first, Colors.black, 0.26)!;
    final days = exam.daysFrom(today);
    final parts = <String>[
      _dateLabel(exam.date),
      _weekdayLabel(exam.date),
      if (exam.startTime.isNotEmpty) exam.startTime,
    ];
    final timeText = parts.where((e) => e.isNotEmpty).join(' ');
    final place = exam.location.isEmpty ? '地点待定' : exam.location;

    return TactileTap(
      pressedScale: 0.985,
      onTap: () => widget.onExamTap(exam),
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 16, 16, 16),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: gradient,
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
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    '距最近一场考试',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.4,
                      color: Colors.white.withValues(alpha: 0.72),
                    ),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    exam.subject,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                      height: 1.25,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.schedule_rounded,
                            size: 12,
                            color: Colors.white.withValues(alpha: 0.75),
                          ),
                          const SizedBox(width: 3),
                          Text(
                            timeText,
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.white.withValues(alpha: 0.86),
                            ),
                          ),
                        ],
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.location_on_outlined,
                            size: 12,
                            color: Colors.white.withValues(alpha: 0.75),
                          ),
                          const SizedBox(width: 3),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 160),
                            child: Text(
                              place,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.white.withValues(alpha: 0.86),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            if (days <= 0)
              const Text(
                '今天',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  height: 1,
                  color: Colors.white,
                ),
              )
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    '$days',
                    style: const TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.w800,
                      height: 1,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 3),
                  const Text(
                    '天',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      height: 1,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  void _selectFilter(int next) {
    if (next == _filter) return;
    HapticFeedback.selectionClick();
    if (_filterAnim.isAnimating && _prevFilter != null) {
      // 滑动中途再切：保留正在滑出的页与当前进度，只换目标页，
      // 避免 stop+from(0) 把列表位置丢弃造成跳变。
      setState(() {
        _slideDir = next > _filter ? 1 : -1;
        _filter = next;
      });
      return;
    }
    final prev = _filter;
    setState(() {
      _prevFilter = prev;
      _slideDir = next > prev ? 1 : -1;
      _filter = next;
    });
    _filterAnim.forward(from: 0);
  }

  List<ExamItem> _examsForFilter(
    int filter,
    List<ExamItem> upcoming,
    List<ExamItem> past,
    List<ExamItem> allSorted,
  ) {
    if (filter == 0) return upcoming;
    if (filter == 1) return past;
    return allSorted;
  }

  Widget _buildFilterResult(
    BuildContext context,
    List<ExamItem> selected,
    int filterIndex,
    DateTime today,
  ) {
    final scheme = Theme.of(context).colorScheme;
    if (selected.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 34),
        child: Center(
          child: Text(
            filterIndex == 0 ? '暂无待考考试' : '暂无考试记录',
            style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
          ),
        ),
      );
    }
    final items = <Widget>[];
    String? lastDate;
    for (final exam in selected) {
      if (exam.date != lastDate) {
        lastDate = exam.date;
        items.add(_buildDateRow(
          context,
          exam.date,
          showYear: filterIndex != 0,
        ));
      }
      items.add(_buildExamCard(context, exam, today));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: items,
    );
  }

  Widget _buildFilterBar(BuildContext context, bool isDark) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final labels = [
      '待考 ${widget.data.visibleExams.where((e) => !e.isEndedAt(_now)).length}',
      '已结束 ${widget.data.visibleExams.where((e) => e.isEndedAt(_now)).length}',
      '全部 ${widget.data.visibleExams.length}',
    ];
    final selectedBg = isDark ? _darkPill : _lightPill;
    final selectedFg = isDark ? _darkAccent : _lightAccent;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: theme.cardTheme.color ?? scheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.07)
              : Colors.black.withValues(alpha: 0.05),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final tabWidth = constraints.maxWidth / labels.length;
          return Stack(
            children: [
              // 选中底板：在待考 / 已结束 / 全部之间平滑滑动
              AnimatedPositioned(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                left: tabWidth * _filter,
                top: 0,
                bottom: 0,
                width: tabWidth,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: selectedBg,
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
              ),
              Row(
                children: [
                  for (var i = 0; i < labels.length; i++)
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _selectFilter(i),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Center(
                            child: AnimatedDefaultTextStyle(
                              duration: const Duration(milliseconds: 180),
                              curve: Curves.easeOutCubic,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: _filter == i
                                    ? FontWeight.w700
                                    : FontWeight.w600,
                                color: _filter == i
                                    ? selectedFg
                                    : scheme.onSurfaceVariant,
                              ),
                              child: Text(labels[i]),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildDateRow(
    BuildContext context,
    String date, {
    bool showYear = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final style = TextStyle(
      fontSize: 13.5,
      fontWeight: FontWeight.w800,
      letterSpacing: 0.2,
      height: 1.2,
      color: scheme.onSurface,
    );
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(_dateLabel(date, showYear: showYear), style: style),
          const SizedBox(width: 6),
          Text(_weekdayLabel(date), style: style),
        ],
      ),
    );
  }

  Widget _metaChip(
    BuildContext context, {
    IconData? icon,
    required String text,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.07)
            : Colors.black.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11, color: scheme.onSurfaceVariant),
            const SizedBox(width: 3),
          ],
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 180),
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildExamCard(BuildContext context, ExamItem exam, DateTime today) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final palette = CoursePalette.of(exam.colorIndex);
    final ended = exam.isEndedAt(_now);
    final days = exam.daysFrom(today);
    final timeLabel = exam.timeRangeLabel;
    final place = exam.location.isEmpty ? '地点待定' : exam.location;
    final seatLabel = '座位 ${exam.seat.isEmpty ? '—' : exam.seat}';

    final side = ended
        ? Center(
            child: Text(
              '已结束',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
              ),
            ),
          )
        : Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                constraints: const BoxConstraints(minWidth: 38),
                height: 30,
                padding: const EdgeInsets.symmetric(horizontal: 7),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: isDark ? palette.bgDark : palette.bgLight,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  days <= 0 ? '今天' : '$days',
                  style: TextStyle(
                    fontSize: days <= 0 ? 13 : 17,
                    fontWeight: FontWeight.w800,
                    height: 1,
                    color: isDark ? palette.fgDark : palette.fgLight,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                days <= 0 ? '开考' : '天后',
                style: TextStyle(
                  fontSize: 9,
                  letterSpacing: 0.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          );

    final card = Opacity(
      opacity: ended ? 0.52 : 1,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Container(
          decoration: BoxDecoration(
            color: theme.cardTheme.color ?? scheme.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: palette.accent.withValues(alpha: isDark ? 0.22 : 0.16),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.16 : 0.03),
                blurRadius: 14,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          padding: const EdgeInsets.fromLTRB(13, 13, 14, 13),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  width: 4,
                  decoration: BoxDecoration(
                    color: palette.accent,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (timeLabel.isNotEmpty) ...[
                        Text(
                          timeLabel,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.2,
                            color: isDark ? palette.fgDark : palette.fgLight,
                          ),
                        ),
                        const SizedBox(height: 5),
                      ],
                      Text(
                        exam.subject,
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: 7),
                      Wrap(
                        spacing: 6,
                        runSpacing: 5,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _metaChip(
                            context,
                            icon: Icons.location_on_outlined,
                            text: place,
                          ),
                          _metaChip(context, text: seatLabel),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                side,
              ],
            ),
          ),
        ),
      ),
    );

    // 同步考试也可点开编辑/选色/删除（编辑与删除在重同步时保留，见 app.dart），
    // 否则「手动选色后同步不覆盖」对同步考试根本不可达。
    return TactileTap(
      pressedScale: 0.978,
      onTap: () => widget.onExamTap(exam),
      child: card,
    );
  }

  Widget _buildFootNote(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Center(
        child: Text(
          '考试安排以教务处最终通知为准',
          style: TextStyle(
            fontSize: 10.5,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
