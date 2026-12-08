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
      final primary = data.resolvePrimaryDay(now, config);
      final dowLabel = _weekdayNames[primary.date.weekday];
      final header = primary.isTomorrowPreview
          ? '明日预告 · 第${primary.weekNumber}周 $dowLabel'
          : '第${primary.weekNumber}周 · $dowLabel ${primary.date.month}/${primary.date.day}';

      // 小卡（下一节课）只讲今天：今天课上完显示已下课；同时预写一份明天，
      // 这样第二天没打开 App 也不至于显示成昨天的课
      final todayDay = DateTime(now.year, now.month, now.day);
      final tomorrowDay = todayDay.add(const Duration(days: 1));
      final todayCourses = data.coursesForDate(todayDay);
      final tomorrowCourses = data.coursesForDate(tomorrowDay);
      final small = <String, String>{
        'widget_small_date1': _dateKey(todayDay),
        'widget_small_date2': _dateKey(tomorrowDay),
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
          'widget_next_badge': '未同步',
          'widget_next_title': '点我导入课表',
          'widget_next_room': '首次登录自动同步',
          'widget_next_time': '之后离线秒开',
          'widget_list_json': '[]',
          'widget_updated_at': now.toIso8601String(),
          ...small,
        });
        return;
      }

      if (primary.courses.isEmpty) {
        await _saveAll({
          'widget_mode': 'free',
          'widget_header': header,
          'widget_next_badge': '今日无课',
          'widget_next_title': '好好休息一下',
          'widget_next_room': '今明两天暂无排课',
          'widget_next_time': '点击查看整周课表',
          'widget_list_json': '[]',
          'widget_updated_at': now.toIso8601String(),
          ...small,
        });
        return;
      }

      // Filter remaining classes if showing today, or all classes if tomorrow preview
      final remaining = primary.isTomorrowPreview
          ? primary.courses
          : primary.courses.where((c) {
              final endMin = config.periodOf(c.endPeriod)?.endMinutes ?? 1320;
              return nowMin < endMin;
            }).toList();

      final listToDisplay = remaining.isNotEmpty ? remaining : primary.courses;
      final nextCourse = listToDisplay.first;
      final nextStart = config.periodOf(nextCourse.startPeriod);
      final nextEnd = config.periodOf(nextCourse.endPeriod);
      final isOngoing = !primary.isTomorrowPreview &&
          nextStart != null &&
          nextEnd != null &&
          nowMin >= nextStart.startMinutes &&
          nowMin < nextEnd.endMinutes;

      final badge = primary.isTomorrowPreview
          ? '明日首节'
          : isOngoing
              ? '正在上课'
              : '下一节课';

      final listItems = listToDisplay.take(4).map((c) {
        final s = config.periodOf(c.startPeriod)?.start ?? '';
        final e = config.periodOf(c.endPeriod)?.end ?? '';
        final pLabel = c.startPeriod == c.endPeriod
            ? '第${c.startPeriod}节'
            : '${c.startPeriod}-${c.endPeriod}节';
        return {
          'name': c.name,
          'room': c.location.isEmpty ? '教室待定' : c.location,
          'time': '$s-$e',
          'periodLabel': pLabel,
          'teacher': c.teacher,
        };
      }).toList();

      final nextPeriodLabel = nextCourse.startPeriod == nextCourse.endPeriod
          ? '第${nextCourse.startPeriod}节'
          : '${nextCourse.startPeriod}-${nextCourse.endPeriod}节';

      await _saveAll({
        'widget_mode': primary.isTomorrowPreview ? 'tomorrow' : 'today',
        'widget_header': header,
        'widget_next_badge': badge,
        'widget_next_title': nextCourse.name,
        'widget_next_room':
            nextCourse.location.isEmpty ? '教室待定' : nextCourse.location,
        'widget_next_time':
            '${config.timeRangeLabel(nextCourse.startPeriod, nextCourse.endPeriod)} · $nextPeriodLabel',
        'widget_list_json': jsonEncode(listItems),
        'widget_updated_at': now.toIso8601String(),
        ...small,
      });
    } catch (_) {
      // Never block main UI if widget sync fails
    }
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
