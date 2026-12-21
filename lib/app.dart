import 'package:flutter/material.dart';
import 'models/app_config.dart';
import 'models/course.dart';
import 'models/exam.dart';
import 'models/timetable_state.dart';
import 'services/config_service.dart';
import 'services/merge_service.dart';
import 'services/native_bridge.dart';
import 'services/notification_service.dart';
import 'services/storage_service.dart';
import 'services/widget_service.dart';
import 'ui/screens/home_shell.dart';
import 'ui/screens/webview_sync_screen.dart';
import 'ui/theme/app_theme.dart';

class AppController extends ChangeNotifier {
  final ConfigService _configService = ConfigService();
  final StorageService _storageService = StorageService();
  final WidgetService _widgetService = WidgetService();
  final NotificationService _notificationService = NotificationService();

  bool _isReady = false;
  late AppRemoteConfig _config;
  late TimetableData _data;

  bool get isReady => _isReady;
  AppRemoteConfig get config => _isReady
      ? _config.withEffectiveBellSchedule(
          campusId: _data.campusId,
          customBellSchedule: _data.customBellSchedule,
        )
      : _config;
  TimetableData get data => _data;

  Future<void> initialize() async {
    _config = await _configService.loadInitialConfig();
    final loaded = await _storageService.loadTimetable(_config);
    // Ensure existing cached courses also have collision-free distinct colors by name
    _data = loaded.copyWith(
      courses: MergeService.assignDistinctColorsByName(loaded.courses),
    );
    _isReady = true;
    notifyListeners();

    // Non-blocking startup tasks: init widgets/notifications + silent remote config check
    await _widgetService.init();
    await _notificationService.init();
    await _widgetService.syncWidgets(_data, config);
    if ((_data.hasAnyCourses || _data.visibleExams.isNotEmpty) &&
        (_data.reminderEnabled || _data.calendarReminderEnabled)) {
      await _notificationService.rescheduleAll(_data, config);
    }

    // Refresh remote config in background (never blocks cold start)
    final updatedConfig = await _configService.refreshRemoteConfig();
    if (updatedConfig != null) {
      _config = updatedConfig;
      notifyListeners();
      await _widgetService.syncWidgets(_data, config);
    }
  }

  Future<String> getParserScript() => _configService.loadParserScript();

  Future<bool> refreshRemoteConfig() async {
    final updated = await _configService.refreshRemoteConfig();
    if (updated == null) return false;
    _config = updated;
    notifyListeners();
    await _syncSideEffects();
    return true;
  }

  /// 从教务考试/课程地点中的“大旺校区 / 星湖校区”识别所在校区，
  /// 从而自动套用对应校区的官方作息时间表（同步时读取作息表）。
  String? _detectCampusFromPayload(SyncPayload payload) {
    var sawDawang = false;
    var sawXinghu = false;
    void scan(String loc) {
      if (loc.contains('大旺校区')) sawDawang = true;
      if (loc.contains('星湖校区')) sawXinghu = true;
    }
    for (final e in payload.exams) {
      scan(e.location);
    }
    for (final c in payload.courses) {
      scan(c.location);
    }
    if (sawDawang && !sawXinghu) return AppRemoteConfig.campusDawang;
    if (sawXinghu && !sawDawang) return AppRemoteConfig.campusXinghu;
    return null;
  }

  Future<SmartMergeResult> applySyncPayload(SyncPayload payload) async {
    final mergeResult = MergeService.smartMerge(
      existing: _data.courses,
      incomingSynced: payload.courses,
      exemptCourseNames: _data.exemptCourseNames,
    );

    // Collect any newly auto-exempted courses from the school system
    final nextExempt = {..._data.exemptCourseNames};
    for (final c in payload.courses) {
      if (c.isHidden) {
        nextExempt.add(c.name);
      }
    }

    final nextExams = _mergeSyncedExams(payload, mergeResult.mergedCourses);
    final autoCampusId = _detectCampusFromPayload(payload);
    _data = _data.copyWith(
      semesterName: payload.semesterName ?? _data.semesterName,
      semesterStartMonday:
          payload.semesterStartMonday ?? _data.semesterStartMonday,
      totalWeeks: payload.totalWeeks ?? _data.totalWeeks,
      campusId: autoCampusId ?? _data.campusId,
      lastSyncedAt: DateTime.now(),
      courses: mergeResult.mergedCourses,
      exams: nextExams,
      // 当周调课例外随重同步保留；课程消失/该周没课/与新原时段相同的清理。
      weekCourseOverrides: TimetableData.pruneWeekOverrides(
        mergeResult.mergedCourses,
        _data.weekCourseOverrides,
      ),
      unslottedCourses: payload.unslottedCourses,
      exemptCourseNames: nextExempt.toList()..sort(),
      hasCompletedOnboarding: true,
    );

    await _storageService.saveTimetable(_data);
    notifyListeners();

    if (_data.reminderEnabled) {
      await _notificationService.requestPermission();
    }
    await _syncSideEffects();
    return mergeResult;
  }

