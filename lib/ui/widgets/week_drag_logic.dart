import 'dart:math' as math;

import '../../models/course.dart';

/// 周课表拖拽落点（星期 1..7、起始节次）。
class WeekDragTarget {
  final int dayOfWeek;
  final int startPeriod;

  const WeekDragTarget(this.dayOfWeek, this.startPeriod);

  @override
  bool operator ==(Object other) =>
      other is WeekDragTarget &&
      other.dayOfWeek == dayOfWeek &&
      other.startPeriod == startPeriod;

  @override
  int get hashCode => Object.hash(dayOfWeek, startPeriod);
}

/// 按卡片中心在网格内的局部坐标算落点；中心拖出网格、
/// 或跨节数超出节次范围时返回 null（松手回弹、不保存）。
/// 起始节次按卡片顶边最近的格判定：跨偶数节时中心正落在
/// 行边界上，按中心 floor 会偏一格——长按原地松手就把课
/// 挪走一节。顶边越过首行但中心还在网格内时吸附到首行。
/// [weekendScale] 为拖拽展开周末列的动画进度 0..1：周六/周日列宽
/// 只有正常列宽的该比例（展开动画中列宽还没长满），落点判定
/// 必须跟随当前实际列边界，否则动画中会跳格错位。
WeekDragTarget? weekDragTargetForCenter({
  required double localX,
  required double localY,
  required double colWidth,
  required double rowHeight,
  required int dayCount,
  required int maxPeriod,
  required int span,
  double weekendScale = 1.0,
}) {
  if (colWidth <= 0 || rowHeight <= 0 || span < 1) return null;
  // 展开 spring overshoot 时 scale 可短暂 >1，周末列略宽于正常列，
  // 落点仍按实际列边界判定；上限钳制防异常值。
  final scale = weekendScale.clamp(0.0, 1.3);
  // 展开动画中网格总宽 = 5 列正常宽 + 2 列压缩宽。
  final totalWidth =
      dayCount >= 7 ? colWidth * (5 + 2 * scale) : colWidth * dayCount;
  if (localX < 0 ||
      localX >= totalWidth ||
      localY < 0 ||
      localY >= rowHeight * maxPeriod) {
    return null;
  }
  final int day;
  if (dayCount < 7 || localX < colWidth * 5) {
    day = (localX / colWidth).floor() + 1;
  } else if (localX < colWidth * (5 + scale)) {
    day = 6;
  } else {
    day = 7;
  }
  final nearestStart =
      ((localY - span * rowHeight / 2) / rowHeight).round() + 1;
  final start = nearestStart < 1 ? 1 : nearestStart;
  if (start + span - 1 > maxPeriod) return null;
  return WeekDragTarget(day, start);
}

/// 目标时段是否与其它可见课程冲突：同星期、节次重叠且周次有交集。
/// 落回原位永不冲突：原格本来就可能有重叠课（+N 组），
/// 长按刚浮起就报红会误导，松手回弹本就不保存。
bool weekDragHasConflict({
  required Iterable<CourseItem> courses,
  required CourseItem dragged,
  required WeekDragTarget target,
  required bool Function(CourseItem course) isHiddenOrExempt,
  int? week,
}) {
  if (target.dayOfWeek == dragged.dayOfWeek &&
      target.startPeriod == dragged.startPeriod) {
    return false;
  }
  final span = dragged.endPeriod - dragged.startPeriod + 1;
  final targetEnd = target.startPeriod + span - 1;
  for (final c in courses) {
    if (c.id == dragged.id || isHiddenOrExempt(c)) continue;
    if (c.dayOfWeek != target.dayOfWeek) continue;
    if (c.startPeriod > targetEnd || target.startPeriod > c.endPeriod) {
      continue;
    }
    // 传了 week 时只认当周实际有课的（courses 应为当周实际位置）；
    // 没传保持旧行为：周次有交集即冲突。
    if (week != null
        ? c.weeks.contains(week)
        : c.weeks.any(dragged.weeks.contains)) {
      return true;
    }
  }
  return false;
}

