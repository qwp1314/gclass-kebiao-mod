# GClass 课刻 · 二改与工程说明

本仓库是 [ArousX/gdbtu-kebiao](https://github.com/ArousX/gdbtu-kebiao) 的非官方二改版，按上游 **GPL-3.0** 协议分发并保留原作者署名。最初从重做 Android 液体玻璃桌面组件起步，现已演进为包含课表同步、考试安排、学期 / 周数 / 作息读取与组件体验维护的完整分支。

> 日常使用说明、下载方式和本地构建请优先看主文档 [README.md](README.md)。

## 相对上游的主要改动

| 方向 | 当前实现 |
| --- | --- |
| 桌面组件视觉 | 液体玻璃浅色 / 深色双主题，26dp 圆角、多层内高光与双描边；组件跟随系统深浅色切换 |
| 4×2 大卡 | 可滚动今日 / 明日课程列表，整分钟刷新；今日 / 明日两页同步平移切换，静止帧不重播动画；增加卡片厚度层次，移除陀螺仪倾斜 |
| 2×2 小卡 | 实时选正在上或下一节课，显示教室、时段与倒计时；整分钟自刷新 |
| 刷新与添加 | 单节拍器统一刷新两张卡；长按图标「添加组件」或设置页一键唤起系统组件授权 |
| 课表导入 | 接入教务同源列表接口（GBK 解码），同时保留二维表兜底与课表直连页兜底 |
| 同步元数据 | 自动读取学期、当前教学周、总周数与第 1 周周一日期，不再固定 20 周；读取并匹配校区作息 |
| 考试安排 | 新增独立考试页，支持多学期 / 多轮次读取、同源 fetch 兜底、日期按原文读取、倒计时、筛选、编辑选色与删除墓碑 |
| 课表交互 | 周表长按拖拽只改当周（支持周末自动展开）、玻璃滚轮选周、滚动位置保留、非本周课程幽灵显示 |
| 提醒与日历 | 系统日历托管、本地课前通知、精准闹钟 / 电池优化体检与课前分钟数选择 |
| 校区作息 | 星湖 11 节、大旺 10 节（大旺删除原第 11 节），支持自动匹配与自定义覆盖 |
| 入口与更新 | 移除「关于制作者」入口；应用内更新改为读取本仓库 GitHub Releases；反馈改为提交到本仓库 Issues |
| 版本管理 | 正式版 `vX.Y.Z+code`；测试版从正式版后追加数字递增（如 `v2.3.2.1`） |

## 桌面组件实现要点

- 源码位于 `glass-widgets/android/`，在 `flutter create` 之后由 `tools/integrate_glass_widgets.py` 并入 `android/`，并由 `scripts/prepare_native.mjs` 提供 Android 平台基础配置。
- 大卡采用单层容器 + 双页同步平移结构，只更新内容不重播切页动画；静止帧不复位当前显示的 flipper，避免桌面刷新时闪回。
- 组件数据由 App 写入 `HomeWidgetPreferences`（大卡列表与下一节课字段），原生端只读渲染；App 与组件通过节拍器刷新保持时间一致。
- 如遇华为等桌面的一键添加限制，可在系统权限中允许「桌面快捷方式」，或回到桌面双指捏合 → 添加小组件 → 搜索「GClass」手动添加。

## 发布流程

1. 更新 `pubspec.yaml` 的 `version`、`version_name.txt`（本地使用）与 `RELEASE_NOTES.md`。
2. 运行回归测试：
   ```bash
   node test/parser_test.mjs
   flutter analyze --no-pub
   flutter test --no-pub
   ```
3. 推送代码并创建 tag（例如 `git tag v2.3.2+198 && git push origin 'refs/tags/v2.3.2+198'`）。
4. GitHub Actions 自动执行测试、构建 Android Release APK，并用 `RELEASE_NOTES.md` 创建本仓库的 GitHub Release。

## 免责

本项目为非官方改版，与广东工商职业技术大学官方及原作者 ArousX 无关；教务页面若改版可能需要更新 `assets/config/parser.js`。软件按「现状（AS IS）」提供，详见 [LICENSE](LICENSE)。