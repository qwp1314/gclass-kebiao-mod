import 'package:flutter/material.dart';
import 'models/app_config.dart';
import 'models/course.dart';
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
    if (_data.hasAnyCourses &&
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

    _data = _data.copyWith(
      semesterName: payload.semesterName ?? _data.semesterName,
      semesterStartMonday:
          payload.semesterStartMonday ?? _data.semesterStartMonday,
      totalWeeks: payload.totalWeeks ?? _data.totalWeeks,
      lastSyncedAt: DateTime.now(),
      courses: mergeResult.mergedCourses,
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
