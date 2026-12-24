import 'package:flutter_test/flutter_test.dart';
import 'package:gdbtu_kebiao/application/app_controller.dart';
import 'package:gdbtu_kebiao/core/contracts/app_services.dart';
import 'package:gdbtu_kebiao/core/contracts/config_port.dart';
import 'package:gdbtu_kebiao/core/contracts/feedback_port.dart';
import 'package:gdbtu_kebiao/core/contracts/platform_port.dart';
import 'package:gdbtu_kebiao/core/contracts/reminder_port.dart';
import 'package:gdbtu_kebiao/core/contracts/timetable_store_port.dart';
import 'package:gdbtu_kebiao/core/contracts/update_port.dart';
import 'package:gdbtu_kebiao/core/contracts/widget_port.dart';
import 'package:gdbtu_kebiao/core/types/feedback_types.dart';
import 'package:gdbtu_kebiao/core/types/platform_results.dart';
import 'package:gdbtu_kebiao/core/types/update_types.dart';
import 'package:gdbtu_kebiao/models/app_config.dart';
import 'package:gdbtu_kebiao/models/sync_payload.dart';
import 'package:gdbtu_kebiao/models/timetable_state.dart';

AppRemoteConfig _config() => const AppRemoteConfig(
      schemaVersion: 1,
      configVersion: 'test',
      schoolId: 'gdbtu',
      schoolName: '广东工商职业技术大学',
      shortName: '广工商课表',
      urls: SchoolUrls(
        entryUrl: 'https://vpn.gdbtu.edu.cn/',
        casLoginMarker: '/cas/login',
        pcOriginPrefix: '',
        pcCasLoginUrl: '',
        pcHomeMarker: '/frame/homes.action',
        pcTimetableUrl: '',
        pcTimetableMarker: 'xkjg.wdkb.jsp',
        pcExamUrl: 'https://vpn.gdbtu.edu.cn/student/ksap.ksapb.html',
        pcExamMarker: 'ksap.ksapb.html',
        allowedScriptHosts: ['vpn.gdbtu.edu.cn'],
        parserScriptUrl: 'https://arousx.fun/kebiao/parser.js',
      ),
      semesterFallback: SemesterFallback(
        name: '2026-2027学年第一学期',
        startMonday: '2026-08-31',
        totalWeeks: 20,
      ),
      bellSchedule: [
        BellPeriod(
            period: 1,
            label: '第1节',
            section: '上午',
            start: '08:00',
            end: '08:45'),
      ],
    );

class _FakeConfig implements ConfigPort {
  @override
  Future<AppRemoteConfig> loadInitialConfig() async => _config();

  @override
  Future<String> loadParserScript() async => '// fake parser';

  @override
  Future<AppRemoteConfig?> refreshRemoteConfig() async => null;
}

class _FakeStore implements TimetableStorePort {
  TimetableData? saved;
  @override
  Future<TimetableData> loadTimetable(AppRemoteConfig config) async =>
      TimetableData.empty(config);

  @override
  Future<bool> saveTimetable(TimetableData data) async {
    saved = data;
    return true;
  }

  @override
  Future<void> clearTimetable() async {}
}

class _FakeWidgets implements WidgetPort {
  int syncCount = 0;
  @override
  Future<void> init() async {}

  @override
  Future<void> syncWidgets(TimetableData data, AppRemoteConfig config) async {
    syncCount++;
  }
}

class _FakeReminders implements ReminderPort {
  @override
  Future<void> init() async {}
  @override
  Future<bool> requestPermission() async => true;
  @override
  Future<int> rescheduleAll(TimetableData data, AppRemoteConfig config) async =>
      0;
  @override
  Future<TestReminderResult> scheduleTestNotification() async =>
      const TestReminderResult(ok: true, mode: 'IMMEDIATE', message: 'ok');
  @override
  Future<CalendarTestResult> scheduleCalendarTest() async =>
      const CalendarTestResult(status: 'OK');
  @override
  Future<CalendarSyncResult> syncSystemCalendar(
    TimetableData data,
    AppRemoteConfig config, {
    bool requestPerm = false,
  }) async =>
      const CalendarSyncResult(status: 'OK', syncedCount: 0);
  @override
  Future<void> clearSystemCalendar() async {}
}

class _NoopPlatform implements PlatformPort {
  @override
  Future<LocalAppInfo> getAppInfo() async => LocalAppInfo.fallback;
  @override
  Future<ReminderDiagnostics> getReminderDiagnostics() async =>
      ReminderDiagnostics.fallback;
  @override
  Future<bool> openAppSettings() async => true;
  @override
  Future<bool> openNotificationChannelSettings(String channelId) async => true;
  @override
  Future<bool> openBatterySettings() async => true;
  @override
  Future<bool> openExactAlarmSettings() async => true;
  @override
  Future<bool> openExternalUrl(String url) async => true;
  @override
  Future<PinWidgetStatus> pinWidget(String kind) async =>
      PinWidgetStatus.unsupported;
  @override
  Future<ApkInstallStatus> installApk(String filePath) async =>
      ApkInstallStatus.failed;
}

class _NoopUpdates implements UpdatePort {
  @override
  Future<UpdateCheckResult> checkForUpdate() async => const UpdateCheckResult(
        localInfo: LocalAppInfo.fallback,
        hasUpdate: false,
      );
  @override
  Future<String> downloadApk(
    ReleaseInfo release, {
    required DownloadProgress onProgress,
  }) async =>
      '';
}

class _NoopFeedback implements FeedbackPort {
  @override
  Future<List<MyFeedbackRecord>> loadHistory() async => const [];
  @override
  int countUnreadReplies(List<MyFeedbackRecord> list) => 0;
  @override
  Future<List<MyFeedbackRecord>> refreshReplies() async => const [];
  @override
  Future<List<MyFeedbackRecord>> markAllRepliesSeen() async => const [];
  @override
  Future<FeedbackSubmitResult> submit({
    required String category,
    required String message,
    required String contact,
    required String configVersion,
  }) async =>
      const FeedbackSubmitResult(ok: true, message: 'ok');
}

void main() {
  test('AppController 仅通过 Port 工作，替换基础设施实现无需改动应用层', () async {
    final store = _FakeStore();
    final widgets = _FakeWidgets();
    final controller = AppController(
      config: _FakeConfig(),
      timetableStore: store,
      widgets: widgets,
      reminders: _FakeReminders(),
    );

    await controller.initialize();
    expect(controller.isReady, isTrue);
    expect(controller.config.configVersion, 'test');
    expect(widgets.syncCount, 1);

    await controller.applySyncPayload(const SyncPayload(
      courses: [],
      unslottedCourses: [],
    ));
    expect(store.saved, isNotNull);
    expect(store.saved!.hasCompletedOnboarding, isTrue);
    expect(widgets.syncCount, greaterThanOrEqualTo(2));
    controller.dispose();
  });

  test('AppServices 聚合全部 Port，可整体替换为测试替身', () {
    final services = AppServices(
      config: _FakeConfig(),
      timetableStore: _FakeStore(),
      widgets: _FakeWidgets(),
      reminders: _FakeReminders(),
      platform: _NoopPlatform(),
      updates: _NoopUpdates(),
      feedback: _NoopFeedback(),
    );
    expect(services.config, isA<ConfigPort>());
    expect(services.timetableStore, isA<TimetableStorePort>());
    expect(services.widgets, isA<WidgetPort>());
    expect(services.reminders, isA<ReminderPort>());
    expect(services.platform, isA<PlatformPort>());
    expect(services.updates, isA<UpdatePort>());
    expect(services.feedback, isA<FeedbackPort>());
  });
}