  int? _courseColorForSubject(String subject, List<CourseItem> courses) {
    final norm = ExamItem.normalizeName(subject);
    if (norm.isEmpty) return null;
    for (final c in courses) {
      if (ExamItem.normalizeName(c.name) == norm) return c.colorIndex;
    }
    return null;
  }

  /// 考试颜色跟课表同一套逻辑：同科目直接沿用课表颜色；否则在 10 套里
  /// 依次取第一个未被其它考试占用的色号，保证不同考试颜色尽量不撞。
  int resolveExamColorIndex(String subject, {int? preferred, String? ignoreId}) {
    final matched = _courseColorForSubject(subject, _data.courses);
    if (matched != null) return matched;
    final used = <int>{
      for (final e in _data.visibleExams)
        if (e.id != ignoreId) e.colorIndex,
    };
    if (preferred != null && !used.contains(preferred)) return preferred;
    for (var i = 0; i < CoursePalette.presets.length; i++) {
      if (!used.contains(i)) return i;
    }
    return CourseItem.defaultColorIndexForName(subject);
  }

  List<ExamItem> _mergeSyncedExams(
    SyncPayload payload,
    List<CourseItem> mergedCourses,
  ) {
    final prevSynced = <String, ExamItem>{
      for (final e in _data.exams)
        if (e.source == ExamSource.synced) e.id: e,
    };
    final manual = _data.exams
        .where((e) => e.source == ExamSource.manual)
        .map((e) {
          if (e.colorPinned) return e;
          final matched = _courseColorForSubject(e.subject, mergedCourses);
          return matched != null ? e.copyWith(colorIndex: matched) : e;
        })
        .toList();
    if (!payload.examsFound) {
      // 本次没识别到教务考试页时保留上次同步到的考试，避免一次失败同步清空。
      return [...manual, ...prevSynced.values];
    }
    final used = <int>{for (final e in manual) e.colorIndex};
    final incoming = <ExamItem>[];
    final seenIds = <String>{};
    for (final raw in payload.exams) {
      if (raw.subject.trim().isEmpty || raw.dateOnly == null) continue;
      // 同一场考试出现在多个轮次时解析器按轮次去重、id 却相同，这里再去重，
      // 避免列表里出现两条同 id（编辑/删除按 id 定位会串）。
      if (!seenIds.add(raw.id)) continue;
      final prev = prevSynced[raw.id];
      // 用户编辑过或删除（墓碑）过的同步考试保留用户版本，不被教务数据覆盖/复活。
      if (prev != null && (prev.isEditedByUser || prev.isHidden)) {
        used.add(prev.colorIndex);
        incoming.add(prev);
        continue;
      }
      int? color;
      if (prev != null && prev.colorPinned) {
        color = prev.colorIndex.abs() % CoursePalette.presets.length;
      } else {
        color = _courseColorForSubject(raw.subject, mergedCourses);
      }
      if (color == null) {
        final oldColor = prev?.colorIndex;
        if (oldColor != null && !used.contains(oldColor)) {
          color = oldColor;
        } else {
          for (var i = 0; i < CoursePalette.presets.length; i++) {
            if (!used.contains(i)) {
              color = i;
              break;
            }
          }
          color ??= raw.colorIndex;
        }
      }
      used.add(color);
      incoming.add(raw.copyWith(
        colorIndex: color,
        colorPinned: prev?.colorPinned ?? false,
        source: ExamSource.synced,
      ));
    }
    return [...manual, ...incoming];
  }

  Future<void> upsertExam(ExamItem exam) async {
    final list = [..._data.exams];
    final idx = list.indexWhere((e) => e.id == exam.id);
    final color = exam.colorPinned
        ? exam.colorIndex.abs() % CoursePalette.presets.length
        : resolveExamColorIndex(
            exam.subject,
            // 新建也传表单里预览的色号，避免保存后颜色与表单不一致
            //（同名课程色仍优先，与同步逻辑一致）。
            preferred: exam.colorIndex,
            ignoreId: exam.id,
          );
    final next = exam.copyWith(colorIndex: color);
    if (idx >= 0) {
      list[idx] = next;
    } else {
      list.add(next);
    }
    _data = _data.copyWith(exams: list);
    await _storageService.saveTimetable(_data);
    notifyListeners();
    await _syncSideEffects();
  }

