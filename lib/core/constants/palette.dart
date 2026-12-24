/// 课程/考试颜色槽位数量（与 UI 的 CoursePalette.presets 保持同步）。
/// 放在 core 常量层，让领域策略无需依赖 Flutter/UI 即可计算色号。
abstract final class CourseColorSlots {
  static const int count = 10;
}
