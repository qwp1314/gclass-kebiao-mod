import 'app_config.dart';
import 'course.dart';
import 'exam.dart';

class DayScheduleView {
  final DateTime date;
  final int weekNumber;
  final bool isTomorrowPreview;
  final List<CourseItem> courses;

  const DayScheduleView({
    required this.date,
    required this.weekNumber,
    required this.isTomorrowPreview,
    required this.courses,
  });
}

/// 当周调课例外：拖拽只改某一周的时段，不影响其他周。
/// 以课程 id + 教学周定位；endPeriod 按原课程跨节数推导，不单独存。
class WeekCourseOverride {
  final String courseId;
  final int week;
  final int dayOfWeek; // 1..7
  final int startPeriod;

  const WeekCourseOverride({
    required this.courseId,
    required this.week,
    required this.dayOfWeek,
    required this.startPeriod,
  });

  factory WeekCourseOverride.fromJson(Map<String, dynamic> json) {
    return WeekCourseOverride(
      courseId: json['courseId'] as String? ?? '',
      week: (json['week'] as num?)?.toInt() ?? 0,
      dayOfWeek: (json['dayOfWeek'] as num?)?.toInt() ?? 1,
      startPeriod: (json['startPeriod'] as num?)?.toInt() ?? 1,
    );
  }

  Map<String, dynamic> toJson() => {
        'courseId': courseId,
        'week': week,
        'dayOfWeek': dayOfWeek,
        'startPeriod': startPeriod,
      };
}

/// 学期总周数固定为 20 周（与同步页默认一致，不再跟随教务页面解析出的 30 周）。
const int kSemesterTotalWeeks = 20;

class TimetableData {
  final String semesterName;
  final String semesterStartMonday; // YYYY-MM-DD
  final int totalWeeks;
  final DateTime? lastSyncedAt;
  final List<CourseItem> courses;
  final List<UnslottedCourse> unslottedCourses;
  final List<ExamItem> exams;

  /// Course names marked as 免听 (exempt from attendance). All slots of these
  /// courses stay hidden across future refreshes and receive no reminders.
  final List<String> exemptCourseNames;

  /// 当周调课例外（拖拽改课只影响当周）。旧数据无此字段时默认空。
  final List<WeekCourseOverride> weekCourseOverrides;

  // User preferences
  final String campusId; // 'xinghu' | 'dawang'

  /// 每个校区各自保存的自定义作息（校区 id → 节次列表），换校区不会互相覆盖
  final Map<String, List<BellPeriod>> customBellSchedules;
  final bool reminderEnabled;
  final bool calendarReminderEnabled;
  final int reminderMinutesBefore;
  final bool liveWindowEnabled;
  final int liveWindowLeadMinutes;
  final bool showNonCurrentWeekInGrid;
  final bool hasCompletedOnboarding;

  const TimetableData({
    required this.semesterName,
    required this.semesterStartMonday,
    required this.totalWeeks,
    this.lastSyncedAt,
    required this.courses,
    this.unslottedCourses = const [],
    this.exams = const [],
    this.exemptCourseNames = const [],
    this.weekCourseOverrides = const [],
    this.campusId = AppRemoteConfig.campusXinghu,
    this.customBellSchedules = const {},
    this.reminderEnabled = true,
    this.calendarReminderEnabled = false,
    this.reminderMinutesBefore = 15,
    this.liveWindowEnabled = true,
    this.liveWindowLeadMinutes = 30,
    this.showNonCurrentWeekInGrid = false,
    this.hasCompletedOnboarding = false,
  });

  /// 当前校区的自定义作息
  List<BellPeriod>? get customBellSchedule => customBellSchedules[campusId];

  List<BellPeriod>? customBellScheduleFor(String campus) =>
      customBellSchedules[campus];

  bool get hasCustomBellSchedule {
    final c = customBellSchedules[campusId];
    return c != null && c.isNotEmpty;
  }

