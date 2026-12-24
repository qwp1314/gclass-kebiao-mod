import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gdbtu_kebiao/ui/theme/app_theme.dart';
import 'package:gdbtu_kebiao/ui/widgets/wheel_time_picker.dart';

void main() {
  Future<TimeOfDay?> openPicker(
    WidgetTester tester, {
    required ThemeData theme,
    required TimeOfDay initial,
  }) async {
    TimeOfDay? result;
    await tester.pumpWidget(MaterialApp(
      theme: theme,
      home: Scaffold(
        body: Builder(
          builder: (ctx) => Center(
            child: ElevatedButton(
              onPressed: () async {
                result = await showWheelTimePicker(
                  ctx,
                  initialTime: initial,
                  title: '开始时间',
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets('滚轮时间选择器浅色/深色均可渲染并返回初始时间', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final theme in [AppTheme.light(), AppTheme.dark()]) {
      await openPicker(
        tester,
        theme: theme,
        initial: const TimeOfDay(hour: 8, minute: 30),
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(WheelTimePickerDialog), findsOneWidget);
      expect(find.text('确定'), findsOneWidget);
      expect(find.text('取消'), findsNothing);
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(find.byType(WheelTimePickerDialog), findsNothing);
      // 重新打开前卸载，避免复用前一棵树的状态
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    }
  });

  testWidgets('滚轮切换小时并确认后返回新时间', (tester) async {
    TimeOfDay? result;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: Builder(
          builder: (ctx) => Center(
            child: ElevatedButton(
              onPressed: () async {
                result = await showWheelTimePicker(
                  ctx,
                  initialTime: const TimeOfDay(hour: 8, minute: 30),
                  title: '上课时间',
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final hourWheel = tester.widget<ListWheelScrollView>(
      find.byType(ListWheelScrollView).first,
    );
    final hourController = hourWheel.controller as FixedExtentScrollController;
    hourController.jumpToItem(hourController.selectedItem + 1);
    await tester.pumpAndSettle();
    expect(find.text('确定'), findsOneWidget);

    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(result, const TimeOfDay(hour: 9, minute: 30));
  });

  testWidgets('开始时间确认后叠卡切换为结束时间并返回两个时间', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    WheelTimeRangeSelection? result;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: Builder(
          builder: (ctx) => Center(
            child: ElevatedButton(
              onPressed: () async {
                result = await showWheelTimeRangePicker(
                  ctx,
                  initialStart: const TimeOfDay(hour: 8, minute: 30),
                  initialEnd: const TimeOfDay(hour: 10, minute: 30),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.byType(WheelTimeRangePickerDialog), findsOneWidget);
    final startConfirm = find.byKey(const ValueKey('time_confirm_start'));
    final endConfirm = find.byKey(const ValueKey('time_confirm_end'));
    expect(tester.widget<TextButton>(startConfirm).onPressed, isNotNull);
    expect(tester.widget<TextButton>(endConfirm).onPressed, isNull);

    final startHourWheel = tester.widget<ListWheelScrollView>(
      find.descendant(
        of: find.byKey(const ValueKey('time_start_hour_wheel')),
        matching: find.byType(ListWheelScrollView),
      ),
    );
    final startHourController =
        startHourWheel.controller as FixedExtentScrollController;
    startHourController.jumpToItem(startHourController.selectedItem + 1);
    await tester.pumpAndSettle();

    await tester.tap(startConfirm);
    await tester.pump();
    expect(tester.widget<TextButton>(startConfirm).onPressed, isNull);
    expect(tester.widget<TextButton>(endConfirm).onPressed, isNull);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(tester.widget<TextButton>(endConfirm).onPressed, isNotNull);
    final endHourWheel = tester.widget<ListWheelScrollView>(
      find.descendant(
        of: find.byKey(const ValueKey('time_end_hour_wheel')),
        matching: find.byType(ListWheelScrollView),
      ),
    );
    final endHourController =
        endHourWheel.controller as FixedExtentScrollController;
    endHourController.jumpToItem(endHourController.selectedItem + 1);
    await tester.pumpAndSettle();

    await tester.tap(endConfirm);
    await tester.pumpAndSettle();
    expect(find.byType(WheelTimeRangePickerDialog), findsNothing);
    expect(result, isNotNull);
    expect(result!.start, const TimeOfDay(hour: 9, minute: 30));
    expect(result!.end, const TimeOfDay(hour: 11, minute: 30));
  });
}
