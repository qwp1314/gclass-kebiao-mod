import '../types/platform_results.dart';

/// 系统能力契约：权限页、通知渠道、桌面小组件快捷添加、APK 安装等。
abstract interface class PlatformPort {
  Future<LocalAppInfo> getAppInfo();

  Future<ReminderDiagnostics> getReminderDiagnostics();

  Future<bool> openAppSettings();

  Future<bool> openNotificationChannelSettings(String channelId);

  Future<bool> openBatterySettings();

  Future<bool> openExactAlarmSettings();

  Future<bool> openExternalUrl(String url);

  Future<PinWidgetStatus> pinWidget(String kind);

  Future<ApkInstallStatus> installApk(String filePath);
}