  Future<void> deleteExam(String examId) async {
    // 已同步考试删除后留墓碑（isHidden），否则下次同步会原样复活；
    // 手动考试直接删掉。
    final next = <ExamItem>[];
    for (final e in _data.exams) {
      if (e.id != examId) {
        next.add(e);
      } else if (e.source == ExamSource.synced) {
        next.add(e.copyWith(isHidden: true));
      }
    }
    _data = _data.copyWith(exams: next);
    await _storageService.saveTimetable(_data);
    notifyListeners();
    await _syncSideEffects();
  }

  Future<void> upsertCourse(CourseItem course) async {
    final list = [..._data.courses];
    final idx = list.indexWhere((c) => c.id == course.id);
    if (idx >= 0) {
      list[idx] = course;
    } else {
      list.add(course);
    }
    // Keep same course name synchronized to the same color across the week
    final syncedColors = list.map((c) {
      if (c.name.trim() == course.name.trim() && c.id != course.id) {
        return c.copyWith(colorIndex: course.colorIndex);
      }
      return c;
    }).toList();
    // 全局编辑改了时段或周次：该课的当周例外以旧时段/旧周次为
    // 基准，清掉免得错位或删周再加回来时旧调课"复活"。
    final prev = idx >= 0 ? _data.courses[idx] : null;
    final slotChanged = prev != null &&
        (prev.dayOfWeek != course.dayOfWeek ||
            prev.startPeriod != course.startPeriod ||
            prev.endPeriod != course.endPeriod ||
            prev.weeks.length != course.weeks.length ||
            !prev.weeks.toSet().containsAll(course.weeks));
    _data = _data.copyWith(
      courses: syncedColors,
      weekCourseOverrides: slotChanged
          ? _data.weekCourseOverrides
              .where((o) => o.courseId != course.id)
              .toList()
          : _data.weekCourseOverrides,
    );
    await _storageService.saveTimetable(_data);
    notifyListeners();
    await _syncSideEffects();
  }

  /// 拖拽调课只改当周：写入当周例外，不动课程本身，其它周原样。
  /// 拖回原时段清除例外。返回是否仍有例外（供提示文案区分）。
  Future<bool> moveCourseInWeek({
    required String courseId,
    required int week,
    required int dayOfWeek,
    required int startPeriod,
  }) async {
    final original = _data.courses.where((c) => c.id == courseId).firstOrNull;
    if (original == null) return false;
    final next = _data.withWeekMove(
      original: original,
      week: week,
      dayOfWeek: dayOfWeek,
      startPeriod: startPeriod,
    );
    // 先落盘再改内存：保存失败时内存与界面保持原时段，
    // 不会出现"提示失败、下次刷新却已移动"的半成品状态。
    final nextData = _data.copyWith(weekCourseOverrides: next);
    // setString 失败返回 false 不抛错：不查返回值会误报保存成功，
    // 界面显示已移动、重启后却恢复原时段。
    final persisted = await _storageService.saveTimetable(nextData);
    if (!persisted) {
      throw StateError('课表落盘失败');
    }
    _data = nextData;
    notifyListeners();
    // 小组件/提醒同步失败不算保存失败：课表已落盘并显示，
    // 不能让上层误报"保存失败已恢复"。
    try {
      await _syncSideEffects();
    } catch (_) {}
    return next.any((o) => o.courseId == courseId && o.week == week);
  }

  Future<void> hideOrDeleteCourse(CourseItem course) async {
    final list = [..._data.courses];
    if (course.source == CourseSource.manual) {
      list.removeWhere((c) => c.id == course.id);
    } else {
      final idx = list.indexWhere((c) => c.id == course.id);
      if (idx >= 0) {
        list[idx] = list[idx].copyWith(isHidden: true);
      }
    }
    _data = _data.copyWith(
      courses: list,
      weekCourseOverrides: course.source == CourseSource.manual
          ? _data.weekCourseOverrides
              .where((o) => o.courseId != course.id)
              .toList()
          : _data.weekCourseOverrides,
    );
    await _storageService.saveTimetable(_data);
    notifyListeners();
    await _syncSideEffects();
  }

  Future<void> exemptCourseByName(String courseName) async {
    final next = {..._data.exemptCourseNames, courseName}.toList()..sort();
    _data = _data.copyWith(exemptCourseNames: next);
    await _storageService.saveTimetable(_data);
    notifyListeners();
    await _syncSideEffects();
  }

  Future<void> unexemptCourseByName(String courseName) async {
    final next = _data.exemptCourseNames.where((n) => n != courseName).toList();
    final updatedCourses = _data.courses
        .map((c) => c.name == courseName ? c.copyWith(isHidden: false) : c)
        .toList();
    _data = _data.copyWith(
      exemptCourseNames: next,
      courses: updatedCourses,
    );
    await _storageService.saveTimetable(_data);
    notifyListeners();
    await _syncSideEffects();
  }

