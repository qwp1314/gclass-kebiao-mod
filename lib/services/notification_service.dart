import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import '../models/app_config.dart';
import '../models/timetable_state.dart';
import 'native_bridge.dart';

class TestReminderResult {
  final bool ok;
  final String mode; // ALARM_CLOCK, EXACT, INEXACT, IMMEDIATE, UNSUPPORTED, FAILED
  final String message;

  const TestReminderResult({
    required this.ok,
    required this.mode,
    required this.message,
  });
}

class NotificationService {
  /// Matches NativeAlarmHelper.CHANNEL_ID in Kotlin (v3 fresh high-priority channel).
  static const String channelId = 'gclass_class_reminder_v3';
  static const String _channelName = '课前上课提醒';
  static const String _channelDesc = '开课前横幅弹窗、响铃并震动提醒教室与节次';
  static const int _maxPendingNotifications = 56; // Safely below iOS 64 limit
  static const int _calendarSyncDays = 21;

  static final Int64List _vibrationPattern =
      Int64List.fromList([0, 220, 120, 220]);

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  NotificationDetails _buildDetails() {
    return NotificationDetails(
      android: AndroidNotificationDetails(
        channelId,
        _channelName,
        channelDescription: _channelDesc,
        importance: Importance.max,
        priority: Priority.max,
        playSound: true,
        enableVibration: true,
        vibrationPattern: _vibrationPattern,
        visibility: NotificationVisibility.public,
        category: AndroidNotificationCategory.reminder,
        ticker: 'GClass提醒',
      ),
      iOS: const DarwinNotificationDetails(
        presentAlert: true,
        presentBanner: true,
        presentSound: true,
      ),
    );
  }

