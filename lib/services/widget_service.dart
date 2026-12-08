import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';
import '../models/app_config.dart';
import '../models/course.dart';
import '../models/timetable_state.dart';

class WidgetService {
  static const String appGroupId = 'group.fun.arousx.gdbtukebiao';
  static const String androidNextWidget = 'NextClassWidgetProvider';
  static const String androidTodayListWidget = 'TodayListWidgetProvider';
  static const String iosWidgetKind = 'GdbtuKebiaoWidgets';

  static const List<String> _weekdayNames = [
    '',
    '周一',
    '周二',
    '周三',
    '周四',
    '周五',
    '周六',
    '周日',
  ];

  Future<void> init() async {
    if (kIsWeb) return;
    try {
      await HomeWidget.setAppGroupId(appGroupId);
    } catch (_) {
      // Safe no-op on unsupported platforms
    }
  }

  /// Pushes pre-computed Today / Tomorrow schedule snapshot to native Android & iOS widgets.
  Future<void> syncWidgets(TimetableData data, AppRemoteConfig config) async {
    if (kIsWeb) return;
    try {
      final now = DateTime.now();
      final nowMin = now.hour * 60 + now.minute;
      final today0 = DateTime(now.year, now.month, now.day);
      final tomorrow0 = today0.add(const Duration(days: 1));
      final todayCourses = data.coursesForDate(today0);
      final tomorrowCourses = data.coursesForDate(tomorrow0);
      final todayWeek = data.weekNumberForDate(today0);
      final todayHeader =
          '第$todayWeek周 · ${_weekdayNames[today0.weekday]} ${today0.month}/${today0.day}';
      final tomorrowHeader =
          '明日 · ${_weekdayNames[tomorrow0.weekday]} ${tomorrow0.month}/${tomorrow0.day}';

      // 小卡（下一节课）只讲今天；大卡分「今日」「明日」两栏，各写一份数据
      final small = <String, String>{
        'widget_small_date1': _dateKey(today0),
        'widget_small_date2': _dateKey(tomorrow0),
        ..._smallSet(
          'next1',
          todayCourses,
          config,
          nowMin: nowMin,
          remainingOnly: true,
        ),
        ..._smallSet(
          'next2',
          tomorrowCourses,
          config,
          nowMin: 0,
          tomorrow: true,
        ),
      };

      if (!data.hasAnyCourses) {
        await _saveAll({
          'widget_mode': 'empty',
          'widget_header': 'GClass 课刻',
          'widget_header_tomorrow': tomorrowHeader,
          'widget_list_json': '[]',
          'widget_list_json_tomorrow': '[]',
          'widget_list_date': _dateKey(today0),
          'widget_updated_at': now.toIso8601String(),
          'widget_data_ver': now.millisecondsSinceEpoch.toString(),
          ...small,
        });
        return;
      }

      final todayRemaining = todayCourses.where((CourseItem c) {
        final endMin = config.periodOf(c.endPeriod)?.endMinutes ?? 1320;
        return nowMin < endMin;
      }).toList();
      final todayDone = todayCourses.isNotEmpty && todayRemaining.isEmpty;

      await _saveAll({
        'widget_mode': 'auto',
        'widget_header': todayHeader,
        'widget_header_tomorrow': tomorrowHeader,
        // 今天最后一节也上完了就收起列表，交给空态显示「今日的课都上完了」
        'widget_today_state':
            todayDone ? 'done' : (todayCourses.isEmpty ? 'none' : 'have'),
        'widget_list_json': todayDone ? '[]' : _rowsJson(todayCourses, config),
        'widget_list_json_tomorrow': _rowsJson(tomorrowCourses, config),
        'widget_list_date': _dateKey(today0),
        // 数据版本：App 内任何改动（课程时间、作息、换校区）都会改变它，
        // 原生侧把它编进列表 URI，强制桌面重建列表，避免继续显示旧课时
        'widget_data_ver': now.millisecondsSinceEpoch.toString(),
        'widget_next_badge': small['next1_badge'] ?? '',
        'widget_next_title': small['next1_title'] ?? '',
        'widget_next_room': small['next1_room'] ?? '',
        'widget_next_time': small['next1_time'] ?? '',
        'widget_updated_at': now.toIso8601String(),
        ...small,
      });
    } catch (_) {
      // Never block main UI if widget sync fails
    }
  }



  /// 大卡列表：整天的课都列出来，当日全部结束后照样显示（已下课）
  static String _rowsJson(List<CourseItem> courses, AppRemoteConfig config) {
    final items = <Map<String, String>>[];
    for (final c in courses.take(8)) {
      final s = config.periodOf(c.startPeriod)?.start ?? '';
      final e = config.periodOf(c.endPeriod)?.end ?? '';
      items.add({
        'name': c.name,
        'room': c.location.isEmpty ? '教室待定' : c.location,
        'time': '$s-$e',
        'periodLabel': c.startPeriod == c.endPeriod
            ? '第${c.startPeriod}节'
            : '${c.startPeriod}-${c.endPeriod}节',
        'teacher': c.teacher,
      });
    }
    return jsonEncode(items);
  }

  static String _dateKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// 生成一组小卡文案：prefix_badge / _title / _room / _time / _label
  static Map<String, String> _smallSet(
    String prefix,
    List<CourseItem> courses,
    AppRemoteConfig config, {
    required int nowMin,
    bool remainingOnly = false,
    bool tomorrow = false,
  }) {
    final list = remainingOnly
        ? courses.where((CourseItem c) {
            final endMin = config.periodOf(c.endPeriod)?.endMinutes ?? 1320;
            return nowMin < endMin;
          }).toList()
        : courses;

    if (list.isNotEmpty) {
      final c = list.first;
      final s1 = config.periodOf(c.startPeriod);
      final e1 = config.periodOf(c.endPeriod);
      final inClass = remainingOnly &&
          s1 != null &&
          e1 != null &&
          nowMin >= s1.startMinutes &&
          nowMin < e1.endMinutes;
      return {
        '${prefix}_badge': tomorrow ? '明日首节' : (inClass ? '正在上课' : '下一节课'),
        '${prefix}_title': c.name,
        '${prefix}_room': c.location.isEmpty ? '教室待定' : c.location,
        '${prefix}_time': '${s1?.start ?? ''}-${e1?.end ?? ''}',
        '${prefix}_label': c.startPeriod == c.endPeriod
            ? '第${c.startPeriod}节'
            : '${c.startPeriod}-${c.endPeriod}节',
      };
    }
    if (remainingOnly && courses.isNotEmpty) {
      return {
        '${prefix}_badge': '今日已下课',
        '${prefix}_title': '今天的课都上完了',
        '${prefix}_room': '好好休息一下',
        '${prefix}_time': '',
        '${prefix}_label': '',
      };
    }
    return {
      '${prefix}_badge': tomorrow ? '明天没课' : '今天没课',
      '${prefix}_title': '好好休息',
      '${prefix}_room': tomorrow ? '明后天暂无排课' : '点击查看整周课表',
      '${prefix}_time': '',
      '${prefix}_label': '',
    };
  }

  Future<void> _saveAll(Map<String, String> values) async {
    for (final entry in values.entries) {
      await HomeWidget.saveWidgetData<String>(entry.key, entry.value);
    }
    await HomeWidget.updateWidget(
      androidName: androidNextWidget,
      iOSName: iosWidgetKind,
    );
    await HomeWidget.updateWidget(
      androidName: androidTodayListWidget,
      iOSName: iosWidgetKind,
    );
  }
}
