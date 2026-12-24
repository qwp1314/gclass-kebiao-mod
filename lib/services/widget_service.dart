import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';
import '../core/contracts/widget_port.dart';
import '../models/app_config.dart';
import '../models/course.dart';
import '../models/timetable_state.dart';

class WidgetService implements WidgetPort {
  static const String appGroupId = 'group.fun.arousx.gdbtukebiao';
  static const String androidNextWidget = 'NextClassWidgetProvider';
  static const String androidTodayListWidget = 'TodayListWidgetProvider';
  // 玻璃版组件的真实类名（清单 receiver 已由 integrate 脚本换成 wpatch 包），
  // updateWidget 必须给全限定名，否则通知发给已删除的旧 provider。
  static const String androidNextWidgetQualified =
      'com.gclass.wpatch.SmallProvider';
  static const String androidTodayListWidgetQualified =
      'com.gclass.wpatch.BigProvider';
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

  @override
  Future<void> init() async {
    if (kIsWeb) return;
    try {
      await HomeWidget.setAppGroupId(appGroupId);
    } catch (_) {
      // Safe no-op on unsupported platforms
    }
  }

  // 同步串行队列：并发调用逐键写入会交错，旧 payload 的提交标记
  // 可能最后落盘。排队执行，后一次完整覆盖前一次。
  Future<void> _syncChain = Future<void>.value();

  /// Pushes pre-computed Today / Tomorrow schedule snapshot to native Android & iOS widgets.
  @override
  Future<void> syncWidgets(TimetableData data, AppRemoteConfig config) {
    _syncChain = _syncChain.then((_) => _syncWidgetsInner(data, config));
    return _syncChain;
  }

