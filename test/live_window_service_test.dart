import 'package:flutter_test/flutter_test.dart';
import 'package:gdbtu_kebiao/models/app_config.dart';
import 'package:gdbtu_kebiao/models/course.dart';
import 'package:gdbtu_kebiao/models/timetable_state.dart';
import 'package:gdbtu_kebiao/services/live_window_service.dart';

AppRemoteConfig _config() {
  return const AppRemoteConfig(
    schemaVersion: 1,
    configVersion: 'test',
    schoolId: 'gdbtu',
    schoolName: '广东工商职业技术大学',
    shortName: '广工商课表',
    urls: SchoolUrls(
      entryUrl: 'https://vpn.gdbtu.edu.cn/',
      casLoginMarker: '/cas/login',
      pcOriginPrefix: '',
      pcCasLoginUrl: '',
      pcHomeMarker: '/frame/homes.action',
      pcTimetableUrl: '',
      pcTimetableMarker: 'xkjg.wdkb.jsp',
      pcExamUrl: 'https://vpn.gdbtu.edu.cn/student/ksap.ksapb.html',
      pcExamMarker: 'ksap.ksapb.html',
      allowedScriptHosts: ['vpn.gdbtu.edu.cn'],
      parserScriptUrl: 'https://arousx.fun/kebiao/parser.js',
    ),
    semesterFallback: SemesterFallback(
      name: '2026-2027学年第一学期',
      startMonday: '2026-08-31',
      totalWeeks: 20,
    ),
    bellSchedule: [
      BellPeriod(
          period: 1, label: '第1节', section: '上午', start: '08:00', end: '08:45'),
      BellPeriod(
          period: 2, label: '第2节', section: '上午', start: '08:55', end: '09:40'),
    ],
  );
}

void main() {
  group('LiveWindowService.buildPlan', () {
    // 2026-08-31 is a Monday (week 1).
    final monday = DateTime(2026, 8, 31);

    TimetableData dataWith(List<CourseItem> courses) => TimetableData(
          semesterName: '2026-2027学年第一学期',
          semesterStartMonday: '2026-08-31',
          totalWeeks: 20,
          courses: courses,
        );

    CourseItem course({
      String id = 'c1',
      String name = '高等数学',
      String teacher = '王老师',
      String location = '教学楼A301',
      int startPeriod = 1,
      int endPeriod = 2,
    }) {
      return CourseItem(
        id: id,
        name: name,
        teacher: teacher,
        dayOfWeek: 1,
        startPeriod: startPeriod,
        endPeriod: endPeriod,
        weeks: const [1],
        weeksText: '1',
        location: location,
        courseCode: '',
        credits: '',
        courseType: '',
        note: '',
        source: CourseSource.manual,
      );
    }

    test('includes upcoming course with room/teacher and bell times', () {
      final plan = LiveWindowService.buildPlan(
        dataWith([course()]),
        _config(),
        now: monday.add(const Duration(hours: 7)),
      );
      expect(plan, hasLength(1));
      expect(plan.single['name'], '高等数学');
      expect(plan.single['room'], '教学楼A301');
      expect(plan.single['teacher'], '王老师');
      expect(plan.single['startLabel'], '08:00');
      expect(plan.single['endLabel'], '09:40');
    });

    test('drops courses already finished', () {
      final plan = LiveWindowService.buildPlan(
        dataWith([course()]),
        _config(),
        now: monday.add(const Duration(hours: 10)),
      );
      expect(plan, isEmpty);
    });

    test('keeps empty room/teacher empty instead of inventing', () {
      final plan = LiveWindowService.buildPlan(
        dataWith([course(teacher: '', location: '')]),
        _config(),
        now: monday.add(const Duration(hours: 7)),
      );
      expect(plan.single['room'], '');
      expect(plan.single['teacher'], '');
    });

    test('live window defaults: enabled, 30 minute lead, json round-trip',
        () {
      final data = dataWith(const []);
      expect(data.liveWindowEnabled, isTrue);
      expect(data.liveWindowLeadMinutes, 30);
      final restored = TimetableData.fromJson(data.toJson(), _config());
      expect(restored.liveWindowEnabled, isTrue);
      expect(restored.liveWindowLeadMinutes, 30);
      final off = data.copyWith(liveWindowEnabled: false, liveWindowLeadMinutes: 60);
      final restoredOff = TimetableData.fromJson(off.toJson(), _config());
      expect(restoredOff.liveWindowEnabled, isFalse);
      expect(restoredOff.liveWindowLeadMinutes, 60);
    });
  });
}