  Future<void> restoreHiddenCourses() async {
    final list = _data.courses
        .map((c) => c.isHidden ? c.copyWith(isHidden: false) : c)
        .toList();
    _data = _data.copyWith(courses: list);
    await _storageService.saveTimetable(_data);
    notifyListeners();
    await _syncSideEffects();
  }

  Future<void> completeOnboarding({
    required String campusId,
    required bool reminderEnabled,
    required int reminderMinutesBefore,
  }) async {
    if (reminderEnabled) {
      await _notificationService.requestPermission();
    }
    _data = _data.copyWith(
      hasCompletedOnboarding: true,
      campusId: campusId,
      reminderEnabled: reminderEnabled,
      reminderMinutesBefore: reminderMinutesBefore,
    );
    await _storageService.saveTimetable(_data);
    notifyListeners();
    if (_data.hasAnyCourses) {
      await _syncSideEffects();
    }
  }

  Future<TestReminderResult> sendTestNotification() =>
      _notificationService.scheduleTestNotification();

  Future<CalendarTestResult> sendCalendarTestNotification() =>
      _notificationService.scheduleCalendarTest();

  Future<CalendarSyncResult> toggleCalendarReminder(bool enabled) async {
    if (enabled) {
      final result = await _notificationService.syncSystemCalendar(
        _data,
        config,
        requestPerm: true,
      );
      if (result.isOk) {
        _data = _data.copyWith(calendarReminderEnabled: true);
        await _storageService.saveTimetable(_data);
        notifyListeners();
      }
      return result;
    } else {
      await _notificationService.clearSystemCalendar();
      _data = _data.copyWith(calendarReminderEnabled: false);
      await _storageService.saveTimetable(_data);
      notifyListeners();
      return const CalendarSyncResult(status: 'OK', syncedCount: 0);
    }
  }

  Future<CalendarSyncResult> syncCalendarNow() =>
      _notificationService.syncSystemCalendar(
        _data,
        config,
        requestPerm: true,
      );

  Future<void> updateReminderSettings({
    bool? enabled,
    int? minutesBefore,
  }) async {
    if (enabled == true) {
      await _notificationService.requestPermission();
    }
    _data = _data.copyWith(
      reminderEnabled: enabled ?? _data.reminderEnabled,
      reminderMinutesBefore: minutesBefore ?? _data.reminderMinutesBefore,
    );
    await _storageService.saveTimetable(_data);
    notifyListeners();
    await _notificationService.rescheduleAll(_data, config);
  }

  Future<void> setCampus(String campusId) async {
    if (_data.campusId == campusId) return;
    // 自定义作息按校区各存一份，换校区只切换当前生效的那份，不丢弃
    _data = _data.copyWith(campusId: campusId);
    await _storageService.saveTimetable(_data);
    notifyListeners();
    await _syncSideEffects();
  }

  Future<void> setCustomBellSchedule(List<BellPeriod>? customSchedule) async {
    final next = Map<String, List<BellPeriod>>.of(_data.customBellSchedules);
    if (customSchedule == null || customSchedule.isEmpty) {
      next.remove(_data.campusId);
    } else {
      next[_data.campusId] = customSchedule;
    }
    _data = _data.copyWith(customBellSchedules: next);
    await _storageService.saveTimetable(_data);
    notifyListeners();
    await _syncSideEffects();
  }

  Future<void> setShowNonCurrentWeek(bool value) async {
    _data = _data.copyWith(showNonCurrentWeekInGrid: value);
    await _storageService.saveTimetable(_data);
    notifyListeners();
  }

  Future<void> setSemesterStartMonday(String startMonday) async {
    _data = _data.copyWith(semesterStartMonday: startMonday);
    await _storageService.saveTimetable(_data);
    notifyListeners();
    await _syncSideEffects();
  }

  Future<void> clearAllData() async {
    await _storageService.clearTimetable();
    _data = TimetableData.empty(_config);
    notifyListeners();
    await _syncSideEffects();
  }

  Future<void> _syncSideEffects() async {
    final activeConfig = config;
    await _widgetService.syncWidgets(_data, activeConfig);
    await _notificationService.rescheduleAll(_data, activeConfig);
  }
}

class GdbtuKebiaoApp extends StatefulWidget {
  const GdbtuKebiaoApp({super.key});

  @override
  State<GdbtuKebiaoApp> createState() => _GdbtuKebiaoAppState();
}

class _GdbtuKebiaoAppState extends State<GdbtuKebiaoApp> {
  final AppController _controller = AppController();

  @override
  void initState() {
    super.initState();
    _controller.initialize();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'GClass',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.system,
      home: HomeShell(controller: _controller),
    );
  }
}
