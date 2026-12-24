import '../../models/app_config.dart';
import '../../models/timetable_state.dart';
import '../../models/sync_payload.dart';
import '../services/merge_service.dart';
import 'exam_policy.dart';

class SyncApplyOutcome {
  final TimetableData data;
  final SmartMergeResult mergeResult;

  const SyncApplyOutcome({
    required this.data,
    required this.mergeResult,
  });
}

/// 教务同步数据的纯合并规则。
/// 输入当前快照 + 标准数据包，输出下一份快照，不触碰存储/通知/UI。
class SyncPolicy {
  /// 从教务考试/课程地点中的“大旺校区 / 星湖校区”识别所在校区，
  /// 从而自动套用对应校区的官方作息时间表（同步时读取作息表）。
  static String? detectCampus(SyncPayload payload) {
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

  static SyncApplyOutcome apply({
    required TimetableData current,
    required SyncPayload payload,
    required DateTime syncedAt,
  }) {
    final mergeResult = MergeService.smartMerge(
      existing: current.courses,
      incomingSynced: payload.courses,
      exemptCourseNames: current.exemptCourseNames,
    );

    // Collect any newly auto-exempted courses from the school system
    final nextExempt = {...current.exemptCourseNames};
    for (final c in payload.courses) {
      if (c.isHidden) {
        nextExempt.add(c.name);
      }
    }

    final nextExams = ExamPolicy.mergeSyncedExams(
      currentExams: current.exams,
      payload: payload,
      mergedCourses: mergeResult.mergedCourses,
    );
    final autoCampusId = detectCampus(payload);
    final next = current.copyWith(
      semesterName: payload.semesterName ?? current.semesterName,
      semesterStartMonday:
          payload.semesterStartMonday ?? current.semesterStartMonday,
      totalWeeks: payload.totalWeeks ?? current.totalWeeks,
      campusId: autoCampusId ?? current.campusId,
      lastSyncedAt: syncedAt,
      courses: mergeResult.mergedCourses,
      exams: nextExams,
      // 当周调课例外随重同步保留；课程消失/该周没课/与新原时段相同的清理。
      weekCourseOverrides: TimetableData.pruneWeekOverrides(
        mergeResult.mergedCourses,
        current.weekCourseOverrides,
      ),
      unslottedCourses: payload.unslottedCourses,
      exemptCourseNames: nextExempt.toList()..sort(),
      hasCompletedOnboarding: true,
    );
    return SyncApplyOutcome(data: next, mergeResult: mergeResult);
  }
}
