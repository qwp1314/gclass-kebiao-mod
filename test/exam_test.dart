import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gdbtu_kebiao/models/exam.dart';
import 'package:gdbtu_kebiao/models/timetable_state.dart';
import 'package:gdbtu_kebiao/ui/screens/exam_screen.dart';
import 'package:gdbtu_kebiao/ui/theme/app_theme.dart';
import 'package:gdbtu_kebiao/ui/widgets/exam_editor_sheet.dart';
import 'package:gdbtu_kebiao/ui/widgets/wheel_time_picker.dart';

void main() {
  test('ExamItem json roundtrip & time normalization', () {
    final e = ExamItem(
      id: 'exam_1',
      subject: '高等数学A（一）',
      date: '2026-12-29',
      startTime: ExamItem.normalizeTime('8:5'),
      endTime: ExamItem.normalizeTime('10:30'),
      location: '致知楼410',
      seat: '23',
      colorIndex: 3,
      colorPinned: true,
    );
    expect(e.startTime, '08:05');
    final back = ExamItem.fromJson(e.toJson());
    expect(back.subject, e.subject);
    expect(back.date, e.date);
    expect(back.startTime, '08:05');
    expect(back.endTime, '10:30');
    expect(back.colorIndex, 3);
    expect(back.colorPinned, isTrue);
    expect(back.seat, '23');
    expect(back.source, ExamSource.manual);
  });

  test('ExamItem 非法日期判空、编辑/墓碑标记 json 往返', () {
    const bad = ExamItem(id: 'x', subject: '科目', date: '2026-02-30');
    expect(bad.dateOnly, isNull);
    const e = ExamItem(
      id: 'sync_exam_1',
      subject: '科目',
      date: '2026-12-29',
      source: ExamSource.synced,
      isEditedByUser: true,
      isHidden: true,
    );
    final back = ExamItem.fromJson(e.toJson());
    expect(back.isEditedByUser, isTrue);
    expect(back.isHidden, isTrue);
    expect(back.source, ExamSource.synced);
    // 旧数据无新字段时默认 false
    final legacy =
        ExamItem.fromJson({'id': 'a', 'subject': '科目', 'date': '2026-12-29'});
    expect(legacy.isEditedByUser, isFalse);
    expect(legacy.isHidden, isFalse);
  });

  testWidgets('ExamScreen renders hero, filters and cards without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final now = DateTime.now();
    String d(int plus) => ExamItem.formatDate(now.add(Duration(days: plus)));
    final data = TimetableData(
      semesterName: '2026-2027学年第一学期',
      semesterStartMonday: '2026-08-31',
      totalWeeks: 20,
      courses: const [],
      exams: [
        ExamItem(
          id: 'e1',
          subject: '高等数学A（一）',
          date: d(12),
          startTime: '08:30',
          endTime: '10:30',
          location: '致知楼410',
          seat: '23',
          colorIndex: 0,
        ),
        ExamItem(
          id: 'e2',
          subject: '大学英语（三）',
          date: d(14),
          startTime: '14:30',
          endTime: '16:30',
          location: '信义楼304',
          seat: '07',
          colorIndex: 1,
        ),
        ExamItem(
          id: 'e-hidden',
          subject: '已删除的同步考试',
          date: d(5),
          startTime: '09:00',
          endTime: '11:00',
          location: '明辨楼302',
          seat: '',
          colorIndex: 3,
          source: ExamSource.synced,
          isHidden: true,
        ),
        ExamItem(
          id: 'e3',
          subject: '已考完的科目',
          date: d(-2),
          startTime: '09:00',
          endTime: '11:00',
          location: '明辨楼302',
          seat: '',
          colorIndex: 2,
        ),
      ],
    );
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: ExamScreen(
          data: data,
          onExamTap: (_) {},
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    expect(find.text('考试安排'), findsOneWidget);
    expect(find.text('+ 添加考试'), findsNothing);
    expect(find.text('高等数学A（一）'), findsWidgets);
    expect(find.text('座位 23'), findsOneWidget);
    expect(find.text('已删除的同步考试'), findsNothing);
    expect(find.text('待考 2'), findsOneWidget);
    await tester.tap(find.text('已结束 1'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('已考完的科目'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('ExamEditorSheet fields render without overflow', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: const Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: ExamEditorSheet(),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);
    expect(find.text('添加考试'), findsOneWidget);
    expect(find.text('考试科目 *'), findsOneWidget);
    expect(find.text('考场'), findsOneWidget);
    expect(find.text('座位号'), findsOneWidget);
    expect(find.text('备注（可选）'), findsOneWidget);
    expect(find.text('卡片色系'), findsOneWidget);
    expect(find.text('考试形式'), findsNothing);
    expect(find.text('考场号'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('考试开始时间使用叠卡选择器并回填开始与结束时间', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: const Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: ExamEditorSheet(),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 200));

    final startField = find.byKey(const ValueKey('exam_start_time_field'));
    await tester.ensureVisible(startField);
    await tester.tap(startField);
    await tester.pumpAndSettle();
    expect(find.byType(WheelTimeRangePickerDialog), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('time_confirm_start')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextButton>(find.byKey(const ValueKey('time_confirm_end')))
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.byKey(const ValueKey('time_confirm_end')));
    await tester.pumpAndSettle();

    expect(find.byType(WheelTimeRangePickerDialog), findsNothing);
    expect(find.text('08:30'), findsOneWidget);
    expect(find.text('10:30'), findsOneWidget);
  });
}