  Future<void> _syncWidgetsInner(
      TimetableData data, AppRemoteConfig config) async {
    if (kIsWeb) return;
    try {
      final now = DateTime.now();
      final nowMin = now.hour * 60 + now.minute;
      final today0 = DateTime(now.year, now.month, now.day);
      final tomorrow0 = today0.add(const Duration(days: 1));
      final todayCourses = data.coursesForDate(today0);
      final tomorrowCourses = data.coursesForDate(tomorrow0);
      // 学期外（开学前/结束后）周次可能 <=0，标题里至少显示第 1 周
      final rawWeek = data.weekNumberForDate(today0);
      final todayWeek = rawWeek < 1 ? 1 : rawWeek;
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
        final emptyPayload = <String, String>{
          'widget_mode': 'empty',
          'widget_today_state': 'none',
          'widget_tomorrow_state': 'none',
          'widget_header': 'GClass',
          'widget_header_tomorrow': tomorrowHeader,
          'widget_list_json': '[]',
          'widget_list_json_tomorrow': '[]',
          'widget_week_json': _weekJson(data, config, today0),
          'widget_list_date': _dateKey(today0),
          'widget_updated_at': now.toIso8601String(),
          ...small,
        };
        emptyPayload['widget_data_ver'] = _fingerprint(emptyPayload);
        await _saveAll(emptyPayload);
        return;
      }

      final todayRemaining = todayCourses.where((CourseItem c) {
        final endMin = config.periodOf(c.endPeriod)?.endMinutes ?? 1320;
        return nowMin < endMin;
      }).toList();
      final todayDone = todayCourses.isNotEmpty && todayRemaining.isEmpty;

      final payload = <String, String>{
        'widget_mode': 'auto',
        'widget_header': todayHeader,
        'widget_header_tomorrow': tomorrowHeader,
        // 今天全部上完了也保留课程行（显示已下课），与 _rowsJson 注释一致；
        // 不管同步时机在下课前还是下课后，大卡表现都一样。
        'widget_today_state':
            todayDone ? 'done' : (todayCourses.isEmpty ? 'none' : 'have'),
        'widget_tomorrow_state': tomorrowCourses.isEmpty ? 'none' : 'have',
        'widget_list_json': _rowsJson(todayCourses, config),
        'widget_list_json_tomorrow': _rowsJson(tomorrowCourses, config),
        'widget_week_json': _weekJson(data, config, today0),
        'widget_list_date': _dateKey(today0),
        'widget_next_badge': small['next1_badge'] ?? '',
        'widget_next_title': small['next1_title'] ?? '',
        'widget_next_room': small['next1_room'] ?? '',
        'widget_next_time': small['next1_time'] ?? '',
        'widget_updated_at': now.toIso8601String(),
        ...small,
      };
      // 数据版本取内容指纹：内容没变就不换绑定地址，桌面无需重建列表（避免闪一下）；
      // 内容变了（改课程、改作息、换校区）指纹随之变化，强制重建
      payload['widget_data_ver'] = _fingerprint(payload);
      await _saveAll(payload);
    } catch (_) {
      // Never block main UI if widget sync fails
    }
  }

  /// 整学期剩余日期的课表快照，key 为 yyyy-mm-dd。
  /// 学期内每一天都写键（无课写 '[]'），这样组件翻篇时能区分
  /// 「这天确实没课」和「快照里没有这天」，不会把无课日误判成过期。
  /// 桌面组件 0 点翻篇时直接查这张表，不依赖 App 再次打开，也不限天数。
  static String _weekJson(
    TimetableData data,
    AppRemoteConfig config,
    DateTime today0,
  ) {
    final map = <String, String>{};
    // 学期最后一天：开学周一 + 总周数
    final termEnd =
        data.startMondayDate.add(Duration(days: data.totalWeeks * 7 - 1));
    var d = today0;
    while (!d.isAfter(termEnd)) {
      map[_dateKey(d)] = _rowsJson(data.coursesForDate(d), config);
      d = d.add(const Duration(days: 1));
    }
    return jsonEncode(map);
  }

  /// 大卡列表：整天的课都列出来，当日全部结束后照样显示（已下课）
  static String _rowsJson(List<CourseItem> courses, AppRemoteConfig config) {
    final items = <Map<String, Object>>[];
    // 不截断：大旺校区一天 10 节，take(8) 会把最后两节吞掉。
    for (final c in courses) {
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
        'colorIndex': c.colorIndex,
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

  /// 内容指纹（FNV-1a 32 位），忽略时间戳类字段
  static String _fingerprint(Map<String, String> values) {
    final relevant = values.entries
        // 倒计时类文案随时间变化，不该影响指纹，否则每次都重建列表
        .where((e) =>
            e.key != 'widget_updated_at' &&
            e.key != 'widget_data_ver' &&
            // 日期/标题变化不需重绑列表，否则跨天指纹必变、滚动被重置
            e.key != 'widget_list_date' &&
            // 整学期快照每天少一天、指纹必变；今日/明日行已单独计入
            e.key != 'widget_week_json' &&
            e.key != 'widget_header' &&
            e.key != 'widget_header_tomorrow' &&
            !e.key.startsWith('widget_next_') &&
            !e.key.startsWith('next1_') &&
            !e.key.startsWith('next2_') &&
            !e.key.startsWith('widget_small_date') &&
            !e.key.contains('label'))
        .map((e) => '${e.key}=${e.value}')
        .toList()
      ..sort();
    var hash = 0x811c9dc5;
    for (final unit in relevant.join('\u0001').codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash.toRadixString(16);
  }

  Future<void> _saveAll(Map<String, String> values) async {
    // 非原子逐键写入：数据键先写，widget_list_date / widget_data_ver
    // 作为提交标记最后写，心跳中途读到时不会把半新数据当已提交。
    const commitKeys = ['widget_list_date', 'widget_data_ver'];
    final ordered = [
      ...values.entries.where((e) => !commitKeys.contains(e.key)),
      ...commitKeys
          .where(values.containsKey)
          .map((k) => MapEntry(k, values[k]!)),
    ];
    for (final entry in ordered) {
      await HomeWidget.saveWidgetData<String>(entry.key, entry.value);
    }
    await HomeWidget.updateWidget(
      androidName: androidNextWidget,
      qualifiedAndroidName: androidNextWidgetQualified,
      iOSName: iosWidgetKind,
    );
    await HomeWidget.updateWidget(
      androidName: androidTodayListWidget,
      qualifiedAndroidName: androidTodayListWidgetQualified,
      iOSName: iosWidgetKind,
    );
  }
}
