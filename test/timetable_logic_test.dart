import 'package:flutter_test/flutter_test.dart';
import 'package:gdbtu_kebiao/models/app_config.dart';
import 'package:gdbtu_kebiao/models/course.dart';
import 'package:gdbtu_kebiao/models/timetable_state.dart';
import 'package:gdbtu_kebiao/services/merge_service.dart';

AppRemoteConfig _sampleConfig() {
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
      BellPeriod(
          period: 3, label: '第3节', section: '上午', start: '10:00', end: '10:45'),
      BellPeriod(
          period: 4, label: '第4节', section: '上午', start: '10:55', end: '11:40'),
      BellPeriod(
          period: 5, label: '第5节', section: '下午', start: '14:30', end: '15:15'),
      BellPeriod(
          period: 6, label: '第6节', section: '下午', start: '15:25', end: '16:10'),
    ],
  );
}

void main() {
  group('TimetableData week & today/tomorrow logic', () {
    test('calculates teaching week accurately from startMonday', () {
      const data = TimetableData(
        semesterName: '2026-2027学年第一学期',
        semesterStartMonday: '2026-08-31',
        totalWeeks: 20,
        courses: [],
      );

      expect(data.weekNumberForDate(DateTime(2026, 8, 31)), 1);
      expect(data.weekNumberForDate(DateTime(2026, 9, 6)), 1);
      expect(data.weekNumberForDate(DateTime(2026, 11, 30)), 14);
      expect(data.weekNumberForDate(DateTime(2026, 12, 6)), 14);
    });

    test('auto-previews tomorrow once today classes finish', () {
      final config = _sampleConfig();
      const mondayClass = CourseItem(
        id: 'c1',
        name: '前端开发技术',
        teacher: '张老师',
        dayOfWeek: 1,
        startPeriod: 1,
        endPeriod: 2,
        weeks: [14],
        weeksText: '14周',
        location: '明辨楼302',
      );
      const tuesdayClass = CourseItem(
        id: 'c2',
        name: '马克思主义基本原理',
        teacher: '李老师',
        dayOfWeek: 2,
        startPeriod: 1,
        endPeriod: 2,
        weeks: [14],
        weeksText: '14周',
        location: '致知楼205',
      );

      const data = TimetableData(
        semesterName: '2026-2027学年第一学期',
        semesterStartMonday: '2026-08-31',
        totalWeeks: 20,
        courses: [mondayClass, tuesdayClass],
      );

      // Monday 08:30 -> still ongoing, should show Monday
      final morning =
          data.resolvePrimaryDay(DateTime(2026, 11, 30, 8, 30), config);
      expect(morning.isTomorrowPreview, isFalse);
      expect(morning.courses.first.name, '前端开发技术');

      // Monday 11:00 -> Monday's 1-2 class ended at 09:40, auto preview Tuesday!
      final afterClass =
          data.resolvePrimaryDay(DateTime(2026, 11, 30, 11, 0), config);
      expect(afterClass.isTomorrowPreview, isTrue);
      expect(afterClass.courses.first.name, '马克思主义基本原理');
    });
  });

  group('MergeService smart merge', () {
    test(
        'preserves manual courses and user-edited synced courses while detecting conflict',
        () {
      final syncedOriginal = CourseItem.fromParserJson({
        'name': '大学英语（三）',
        'teacher': '赵老师',
        'dayOfWeek': 5,
        'startPeriod': 1,
        'endPeriod': 2,
        'weeks': [2, 6, 8, 10, 12, 14, 16],
        'location': '信义楼304',
      });

      final editedSynced = syncedOriginal.copyWith(
        location: '临时换到明辨楼101',
        isEditedByUser: true,
      );

      const manualAudit = CourseItem(
        id: 'manual_1',
        name: 'Python 蹭课',
        teacher: '王老师',
        dayOfWeek: 5,
        startPeriod: 1,
        endPeriod: 2,
        weeks: [14, 15],
        weeksText: '14-15周',
        location: '实训楼202',
        source: CourseSource.manual,
      );

      final result = MergeService.smartMerge(
        existing: [editedSynced, manualAudit],
        incomingSynced: [syncedOriginal],
      );

      expect(result.syncedCount, 1);
      expect(result.preservedManualCount, 1);
      expect(result.preservedEditedCount, 1);
      expect(result.mergedCourses.length, 2);

      // User's edited classroom on the synced course MUST survive refresh
      final keptSynced =
          result.mergedCourses.firstWhere((c) => c.id == syncedOriginal.id);
      expect(keptSynced.location, '临时换到明辨楼101');

      // Overlap on week 14 between manualAudit and syncedOriginal detected!
      expect(result.conflicts.length, 1);
      expect(result.conflicts.first.overlappingWeeks, [14]);

      // Exempting a retake course hides it and suppresses overlap conflicts
      final exemptResult = MergeService.smartMerge(
        existing: [editedSynced, manualAudit],
        incomingSynced: [syncedOriginal],
        exemptCourseNames: const ['大学英语（三）'],
      );
      expect(exemptResult.conflicts, isEmpty);

      final dataWithExempt = TimetableData(
        semesterName: '2026-2027学年第一学期',
        semesterStartMonday: '2026-08-31',
        totalWeeks: 20,
        courses: [syncedOriginal],
        exemptCourseNames: const ['大学英语（三）'],
      );
      expect(dataWithExempt.coursesForDate(DateTime(2026, 12, 4)), isEmpty);
    });

    test(
        'assigns distinct colors to different course names and identical color to same course name',
        () {
      const js1 = CourseItem(
        id: 'js1',
        name: '前端开发技术（JsJq）',
        teacher: '郭源',
        dayOfWeek: 1,
        startPeriod: 1,
        endPeriod: 2,
        weeks: [15],
        weeksText: '15周',
        location: '明辨楼302',
        colorIndex: 5,
      );
      const js2 = CourseItem(
        id: 'js2',
        name: '前端开发技术（JsJq）',
        teacher: '郭源',
        dayOfWeek: 1,
        startPeriod: 3,
        endPeriod: 4,
        weeks: [15],
        weeksText: '15周',
        location: '明辨楼302',
        colorIndex: 5,
      );
      const mathCourse = CourseItem(
        id: 'math1',
        name: '高等数学A（一）',
        teacher: '梁拯',
        dayOfWeek: 1,
        startPeriod: 3,
        endPeriod: 4,
        weeks: [15],
        weeksText: '15周',
        location: '致知楼410',
        colorIndex: 5, // Simulated hash collision
      );

      final colored =
          MergeService.assignDistinctColorsByName([js1, js2, mathCourse]);
      expect(colored[0].colorIndex, colored[1].colorIndex);
      expect(colored[0].colorIndex, isNot(colored[2].colorIndex));
    });
  });

  group('Campus bell schedule switching & custom override', () {
    test(
        'switches cleanly between Xinghu and Dawang official bell schedules and supports custom override',
        () {
      final base = _sampleConfig();

      final xinghu = base.withEffectiveBellSchedule(
        campusId: AppRemoteConfig.campusXinghu,
      );
      expect(xinghu.periodOf(1)?.start, '08:00');
      expect(xinghu.periodOf(5)?.start, '14:30');

      final dawang = base.withEffectiveBellSchedule(
        campusId: AppRemoteConfig.campusDawang,
      );
      expect(dawang.periodOf(1)?.start, '08:15');
      expect(dawang.periodOf(2)?.start, '09:05');
      expect(dawang.periodOf(5)?.start, '14:15');
      expect(dawang.periodOf(7)?.start, '16:00');
      expect(dawang.periodOf(10)?.end, '21:05');

      final custom = dawang.withEffectiveBellSchedule(
        campusId: AppRemoteConfig.campusDawang,
        customBellSchedule: const [
          BellPeriod(
            period: 1,
            label: '第1节',
            section: '上午',
            start: '08:20',
            end: '09:05',
          ),
        ],
      );
      expect(custom.periodOf(1)?.start, '08:20');
      expect(custom.periodOf(1)?.end, '09:05');
    });
  });

  group('当周调课例外（拖拽只改当周）', () {
    const mathCourse = CourseItem(
      id: 'm1',
      name: '高等数学',
      teacher: '',
      dayOfWeek: 1,
      startPeriod: 1,
      endPeriod: 2,
      weeks: [14, 15, 16],
      weeksText: '14-16周',
      location: '教1-301',
    );
    // 2026-08-31 为第 1 周周一：第 15 周周一 12-07，周六 12-12；
    // 第 16 周周一 12-14。
    TimetableData dataWith(List<WeekCourseOverride> overrides) => TimetableData(
          semesterName: 'test',
          semesterStartMonday: '2026-08-31',
          totalWeeks: 20,
          courses: const [mathCourse],
          weekCourseOverrides: overrides,
        );

    test('只影响当周：本周六有课、本周一没课、其他周原样', () {
      final base = dataWith(const []);
      final next = base.withWeekMove(
          original: mathCourse, week: 15, dayOfWeek: 6, startPeriod: 3);
      final data = dataWith(next);
      expect(data.coursesForDate(DateTime(2026, 12, 7)), isEmpty);
      final sat = data.coursesForDate(DateTime(2026, 12, 12));
      expect(sat.single.dayOfWeek, 6);
      expect(sat.single.startPeriod, 3);
      expect(sat.single.endPeriod, 4); // 跨节数保持
      final nextMon = data.coursesForDate(DateTime(2026, 12, 14));
      expect(nextMon.single.dayOfWeek, 1);
      expect(nextMon.single.startPeriod, 1);
      // 课程本身未被改动
      expect(data.courses.single.dayOfWeek, 1);
    });

    test('拖回原位清除例外', () {
      final base = dataWith(const []);
      final moved = base.withWeekMove(
          original: mathCourse, week: 15, dayOfWeek: 6, startPeriod: 3);
      final back = dataWith(moved).withWeekMove(
          original: mathCourse, week: 15, dayOfWeek: 1, startPeriod: 1);
      expect(back, isEmpty);
    });

    test('重同步保留例外，失效例外清理', () {
      const keep = WeekCourseOverride(
          courseId: 'm1', week: 15, dayOfWeek: 6, startPeriod: 3);
      const gone = WeekCourseOverride(
          courseId: 'nope', week: 15, dayOfWeek: 6, startPeriod: 3);
      const noClassWeek = WeekCourseOverride(
          courseId: 'm1', week: 9, dayOfWeek: 6, startPeriod: 3);
      const sameAsOriginal = WeekCourseOverride(
          courseId: 'm1', week: 16, dayOfWeek: 1, startPeriod: 1);
      final pruned = TimetableData.pruneWeekOverrides(
        const [mathCourse],
        const [keep, gone, noClassWeek, sameAsOriginal],
      );
      expect(pruned, [keep]);
    });

    test('非法例外不写入、解析与重同步时丢弃，重复只留一条', () {
      final base = dataWith(const []);
      // 该周没课 / 星期越界 / 节次非法：原样返回，不产生例外。
      expect(
          base.withWeekMove(
              original: mathCourse, week: 9, dayOfWeek: 6, startPeriod: 3),
          isEmpty);
      expect(
          base.withWeekMove(
              original: mathCourse, week: 15, dayOfWeek: 8, startPeriod: 3),
          isEmpty);
      expect(
          base.withWeekMove(
              original: mathCourse, week: 15, dayOfWeek: 6, startPeriod: 0),
          isEmpty);
      // 存储里混入非法/重复例外：解析后只剩合法第一条，
      // 课程不会因 day=8 从该周所有视图消失。
      final dirty = dataWith(const []).toJson()
        ..['weekCourseOverrides'] = [
          {
            'courseId': 'm1',
            'week': 15,
            'dayOfWeek': 8,
            'startPeriod': 3,
          },
          {
            'courseId': 'm1',
            'week': 15,
            'dayOfWeek': 6,
            'startPeriod': 3,
          },
          {
            'courseId': 'm1',
            'week': 15,
            'dayOfWeek': 7,
            'startPeriod': 5,
          },
        ];
      final restored = TimetableData.fromJson(dirty, _sampleConfig());
      expect(restored.weekCourseOverrides.single.dayOfWeek, 6);
      expect(restored.coursesForDate(DateTime(2026, 12, 12)), isNotEmpty);
      final pruned = TimetableData.pruneWeekOverrides(
        const [mathCourse],
        const [
          WeekCourseOverride(
              courseId: 'm1', week: 15, dayOfWeek: 0, startPeriod: 3),
          WeekCourseOverride(
              courseId: 'm1', week: 15, dayOfWeek: 6, startPeriod: 3),
          WeekCourseOverride(
              courseId: 'm1', week: 15, dayOfWeek: 7, startPeriod: 5),
        ],
      );
      expect(pruned.single.dayOfWeek, 6);
    });

    test('序列化往返与旧数据兼容', () {
      final data = dataWith(const [
        WeekCourseOverride(
            courseId: 'm1', week: 15, dayOfWeek: 6, startPeriod: 3),
      ]);
      final restored = TimetableData.fromJson(data.toJson(), _sampleConfig());
      expect(restored.weekCourseOverrides.single.courseId, 'm1');
      expect(restored.weekCourseOverrides.single.dayOfWeek, 6);
      // 旧数据没有 weekCourseOverrides 字段
      final legacy = data.toJson()..remove('weekCourseOverrides');
      expect(
          TimetableData.fromJson(legacy, _sampleConfig()).weekCourseOverrides,
          isEmpty);
    });
  });
}