/// 课名均衡分行：先按每行最多 [maxCharsPerLine] 字算行数，
/// 再把字数均分到各行（余数放前面几行），避免一行只有一个字：
/// 7 字分 4+3、5 字分 3+2、9 字分 3+3+3、10 字分 4+3+3。
/// 按 rune 切分，emoji/生僻字不被拆坏；空名返回空列表。
List<String> balancedCourseNameLines(
  String name, {
  int maxCharsPerLine = 4,
}) {
  final chars = name.trim().runes.toList();
  if (chars.isEmpty) return const [];
  final perLine = math.max(2, maxCharsPerLine);
  final lineCount = (chars.length / perLine).ceil();
  final base = chars.length ~/ lineCount;
  final remainder = chars.length % lineCount;
  final lines = <String>[];
  var index = 0;
  for (var i = 0; i < lineCount; i++) {
    final count = base + (i < remainder ? 1 : 0);
    lines.add(String.fromCharCodes(chars.sublist(index, index + count)));
    index += count;
  }
  return lines;
}

/// 速度拉伸：沿运动方向按速度比例拉长（上限 1.35），
/// 垂直方向轻微挤压，模拟 velocity-drag 的形变。
({double scaleX, double scaleY}) weekDragStretch(
  double velocityX,
  double velocityY,
) {
  final fx = (velocityX.abs() / 1800).clamp(0.0, 1.0);
  final fy = (velocityY.abs() / 1800).clamp(0.0, 1.0);
  return (
    scaleX: math.min(1.35, (1 + 0.35 * fx) * (1 - 0.08 * fy)),
    scaleY: math.min(1.35, (1 + 0.35 * fy) * (1 - 0.08 * fx)),
  );
}

/// 整表一体缩放（方案 A）：五天变七天不逐列伸缩，网格按 7 列布局
/// 渲染，整体缩放从 7/5（五列填满、周末在画面外）到 1.0（七列全显）。
/// [progress] 为展开动画进度 0..1，spring overshoot 时可略大于 1，
/// 缩放随之略小于 1.0 再弹回；钳制防异常值把表格缩没。
double wholeGridScaleForProgress(double progress) {
  final p = progress.clamp(0.0, 1.08);
  return 7 / 5 - (2 / 5) * p;
}

/// 整表缩放时卡片文字的视觉字号：随视觉列宽连续变化，
/// 五列宽时为 [baseFontSize]，七列宽时平滑变小，不跳变。
double smoothCardVisualFontSize({
  required double baseFontSize,
  required double visualColWidth,
  required double baseColWidth,
}) {
  if (baseColWidth <= 0 || visualColWidth <= 0) return baseFontSize;
  final ratio = (visualColWidth / baseColWidth).clamp(0.5, 1.2);
  return baseFontSize * math.sqrt(ratio);
}

/// 均衡换行下每个字所在的（列，行），供缩放时逐字平滑移动：
/// 同一个字在宽/窄两种排版里的格子位置之间插值，字滑过去
/// 而不是整段文字突然重新排列。
List<(int, int)> balancedCharCells(String name, {int maxCharsPerLine = 4}) {
  final lines = balancedCourseNameLines(name, maxCharsPerLine: maxCharsPerLine);
  final cells = <(int, int)>[];
  for (var row = 0; row < lines.length; row++) {
    final count = lines[row].runes.length;
    for (var col = 0; col < count; col++) {
      cells.add((col, row));
    }
  }
  return cells;
}

/// 逐字移动时第 [index] 个字（共 [count] 个）在展开进度
/// [expandP] 下的个人进度 0..1（smoothstep 缓动、带先后错峰）。
/// 总错峰量封顶 0.3：课名再长每个字也有至少 0.7 的进度区间
/// 平滑滑过去，不会越长越突然、更不会错峰总量超过 1 反向乱跳。
double charMoveProgress(double expandP, int index, int count) {
  if (count <= 1) {
    final p = expandP.clamp(0.0, 1.0);
    return p * p * (3 - 2 * p);
  }
  final step = math.min(0.02, 0.3 / (count - 1));
  final span = 1 - step * (count - 1);
  final p = ((expandP - step * index) / span).clamp(0.0, 1.0);
  return p * p * (3 - 2 * p);
}
