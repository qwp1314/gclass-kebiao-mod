import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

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

class NativeBridge {
  static const MethodChannel _channel =
      MethodChannel('com.arousx.gdbtu_kebiao/native');

  static Future<LocalAppInfo> getAppInfo() async {
    if (kIsWeb) return LocalAppInfo.fallback;
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('getAppInfo');
      if (raw == null) return LocalAppInfo.fallback;
      return LocalAppInfo(
        versionName: (raw['versionName'] as String?) ?? '1.0.0',
        versionCode: (raw['versionCode'] as num?)?.toInt() ?? 1,
        cacheDir: (raw['cacheDir'] as String?) ?? '',
        deviceModel: (raw['deviceModel'] as String?) ?? 'Android',
        sdkInt: (raw['sdkInt'] as num?)?.toInt() ?? 0,
        ignoringBattery: (raw['ignoringBattery'] as bool?) ?? false,
      );
    } catch (_) {
      return LocalAppInfo.fallback;
    }
  }

  static Future<ApkInstallStatus> installApk(String filePath) async {
    if (kIsWeb) return ApkInstallStatus.unsupported;
    try {
      final res = await _channel.invokeMethod<String>(
        'installApk',
        {'filePath': filePath},
      );
      if (res == 'STARTED') return ApkInstallStatus.started;
      if (res == 'NEEDS_PERMISSION') return ApkInstallStatus.needsPermission;
      return ApkInstallStatus.failed;
    } catch (_) {
      return ApkInstallStatus.failed;
    }
  }

  static Future<bool> openBatterySettings() async {
    if (kIsWeb) return false;
    try {
      return await _channel.invokeMethod<bool>('openBatterySettings') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> openExactAlarmSettings() async {
    if (kIsWeb) return false;
    try {
      return await _channel.invokeMethod<bool>('openExactAlarmSettings') ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> openExternalUrl(String url) async {
    if (kIsWeb) return false;
    try {
      return await _channel.invokeMethod<bool>(
            'openExternalUrl',
            {'url': url},
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> openNotificationChannelSettings(String channelId) async {
    if (kIsWeb) return false;
    try {
      return await _channel.invokeMethod<bool>(
            'openNotificationChannelSettings',
            {'channelId': channelId},
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> openAppSettings() async {
    if (kIsWeb) return false;
    try {
      return await _channel.invokeMethod<bool>('openAppSettings') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Requests Android launcher to pin a desktop widget directly ('next' or 'today').
  static Future<PinWidgetStatus> pinWidget(String kind) async {
    if (kIsWeb) return PinWidgetStatus.unsupported;
    try {
      final res = await _channel.invokeMethod<String>(
        'pinWidget',
        {'kind': kind},
      );
      if (res == 'REQUESTED') return PinWidgetStatus.requested;
      if (res == 'UNSUPPORTED') return PinWidgetStatus.unsupported;
      return PinWidgetStatus.failed;
    } catch (_) {
      return PinWidgetStatus.failed;
    }
  }

  static Future<ReminderDiagnostics> getReminderDiagnostics() async {
    if (kIsWeb) return ReminderDiagnostics.fallback;
    try {
      final raw = await _channel
          .invokeMapMethod<String, dynamic>('getReminderDiagnostics');
      if (raw == null) return ReminderDiagnostics.fallback;
      return ReminderDiagnostics(
        notificationsEnabled: (raw['notificationsEnabled'] as bool?) ?? true,
        channelImportance: (raw['channelImportance'] as num?)?.toInt() ?? 4,
        channelHasSound: (raw['channelHasSound'] as bool?) ?? false,
        channelHasVibration: (raw['channelHasVibration'] as bool?) ?? false,
        ignoringBattery: (raw['ignoringBattery'] as bool?) ?? false,
        canExactAlarm: (raw['canExactAlarm'] as bool?) ?? false,
        hasCalendarPermission: (raw['hasCalendarPermission'] as bool?) ?? false,
        channelId: (raw['channelId'] as String?) ?? 'gclass_class_reminder_v3',
      );
    } catch (_) {
      return ReminderDiagnostics.fallback;
    }
  }

  static Future<bool> requestCalendarPermission() async {
    if (kIsWeb) return false;
    try {
      return await _channel.invokeMethod<bool>('requestCalendarPermission') ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<CalendarSyncResult> syncCalendarEvents(
    List<Map<String, dynamic>> events,
  ) async {
    if (kIsWeb) {
      return const CalendarSyncResult(status: 'UNSUPPORTED', syncedCount: 0);
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'syncCalendarEvents',
        {'events': events},
      );
      if (raw == null) {
        return const CalendarSyncResult(status: 'FAILED', syncedCount: 0);
      }
      return CalendarSyncResult(
        status: (raw['status'] as String?) ?? 'FAILED',
        syncedCount: (raw['syncedCount'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return const CalendarSyncResult(status: 'FAILED', syncedCount: 0);
    }
  }

  static Future<int> clearCalendarEvents() async {
    if (kIsWeb) return 0;
    try {
      return await _channel.invokeMethod<int>('clearCalendarEvents') ?? 0;
    } catch (_) {
      return 0;
    }
  }

  static Future<CalendarTestResult> scheduleCalendarTest() async {
    if (kIsWeb) {
      return const CalendarTestResult(status: 'UNSUPPORTED');
    }
    try {
      final raw = await _channel
          .invokeMapMethod<String, dynamic>('scheduleCalendarTest');
      if (raw == null) {
        return const CalendarTestResult(status: 'FAILED');
      }
      return CalendarTestResult(
        status: (raw['status'] as String?) ?? 'FAILED',
        secondsUntil: (raw['secondsUntil'] as num?)?.toInt() ?? 60,
      );
    } catch (_) {
      return const CalendarTestResult(status: 'FAILED');
    }
  }

  static Future<String> scheduleNativeAlarm({
    required int id,
    required String title,
    required String body,
    required int triggerAtMillis,
    bool persist = false,
  }) async {
    if (kIsWeb) return 'UNSUPPORTED';
    try {
      return await _channel.invokeMethod<String>(
            'scheduleNativeAlarm',
            {
              'id': id,
              'title': title,
              'body': body,
              'triggerAtMillis': triggerAtMillis,
              'persist': persist,
            },
          ) ??
          'FAILED';
    } catch (_) {
      return 'FAILED';
    }
  }

  static Future<int> replaceNativeAlarms(
    List<Map<String, dynamic>> alarms,
  ) async {
    if (kIsWeb) return 0;
    try {
      return await _channel.invokeMethod<int>(
            'replaceNativeAlarms',
            {'alarms': alarms},
          ) ??
          0;
    } catch (_) {
      return 0;
    }
  }

  static Future<void> cancelNativeAlarms() async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod<bool>('cancelNativeAlarms');
    } catch (_) {}
  }

  static Future<bool> showNativeNotificationNow({
    required int id,
    required String title,
    required String body,
  }) async {
    if (kIsWeb) return false;
    try {
      return await _channel.invokeMethod<bool>(
            'showNativeNotificationNow',
            {'id': id, 'title': title, 'body': body},
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }
}
