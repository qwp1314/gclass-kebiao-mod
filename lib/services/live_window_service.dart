import '../models/app_config.dart';
import '../models/timetable_state.dart';
import 'native_bridge.dart';

/// Builds the Huawei live-window plan (next 7 days of courses) and hands it
/// to the native layer, which stores it and drives the per-minute updates
/// itself via an alarm chain — so the capsule / ongoing notification keeps
/// counting down while the app process is dead, and no Dart timer is needed.
///
/// Course positions come from [TimetableData.coursesForDate], i.e. the
/// effective position including same-week drag overrides. Room/teacher are
/// passed through only when present; nothing is invented here.
class LiveWindowService {
  static const int planDays = 7;

  static List<Map<String, dynamic>> buildPlan(
    TimetableData data,
    AppRemoteConfig config, {
    DateTime? now,
  }) {
    final current = now ?? DateTime.now();
    final today = DateTime(current.year, current.month, current.day);
    final plan = <Map<String, dynamic>>[];
    for (var offset = 0; offset < planDays; offset++) {
      final date = today.add(Duration(days: offset));
      for (final course in data.coursesForDate(date)) {
        final startBell = config.periodOf(course.startPeriod);
        final endBell = config.periodOf(course.endPeriod) ?? startBell;
        if (startBell == null || endBell == null) continue;
        final start = _at(date, startBell.start);
        final end = _at(date, endBell.end);
        if (start == null || end == null || !end.isAfter(start)) continue;
        if (!end.isAfter(current)) continue;
        plan.add({
          'name': course.name,
          'room': course.location,
          'teacher': course.teacher,
          'startMillis': start.millisecondsSinceEpoch,
          'endMillis': end.millisecondsSinceEpoch,
          'startLabel': startBell.start,
          'endLabel': endBell.end,
        });
      }
    }
    plan.sort((a, b) =>
        (a['startMillis'] as int).compareTo(b['startMillis'] as int));
    return plan;
  }

  static DateTime? _at(DateTime date, String hhmm) {
    final parts = hhmm.split(':');
    if (parts.length != 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null) return null;
    return DateTime(date.year, date.month, date.day, h, m);
  }

  static Future<void> sync(TimetableData data, AppRemoteConfig config) async {
    await NativeBridge.syncLiveWindowPlan(
      enabled: data.liveWindowEnabled,
      leadMinutes: data.liveWindowLeadMinutes.clamp(5, 120),
      courses: data.liveWindowEnabled ? buildPlan(data, config) : const [],
    );
  }
}