  Future<void> init() async {
    if (kIsWeb || _initialized) return;
    try {
      tz.initializeTimeZones();
      tz.setLocalLocation(tz.getLocation('Asia/Shanghai'));

      const androidInit =
          AndroidInitializationSettings('ic_stat_notification');
      const darwinInit = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );
      const settings = InitializationSettings(
        android: androidInit,
        iOS: darwinInit,
      );
      await _plugin.initialize(settings);
      _initialized = true;
    } catch (_) {
      // Safe fallback in test environments
    }
  }

  Future<bool> requestPermission() async {
    if (kIsWeb) return false;
    await init();
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (android != null) {
        final granted = await android.requestNotificationsPermission();
        return granted ?? true;
      }
      final ios = _plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();
      if (ios != null) {
        final granted = await ios.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        );
        return granted ?? false;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Schedules a 5-second test notification using our native Kotlin AlarmManager
  /// (with real Activity showIntent + WakeLock + gentle vibration fallback).
  Future<TestReminderResult> scheduleTestNotification() async {
    if (kIsWeb) {
      return const TestReminderResult(
        ok: false,
        mode: 'UNSUPPORTED',
        message: '网页预览模式不支持系统通知，请在手机端测试',
      );
    }
    await init();
    await requestPermission();

    if (_isAndroid) {
      final triggerAt =
          DateTime.now().add(const Duration(seconds: 5)).millisecondsSinceEpoch;
      final mode = await NativeBridge.scheduleNativeAlarm(
        id: 9999,
        title: 'GClass · 提醒测试成功',
        body: '原生系统闹钟已唤醒，切回桌面也能准点提醒',
        triggerAtMillis: triggerAt,
        persist: false,
      );
      if (mode == 'ALARM_CLOCK' || mode == 'EXACT') {
        return const TestReminderResult(
          ok: true,
          mode: 'ALARM_CLOCK',
          message: '已预约 5 秒后通过系统闹钟弹出提醒，请立刻切回桌面或锁屏测试',
        );
      }
      if (mode == 'INEXACT') {
        return const TestReminderResult(
          ok: true,
          mode: 'INEXACT',
          message: '未授予「精准定时闹钟」，系统可能会把 5 秒测试推迟；建议点上方开启精准闹钟，或直接使用「系统日历提醒」',
        );
      }
      final shown = await NativeBridge.showNativeNotificationNow(
        id: 9999,
        title: 'GClass · 提醒测试成功',
        body: '通知通道正常；建议开启系统日历提醒以获得免杀后台横幅与铃声',
      );
      return TestReminderResult(
        ok: shown,
        mode: shown ? 'IMMEDIATE' : 'FAILED',
        message: shown ? '已直接发送测试通知' : '测试通知发送失败，请检查系统通知权限',
      );
    }

    // iOS / non-Android path
    if (!_initialized) {
      return const TestReminderResult(
        ok: false,
        mode: 'FAILED',
        message: '本地通知尚未初始化',
      );
    }
    try {
      final fireAt = tz.TZDateTime.now(tz.local).add(const Duration(seconds: 5));
      await _plugin.zonedSchedule(
        9999,
        'GClass · 提醒测试成功',
        '课前本地提醒已就绪',
        fireAt,
        _buildDetails(),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
      );
      return const TestReminderResult(
        ok: true,
        mode: 'EXACT',
        message: '已预约 5 秒后弹出测试提醒，你可以立刻切回桌面测试',
      );
    } catch (_) {
      return const TestReminderResult(
        ok: false,
        mode: 'FAILED',
        message: '测试提醒预约失败',
      );
    }
  }

  /// Builds the next [_calendarSyncDays] days of class events for System Calendar sync.
  List<Map<String, dynamic>> _buildCalendarEvents(
    TimetableData data,
    AppRemoteConfig config,
  ) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final leadMinutes = data.reminderMinutesBefore.clamp(5, 60);
    final events = <Map<String, dynamic>>[];

    for (var dayOffset = 0; dayOffset < _calendarSyncDays; dayOffset++) {
      final date = today.add(Duration(days: dayOffset));
      final dayCourses = data.coursesForDate(date);
      for (final course in dayCourses) {
        final startBell = config.periodOf(course.startPeriod);
        final endBell = config.periodOf(course.endPeriod) ?? startBell;
        if (startBell == null || endBell == null) continue;

        final sp = startBell.start.split(':');
        final ep = endBell.end.split(':');
        final startDt = DateTime(
          date.year,
          date.month,
          date.day,
          int.tryParse(sp[0]) ?? 8,
          int.tryParse(sp[1]) ?? 0,
        );
        final endDt = DateTime(
          date.year,
          date.month,
          date.day,
          int.tryParse(ep[0]) ?? 9,
          int.tryParse(ep[1]) ?? 40,
        );
        if (!endDt.isAfter(now)) continue;

        final room = course.location.isEmpty ? '教室待定' : course.location;
        final periodLabel = course.startPeriod == course.endPeriod
            ? '第${course.startPeriod}节'
            : '${course.startPeriod}-${course.endPeriod}节';
        final teacherPart =
            course.teacher.isNotEmpty ? ' · ${course.teacher}' : '';

        events.add({
          'title': '上课：${course.name}',
          'location': room,
          'description': '$periodLabel（${startBell.start}-${endBell.end}）$teacherPart',
          'startMillis': startDt.millisecondsSinceEpoch,
          'endMillis': endDt.millisecondsSinceEpoch,
          'reminderMinutes': leadMinutes,
        });
      }
    }

    // 考试：全部未来的考试都写入系统日历（不受 21 天窗口限制），提前 1 小时提醒。
    final exams = [...data.visibleExams]..sort((a, b) {
        final byDate = a.date.compareTo(b.date);
        return byDate != 0 ? byDate : a.startTime.compareTo(b.startTime);
      });
    for (final exam in exams) {
      final startDt = exam.startDateTime;
      if (startDt == null) continue;
      final endDt = exam.endDateTime ??
          startDt.add(const Duration(minutes: 120));
      if (!endDt.isAfter(now)) continue;
      final room = exam.location.isEmpty ? '考场待定' : exam.location;
      final descParts = <String>[];
      final range = exam.timeRangeLabel;
      if (range.isNotEmpty) descParts.add(range);
      if (exam.seat.isNotEmpty) descParts.add('座位 ${exam.seat}');
      if (exam.note.isNotEmpty) descParts.add(exam.note);
      events.add({
        'title': '考试：${exam.subject}',
        'location': room,
        'description': descParts.join(' · '),
        'startMillis': startDt.millisecondsSinceEpoch,
        'endMillis': endDt.millisecondsSinceEpoch,
        'reminderMinutes': 60,
      });
    }
    return events;
  }

  /// Syncs classes to System Calendar (requests permission if [requestPerm] is true).
  Future<CalendarSyncResult> syncSystemCalendar(
    TimetableData data,
    AppRemoteConfig config, {
    bool requestPerm = false,
  }) async {
    if (!_isAndroid) {
      return const CalendarSyncResult(status: 'UNSUPPORTED', syncedCount: 0);
    }
    if (requestPerm) {
      final granted = await NativeBridge.requestCalendarPermission();
      if (!granted) {
        return const CalendarSyncResult(status: 'NO_PERMISSION', syncedCount: 0);
      }
    }
    if (!data.hasAnyCourses && data.visibleExams.isEmpty) {
      await NativeBridge.clearCalendarEvents();
      return const CalendarSyncResult(status: 'OK', syncedCount: 0);
    }
    final events = _buildCalendarEvents(data, config);
    return NativeBridge.syncCalendarEvents(events);
  }

  Future<void> clearSystemCalendar() async {
    if (!_isAndroid) return;
    await NativeBridge.clearCalendarEvents();
  }

  Future<CalendarTestResult> scheduleCalendarTest() async {
    if (!_isAndroid) {
      return const CalendarTestResult(status: 'UNSUPPORTED');
    }
    final granted = await NativeBridge.requestCalendarPermission();
    if (!granted) {
      return const CalendarTestResult(status: 'NO_PERMISSION');
    }
    return NativeBridge.scheduleCalendarTest();
  }

  /// Re-syncs BOTH reminder engines:
  /// 1. Native Kotlin AlarmManager (if [data.reminderEnabled])
  /// 2. System Calendar Contract (if [data.calendarReminderEnabled])
  Future<int> rescheduleAll(
    TimetableData data,
    AppRemoteConfig config,
  ) async {
    if (kIsWeb) return 0;
    await init();

    // Always clear legacy flutter_local_notifications alarms on Android so we never double-fire
    if (_initialized) {
      try {
        await _plugin.cancelAll();
      } catch (_) {}
    }

    var scheduledCount = 0;

    if (_isAndroid) {
      // Engine 1: App Native Kotlin AlarmManager
      if (data.reminderEnabled &&
          (data.hasAnyCourses || data.visibleExams.isNotEmpty)) {
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        final leadMinutes = data.reminderMinutesBefore.clamp(5, 60);
        final alarms = <Map<String, dynamic>>[];

        for (var dayOffset = 0; dayOffset < 10; dayOffset++) {
          if (alarms.length >= _maxPendingNotifications) break;
          final date = today.add(Duration(days: dayOffset));
          final dayCourses = data.coursesForDate(date);
          for (final course in dayCourses) {
            if (alarms.length >= _maxPendingNotifications) break;
            final bell = config.periodOf(course.startPeriod);
            if (bell == null) continue;
            final parts = bell.start.split(':');
            final classStart = DateTime(
              date.year,
              date.month,
              date.day,
              int.tryParse(parts[0]) ?? 8,
              int.tryParse(parts[1]) ?? 0,
            );
            final notifyAt = classStart.subtract(Duration(minutes: leadMinutes));
            if (!notifyAt.isAfter(now)) continue;

            final room = course.location.isEmpty ? '教室待定' : course.location;
            final periodLabel = course.startPeriod == course.endPeriod
                ? '第${course.startPeriod}节'
                : '${course.startPeriod}-${course.endPeriod}节';

            alarms.add({
              'id': 1000 + alarms.length,
              'title': '$leadMinutes分钟后上课：${course.name}',
              'body': '${bell.start} · $periodLabel · $room',
              'triggerAtMillis': notifyAt.millisecondsSinceEpoch,
            });
          }
        }

        // 考试提醒：考前一晚 20:00 + 开考前 1 小时，独立 id 段与课表提醒互不冲突。
        final exams = [...data.visibleExams]..sort((a, b) {
            final byDate = a.date.compareTo(b.date);
            return byDate != 0
                ? byDate
                : a.startTime.compareTo(b.startTime);
          });
        var examIndex = 0;
        for (final exam in exams) {
          if (examIndex >= 120) break;
          final d = exam.dateOnly;
          if (d == null) continue;
          final place = exam.location.isEmpty ? '考场待定' : exam.location;
          final seatPart =
              exam.seat.isEmpty ? '' : ' · 座位 ${exam.seat}';
          final start = exam.startDateTime;
          final startLabel =
              start != null ? '${exam.startTime} · ' : '';

          final eve = DateTime(d.year, d.month, d.day, 20, 0)
              .subtract(const Duration(days: 1));
          if (eve.isAfter(now)) {
            alarms.add({
              'id': 5000 + examIndex++,
              'title': '明天有考试：${exam.subject}',
              'body': '$startLabel$place$seatPart',
              'triggerAtMillis': eve.millisecondsSinceEpoch,
            });
          }
          if (start != null && examIndex < 120) {
            final before = start.subtract(const Duration(hours: 1));
            if (before.isAfter(now)) {
              alarms.add({
                'id': 5000 + examIndex++,
                'title': '1 小时后考试：${exam.subject}',
                'body':
                    '${exam.startTime} 开考 · $place$seatPart',
                'triggerAtMillis': before.millisecondsSinceEpoch,
              });
            }
          }
        }

        scheduledCount = await NativeBridge.replaceNativeAlarms(alarms);
      } else {
        await NativeBridge.cancelNativeAlarms();
      }

      // Engine 2: System Calendar Reminder Sync (silent when already permitted)
      if (data.calendarReminderEnabled) {
        await syncSystemCalendar(data, config, requestPerm: false);
      }

      return scheduledCount;
    }

    // iOS fallback using flutter_local_notifications
    if (!_initialized ||
        !data.reminderEnabled ||
        (!data.hasAnyCourses && data.visibleExams.isEmpty)) {
      return 0;
    }

    final leadMinutes = data.reminderMinutesBefore.clamp(5, 60);
    final now = tz.TZDateTime.now(tz.local);
    final today = DateTime(now.year, now.month, now.day);
    final details = _buildDetails();

    for (var dayOffset = 0; dayOffset < 10; dayOffset++) {
      if (scheduledCount >= _maxPendingNotifications) break;
      final date = today.add(Duration(days: dayOffset));
      final dayCourses = data.coursesForDate(date);

      for (final course in dayCourses) {
        if (scheduledCount >= _maxPendingNotifications) break;
        final bell = config.periodOf(course.startPeriod);
        if (bell == null) continue;

        final parts = bell.start.split(':');
        final classStart = tz.TZDateTime(
          tz.local,
          date.year,
          date.month,
          date.day,
          int.tryParse(parts[0]) ?? 8,
          int.tryParse(parts[1]) ?? 0,
        );
        final notifyAt = classStart.subtract(Duration(minutes: leadMinutes));
        if (!notifyAt.isAfter(now)) continue;

        final room = course.location.isEmpty ? '教室待定' : course.location;
        final periodLabel = course.startPeriod == course.endPeriod
            ? '第${course.startPeriod}节'
            : '${course.startPeriod}-${course.endPeriod}节';

        try {
          await _plugin.zonedSchedule(
            1000 + scheduledCount,
            '$leadMinutes分钟后上课：${course.name}',
            '${bell.start} · $periodLabel · $room',
            notifyAt,
            details,
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            uiLocalNotificationDateInterpretation:
                UILocalNotificationDateInterpretation.absoluteTime,
          );
          scheduledCount++;
        } catch (_) {}
      }
    }

    // iOS exam reminders: 考前一晚 20:00 + 开考前 1 小时
    final exams = [...data.visibleExams]..sort((a, b) {
        final byDate = a.date.compareTo(b.date);
        return byDate != 0 ? byDate : a.startTime.compareTo(b.startTime);
      });
    var examScheduled = 0;
    for (final exam in exams) {
      if (scheduledCount >= _maxPendingNotifications || examScheduled >= 40) {
        break;
      }
      final d = exam.dateOnly;
      if (d == null) continue;
      final place = exam.location.isEmpty ? '考场待定' : exam.location;
      final seatPart = exam.seat.isEmpty ? '' : ' · 座位 ${exam.seat}';
      final start = exam.startDateTime;
      final startLabel = start != null ? '${exam.startTime} · ' : '';

      final eve = tz.TZDateTime(
        tz.local,
        d.year,
        d.month,
        d.day,
        20,
        0,
      ).subtract(const Duration(days: 1));
      if (eve.isAfter(now) && scheduledCount < _maxPendingNotifications) {
        try {
          await _plugin.zonedSchedule(
            5000 + scheduledCount,
            '明天有考试：${exam.subject}',
            '$startLabel$place$seatPart',
            eve,
            details,
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            uiLocalNotificationDateInterpretation:
                UILocalNotificationDateInterpretation.absoluteTime,
          );
          scheduledCount++;
          examScheduled++;
        } catch (_) {}
      }
      if (start != null &&
          examScheduled < 40 &&
          scheduledCount < _maxPendingNotifications) {
        final before = tz.TZDateTime.from(
          start.subtract(const Duration(hours: 1)),
          tz.local,
        );
        if (before.isAfter(now)) {
          try {
            await _plugin.zonedSchedule(
              5000 + scheduledCount,
              '1 小时后考试：${exam.subject}',
              '${exam.startTime} 开考 · $place$seatPart',
              before,
              details,
              androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
              uiLocalNotificationDateInterpretation:
                  UILocalNotificationDateInterpretation.absoluteTime,
            );
            scheduledCount++;
            examScheduled++;
          } catch (_) {}
        }
      }
    }

    return scheduledCount;
  }
}
