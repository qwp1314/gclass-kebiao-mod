import '../../core/contracts/platform_port.dart';
import '../../services/native_bridge.dart';

/// 把现有静态 NativeBridge 适配为可注入的 PlatformPort。
/// 内部仍走 MethodChannel，替换平台实现时不影响 UI / 应用层。
class NativePlatformGateway implements PlatformPort {
  const NativePlatformGateway();

  @override
  Future<LocalAppInfo> getAppInfo() => NativeBridge.getAppInfo();

  @override
  Future<ReminderDiagnostics> getReminderDiagnostics() =>
      NativeBridge.getReminderDiagnostics();

  @override
  Future<bool> openAppSettings() => NativeBridge.openAppSettings();

  @override
  Future<bool> openNotificationChannelSettings(String channelId) =>
      NativeBridge.openNotificationChannelSettings(channelId);

  @override
  Future<bool> openBatterySettings() => NativeBridge.openBatterySettings();

  @override
  Future<bool> openExactAlarmSettings() =>
      NativeBridge.openExactAlarmSettings();

  @override
  Future<bool> openExternalUrl(String url) => NativeBridge.openExternalUrl(url);

  @override
  Future<PinWidgetStatus> pinWidget(String kind) =>
      NativeBridge.pinWidget(kind);

  @override
  Future<ApkInstallStatus> installApk(String filePath) =>
      NativeBridge.installApk(filePath);
}