  bool get hasAnyCourses => courses.isNotEmpty || unslottedCourses.isNotEmpty;

  /// 未被用户删除的考试（已同步考试删除后留墓碑 isHidden，不展示不提醒）。
  List<ExamItem> get visibleExams => exams.where((e) => !e.isHidden).toList();

  bool isCourseHiddenOrExempt(CourseItem c) =>
      c.isHidden || exemptCourseNames.contains(c.name);

  DateTime get startMondayDate {
    final parts = semesterStartMonday.split('-');
    if (parts.length == 3) {
      final y = int.tryParse(parts[0]) ?? 2026;
      final m = int.tryParse(parts[1]) ?? 8;
      final d = int.tryParse(parts[2]) ?? 31;
      return DateTime(y, m, d);
    }
    return DateTime(2026, 8, 31);
  }

  /// Returns 1-based teaching week for [date]. Can be <= 0 before semester
  /// starts or > totalWeeks after semester ends.
  int weekNumberForDate(DateTime date) {
    final localDate = DateTime(date.year, date.month, date.day);
    final diffDays = localDate.difference(startMondayDate).inDays;
    if (diffDays < 0) {
      return -((-diffDays + 6) ~/ 7);
    }
    return (diffDays ~/ 7) + 1;
  }

  int clampedWeekForDate(DateTime date) {
    final w = weekNumberForDate(date);
    if (w < 1) return 1;
    if (w > totalWeeks) return totalWeeks;
    return w;
  }

  DateTime dateForWeekAndDay(int week, int dayOfWeek) {
    return startMondayDate
        .add(Duration(days: (week - 1) * 7 + (dayOfWeek - 1)));
  }

  WeekCourseOverride? weekOverrideFor(String courseId, int week) {
    for (final o in weekCourseOverrides) {
      if (o.courseId == courseId && o.week == week) return o;
    }
    return null;
  }

  /// 课程在某一周的实际位置：有当周例外且该周本来有课时套用例外，
  /// 其它周原样返回。周视图/今日/小组件/提醒统一走这里。
  CourseItem effectiveCourse(CourseItem c, int week) {
    if (!c.weeks.contains(week)) return c;
    final o = weekOverrideFor(c.id, week);
    if (o == null) return c;
    final span = c.endPeriod - c.startPeriod;
    return c.copyWith(
      dayOfWeek: o.dayOfWeek,
      startPeriod: o.startPeriod,
      endPeriod: o.startPeriod + span,
    );
  }

  /// 某一周全部课程的实际位置（冲突判定按当周实际显示位置算）。
  List<CourseItem> effectiveCoursesForWeek(int week) =>
      courses.map((c) => effectiveCourse(c, week)).toList();

  /// 写入/清除当周例外：拖回原时段清除，其余 upsert 同 courseId+week。
  /// 返回新例外列表（纯函数，便于单测）。
  List<WeekCourseOverride> withWeekMove({
    required CourseItem original,
    required int week,
    required int dayOfWeek,
    required int startPeriod,
  }) {
    // 非法落点不写入：day 超出 1..7 的例外会让该周课程从
    // 今日/小组件/周视图全部消失且拖不回来；该周本来没课
    // 的例外同样无意义（周次编辑后还会"复活"）。
    if (!original.weeks.contains(week) ||
        dayOfWeek < 1 ||
        dayOfWeek > 7 ||
        startPeriod < 1) {
      return weekCourseOverrides;
    }
    final next = weekCourseOverrides
        .where((o) => !(o.courseId == original.id && o.week == week))
        .toList();
    final backToOriginal =
        dayOfWeek == original.dayOfWeek && startPeriod == original.startPeriod;
    if (!backToOriginal) {
      next.add(WeekCourseOverride(
        courseId: original.id,
        week: week,
        dayOfWeek: dayOfWeek,
        startPeriod: startPeriod,
      ));
    }
    return next;
  }

