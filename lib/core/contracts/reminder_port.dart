import '../../models/app_config.dart';
import '../../models/timetable_state.dart';
import '../types/platform_results.dart';

/// 课前提醒与系统日历托管的统一契约。
abstract interface class ReminderPort {
  Future<void> init();

  Future<bool> requestPermission();

  Future<int> rescheduleAll(TimetableData data, AppRemoteConfig config);

  Future<TestReminderResult> scheduleTestNotification();

  Future<CalendarTestResult> scheduleCalendarTest();

  Future<CalendarSyncResult> syncSystemCalendar(
    TimetableData data,
    AppRemoteConfig config, {
    bool requestPerm = false,
  });

  Future<void> clearSystemCalendar();
}
