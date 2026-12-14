import 'package:flutter_test/flutter_test.dart';
import 'package:gdbtu_kebiao/models/course.dart';
import 'package:gdbtu_kebiao/ui/widgets/week_drag_logic.dart';

CourseItem _course({
  String id = 'a',
  int day = 1,
  int start = 1,
  int end = 2,
  List<int> weeks = const [1, 2, 3],
  bool hidden = false,
}) {
  return CourseItem(
    id: id,
    name: id,
    teacher: '',
    dayOfWeek: day,
    startPeriod: start,
    endPeriod: end,
    weeks: weeks,
    weeksText: '',
    location: '',
    isHidden: hidden,
  );
}

void main() {
  group('weekDragTargetForCenter', () {
    WeekDragTarget? target(double x, double y, {int span = 2}) =>
        weekDragTargetForCenter(
          localX: x,
          localY: y,
          colWidth: 70,
          rowHeight: 60,
          dayCount: 5,
          maxPeriod: 10,
          span: span,
        );

    test('中心落点换算星期与节次', () {
      expect(target(10, 10), const WeekDragTarget(1, 1));
      expect(target(3 * 70 + 35, 60 + 30), const WeekDragTarget(4, 2));
      expect(target(349, 599, span: 1), const WeekDragTarget(5, 10));
    });

    test('拖出网格返回 null', () {
      expect(target(-1, 10), isNull);
      expect(target(350, 10), isNull);
      expect(target(10, -1), isNull);
      expect(target(10, 600), isNull);
    });

    test('展开动画中周末列按压缩列宽判定落点', () {
      // 展开一半（scale=0.5）：列宽按有效列数 6 算，网格总宽 6*70，
      // 周六列占 [350,385)、周日列占 [385,420)，判定跟随实际列边界。
      WeekDragTarget? expanding(double x) => weekDragTargetForCenter(
            localX: x,
            localY: 10,
            colWidth: 70,
            rowHeight: 60,
            dayCount: 7,
            maxPeriod: 10,
            span: 1,
            weekendScale: 0.5,
          );
      expect(expanding(349), const WeekDragTarget(5, 1));
      expect(expanding(350), const WeekDragTarget(6, 1));
      expect(expanding(384), const WeekDragTarget(6, 1));
      expect(expanding(385), const WeekDragTarget(7, 1));
      expect(expanding(419), const WeekDragTarget(7, 1));
      expect(expanding(420), isNull);
      // 展开完成（scale=1）周六/周日恢复满列宽。
      expect(
        weekDragTargetForCenter(
          localX: 6 * 70 + 35,
          localY: 10,
          colWidth: 70,
          rowHeight: 60,
          dayCount: 7,
          maxPeriod: 10,
          span: 1,
        ),
        const WeekDragTarget(7, 1),
      );
      // 展开刚开始（scale=0）周末列宽为 0，落点最多到周五。
      expect(
        weekDragTargetForCenter(
          localX: 349,
          localY: 10,
          colWidth: 70,
          rowHeight: 60,
          dayCount: 7,
          maxPeriod: 10,
          span: 1,
          weekendScale: 0,
        ),
        const WeekDragTarget(5, 1),
      );
    });

    test('整表一体缩放倍率与逆变换落点', () {
      // 展开前 7/5（五列填满、周末在画面外），展开完 1.0。
      expect(wholeGridScaleForProgress(0), closeTo(7 / 5, 1e-9));
      expect(wholeGridScaleForProgress(1), closeTo(1.0, 1e-9));
      // spring overshoot 略小于 1 再弹回，异常进度钳制。
      expect(wholeGridScaleForProgress(1.05), lessThan(1.0));
      expect(wholeGridScaleForProgress(9), wholeGridScaleForProgress(1.08));
      // 7 列布局列宽 70：手指屏幕坐标除以倍率逆变换回布局坐标判落点。
      WeekDragTarget? scaled(double screenX, double progress) {
        final s = wholeGridScaleForProgress(progress);
        return weekDragTargetForCenter(
          localX: screenX / s,
          localY: 10 / s,
          colWidth: 70,
          rowHeight: 60,
          dayCount: 7,
          maxPeriod: 10,
          span: 1,
        );
      }

      // 未展开时五列填满屏幕宽 490，右缘内最多落到周五，周末在画面外。
      expect(scaled(489, 0), const WeekDragTarget(5, 1));
      // 展开一半倍率 1.2：周六屏幕区间 [420,504)、周日 [504,588)。
      expect(scaled(419, 0.5), const WeekDragTarget(5, 1));
      expect(scaled(420, 0.5), const WeekDragTarget(6, 1));
      expect(scaled(504, 0.5), const WeekDragTarget(7, 1));
      // 展开完成倍率 1.0：周日 [420,490)。
      expect(scaled(489, 1), const WeekDragTarget(7, 1));
      expect(scaled(490, 1), isNull);
    });

    test('跨节超出节次范围返回 null', () {
      expect(target(10, 9 * 60 + 30, span: 2), isNull);
      expect(target(10, 8 * 60 + 30, span: 2), const WeekDragTarget(1, 9));
    });
  });

  group('weekDragHasConflict', () {
    final dragged = _course();
    bool conflict(List<CourseItem> courses, WeekDragTarget t) =>
        weekDragHasConflict(
          courses: courses,
          dragged: dragged,
          target: t,
          isHiddenOrExempt: (c) => c.isHidden,
        );

    test('同星期节次重叠且周次相交才冲突', () {
      final other = _course(id: 'b', day: 4, start: 2, end: 3);
      expect(conflict([dragged, other], const WeekDragTarget(4, 2)), isTrue);
      expect(conflict([dragged, other], const WeekDragTarget(4, 4)), isFalse);
      expect(conflict([dragged, other], const WeekDragTarget(3, 2)), isFalse);
    });

    test('周次不相交、隐藏课、自身都不冲突', () {
      final oddWeek = _course(id: 'c', day: 4, start: 2, end: 3, weeks: [5]);
      final hidden = _course(id: 'd', day: 4, start: 2, end: 3, hidden: true);
      expect(conflict([oddWeek], const WeekDragTarget(4, 2)), isFalse);
      expect(conflict([hidden], const WeekDragTarget(4, 2)), isFalse);
      expect(conflict([dragged], const WeekDragTarget(1, 1)), isFalse);
    });

    test('落回原位不冲突，哪怕原格有重叠课', () {
      final overlap = _course(id: 'e', day: 1, start: 1, end: 2);
      expect(conflict([dragged, overlap], const WeekDragTarget(1, 1)), isFalse);
      // 挪开一节与重叠课相撞仍是真冲突。
      expect(conflict([dragged, overlap], const WeekDragTarget(1, 2)), isTrue);
    });
  });

  group('balancedCourseNameLines', () {
    test('1-12 字均衡分行，不出现一行只有一个字', () {
      const expected = <int, List<int>>{
        1: [1],
        2: [2],
        3: [3],
        4: [4],
        5: [3, 2],
        6: [3, 3],
        7: [4, 3],
        8: [4, 4],
        9: [3, 3, 3],
        10: [4, 3, 3],
        11: [4, 4, 3],
        12: [4, 4, 4],
      };
      for (final entry in expected.entries) {
        final name = List.filled(entry.key, '课').join();
        final lines = balancedCourseNameLines(name);
        expect(
          lines.map((l) => l.runes.length).toList(),
          entry.value,
          reason: '${entry.key} 字应分 ${entry.value}',
        );
        expect(lines.join(), name);
        if (entry.key > 1) {
          expect(lines.every((l) => l.runes.length > 1), isTrue);
        }
      }
    });

    test('真实课名与按卡宽调整每行字数', () {
      expect(balancedCourseNameLines('思想道德与法治'), ['思想道德', '与法治']);
      expect(balancedCourseNameLines('高等数学'), ['高等数学']);
      expect(
        balancedCourseNameLines('思想道德与法治', maxCharsPerLine: 3),
        ['思想道', '德与', '法治'],
      );
      expect(balancedCourseNameLines('  '), isEmpty);
    });
  });

  group('weekDragStretch', () {
    test('静止不拉伸，高速沿方向拉伸且不超过 1.35', () {
      expect(weekDragStretch(0, 0), (scaleX: 1.0, scaleY: 1.0));
      final fast = weekDragStretch(3600, 0);
      expect(fast.scaleX, 1.35);
      expect(fast.scaleY, lessThan(1.0));
      final down = weekDragStretch(0, 900);
      expect(down.scaleY, closeTo(1.175, 0.001));
    });
  });
}
