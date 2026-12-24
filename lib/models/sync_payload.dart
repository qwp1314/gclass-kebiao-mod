import 'app_config.dart';
import 'course.dart';
import 'exam.dart';

/// 教务同步页面交给应用层的标准数据包。
/// 原先定义在 UI 页面里，移到 models 后应用层不再依赖 UI。
class SyncPayload {
  final List<CourseItem> courses;
  final List<UnslottedCourse> unslottedCourses;
  final List<ExamItem> exams;
  final bool examsFound;
  final String? semesterName;
  final String? semesterStartMonday;
  final int? totalWeeks;
  final int? currentWeek;
  final List<BellPeriod> bellSchedule;

  const SyncPayload({
    required this.courses,
    required this.unslottedCourses,
    this.exams = const [],
    this.examsFound = false,
    this.semesterName,
    this.semesterStartMonday,
    this.totalWeeks,
    this.currentWeek,
    this.bellSchedule = const [],
  });
}
