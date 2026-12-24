enum ApkInstallStatus {
  started,
  needsPermission,
  unsupported,
  failed,
}

enum PinWidgetStatus {
  requested,
  unsupported,
  failed,
}

class LocalAppInfo {
  final String versionName;
  final int versionCode;
  final String cacheDir;
  final String deviceModel;
  final int sdkInt;
  final bool ignoringBattery;

  const LocalAppInfo({
    required this.versionName,
    required this.versionCode,
    required this.cacheDir,
    required this.deviceModel,
    required this.sdkInt,
    required this.ignoringBattery,
  });

  static const fallback = LocalAppInfo(
    versionName: '1.0.1',
    versionCode: 2,
    cacheDir: '',
    deviceModel: 'Web / Desktop',
    sdkInt: 0,
    ignoringBattery: true,
  );
}

class ReminderDiagnostics {
  final bool notificationsEnabled;
  final int channelImportance;
  final bool channelHasSound;
  final bool channelHasVibration;
  final bool ignoringBattery;
  final bool canExactAlarm;
  final bool hasCalendarPermission;
  final String channelId;

  const ReminderDiagnostics({
    required this.notificationsEnabled,
    required this.channelImportance,
    required this.channelHasSound,
    required this.channelHasVibration,
    required this.ignoringBattery,
    required this.canExactAlarm,
    required this.hasCalendarPermission,
    required this.channelId,
  });

  bool get channelReady =>
      notificationsEnabled &&
      channelImportance >= 4 &&
      channelHasSound &&
      channelHasVibration;

  static const fallback = ReminderDiagnostics(
    notificationsEnabled: true,
    channelImportance: 4,
    channelHasSound: true,
    channelHasVibration: true,
    ignoringBattery: true,
    canExactAlarm: true,
    hasCalendarPermission: false,
    channelId: 'gclass_class_reminder_v3',
  );
}

class CalendarSyncResult {
  final String status; // OK, NO_PERMISSION, NO_CALENDAR, UNSUPPORTED, FAILED
  final int syncedCount;

  const CalendarSyncResult({
    required this.status,
    required this.syncedCount,
  });

  bool get isOk => status == 'OK';
}

class CalendarTestResult {
  final String status; // OK, NO_PERMISSION, NO_CALENDAR, UNSUPPORTED, FAILED
  final int secondsUntil;

  const CalendarTestResult({
    required this.status,
    this.secondsUntil = 60,
  });

  bool get isOk => status == 'OK';
}

class TestReminderResult {
  final bool ok;
  final String
      mode; // ALARM_CLOCK, EXACT, INEXACT, IMMEDIATE, UNSUPPORTED, FAILED
  final String message;

  const TestReminderResult({
    required this.ok,
    required this.mode,
    required this.message,
  });
}
