import '../../models/app_config.dart';
import '../../models/timetable_state.dart';

/// 桌面小组件同步契约。平台通道与 payload 结构封装在实现内部。
abstract interface class WidgetPort {
  Future<void> init();

  Future<void> syncWidgets(TimetableData data, AppRemoteConfig config);
}
