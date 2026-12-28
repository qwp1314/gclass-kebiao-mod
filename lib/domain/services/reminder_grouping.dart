import '../../models/app_config.dart';
import '../../models/course.dart';

/// 一门课在某个“大节”（1-2 / 3-4 / 5-6 / 7-8 / 9-10 / 11）内的片段。
class BigSectionCoursePart {
  final CourseItem course;
  final int startPeriod;
  final int endPeriod;
  final String startTime;
  final String periodLabel;
  final String room;

  const BigSectionCoursePart({
    required this.course,
    required this.startPeriod,
    required this.endPeriod,
    required this.startTime,
    required this.periodLabel,
    required this.room,
  });
}

/// 某天某个大节合并后的一条课程提醒。
class BigSectionReminder {
  final DateTime classStart;
  final DateTime notifyAt;
  final DateTime liveEndAt;
  final int startPeriod;
  final int endPeriod;
  final String startTime;
  final String title;
  final String body;
  final List<BigSectionCoursePart> parts;

  const BigSectionReminder({
    required this.classStart,
    required this.notifyAt,
    required this.liveEndAt,
    required this.startPeriod,
    required this.endPeriod,
    required this.startTime,
    required this.title,
    required this.body,
    required this.parts,
  });

  String get courseLabel =>
      parts.map((p) => p.course.name).toSet().join('、');

  String get roomLabel => parts.first.room;
}

/// 将一天内的课程按“大节”（每两小节为一大节，第 11 节单列）归并：
/// - 同一大节内多门课只发一条通知；
/// - 跨多个大节的课（如 1-4 节）在每个大节各提醒一次；
/// - 提醒时间取该大节内实际最早开始的那节课的起始时间。
List<BigSectionReminder> buildBigSectionReminders({
  required List<CourseItem> courses,
  required AppRemoteConfig config,
  required DateTime date,
  required int leadMinutes,
}) {
  final grouped = <int, List<BigSectionCoursePart>>{};

  for (final course in courses) {
    final rawStart = course.startPeriod;
    final rawEnd = course.endPeriod < rawStart ? rawStart : course.endPeriod;
    final firstGroup = (rawStart - 1) ~/ 2;
    final lastGroup = (rawEnd - 1) ~/ 2;

    for (var group = firstGroup; group <= lastGroup; group++) {
      final groupStart = group * 2 + 1;
      final groupEnd = groupStart + 1;
      final segStart = rawStart > groupStart ? rawStart : groupStart;
      final segEnd = rawEnd < groupEnd ? rawEnd : groupEnd;
      final bell = config.periodOf(segStart);
      if (bell == null) continue;

      final periodLabel = segStart == segEnd
          ? '第$segStart节'
          : '第$segStart-$segEnd节';
      final room = course.location.trim().isEmpty
          ? '教室待定'
          : course.location.trim();
      grouped.putIfAbsent(group, () => []).add(
            BigSectionCoursePart(
              course: course,
              startPeriod: segStart,
              endPeriod: segEnd,
              startTime: bell.start,
              periodLabel: periodLabel,
              room: room,
            ),
          );
    }
  }

  final groupKeys = grouped.keys.toList()..sort();
  final reminders = <BigSectionReminder>[];

  for (final key in groupKeys) {
    final parts = grouped[key]!;
    parts.sort((a, b) {
      final byPeriod = a.startPeriod.compareTo(b.startPeriod);
      if (byPeriod != 0) return byPeriod;
      return a.course.name.compareTo(b.course.name);
    });

    final first = parts.first;
    final timeParts = first.startTime.split(':');
    final classStart = DateTime(
      date.year,
      date.month,
      date.day,
      int.tryParse(timeParts[0]) ?? 8,
      int.tryParse(timeParts[1]) ?? 0,
    );
    final notifyAt = classStart.subtract(Duration(minutes: leadMinutes));
    final names = parts.map((p) => p.course.name).toSet().join('、');

    final String body;
    if (parts.length == 1) {
      body = '${first.startTime} · ${first.periodLabel} · ${first.room}';
    } else {
      body = parts
          .map((p) =>
              '${p.course.name} ${p.startTime} ${p.periodLabel} ${p.room}')
          .join('\n');
    }

    final maxEnd = parts
        .map((p) => p.endPeriod)
        .reduce((a, b) => a > b ? a : b);

    reminders.add(
      BigSectionReminder(
        classStart: classStart,
        notifyAt: notifyAt,
        liveEndAt: classStart.add(const Duration(minutes: 5)),
        startPeriod: first.startPeriod,
        endPeriod: maxEnd,
        startTime: first.startTime,
        title: '$leadMinutes分钟后上课：$names',
        body: body,
        parts: parts,
      ),
    );
  }

  return reminders;
}