import 'package:flutter/material.dart';
import '../../models/app_config.dart';
import '../../models/course.dart';
import '../theme/app_theme.dart';

class CourseDetailSheet extends StatelessWidget {
  final CourseItem course;
  final AppRemoteConfig config;
  final VoidCallback onEdit;
  final VoidCallback onHideOrDelete;
  final VoidCallback? onExemptWholeCourse;

  const CourseDetailSheet({
    super.key,
    required this.course,
    required this.config,
    required this.onEdit,
    required this.onHideOrDelete,
    this.onExemptWholeCourse,
  });

  static const _weekdays = ['', '周一', '周二', '周三', '周四', '周五', '周六', '周日'];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = CoursePalette.of(course.colorIndex);
    final scheme = Theme.of(context).colorScheme;
    final periodLabel = course.startPeriod == course.endPeriod
        ? '第${course.startPeriod}节'
        : '第${course.startPeriod}-${course.endPeriod}节';
    final timeRange =
        config.timeRangeLabel(course.startPeriod, course.endPeriod);

    final tags = <String>[
      if (course.source == CourseSource.manual)
        '手动添加'
      else if (course.isEditedByUser)
        '教务同步 · 已微调'
      else
        '教务同步',
      if (course.courseType.isNotEmpty) course.courseType,
    ];

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.25),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Text(
              course.name,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              children: tags.map((tag) {
                final isRetakeTag = tag.contains('重修') || tag.contains('补修');
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: isRetakeTag
                        ? AppColors.accentSoft(context)
                        : (isDark ? palette.bgDark : palette.bgLight),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    tag,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: isRetakeTag
                          ? AppColors.accent(context)
                          : (isDark ? palette.fgDark : palette.fgLight),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 18),
            _infoRow(
              context,
              '时间',
              '${_weekdays[course.dayOfWeek]} $periodLabel（$timeRange）',
            ),
            _infoRow(
              context,
              '教室',
              course.location.isEmpty ? '地点待定' : course.location,
            ),
            if (course.teacher.isNotEmpty)
              _infoRow(context, '教师', course.teacher),
            _infoRow(
              context,
              '周次',
              course.weeksText.isEmpty
                  ? CourseItem.formatWeeksLabel(course.weeks)
                  : course.weeksText,
            ),
            if (course.credits.isNotEmpty || course.courseCode.isNotEmpty)
              _infoRow(
                context,
                '课程',
                [
                  if (course.courseCode.isNotEmpty) course.courseCode,
                  if (course.credits.isNotEmpty) '${course.credits} 学分',
                ].join(' · '),
              ),
            if (course.note.isNotEmpty)
              _infoRow(context, '备注', course.note),
            const SizedBox(height: 18),
            if (onExemptWholeCourse != null &&
                course.source == CourseSource.synced) ...[
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    onExemptWholeCourse!();
                  },
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    side: BorderSide(color: AppColors.hairline(context)),
                  ),
                  icon: const Icon(Icons.hearing_disabled_rounded, size: 17),
                  label: const Text('整门课设为免听（全周隐藏且不提醒）'),
                ),
              ),
              const SizedBox(height: 10),
            ],
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      Navigator.of(context).pop();
                      onHideOrDelete();
                    },
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      side: BorderSide(color: AppColors.hairline(context)),
                    ),
                    child: Text(
                      course.source == CourseSource.manual ? '删除课程' : '仅隐藏此时段',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: () {
                      Navigator.of(context).pop();
                      onEdit();
                    },
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    child: const Text('编辑微调'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _infoRow(BuildContext context, String label, String value) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 46,
            child: Text(
              label,
              style: TextStyle(fontSize: 13.5, color: scheme.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}