  /// 重同步后清理失效例外：课程已不存在、该周本来没课、
  /// 或例外位置与新原时段相同（等于没调）时丢弃，其余保留。
  static List<WeekCourseOverride> pruneWeekOverrides(
    List<CourseItem> courses,
    List<WeekCourseOverride> overrides,
  ) {
    final byId = {for (final c in courses) c.id: c};
    final seen = <String>{};
    return overrides.where((o) {
      final c = byId[o.courseId];
      if (c == null || !c.weeks.contains(o.week)) return false;
      if (o.dayOfWeek < 1 || o.dayOfWeek > 7 || o.startPeriod < 1) {
        return false;
      }
      // 同 courseId+week 重复例外只留第一条（与当前显示一致）。
      if (!seen.add('${o.courseId}@${o.week}')) return false;
      return !(o.dayOfWeek == c.dayOfWeek && o.startPeriod == c.startPeriod);
    }).toList();
  }

  List<CourseItem> coursesForDate(DateTime date) {
    final week = weekNumberForDate(date);
    if (week < 1 || week > totalWeeks) return const [];
    final dow = date.weekday; // 1=Mon..7=Sun
    final list = courses
        .map((c) => effectiveCourse(c, week))
        .where((c) =>
            !isCourseHiddenOrExempt(c) &&
            c.dayOfWeek == dow &&
            c.weeks.contains(week))
        .toList()
      ..sort((a, b) {
        final p = a.startPeriod.compareTo(b.startPeriod);
        if (p != 0) return p;
        // Put non-retake courses ahead of retake courses on overlap
        if (a.isRetake != b.isRetake) return a.isRetake ? 1 : -1;
        return a.name.compareTo(b.name);
      });
    return list;
  }

  /// Resolves what the default Today screen should highlight:
  /// - If today still has ongoing or upcoming classes -> show Today.
  /// - If today has no classes OR all today's classes have ended -> auto preview Tomorrow!
  DayScheduleView resolvePrimaryDay(DateTime now, AppRemoteConfig config) {
    final today = DateTime(now.year, now.month, now.day);
    final todayCourses = coursesForDate(today);
    final nowMinutes = now.hour * 60 + now.minute;

    final hasRemainingToday = todayCourses.any((c) {
      final endMin = config.periodOf(c.endPeriod)?.endMinutes ?? 1320;
      return nowMinutes < endMin;
    });

    if (hasRemainingToday) {
      return DayScheduleView(
        date: today,
        weekNumber: weekNumberForDate(today),
        isTomorrowPreview: false,
        courses: todayCourses,
      );
    }

    final tomorrow = today.add(const Duration(days: 1));
    final tomorrowCourses = coursesForDate(tomorrow);
    if (tomorrowCourses.isNotEmpty) {
      return DayScheduleView(
        date: tomorrow,
        weekNumber: weekNumberForDate(tomorrow),
        isTomorrowPreview: true,
        courses: tomorrowCourses,
      );
    }

    return DayScheduleView(
      date: today,
      weekNumber: weekNumberForDate(today),
      isTomorrowPreview: false,
      courses: todayCourses,
    );
  }

