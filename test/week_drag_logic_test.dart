import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gdbtu_kebiao/models/app_config.dart';
import 'package:gdbtu_kebiao/models/course.dart';
import 'package:gdbtu_kebiao/models/timetable_state.dart';
import 'package:gdbtu_kebiao/ui/screens/week_screen.dart';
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

    test('偶数跨节中心在行边界上不偏格，长按原地松手不挪课', () {
      // 跨 2 节第 1 节起：中心 y=60 正落在第 1/2 行边界，
      // 按中心 floor 会算成第 2 节起；按顶边最近格应为第 1 节。
      expect(target(10, 60), const WeekDragTarget(1, 1));
      // 上下移动不足半行仍是原格，超过半行才换格（对称吸附）。
      expect(target(10, 89), const WeekDragTarget(1, 1));
      expect(target(10, 91), const WeekDragTarget(1, 2));
      expect(target(10, 31), const WeekDragTarget(1, 1));
      // 跨 4 节第 1 节起中心 y=120，原地仍是第 1 节（旧算法偏到第 3 节）。
      expect(target(10, 120, span: 4), const WeekDragTarget(1, 1));
      // 跨 3 节中心在中间行正中，原地不变。
      expect(target(10, 90, span: 3), const WeekDragTarget(1, 1));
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

  group('smoothCardVisualFontSize', () {
    test('五列宽为基准字号，七列宽平滑变小且连续', () {
      const baseCol = 70.0;
      expect(
          smoothCardVisualFontSize(
              baseFontSize: 11, visualColWidth: baseCol, baseColWidth: baseCol),
          11);
      final seven = smoothCardVisualFontSize(
          baseFontSize: 11,
          visualColWidth: baseCol * 5 / 7,
          baseColWidth: baseCol);
      expect(seven, lessThan(11));
      expect(seven, greaterThan(9));
      // 连续性：列宽微变字号微变，不跳变
      var prev = 11.0;
      for (var i = 1; i <= 20; i++) {
        final w = baseCol * (1 - i * 0.014);
        final f = smoothCardVisualFontSize(
            baseFontSize: 11, visualColWidth: w, baseColWidth: baseCol);
        expect((prev - f).abs(), lessThan(0.2));
        prev = f;
      }
    });
  });

  group('balancedCharCells', () {
    test('每字格子位置与均衡分行一致，宽窄排版可逐字插值', () {
      expect(balancedCharCells('思想道德与法治', maxCharsPerLine: 4),
          [(0,0),(1,0),(2,0),(3,0),(0,1),(1,1),(2,1)]);
      expect(balancedCharCells('思想道德与法治', maxCharsPerLine: 3),
          [(0,0),(1,0),(2,0),(0,1),(1,1),(0,2),(1,2)]);
      expect(balancedCharCells('大学英语', maxCharsPerLine: 5),
          [(0,0),(1,0),(2,0),(3,0)]);
      expect(balancedCharCells('', maxCharsPerLine: 4), isEmpty);
    });

    test('逐字错峰总封顶，长课名也平滑不反向', () {
      for (final n in [1, 2, 7, 16, 32, 60, 120]) {
        for (var i = 0; i < n; i++) {
          expect(charMoveProgress(0, i, n), 0, reason: 'n=$n i=$i 起点');
          expect(charMoveProgress(1, i, n), 1, reason: 'n=$n i=$i 终点');
          var prev = 0.0;
          for (var k = 1; k <= 20; k++) {
            final p = charMoveProgress(k / 20, i, n);
            expect(p, greaterThanOrEqualTo(prev), reason: 'n=$n i=$i 单调');
            // 每步增量有界：不会一帧突然跳到位
            expect(p - prev, lessThan(0.35), reason: 'n=$n i=$i 不突然');
            prev = p;
          }
        }
      }
      // 错峰仍在：中间进度时后面的字落后于前面的字
      expect(charMoveProgress(0.5, 6, 7),
          lessThan(charMoveProgress(0.5, 0, 7)));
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

  group('WeekScreen 拖拽 widget 回归', () {
    CourseItem course(String id, int day, int start) => CourseItem(
          id: id,
          name: '课$id',
          teacher: '',
          dayOfWeek: day,
          startPeriod: start,
          endPeriod: start + 1,
          weeks: List.generate(20, (i) => i + 1),
          weeksText: '',
          location: '',
        );

    Future<void> pumpHarness(
      WidgetTester tester, {
      required List<CourseItem> courses,
      required List<String> moves,
      bool failSave = false,
      Duration saveDelay = Duration.zero,
    }) async {
      await tester.pumpWidget(
        _DragHarness(
          courses: courses,
          moves: moves,
          failSave: failSave,
          saveDelay: saveDelay,
        ),
      );
      await tester.pump();
    }

    Future<TestGesture> longPressCourse(
        WidgetTester tester, String name) async {
      final gesture =
          await tester.startGesture(tester.getCenter(find.text(name).first));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      return gesture;
    }

    Future<void> pumpSeconds(WidgetTester tester, int millis) async {
      var elapsed = 0;
      while (elapsed < millis) {
        await tester.pump(const Duration(milliseconds: 100));
        elapsed += 100;
      }
    }

    testWidgets('每行字数四舍五入后课名仍不出卡内边距', (tester) async {
      // 393 宽五列：列宽约 68.6，卡内可用约 51.6，
      // 每行字数 (68.6-17)/11≈4.69 取整为 5，5 字宽 55 超出内边距，
      // 必须等比缩到塞进卡内，不能裁掉末字。
      tester.view.physicalSize = const Size(393, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final moves = <String>[];
      await pumpHarness(
        tester,
        courses: [
          CourseItem(
            id: 'a',
            name: '高等数学线性代数概率',
            teacher: '',
            dayOfWeek: 1,
            startPeriod: 1,
            endPeriod: 2,
            weeks: List.generate(20, (i) => i + 1),
            weeksText: '',
            location: '',
          ),
        ],
        moves: moves,
      );
      // 静止整段渲染：课名宽度仍须塞进卡内边距，不裁末字。
      final nameFinder = find.text('高等数学线\n性代数概率');
      expect(nameFinder, findsOneWidget);
      expect(tester.getRect(nameFinder).width, lessThanOrEqualTo(51.7));
      expect(tester.takeException(), isNull);
    });

    testWidgets('左右滑切周后竖直滚动位置保留，不跳回顶部', (tester) async {
      final moves = <String>[];
      await pumpHarness(tester, courses: [course('a', 1, 1)], moves: moves);
      double verticalPixels() {
        final states = tester.stateList<ScrollableState>(
            find.byWidgetPredicate((w) =>
                w is Scrollable && w.axisDirection == AxisDirection.down));
        return states.first.position.pixels;
      }

      // 竖直滚下去
      await tester.drag(
          find.byType(SingleChildScrollView).first, const Offset(0, -320));
      await tester.pumpAndSettle();
      final before = verticalPixels();
      expect(before, greaterThan(50));
      // 左滑到下一周再右滑回来
      await tester.fling(
          find.byType(PageView), const Offset(-500, 0), 1200);
      await tester.pumpAndSettle();
      await tester.fling(find.byType(PageView), const Offset(500, 0), 1200);
      await tester.pumpAndSettle();
      expect(verticalPixels(), closeTo(before, 1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('长按原地松手不挪课，展开期间表头不溢出', (tester) async {
      final moves = <String>[];
      await pumpHarness(tester, courses: [course('a', 1, 1)], moves: moves);
      final gesture = await longPressCourse(tester, '课a');
      expect(find.byIcon(Icons.drag_indicator_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);
      await gesture.up();
      await pumpSeconds(tester, 2000);
      expect(moves, isEmpty);
      expect(find.byIcon(Icons.drag_indicator_rounded), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('拖拽中途尺寸变化后按新几何落点，不保存旧格', (tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final moves = <String>[];
      // 周六有课使网格为 7 列；拖周一课右移两列后把窗口变窄，
      // 卡片中心在新几何下已落到周六列，松手应保存到周六而非旧的周三。
      await pumpHarness(
        tester,
        courses: [course('a', 1, 1), course('b', 6, 5)],
        moves: moves,
      );
      final gesture = await longPressCourse(tester, '课a');
      await gesture.moveBy(const Offset(214, 0));
      await tester.pump();
      tester.view.physicalSize = const Size(400, 800);
      await tester.pump();
      await tester.pump();
      await gesture.up();
      await pumpSeconds(tester, 2000);
      expect(moves.single, contains('d6 s1'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('唯一周末课拖回工作日后整表动画缩回，不瞬间跳变', (tester) async {
      final moves = <String>[];
      await pumpHarness(tester, courses: [course('a', 6, 1)], moves: moves);
      expect(find.text('周日'), findsOneWidget);
      final gesture = await longPressCourse(tester, '课a');
      // 7 列列宽约 107，左移五列到周一。
      await gesture.moveBy(const Offset(-535, 0));
      await tester.pump();
      await gesture.up();
      // 吸附 380ms + 保存后应进入缩回动画：周日列还在画面上。
      await pumpSeconds(tester, 500);
      expect(moves.single, contains('d1 s1'));
      expect(find.text('周日'), findsOneWidget);
      // 缩回完成回到 5 列。
      await pumpSeconds(tester, 1000);
      expect(find.text('周日'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('拖到周末保存后保持七列且能再次拖拽', (tester) async {
      final moves = <String>[];
      await pumpHarness(tester, courses: [course('a', 1, 1)], moves: moves);
      expect(find.text('周日'), findsNothing);
      var gesture = await longPressCourse(tester, '课a');
      // 展开完成后 7 列列宽约 107，右移五列到周六。
      await pumpSeconds(tester, 600);
      await gesture.moveBy(const Offset(535, 0));
      await tester.pump();
      await gesture.up();
      await pumpSeconds(tester, 1500);
      expect(moves.single, contains('d6 s1'));
      expect(find.text('周日'), findsOneWidget);
      // 再次拖拽同一门课回周一：展开状态已归零，不误判、不卡住。
      gesture = await longPressCourse(tester, '课a');
      await gesture.moveBy(const Offset(-535, 0));
      await tester.pump();
      await gesture.up();
      await pumpSeconds(tester, 2000);
      expect(moves.length, 2);
      expect(moves.last, contains('d1 s1'));
      expect(find.text('周日'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('保存失败有提示且拖拽态清干净', (tester) async {
      final moves = <String>[];
      await pumpHarness(
        tester,
        courses: [course('a', 1, 1)],
        moves: moves,
        failSave: true,
      );
      final gesture = await longPressCourse(tester, '课a');
      await gesture.moveBy(const Offset(320, 0));
      await tester.pump();
      await gesture.up();
      await pumpSeconds(tester, 1000);
      expect(find.text('保存失败，已恢复原时段'), findsOneWidget);
      expect(find.byIcon(Icons.drag_indicator_rounded), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('系统取消指针（来电/手势导航）后拖拽不卡死、不保存', (tester) async {
      final moves = <String>[];
      await pumpHarness(tester, courses: [course('a', 1, 1)], moves: moves);
      final gesture = await longPressCourse(tester, '课a');
      await gesture.moveBy(const Offset(320, 0));
      await tester.pump();
      // 长按已接受后系统发 PointerCancel：走 onLongPressCancel
      // 回弹不保存，浮动卡与全屏 barrier 必须清干净。
      await gesture.cancel();
      await pumpSeconds(tester, 2000);
      expect(moves, isEmpty);
      expect(find.byIcon(Icons.drag_indicator_rounded), findsNothing);
      expect(tester.takeException(), isNull);
      // barrier 已移除：还能再次拖拽并保存。
      final again = await longPressCourse(tester, '课a');
      await again.moveBy(const Offset(320, 0));
      await tester.pump();
      await again.up();
      await pumpSeconds(tester, 2000);
      expect(moves.single, contains('d3 s1'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('拖拽中途有卡插入网格（飞入动画结束）不串手势', (tester) async {
      final moves = <String>[];
      final flying = ValueNotifier<String?>('b');
      addTearDown(flying.dispose);
      await tester.pumpWidget(
        _DragHarness(
          courses: [course('b', 1, 5), course('a', 2, 1)],
          moves: moves,
          flyingId: flying,
        ),
      );
      await tester.pump();
      final gesture = await longPressCourse(tester, '课a');
      await gesture.moveBy(const Offset(160, 0));
      await tester.pump();
      // 飞入动画结束，b 卡插入 Stack 且排在 a 前面：无 key 时
      // 元素按顺序复用，a 的长按识别器会被串到 b 上，
      // 后续 move/end 丢失、拖拽卡死。
      flying.value = null;
      await tester.pump();
      await gesture.moveBy(const Offset(160, 0));
      await tester.pump();
      await gesture.up();
      await pumpSeconds(tester, 2000);
      expect(moves.single, contains('a '));
      expect(find.byIcon(Icons.drag_indicator_rounded), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('保存等待期间页面被移除不崩', (tester) async {
      final moves = <String>[];
      await pumpHarness(
        tester,
        courses: [course('a', 1, 1)],
        moves: moves,
        saveDelay: const Duration(seconds: 5),
      );
      final gesture = await longPressCourse(tester, '课a');
      await gesture.moveBy(const Offset(320, 120));
      await tester.pump();
      await gesture.up();
      // 吸附完成、保存仍在等待时移除页面。
      await pumpSeconds(tester, 500);
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await pumpSeconds(tester, 6000);
      expect(tester.takeException(), isNull);
    });
  });
}

class _DragHarness extends StatefulWidget {
  final List<CourseItem> courses;
  final List<String> moves;
  final bool failSave;
  final Duration saveDelay;
  final ValueNotifier<String?>? flyingId;

  const _DragHarness({
    required this.courses,
    required this.moves,
    this.failSave = false,
    this.saveDelay = Duration.zero,
    this.flyingId,
  });

  @override
  State<_DragHarness> createState() => _DragHarnessState();
}

class _DragHarnessState extends State<_DragHarness> {
  late TimetableData _data = TimetableData(
    semesterName: 'test',
    semesterStartMonday: '2026-08-31',
    totalWeeks: 20,
    courses: widget.courses,
  );

  static const _config = AppRemoteConfig(
    schemaVersion: 1,
    configVersion: 'test',
    schoolId: 'gdbtu',
    schoolName: 'test',
    shortName: 'test',
    urls: SchoolUrls(
      entryUrl: '',
      casLoginMarker: '',
      pcOriginPrefix: '',
      pcTimetableUrl: '',
      pcCasLoginUrl: '',
      pcHomeMarker: '',
      pcTimetableMarker: '',
      pcExamUrl: '',
      pcExamMarker: '',
      allowedScriptHosts: [],
      parserScriptUrl: '',
    ),
    semesterFallback: SemesterFallback(
      name: 'test',
      startMonday: '2026-08-31',
      totalWeeks: 20,
    ),
    bellSchedule: AppRemoteConfig.defaultXinghuBellSchedule,
  );

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        body: ValueListenableBuilder<String?>(
          valueListenable: widget.flyingId ?? ValueNotifier<String?>(null),
          builder: (_, flyingId, __) => WeekScreen(
            data: _data,
            config: _config,
            hiddenFlyingCourseId: flyingId,
            onCourseTap: (_) {},
            onCourseMoved: (course, week, day, start) async {
              if (widget.saveDelay > Duration.zero) {
                await Future<void>.delayed(widget.saveDelay);
              }
              if (widget.failSave) throw StateError('save failed');
              widget.moves.add('${course.id} w$week d$day s$start');
              setState(() {
                _data = _data.copyWith(
                  weekCourseOverrides: _data.withWeekMove(
                    original:
                        _data.courses.firstWhere((c) => c.id == course.id),
                    week: week,
                    dayOfWeek: day,
                    startPeriod: start,
                  ),
                );
              });
            },
            onSyncTap: () {},
          ),
        ),
      ),
    );
  }
}
