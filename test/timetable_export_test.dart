import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gdbtu_kebiao/models/course.dart';
import 'package:gdbtu_kebiao/models/timetable_state.dart';

/// 设置页「导出课表」复制的 JSON 结构守卫：顶层保留 TimetableData
/// 原始字段（接收端可直接按原结构解析），只附加导出元信息，
/// 且不含账号密码等凭据字段。
void main() {
  test('导出 JSON 包含关键字段且无凭据字段', () {
    const data = TimetableData(
      semesterName: '2026-2027学年第一学期',
      semesterStartMonday: '2026-09-07',
      totalWeeks: 18,
      courses: [
        CourseItem(
          id: 'c1',
          name: '高等数学',
          teacher: '张老师',
          dayOfWeek: 1,
          startPeriod: 1,
          endPeriod: 2,
          weeks: [1, 2, 3],
          weeksText: '1-3周',
          location: '教学楼A101',
        ),
      ],
      exemptCourseNames: ['体育'],
      weekCourseOverrides: [
        WeekCourseOverride(
            courseId: 'c1', week: 2, dayOfWeek: 3, startPeriod: 5),
      ],
      campusId: 'dawang',
    );

    // 与设置页 _exportTimetable 相同的组装方式
    final payload = <String, dynamic>{
      ...data.toJson(),
      '_exportedFrom': 'gclass-kebiao-mod',
      '_exportedAt': DateTime.now().toIso8601String(),
    };
    final decoded = jsonDecode(jsonEncode(payload)) as Map<String, dynamic>;

    expect(decoded['semesterName'], '2026-2027学年第一学期');
    expect(decoded['semesterStartMonday'], '2026-09-07');
    expect(decoded['totalWeeks'], 18);
    expect(decoded['campusId'], 'dawang');
    expect(decoded['exemptCourseNames'], ['体育']);
    final courses = decoded['courses'] as List<dynamic>;
    expect(courses, hasLength(1));
    final course = courses.single as Map<String, dynamic>;
    expect(course['name'], '高等数学');
    expect(course['dayOfWeek'], 1);
    expect(course['weeks'], [1, 2, 3]);
    expect(decoded['unslottedCourses'], isA<List<dynamic>>());
    expect(decoded['exams'], isA<List<dynamic>>());
    final overrides = decoded['weekCourseOverrides'] as List<dynamic>;
    expect(overrides, hasLength(1));
    expect(decoded['_exportedFrom'], 'gclass-kebiao-mod');
    expect(decoded['_exportedAt'], isA<String>());

    final text = jsonEncode(decoded).toLowerCase();
    for (final banned in ['password', 'passwd', 'token', 'cookie']) {
      expect(text.contains(banned), isFalse, reason: '导出不应含 $banned');
    }
  });
}