  TimetableData copyWith({
    String? semesterName,
    String? semesterStartMonday,
    int? totalWeeks,
    DateTime? lastSyncedAt,
    List<CourseItem>? courses,
    List<UnslottedCourse>? unslottedCourses,
    List<ExamItem>? exams,
    List<String>? exemptCourseNames,
    List<WeekCourseOverride>? weekCourseOverrides,
    String? campusId,
    Map<String, List<BellPeriod>>? customBellSchedules,
    bool clearCustomBellSchedule = false,
    bool? reminderEnabled,
    bool? calendarReminderEnabled,
    int? reminderMinutesBefore,
    bool? liveWindowEnabled,
    int? liveWindowLeadMinutes,
    bool? showNonCurrentWeekInGrid,
    bool? hasCompletedOnboarding,
  }) {
    final nextCampus = campusId ?? this.campusId;
    var nextSchedules = customBellSchedules ?? this.customBellSchedules;
    if (clearCustomBellSchedule) {
      nextSchedules = Map<String, List<BellPeriod>>.of(this.customBellSchedules)
        ..remove(nextCampus);
    }
    return TimetableData(
      semesterName: semesterName ?? this.semesterName,
      semesterStartMonday: semesterStartMonday ?? this.semesterStartMonday,
      totalWeeks: totalWeeks ?? this.totalWeeks,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      courses: courses ?? this.courses,
      unslottedCourses: unslottedCourses ?? this.unslottedCourses,
      exams: exams ?? this.exams,
      exemptCourseNames: exemptCourseNames ?? this.exemptCourseNames,
      weekCourseOverrides: weekCourseOverrides ?? this.weekCourseOverrides,
      campusId: nextCampus,
      customBellSchedules: nextSchedules,
      reminderEnabled: reminderEnabled ?? this.reminderEnabled,
      calendarReminderEnabled:
          calendarReminderEnabled ?? this.calendarReminderEnabled,
      reminderMinutesBefore:
          reminderMinutesBefore ?? this.reminderMinutesBefore,
      liveWindowEnabled: liveWindowEnabled ?? this.liveWindowEnabled,
      liveWindowLeadMinutes:
          liveWindowLeadMinutes ?? this.liveWindowLeadMinutes,
      showNonCurrentWeekInGrid:
          showNonCurrentWeekInGrid ?? this.showNonCurrentWeekInGrid,
      hasCompletedOnboarding:
          hasCompletedOnboarding ?? this.hasCompletedOnboarding,
    );
  }

  factory TimetableData.empty(AppRemoteConfig config) {
    return TimetableData(
      semesterName: config.semesterFallback.name,
      semesterStartMonday: config.semesterFallback.startMonday,
      totalWeeks: config.semesterFallback.totalWeeks,
      courses: const [],
      unslottedCourses: const [],
      exemptCourseNames: const [],
    );
  }

