import '../../core/constants/palette.dart';
import '../../models/course.dart';
import '../../models/exam.dart';
import '../../models/sync_payload.dart';

/// 考试相关纯规则：颜色分配与教务考试合并。
/// 不依赖 Flutter、存储或平台能力，可独立测试。
class ExamPolicy {
  static int? courseColorForSubject(String subject, List<CourseItem> courses) {
    final norm = ExamItem.normalizeName(subject);
    if (norm.isEmpty) return null;
    for (final c in courses) {
      if (ExamItem.normalizeName(c.name) == norm) return c.colorIndex;
    }
    return null;
  }

  /// 考试颜色跟课表同一套逻辑：同科目直接沿用课表颜色；否则在 10 套里
  /// 依次取第一个未被其它考试占用的色号，保证不同考试颜色尽量不撞。
  static int resolveColorIndex({
    required String subject,
    required List<CourseItem> courses,
    required Iterable<ExamItem> visibleExams,
    int? preferred,
    String? ignoreId,
  }) {
    final matched = courseColorForSubject(subject, courses);
    if (matched != null) return matched;
    final used = <int>{
      for (final e in visibleExams)
        if (e.id != ignoreId) e.colorIndex,
    };
    if (preferred != null && !used.contains(preferred)) return preferred;
    for (var i = 0; i < CourseColorSlots.count; i++) {
      if (!used.contains(i)) return i;
    }
    return CourseItem.defaultColorIndexForName(subject);
  }

  static List<ExamItem> mergeSyncedExams({
    required List<ExamItem> currentExams,
    required SyncPayload payload,
    required List<CourseItem> mergedCourses,
  }) {
    final prevSynced = <String, ExamItem>{
      for (final e in currentExams)
        if (e.source == ExamSource.synced) e.id: e,
    };
    final manual = currentExams.where((e) => e.source == ExamSource.manual).map(
      (e) {
        if (e.colorPinned) return e;
        final matched = courseColorForSubject(e.subject, mergedCourses);
        return matched != null ? e.copyWith(colorIndex: matched) : e;
      },
    ).toList();
    if (!payload.examsFound) {
      // 本次没识别到教务考试页时保留上次同步到的考试，避免一次失败同步清空。
      return [...manual, ...prevSynced.values];
    }
    final used = <int>{for (final e in manual) e.colorIndex};
    final incoming = <ExamItem>[];
    final seenIds = <String>{};
    for (final raw in payload.exams) {
      if (raw.subject.trim().isEmpty || raw.dateOnly == null) continue;
      // 同一场考试出现在多个轮次时解析器按轮次去重、id 却相同，这里再去重，
      // 避免列表里出现两条同 id（编辑/删除按 id 定位会串）。
      if (!seenIds.add(raw.id)) continue;
      final prev = prevSynced[raw.id];
      // 用户编辑过或删除（墓碑）过的同步考试保留用户版本，不被教务数据覆盖/复活。
      if (prev != null && (prev.isEditedByUser || prev.isHidden)) {
        used.add(prev.colorIndex);
        incoming.add(prev);
        continue;
      }
      int? color;
      if (prev != null && prev.colorPinned) {
        color = prev.colorIndex.abs() % CourseColorSlots.count;
      } else {
        color = courseColorForSubject(raw.subject, mergedCourses);
      }
      if (color == null) {
        final oldColor = prev?.colorIndex;
        if (oldColor != null && !used.contains(oldColor)) {
          color = oldColor;
        } else {
          for (var i = 0; i < CourseColorSlots.count; i++) {
            if (!used.contains(i)) {
              color = i;
              break;
            }
          }
          color ??= raw.colorIndex;
        }
      }
      used.add(color);
      incoming.add(raw.copyWith(
        colorIndex: color,
        colorPinned: prev?.colorPinned ?? false,
        source: ExamSource.synced,
      ));
    }
    return [...manual, ...incoming];
  }
}
