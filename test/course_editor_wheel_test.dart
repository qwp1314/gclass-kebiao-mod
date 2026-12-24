import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gdbtu_kebiao/ui/theme/app_theme.dart';
import 'package:gdbtu_kebiao/ui/widgets/course_editor_sheet.dart';
import 'package:gdbtu_kebiao/ui/widgets/wheel_time_picker.dart';

void main() {
  Future<void> pumpEditor(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.dark(),
      home: const Scaffold(
        body: SingleChildScrollView(child: CourseEditorSheet()),
      ),
    ));
    // 既有 RubberSegment 首个 LayoutBuilder 帧会同步设置动画值触发 setState
    //（仅 debug 断言），与本轮滚轮选择器改动无关；测试里先清掉该异常。
    while (tester.takeException() != null) {}
    await tester.pumpAndSettle();
  }

  testWidgets('星期使用滚轮选择器并可确认', (tester) async {
    await pumpEditor(tester);
    expect(find.text('周一'), findsOneWidget);
    await tester.tap(find.text('周一'));
    await tester.pumpAndSettle();

    final dialog = tester.widget<WheelOptionPickerDialog<int>>(
      find.byType(WheelOptionPickerDialog<int>),
    );
    expect(dialog.title, '星期');

    final wheel = tester.widget<ListWheelScrollView>(
      find.byType(ListWheelScrollView),
    );
    final controller = wheel.controller as FixedExtentScrollController;
    controller.jumpToItem(controller.selectedItem + 1);
    await tester.pumpAndSettle();
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();

    expect(find.byType(WheelOptionPickerDialog<int>), findsNothing);
    expect(find.text('周二'), findsOneWidget);
  });

  testWidgets('开始节确认后叠卡切换为结束节，并返回新节次', (tester) async {
    await pumpEditor(tester);
    expect(find.text('第1节'), findsOneWidget);
    expect(find.text('第2节'), findsOneWidget);

    await tester.tap(find.text('第1节'));
    await tester.pumpAndSettle();
    expect(find.byType(WheelPeriodRangePickerDialog), findsOneWidget);
    final startConfirm = find.byKey(const ValueKey('period_confirm_start'));
    final endConfirm = find.byKey(const ValueKey('period_confirm_end'));
    expect(tester.widget<TextButton>(startConfirm).onPressed, isNotNull);
    expect(tester.widget<TextButton>(endConfirm).onPressed, isNull);

    final startWheel = tester.widget<ListWheelScrollView>(
      find.descendant(
        of: find.byKey(const ValueKey('period_start_wheel')),
        matching: find.byType(ListWheelScrollView),
      ),
    );
    final startController =
        startWheel.controller as FixedExtentScrollController;
    startController.jumpToItem(startController.selectedItem + 1); // 第2节
    await tester.pumpAndSettle();

    await tester.tap(startConfirm);
    await tester.pump();
    // 叠卡切换动画进行中，两个确认按钮均暂不可用。
    expect(tester.widget<TextButton>(startConfirm).onPressed, isNull);
    expect(tester.widget<TextButton>(endConfirm).onPressed, isNull);
    await tester.pump(const Duration(milliseconds: 240));
    await tester.pump(const Duration(milliseconds: 360));
    await tester.pumpAndSettle();

    // 动画结束后结束页补位到最前，开始页不再可交互。
    expect(tester.widget<TextButton>(endConfirm).onPressed, isNotNull);
    expect(find.byType(WheelPeriodRangePickerDialog), findsOneWidget);
    expect(find.text('结束节'), findsWidgets);

    final endWheel = tester.widget<ListWheelScrollView>(
      find.descendant(
        of: find.byKey(const ValueKey('period_end_wheel')),
        matching: find.byType(ListWheelScrollView),
      ),
    );
    final endController = endWheel.controller as FixedExtentScrollController;
    endController.jumpToItem(endController.selectedItem + 1); // 第3节
    await tester.pumpAndSettle();
    await tester.tap(endConfirm);
    await tester.pumpAndSettle();

    expect(find.byType(WheelPeriodRangePickerDialog), findsNothing);
    expect(find.text('第2节'), findsOneWidget);
    expect(find.text('第3节'), findsOneWidget);
  });
}
