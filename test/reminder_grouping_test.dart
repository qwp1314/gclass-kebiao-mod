import 'package:flutter_test/flutter_test.dart';
import 'package:gdbtu_kebiao/domain/services/reminder_grouping.dart';
import 'package:gdbtu_kebiao/models/app_config.dart';
import 'package:gdbtu_kebiao/models/course.dart';

CourseItem _course({
  required String id,
  required String name,
  required int startPeriod,
  required int endPeriod,
  String location = '明辨楼302',
}) {
  return CourseItem(
    id: id,
    name: name,
    teacher: '',
    dayOfWeek: 1,
    startPeriod: startPeriod,
    endPeriod: endPeriod,
    weeks: const [17],
    weeksText: '第17周',
    location: location,
  );
}

void main() {
  final config = AppRemoteConfig.fromJson({});
  final date = DateTime(2026, 12, 28);

  test('跨两个大节的课在每个大节各提醒一次', () {
    final reminders = buildBigSectionReminders(
      courses: [
        _course(id: 'a', name: '高等数学', startPeriod: 1, endPeriod: 4),
      ],
      config: config,
      date: date,
      leadMinutes: 15,
    );

    expect(reminders.length, 2);
    expect(reminders[0].startPeriod, 1);
    expect(reminders[0].endPeriod, 2);
    expect(reminders[0].startTime, '08:00');
    expect(reminders[0].notifyAt, DateTime(2026, 12, 28, 7, 45));
    expect(reminders[0].title, '15分钟后上课：高等数学');
    expect(reminders[0].body, '08:00 · 第1-2节 · 明辨楼302');

    expect(reminders[1].startPeriod, 3);
    expect(reminders[1].endPeriod, 4);
    expect(reminders[1].startTime, '10:00');
    expect(reminders[1].notifyAt, DateTime(2026, 12, 28, 9, 45));
    expect(reminders[1].body, '10:00 · 第3-4节 · 明辨楼302');
  });

  test('同一大节内多门课合并为一条通知', () {
    final reminders = buildBigSectionReminders(
      courses: [
        _course(
          id: 'a',
          name: '高等数学',
          startPeriod: 1,
          endPeriod: 2,
          location: '明辨楼302',
        ),
        _course(
          id: 'b',
          name: '大学英语',
          startPeriod: 2,
          endPeriod: 2,
          location: '格物楼105',
        ),
      ],
      config: config,
      date: date,
      leadMinutes: 15,
    );

    expect(reminders.length, 1);
    expect(reminders[0].parts.length, 2);
    expect(reminders[0].title, '15分钟后上课：高等数学、大学英语');
    expect(
      reminders[0].body,
      '高等数学 08:00 第1-2节 明辨楼302\n大学英语 08:55 第2节 格物楼105',
    );
  });

  test('独立第 11 节单独成组', () {
    final reminders = buildBigSectionReminders(
      courses: [
        _course(id: 'a', name: '晚自习', startPeriod: 11, endPeriod: 11),
      ],
      config: config,
      date: date,
      leadMinutes: 15,
    );

    expect(reminders.length, 1);
    expect(reminders[0].startPeriod, 11);
    expect(reminders[0].endPeriod, 11);
    expect(reminders[0].startTime, '21:20');
    expect(reminders[0].body, '21:20 · 第11节 · 明辨楼302');
  });

  test('5-8 节拆成两个大节提醒', () {
    final reminders = buildBigSectionReminders(
      courses: [
        _course(id: 'a', name: '实训', startPeriod: 5, endPeriod: 8),
      ],
      config: config,
      date: date,
      leadMinutes: 15,
    );

    expect(reminders.map((r) => r.startPeriod).toList(), [5, 7]);
    expect(reminders[0].body, '14:30 · 第5-6节 · 明辨楼302');
    expect(reminders[1].body, '16:30 · 第7-8节 · 明辨楼302');
  });
}