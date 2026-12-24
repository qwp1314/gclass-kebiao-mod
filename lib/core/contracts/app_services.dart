import 'config_port.dart';
import 'feedback_port.dart';
import 'platform_port.dart';
import 'reminder_port.dart';
import 'timetable_store_port.dart';
import 'update_port.dart';
import 'widget_port.dart';

/// 应用层与基础设施之间的组合包。
/// 外部模块只依赖各 Port，替换实现时无需修改调用方。
class AppServices {
  final ConfigPort config;
  final TimetableStorePort timetableStore;
  final WidgetPort widgets;
  final ReminderPort reminders;
  final PlatformPort platform;
  final UpdatePort updates;
  final FeedbackPort feedback;

  const AppServices({
    required this.config,
    required this.timetableStore,
    required this.widgets,
    required this.reminders,
    required this.platform,
    required this.updates,
    required this.feedback,
  });
}
