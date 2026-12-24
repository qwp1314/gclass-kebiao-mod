import '../core/contracts/app_services.dart';
import '../services/config_service.dart';
import '../services/notification_service.dart';
import '../services/storage_service.dart';
import '../services/widget_service.dart';
import 'gateways/feedback_gateway.dart';
import 'gateways/platform_gateway.dart';
import 'gateways/update_gateway.dart';

/// 生产环境唯一组装点：把基础设施实现注入统一 Port。
/// UI / 应用层只依赖 Port，替换底层实现时无须改动调用方。
AppServices buildProductionServices() {
  return AppServices(
    config: ConfigService(),
    timetableStore: StorageService(),
    widgets: WidgetService(),
    reminders: NotificationService(),
    platform: const NativePlatformGateway(),
    updates: const UpdateGateway(),
    feedback: const FeedbackGateway(),
  );
}
