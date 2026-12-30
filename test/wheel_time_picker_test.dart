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

  testWidgets('已有分钟非 5 倍数时不取整，23:58 不回绕成 00:00', (tester) async {
    for (final initial in [
      const TimeOfDay(hour: 8, minute: 42),
      const TimeOfDay(hour: 23, minute: 58),
    ]) {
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
                    initialTime: initial,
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
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(result, initial);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    }
  });

  testWidgets('叠卡返回途中开始卡滚轮位置不重置回初始值', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: Builder(
          builder: (ctx) => Center(
            child: ElevatedButton(
              onPressed: () => showWheelTimeRangePicker(
                ctx,
                initialStart: const TimeOfDay(hour: 8, minute: 30),
                initialEnd: const TimeOfDay(hour: 10, minute: 30),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    FixedExtentScrollController startHourController() => tester
        .widget<ListWheelScrollView>(
          find.descendant(
            of: find.byKey(const ValueKey('time_start_hour_wheel')),
            matching: find.byType(ListWheelScrollView),
          ),
        )
        .controller as FixedExtentScrollController;

    final controller = startHourController();
    final target = controller.selectedItem + 1;
    controller.jumpToItem(target);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('time_confirm_start')));
    // 动画中段（开始卡已滑出并在返回途中）滚轮位置应保持用户选的值
    await tester.pump(const Duration(milliseconds: 400));
    expect(startHourController().selectedItem, target);
    await tester.pumpAndSettle();
    expect(startHourController().selectedItem, target);
  });

  testWidgets('窄屏下时间滚轮不溢出', (tester) async {
    tester.view.physicalSize = const Size(280, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: Builder(
          builder: (ctx) => Center(
            child: ElevatedButton(
              onPressed: () => showWheelTimePicker(
                ctx,
                initialTime: const TimeOfDay(hour: 8, minute: 30),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(WheelTimePickerDialog), findsOneWidget);
  });

  testWidgets('节次叠卡：初始 11-11 改开始节为 1，结束节仍停在第11节', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    WheelPeriodSelection? result;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: Builder(
          builder: (ctx) => Center(
            child: ElevatedButton(
              onPressed: () async {
                result = await showWheelPeriodRangePicker(
                  ctx,
                  initialStart: 11,
                  initialEnd: 11,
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

    FixedExtentScrollController controllerOf(String key) => tester
        .widget<ListWheelScrollView>(
          find.descendant(
            of: find.byKey(ValueKey(key)),
            matching: find.byType(ListWheelScrollView),
          ),
        )
        .controller as FixedExtentScrollController;

    // 结束节选项从 1 个变 11 个：jump 目标 index 远超旧范围，
    // 不能被旧 maxScrollExtent 夹住导致卡面与确认值不一致。
    final start = controllerOf('period_start_wheel');
    start.jumpToItem(start.selectedItem - 10);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('period_confirm_start')));
    await tester.pumpAndSettle();
    expect(controllerOf('period_end_wheel').selectedItem % 11, 10);
    await tester.tap(find.byKey(const ValueKey('period_confirm_end')));
    await tester.pumpAndSettle();
    expect(result?.start, 1);
    expect(result?.end, 11);
  });

  testWidgets('时间叠卡已有分钟非 5 倍数时两端都不取整', (tester) async {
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
                  initialStart: const TimeOfDay(hour: 9, minute: 2),
                  initialEnd: const TimeOfDay(hour: 11, minute: 2),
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
    await tester.tap(find.byKey(const ValueKey('time_confirm_start')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('time_confirm_end')));
    await tester.pumpAndSettle();
    expect(result?.start, const TimeOfDay(hour: 9, minute: 2));
    expect(result?.end, const TimeOfDay(hour: 11, minute: 2));
  });

  testWidgets('连点确定不多 pop 一层，底层编辑页保留', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: Builder(
          builder: (ctx) => Center(
            child: ElevatedButton(
              onPressed: () => Navigator.of(ctx).push(MaterialPageRoute(
                builder: (pageCtx) => Scaffold(
                  body: Center(
                    child: ElevatedButton(
                      onPressed: () => showWheelTimePicker(
                        pageCtx,
                        initialTime: const TimeOfDay(hour: 8, minute: 30),
                      ),
                      child: const Text('editor-page'),
                    ),
                  ),
                ),
              )),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('editor-page'));
    await tester.pumpAndSettle();

    // 退场动画期间按钮仍可命中（双指连点）：直接连调两次回调，
    // 第二次不能把底层 editor-page 一并 pop 掉。
    final confirm = tester.widget<TextButton>(
      find.ancestor(
        of: find.text('确定'),
        matching: find.byType(TextButton),
      ),
    );
    confirm.onPressed!();
    confirm.onPressed!();
    await tester.pumpAndSettle();
    expect(find.text('editor-page'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