  factory TimetableData.fromJson(
    Map<String, dynamic> json,
    AppRemoteConfig fallbackConfig,
  ) {
    final parsedCourses = ((json['courses'] as List<dynamic>?) ?? const [])
        .map((e) => CourseItem.fromJson(e as Map<String, dynamic>))
        .toList();
    final parsedUnslotted =
        ((json['unslottedCourses'] as List<dynamic>?) ?? const [])
            .map((e) => UnslottedCourse.fromJson(e as Map<String, dynamic>))
            .toList();
    final parsedExams = ((json['exams'] as List<dynamic>?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(ExamItem.fromJson)
        .where((e) => e.subject.isNotEmpty && e.dateOnly != null)
        .toList();
    final campusId =
        json['campusId'] as String? ?? AppRemoteConfig.campusXinghu;
    final schedules = _parseCustomSchedules(json, campusId);
    return TimetableData(
      semesterName: json['semesterName'] as String? ??
          fallbackConfig.semesterFallback.name,
      semesterStartMonday: json['semesterStartMonday'] as String? ??
          fallbackConfig.semesterFallback.startMonday,
      totalWeeks: ((json['totalWeeks'] as num?)?.toInt() ??
              fallbackConfig.semesterFallback.totalWeeks)
          .clamp(1, 30),
      lastSyncedAt: json['lastSyncedAt'] != null
          ? DateTime.tryParse(json['lastSyncedAt'] as String)
          : null,
      courses: parsedCourses,
      unslottedCourses: parsedUnslotted,
      exams: parsedExams,
      exemptCourseNames:
          ((json['exemptCourseNames'] as List<dynamic>?) ?? const [])
              .map((e) => e.toString())
              .toList(),
      // 旧数据没有这个字段，默认空，不影响兼容。
      weekCourseOverrides: _parseWeekOverrides(json['weekCourseOverrides']),
      campusId: campusId,
      customBellSchedules: schedules,
      reminderEnabled: json['reminderEnabled'] as bool? ?? true,
      calendarReminderEnabled:
          json['calendarReminderEnabled'] as bool? ?? false,
      reminderMinutesBefore:
          (json['reminderMinutesBefore'] as num?)?.toInt() ?? 15,
      liveWindowEnabled: json['liveWindowEnabled'] as bool? ?? true,
      liveWindowLeadMinutes:
          ((json['liveWindowLeadMinutes'] as num?)?.toInt() ?? 30).clamp(5, 120),
      showNonCurrentWeekInGrid:
          json['showNonCurrentWeekInGrid'] as bool? ?? false,
      hasCompletedOnboarding: json['hasCompletedOnboarding'] as bool? ??
          (parsedCourses.isNotEmpty || parsedUnslotted.isNotEmpty),
    );
  }

  /// 解析当周例外：非法星期/节次直接丢弃（否则该周课程会从
  /// 所有视图消失且拖不回来），同 courseId+week 只留第一条。
  static List<WeekCourseOverride> _parseWeekOverrides(dynamic raw) {
    final seen = <String>{};
    return ((raw as List<dynamic>?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(WeekCourseOverride.fromJson)
        .where((o) =>
            o.courseId.isNotEmpty &&
            o.week >= 1 &&
            o.dayOfWeek >= 1 &&
            o.dayOfWeek <= 7 &&
            o.startPeriod >= 1 &&
            seen.add('${o.courseId}@${o.week}'))
        .toList();
  }

  /// 兼容旧数据：老的全局 `customBellSchedule` 归到当时所在校区
  static Map<String, List<BellPeriod>> _parseCustomSchedules(
    Map<String, dynamic> json,
    String campusId,
  ) {
    final result = <String, List<BellPeriod>>{};
    final rawMap = json['customBellSchedules'];
    if (rawMap is Map) {
      for (final entry in rawMap.entries) {
        final key = entry.key.toString();
        final raw = entry.value;
        if (raw is! List) continue;
        final parsed = raw
            .whereType<Map<String, dynamic>>()
            .map(BellPeriod.fromJson)
            .toList();
        if (parsed.isNotEmpty) result[key] = parsed;
      }
    }
    final legacy = json['customBellSchedule'];
    if (legacy is List && result.isEmpty) {
      final parsed = legacy
          .whereType<Map<String, dynamic>>()
          .map(BellPeriod.fromJson)
          .toList();
      if (parsed.isNotEmpty) result[campusId] = parsed;
    }
    return result;
  }

  Map<String, dynamic> toJson() => {
        'semesterName': semesterName,
        'semesterStartMonday': semesterStartMonday,
        'totalWeeks': totalWeeks,
        'lastSyncedAt': lastSyncedAt?.toIso8601String(),
        'courses': courses.map((e) => e.toJson()).toList(),
        'unslottedCourses': unslottedCourses.map((e) => e.toJson()).toList(),
        'exams': exams.map((e) => e.toJson()).toList(),
        'exemptCourseNames': exemptCourseNames,
        if (weekCourseOverrides.isNotEmpty)
          'weekCourseOverrides':
              weekCourseOverrides.map((e) => e.toJson()).toList(),
        'campusId': campusId,
        if (customBellSchedules.isNotEmpty)
          'customBellSchedules': customBellSchedules.map(
            (k, v) => MapEntry(k, v.map((e) => e.toJson()).toList()),
          ),
        'reminderEnabled': reminderEnabled,
        'calendarReminderEnabled': calendarReminderEnabled,
        'reminderMinutesBefore': reminderMinutesBefore,
        'liveWindowEnabled': liveWindowEnabled,
        'liveWindowLeadMinutes': liveWindowLeadMinutes,
        'showNonCurrentWeekInGrid': showNonCurrentWeekInGrid,
        'hasCompletedOnboarding': hasCompletedOnboarding,
      };
}
