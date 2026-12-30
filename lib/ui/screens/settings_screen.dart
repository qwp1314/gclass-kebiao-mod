import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../application/app_scope.dart';
import '../../core/contracts/feedback_port.dart';
import '../../core/contracts/platform_port.dart';
import '../../core/contracts/update_port.dart';
import '../../core/types/platform_results.dart';
import '../../core/types/update_types.dart';
import '../../models/app_config.dart';
import '../../models/timetable_state.dart';
import '../widgets/bell_schedule_editor_sheet.dart';
import '../widgets/feedback_sheet.dart';
import '../widgets/rubber_segment.dart';
import '../widgets/update_dialog.dart';

class SettingsScreen extends StatefulWidget {
  final TimetableData data;
  final AppRemoteConfig config;
  final ValueChanged<bool> onReminderToggled;
  final Future<CalendarSyncResult> Function(bool enabled)
      onCalendarReminderToggled;
  final ValueChanged<int> onReminderMinutesChanged;
  final ValueChanged<bool> onLiveWindowToggled;
  final ValueChanged<int> onLiveWindowLeadChanged;
  final Future<TestReminderResult> Function() onSendTestReminder;
  final Future<CalendarTestResult> Function() onSendCalendarTestReminder;
  final ValueChanged<bool> onShowNonCurrentWeekChanged;
  final ValueChanged<String> onStartMondayChanged;
  final ValueChanged<String> onCampusChanged;
  final ValueChanged<List<BellPeriod>?> onCustomBellScheduleChanged;
  final ValueChanged<String> onUnexemptCourse;
  final VoidCallback onRestoreHiddenCourses;
  final VoidCallback onCheckRemoteConfig;
  final VoidCallback onResync;
  final VoidCallback onReplayOnboarding;
  final VoidCallback onClearData;

  const SettingsScreen({
    super.key,
    required this.data,
    required this.config,
    required this.onReminderToggled,
    required this.onCalendarReminderToggled,
    required this.onReminderMinutesChanged,
    required this.onLiveWindowToggled,
    required this.onLiveWindowLeadChanged,
    required this.onSendTestReminder,
    required this.onSendCalendarTestReminder,
    required this.onShowNonCurrentWeekChanged,
    required this.onStartMondayChanged,
    required this.onCampusChanged,
    required this.onCustomBellScheduleChanged,
    required this.onUnexemptCourse,
    required this.onRestoreHiddenCourses,
    required this.onCheckRemoteConfig,
    required this.onResync,
    required this.onReplayOnboarding,
    required this.onClearData,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen>
    with WidgetsBindingObserver {
  static String? _autoPromptedVersion;

  LocalAppInfo _appInfo = LocalAppInfo.fallback;
  ReminderDiagnostics _diag = ReminderDiagnostics.fallback;
  ReleaseInfo? _availableUpdate;
  int _unreadFeedbackReplies = 0;
  bool _checkingUpdate = false;
  // 设置列表滚动控制器：驱动条目右进右出偏移。
  final ScrollController _scrollController = ScrollController();
  bool _syncingCalendar = false;
  bool _servicesBound = false;
  late FeedbackPort _feedback;
  late PlatformPort _platform;
  late UpdatePort _updates;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_servicesBound) return;
    _servicesBound = true;
    final services = AppScope.of(context);
    _feedback = services.feedback;
    _platform = services.platform;
    _updates = services.updates;
    _loadAppInfo();
    _checkUpdateOnSettingsEntry();
    _checkFeedbackReplies();
  }

  Future<void> _checkFeedbackReplies() async {
    final list = await _feedback.refreshReplies();
    if (!mounted) return;
    setState(() {
      _unreadFeedbackReplies = _feedback.countUnreadReplies(list);
    });
  }

  Future<void> _checkUpdateOnSettingsEntry() async {
    final res = await _updates.checkForUpdate();
    if (!mounted) return;
    setState(() {
      _appInfo = res.localInfo;
      _availableUpdate = res.hasUpdate ? res.remote : null;
    });
    if (res.hasUpdate &&
        res.remote != null &&
        _autoPromptedVersion != res.remote!.version) {
      _autoPromptedVersion = res.remote!.version;
      await showUpdateDialog(
        context,
        release: res.remote!,
        localInfo: res.localInfo,
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadAppInfo();
    }
  }

  Future<void> _loadAppInfo() async {
    final results = await Future.wait([
      _platform.getAppInfo(),
      _platform.getReminderDiagnostics(),
    ]);
    if (mounted) {
      setState(() {
        _appInfo = results[0] as LocalAppInfo;
        _diag = results[1] as ReminderDiagnostics;
      });
    }
  }

  Future<void> _handleCalendarToggle(bool enabled) async {
    if (_syncingCalendar) return;
    setState(() => _syncingCalendar = true);
    final res = await widget.onCalendarReminderToggled(enabled);
    await _loadAppInfo();
    if (!mounted) return;
    setState(() => _syncingCalendar = false);

    final String msg;
    if (!enabled) {
      msg = '已关闭并清空系统日历中的「GClass」课程日程';
    } else if (res.isOk) {
      msg = res.syncedCount > 0
          ? '已写入 ${res.syncedCount} 节近期课程到系统日历，开课前 ${widget.data.reminderMinutesBefore} 分钟将由系统日历准点响铃弹窗'
          : '已开启系统日历托管，同步课表后将自动写入系统日历';
    } else if (res.status == 'NO_PERMISSION') {
      msg = '未授予日历权限，请在系统弹窗或应用权限中允许「日历」读写';
    } else if (res.status == 'UNSUPPORTED') {
      msg = '系统日历同步仅支持 Android 手机端';
    } else {
      msg = '写入系统日历失败，请检查手机自带日历应用是否已启用';
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        duration: const Duration(seconds: 4),
        action: res.status == 'NO_PERMISSION'
            ? SnackBarAction(
                label: '去授权',
                onPressed: () => _platform.openAppSettings(),
              )
            : null,
      ),
    );
  }

  Future<void> _checkAppUpdate() async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    final res = await _updates.checkForUpdate();
    if (!mounted) return;
    setState(() {
      _checkingUpdate = false;
      _appInfo = res.localInfo;
      _availableUpdate = res.hasUpdate ? res.remote : null;
    });

    if (res.hasUpdate && res.remote != null) {
      await showUpdateDialog(
        context,
        release: res.remote!,
        localInfo: res.localInfo,
      );
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res.error ?? '当前已是最新版本 v${res.localInfo.versionName}',
        ),
      ),
    );
  }

  void _showPinWidgetSheet(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '一键添加桌面小组件',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text(
                  '选择一款样式直接添加到手机桌面，不进 App 也能随时看教室和下节倒计时：',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 14),
                Card(
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.view_agenda_outlined),
                        title: const Text('今日课表（推荐 · 宽卡）'),
                        subtitle: const Text('展示今日最多 3 节剩余课程，课后自动切明日预告'),
                        trailing: const Icon(Icons.add_circle_outline_rounded),
                        onTap: () => _pinWidgetFromSheet(ctx, 'today', '今日课表'),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.crop_square_rounded),
                        title: const Text('下一节课（小巧 · 方卡）'),
                        subtitle: const Text('紧凑展示下一节课程名、教室与上课时间'),
                        trailing: const Icon(Icons.add_circle_outline_rounded),
                        onTap: () => _pinWidgetFromSheet(ctx, 'next', '下一节课'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  '提示：小米/红米/OPPO/vivo/华为等国产桌面可能默认拦截一键添加；如点击后未弹窗，点下方打开权限开启「桌面快捷方式」，或回到桌面双指捏合 → 添加小组件 → 搜索「GClass」手动拖放。',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      _platform.openAppSettings();
                    },
                    icon: const Icon(Icons.admin_panel_settings_outlined,
                        size: 18),
                    label: const Text('打开应用权限设置（开启桌面快捷方式）'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _pinWidgetFromSheet(
    BuildContext sheetCtx,
    String kind,
    String label,
  ) async {
    final status = await _platform.pinWidget(kind);
    if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
    if (!mounted) return;
    final msg = switch (status) {
      PinWidgetStatus.requested =>
        '已发起添加「$label」：若未弹出确认窗或桌面没出现，请开启「桌面快捷方式」权限或回桌面双指捏合手动添加',
      PinWidgetStatus.unsupported =>
        '当前桌面不支持一键唤起，请回到桌面双指捏合 → 小组件 → 找到「GClass」手动拖放',
      PinWidgetStatus.failed => '唤起失败，请回到桌面手动添加「GClass」小组件',
    };
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        duration: const Duration(seconds: 5),
        action: SnackBarAction(
          label: '去开权限',
          onPressed: () => _platform.openAppSettings(),
        ),
      ),
    );
  }

  Future<void> _showReminderKeepAliveSheet(BuildContext context) async {
    await _loadAppInfo();
    if (!context.mounted) return;
    final scheme = Theme.of(context).colorScheme;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            Future<void> refreshSheet() async {
              await _loadAppInfo();
              if (ctx.mounted) setSheetState(() {});
            }

            final diag = _diag;
            final channelStatusText = diag.channelReady
                ? '已开启横幅、响铃与震动'
                : '系统默认关掉了部分提醒项（${!diag.notificationsEnabled ? '总通知' : ''}${!diag.channelHasSound ? ' 铃声' : ''}${!diag.channelHasVibration ? ' 震动' : ''}${diag.channelImportance < 4 ? ' 横幅' : ''}），点此一键补开';

            return SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '提醒体检与后台防拦截测试',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '国产系统对独立 App 通知管控较严：最省心的方式是开启「托管到系统日历提醒」（天生带横幅、响铃与震动）；若使用 App 本地提醒，请确保下方各项亮绿勾：',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Card(
                      child: Column(
                        children: [
                          ListTile(
                            leading: const Icon(Icons.event_available_rounded),
                            title: const Text('系统日历提醒权限（最稳推荐）'),
                            subtitle: Text(
                              diag.hasCalendarPermission
                                  ? '已授权 · 系统日历自带横幅、响铃、震动且不杀后台'
                                  : '点此授权，开启后彻底免去手动调通知设置',
                            ),
                            trailing: Icon(
                              diag.hasCalendarPermission
                                  ? Icons.check_circle_rounded
                                  : Icons.chevron_right_rounded,
                              color: diag.hasCalendarPermission
                                  ? const Color(0xFF22C55E)
                                  : null,
                            ),
                            onTap: () async {
                              await _handleCalendarToggle(true);
                              await refreshSheet();
                            },
                          ),
                          const Divider(height: 1),
                          ListTile(
                            leading:
                                const Icon(Icons.notifications_active_rounded),
                            title: const Text('App 通知横幅、铃声与震动'),
                            subtitle: Text(channelStatusText.trim()),
                            trailing: Icon(
                              diag.channelReady
                                  ? Icons.check_circle_rounded
                                  : Icons.warning_amber_rounded,
                              color: diag.channelReady
                                  ? const Color(0xFF22C55E)
                                  : const Color(0xFFF59E0B),
                            ),
                            onTap: () async {
                              await _platform.openNotificationChannelSettings(
                                diag.channelId,
                              );
                              await Future<void>.delayed(
                                const Duration(milliseconds: 500),
                              );
                              await refreshSheet();
                            },
                          ),
                          const Divider(height: 1),
                          ListTile(
                            leading: const Icon(Icons.battery_saver_rounded),
                            title: const Text('允许后台无限制运行'),
                            subtitle: Text(
                              diag.ignoringBattery
                                  ? '已加入系统电池优化白名单'
                                  : '点此将 GClass加入电池优化白名单',
                            ),
                            trailing: Icon(
                              diag.ignoringBattery
                                  ? Icons.check_circle_rounded
                                  : Icons.chevron_right_rounded,
                              color: diag.ignoringBattery
                                  ? const Color(0xFF22C55E)
                                  : null,
                            ),
                            onTap: () async {
                              await _platform.openBatterySettings();
                              await Future<void>.delayed(
                                const Duration(milliseconds: 500),
                              );
                              await refreshSheet();
                            },
                          ),
                          const Divider(height: 1),
                          ListTile(
                            leading: const Icon(Icons.alarm_on_rounded),
                            title: const Text('开启精准定时闹钟'),
                            subtitle: Text(
                              diag.canExactAlarm
                                  ? '已授予精准闹钟权限'
                                  : '未开启时系统会把 5 秒/课前提醒延迟 5–15 分钟',
                            ),
                            trailing: Icon(
                              diag.canExactAlarm
                                  ? Icons.check_circle_rounded
                                  : Icons.warning_amber_rounded,
                              color: diag.canExactAlarm
                                  ? const Color(0xFF22C55E)
                                  : const Color(0xFFF59E0B),
                            ),
                            onTap: () async {
                              await _platform.openExactAlarmSettings();
                              await Future<void>.delayed(
                                const Duration(milliseconds: 500),
                              );
                              await refreshSheet();
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: () async {
                          final res = await widget.onSendCalendarTestReminder();
                          await refreshSheet();
                          if (ctx.mounted) Navigator.of(ctx).pop();
                          if (mounted) {
                            final msg = res.isOk
                                ? '已写入系统日历测试日程，约 ${res.secondsUntil} 秒后系统日历将自动弹横幅并响铃震动（可直接回桌面或锁屏等待）'
                                : res.status == 'NO_PERMISSION'
                                    ? '请先授予日历权限后再测试系统日历提醒'
                                    : '写入系统日历测试日程失败';
                            ScaffoldMessenger.of(this.context).showSnackBar(
                              SnackBar(
                                content: Text(msg),
                                duration: const Duration(seconds: 5),
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.event_available_rounded),
                        label: const Text('测试系统日历提醒（约 1 分钟后 · 推荐）'),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final res = await widget.onSendTestReminder();
                          if (ctx.mounted) Navigator.of(ctx).pop();
                          if (mounted) {
                            ScaffoldMessenger.of(this.context).showSnackBar(
                              SnackBar(
                                content: Text(res.message),
                                duration: const Duration(seconds: 5),
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.notifications_active_outlined),
                        label: const Text('测试 App 原生 5 秒后提醒'),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _pickStartMonday(BuildContext context) async {
    final initial = widget.data.startMondayDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2024, 1, 1),
      lastDate: DateTime(2032, 12, 31),
      helpText: '选择本学期第 1 周的周一日期',
    );
    if (picked == null) return;
    final monday = picked.subtract(Duration(days: picked.weekday - 1));
    final formatted =
        '${monday.year.toString().padLeft(4, '0')}-${monday.month.toString().padLeft(2, '0')}-${monday.day.toString().padLeft(2, '0')}';
    widget.onStartMondayChanged(formatted);
  }

  Future<void> _showBellScheduleSheet(BuildContext context) async {
    final result = await showBellScheduleEditorSheet(
      context,
      campusId: widget.data.campusId,
      currentSchedule: widget.config.bellSchedule,
      campusDefaultSchedule:
          widget.config.defaultScheduleForCampus(widget.data.campusId),
      isCustomized: widget.data.hasCustomBellSchedule,
    );
    if (result == null || !context.mounted) return;
    widget.onCustomBellScheduleChanged(
      result.resetToDefault ? null : result.customSchedule,
    );
  }

  /// 导出课表：把当前 TimetableData 完整 JSON 复制到剪贴板，
  /// 供粘贴发送后喂给电脑端工具（如桌面灵动岛课表插件）。
  /// toJson 不含账号密码等凭据字段；顶层保留原始字段，
  /// 只附加导出元信息，接收端可直接按原结构解析。
  Future<void> _exportTimetable() async {
    final data = widget.data;
    final payload = <String, dynamic>{
      ...data.toJson(),
      '_exportedFrom': 'gclass-kebiao-mod',
      '_exportedAt': DateTime.now().toIso8601String(),
    };
    try {
      await Clipboard.setData(ClipboardData(text: jsonEncode(payload)));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('复制失败，请重试')),
      );
      return;
    }
    if (!mounted) return;
    final count = data.courses.length;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(count == 0
            ? '已复制，但当前课表是空的（0 门课程），请先同步教务课表再导出'
            : '已复制课表 JSON（$count 门课程），粘贴发送即可'),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final config = widget.config;
    final hiddenCount = data.courses.where((c) => c.isHidden).length;
    final syncedTime = data.lastSyncedAt;
    final syncedLabel = syncedTime == null
        ? '尚未同步'
        : '${syncedTime.month}月${syncedTime.day}日 '
            '${syncedTime.hour.toString().padLeft(2, '0')}:${syncedTime.minute.toString().padLeft(2, '0')}';

    return Scaffold(
      appBar: AppBar(title: const Text('课表设置')),
      body: ListView(
        controller: _scrollController,
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          _StaggerIn(
              index: 0,
              child: _RowShift(
                  scrollController: _scrollController,
                  child: _sectionTitle(context, '课前提醒'))),
          _StaggerIn(
              index: 0,
              child: Card(
                child: Column(
                  children: _shiftRows([
                    SwitchListTile(
                      title: const Text('托管到系统日历提醒（推荐）'),
                      subtitle: Text(
                        _syncingCalendar
                            ? '正在写入专属「GClass」系统日历...'
                            : '写入专属系统日历，杀后台/重启必弹横幅、响铃与震动，适配流体云/实况窗',
                      ),
                      value: data.calendarReminderEnabled,
                      onChanged:
                          _syncingCalendar ? null : _handleCalendarToggle,
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      title: const Text('开启 App 本地课前通知'),
                      subtitle: const Text('由原生系统闹钟唤醒推送（含上课与考试提醒）'),
                      value: data.reminderEnabled,
                      onChanged: widget.onReminderToggled,
                    ),
                    if (data.reminderEnabled || data.calendarReminderEnabled)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 2, 16, 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '提前提醒时长',
                              style: TextStyle(fontSize: 12.5),
                            ),
                            const SizedBox(height: 8),
                            RubberSegment<int>(
                              expand: true,
                              height: 36,
                              fontSize: 12.5,
                              radius: 10,
                              inset: 3,
                              items: const [
                                RubberSegmentItem(value: 10, label: '10分'),
                                RubberSegmentItem(value: 15, label: '15分'),
                                RubberSegmentItem(value: 20, label: '20分'),
                                RubberSegmentItem(value: 30, label: '30分'),
                              ],
                              value: data.reminderMinutesBefore,
                              onChanged: widget.onReminderMinutesChanged,
                            ),
                          ],
                        ),
                      ),
                    const Divider(height: 1),
                    SwitchListTile(
                      title: const Text('实况窗 / 常驻倒计时'),
                      subtitle: Text(
                        !_diag.notificationsEnabled
                            ? '系统通知权限未开启，开启后才能显示实况窗'
                            : '课前挂到状态栏胶囊与锁屏（华为实况窗），无权益时以常驻通知显示倒计时',
                      ),
                      value: data.liveWindowEnabled,
                      onChanged: widget.onLiveWindowToggled,
                    ),
                    if (data.liveWindowEnabled)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 2, 16, 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '实况窗提前出现',
                              style: TextStyle(fontSize: 12.5),
                            ),
                            const SizedBox(height: 8),
                            RubberSegment<int>(
                              expand: true,
                              height: 36,
                              fontSize: 12.5,
                              radius: 10,
                              inset: 3,
                              items: const [
                                RubberSegmentItem(value: 15, label: '15分'),
                                RubberSegmentItem(value: 30, label: '30分'),
                                RubberSegmentItem(value: 60, label: '60分'),
                              ],
                              value: data.liveWindowLeadMinutes,
                              onChanged: widget.onLiveWindowLeadChanged,
                            ),
                          ],
                        ),
                      ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.notifications_active_outlined),
                      title: const Text('提醒体检与测试'),
                      subtitle: const Text('实时检测系统日历、横幅铃声、电池白名单并测试弹窗'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => _showReminderKeepAliveSheet(context),
                    ),
                  ]),
                ),
              )),
          const SizedBox(height: 16),
          _StaggerIn(
              index: 1,
              child: _RowShift(
                  scrollController: _scrollController,
                  child: _sectionTitle(context, '校历与显示'))),
          _StaggerIn(
              index: 1,
              child: Card(
                child: Column(
                  children: _shiftRows([
                    ListTile(
                      leading: const Icon(Icons.calendar_month_outlined),
                      title: const Text('当前学期'),
                      subtitle: Text(data.semesterName),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.event_note_outlined),
                      title: const Text('第 1 周周一日期'),
                      subtitle: Text(
                          '${data.semesterStartMonday}（共 ${data.totalWeeks} 周）'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => _pickStartMonday(context),
                    ),
                    const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.location_city_rounded, size: 19),
                              const SizedBox(width: 8),
                              const Text(
                                '所属校区作息',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const Spacer(),
                              Text(
                                '${config.periodOf(1)?.start ?? "08:00"} 上午 · ${config.periodOf(5)?.start ?? "14:30"} 下午',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          RubberSegment<String>(
                            expand: true,
                            height: 36,
                            fontSize: 13,
                            radius: 10,
                            inset: 3,
                            items: const [
                              RubberSegmentItem(
                                value: AppRemoteConfig.campusXinghu,
                                label: '星湖校区（08:00）',
                              ),
                              RubberSegmentItem(
                                value: AppRemoteConfig.campusDawang,
                                label: '大旺校区（08:15）',
                              ),
                            ],
                            value: data.campusId,
                            onChanged: widget.onCampusChanged,
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.access_time_rounded),
                      title: Row(
                        children: [
                          const Text('作息时间表与自定义'),
                          if (data.hasCustomBellSchedule) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF3B82F6)
                                    .withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: const Text(
                                '已自定义',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF60A5FA),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      subtitle: Text(
                        '${AppRemoteConfig.campusDisplayName(data.campusId)} · '
                        '第1节 ${config.periodOf(1)?.start ?? "08:00"} 起 · '
                        '第10节 ${config.periodOf(10)?.end ?? "21:10"} 止（点击可逐节修改）',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => _showBellScheduleSheet(context),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.widgets_outlined),
                      title: const Text('一键添加桌面小组件'),
                      subtitle: const Text('直接把「今日课表」或「下一节课」放到手机桌面'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => _showPinWidgetSheet(context),
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      title: const Text('周课表显示非本周课程'),
                      subtitle: const Text('在周网格中以淡灰色显示其他周次的课'),
                      value: data.showNonCurrentWeekInGrid,
                      onChanged: widget.onShowNonCurrentWeekChanged,
                    ),
                    if (data.exemptCourseNames.isNotEmpty) ...[
                      const Divider(height: 1),
                      ...data.exemptCourseNames.map(
                        (courseName) => ListTile(
                          leading: const Icon(Icons.hearing_disabled_rounded),
                          title: Text('免听：$courseName'),
                          subtitle: const Text('已全周隐藏且不提醒，点右侧可恢复'),
                          trailing: TextButton(
                            onPressed: () =>
                                widget.onUnexemptCourse(courseName),
                            child: const Text('恢复'),
                          ),
                        ),
                      ),
                    ],
                    if (hiddenCount > 0) ...[
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.restore_rounded),
                        title: Text('恢复单次隐藏的课程（$hiddenCount 条）'),
                        onTap: widget.onRestoreHiddenCourses,
                      ),
                    ],
                  ]),
                ),
              )),
          const SizedBox(height: 16),
          _StaggerIn(
              index: 2,
              child: _RowShift(
                  scrollController: _scrollController,
                  child: _sectionTitle(context, '数据同步与远程规则'))),
          _StaggerIn(
              index: 2,
              child: Card(
                child: Column(
                  children: _shiftRows([
                    ListTile(
                      leading: const Icon(Icons.sync_rounded),
                      title: const Text('重新同步教务课表'),
                      subtitle: Text('上次同步：$syncedLabel'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () {
                        Navigator.of(context).pop();
                        widget.onResync();
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.ios_share_rounded),
                      title: const Text('导出课表'),
                      subtitle: Text(
                        '共 ${data.courses.length} 门课程'
                        '${data.unslottedCourses.isEmpty ? '' : '（含未排课 ${data.unslottedCourses.length} 门）'}'
                        ' · 复制完整 JSON 到剪贴板，粘贴发送即可',
                      ),
                      trailing: const Icon(Icons.copy_rounded),
                      onTap: _exportTimetable,
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.cloud_done_outlined),
                      title: const Text('检查校历与解析规则更新'),
                      subtitle: Text(
                        '当前规则版本：${config.configVersion} · 仅下发规则，不上传个人数据',
                      ),
                      onTap: widget.onCheckRemoteConfig,
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.auto_awesome_outlined),
                      title: const Text('重看首次引导'),
                      subtitle: const Text('预览 3 步磨砂引导页与课前提醒设置'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () {
                        Navigator.of(context).pop();
                        widget.onReplayOnboarding();
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: Icon(
                        Icons.delete_outline_rounded,
                        color: Theme.of(context).colorScheme.error,
                      ),
                      title: Text(
                        '清空本机课表数据',
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error),
                      ),
                      onTap: () async {
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: const Text('清空本机课表？'),
                            content:
                                const Text('将删除本机保存的所有同步课程与手动课程，之后可随时重新登录同步。'),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.of(ctx).pop(false),
                                child: const Text('取消'),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.of(ctx).pop(true),
                                child: const Text('确认清空'),
                              ),
                            ],
                          ),
                        );
                        if (ok == true) {
                          widget.onClearData();
                          if (context.mounted) Navigator.of(context).pop();
                        }
                      },
                    ),
                  ]),
                ),
              )),
          const SizedBox(height: 16),
          _StaggerIn(
              index: 3,
              child: _RowShift(
                  scrollController: _scrollController,
                  child: _sectionTitle(context, '软件更新、反馈与关于'))),
          _StaggerIn(
              index: 3,
              child: Card(
                child: Column(
                  children: _shiftRows([
                    ListTile(
                      leading: const Icon(Icons.system_update_rounded),
                      title: Row(
                        children: [
                          const Text('检查软件更新'),
                          if (_availableUpdate != null) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF22C55E)
                                    .withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Text(
                                '新版 v${_availableUpdate!.version}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF22C55E),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      subtitle: Text(
                        _availableUpdate != null
                            ? '当前 v${_appInfo.versionName} · 点击立即更新至 v${_availableUpdate!.version}'
                            : '当前版本 v${_appInfo.versionName} (${_appInfo.versionCode}) · 支持应用内直装新版',
                      ),
                      trailing: _checkingUpdate
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.chevron_right_rounded),
                      onTap: _checkAppUpdate,
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.feedback_outlined),
                      title: Row(
                        children: [
                          const Text('意见反馈与 Bug 上报'),
                          if (_unreadFeedbackReplies > 0) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF10B981)
                                    .withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Text(
                                _unreadFeedbackReplies == 1
                                    ? '作者已回复'
                                    : '$_unreadFeedbackReplies 条新回复',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF10B981),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      subtitle: Text(
                        _unreadFeedbackReplies > 0
                            ? '作者已回复你的反馈，点击进入「我的记录」查看'
                            : '遇到闪退、适配问题或好点子？直接传给作者并接收回复',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () async {
                        await showFeedbackSheet(
                          context,
                          configVersion: config.configVersion,
                          openHistoryFirst: _unreadFeedbackReplies > 0,
                        );
                        await _checkFeedbackReplies();
                      },
                    ),
                  ]),
                ),
              )),
        ],
      ),
    );
  }

  /// 卡片内逐条滑动渐显：每一行单独渐显/渐隐，分割线与卡片外框不动，
  /// 避免整块板块一起移动。
  List<Widget> _shiftRows(List<Widget> children) => [
        for (final child in children)
          if (child is Divider)
            child
          else
            _RowShift(scrollController: _scrollController, child: child),
      ];

  Widget _sectionTitle(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// 分组错峰入场：每组延迟 40ms 上移淡入，只播一次。
/// keepAlive 保住已播状态，页内滚动不重播入场；重新打开设置页才再播。
/// 滚动滑动渐显不在这里做整块偏移，逐条下沉到 [_RowShift]。
class _StaggerIn extends StatefulWidget {
  final int index;
  final Widget child;
  const _StaggerIn({required this.index, required this.child});

  @override
  State<_StaggerIn> createState() => _StaggerInState();
}

class _StaggerInState extends State<_StaggerIn>
    with SingleTickerProviderStateMixin, AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  late final Animation<double> _curved = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(Duration(milliseconds: 40 * widget.index), () {
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context); // AutomaticKeepAliveClientMixin 需要
    return FadeTransition(
      opacity: _curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.04),
          end: Offset.zero,
        ).animate(_curved),
        child: widget.child,
      ),
    );
  }
}

/// 单条设置项滑动渐显：上下滑动时，接近顶部出去的条目渐隐、
/// 接近底部进来的条目渐显，以透明度为主，只沿竖直方向微滑 16·k，
/// 透明度 1-0.85k（最低约 0.15），k 为该条自身进出视口的比例，
/// 完全在视口内不透明无偏移。每条独立计算，一条条移动。
class _RowShift extends StatefulWidget {
  final ScrollController scrollController;
  final Widget child;
  const _RowShift({required this.scrollController, required this.child});

  @override
  State<_RowShift> createState() => _RowShiftState();
}

class _RowShiftState extends State<_RowShift> {
  bool _settleScheduled = false;

  /// 条目进出视口的进度 0..1：0=完全在视口内，1=刚出去/刚进来。
  /// 顶部出去与底部进来都取「距边缘 zone 比例」与「越界高度比例」
  /// 两者较小值，避免小标题静止在顶部时跳变、高条目中段被偏移。
  double _edgeProgress() {
    final box = context.findRenderObject() as RenderBox?;
    final viewportBox =
        Scrollable.maybeOf(context)?.context.findRenderObject() as RenderBox?;
    if (box == null ||
        viewportBox == null ||
        !box.hasSize ||
        !viewportBox.hasSize) {
      return 0;
    }
    final top = box.localToGlobal(Offset.zero).dy;
    final height = box.size.height;
    if (height <= 0) return 0;
    final bottom = top + height;
    final vpTop = viewportBox.localToGlobal(Offset.zero).dy;
    final vpBottom = vpTop + viewportBox.size.height;
    const zone = 140.0;
    double clamp01(double v) => v.clamp(0.0, 1.0);
    final exitK = math.min(
      clamp01(1 - (bottom - vpTop) / zone),
      clamp01((vpTop - top) / height),
    );
    final enterK = math.min(
      clamp01(1 - (vpBottom - top) / zone),
      clamp01((bottom - vpBottom) / height),
    );
    // 带符号：顶部出去为负（向上微滑），底部进来为正（向下微滑），无横向移动。
    return enterK >= exitK ? enterK : -exitK;
  }

  /// 滚动通知时量到的是上一帧位置，帧后复核一次，
  /// 保证停稳后偏移精确归位、不残留。
  void _scheduleSettle(double k) {
    if (_settleScheduled) return;
    _settleScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _settleScheduled = false;
      if (!mounted) return;
      if ((_edgeProgress() - k).abs() > 0.001) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.scrollController,
      builder: (context, child) {
        final signed = _edgeProgress();
        final k = signed.abs();
        if (k > 0) _scheduleSettle(signed);
        // 完全在视口内直接返回本体，不挂 Transform/Opacity 图层，
        // 滚动时只有边缘几条付出合成代价。
        if (k <= 0) return child!;
        return Transform.translate(
          offset: Offset(0, 16 * signed),
          child: Opacity(opacity: 1 - 0.85 * k, child: child),
        );
      },
      // 条目本体作缓存 child，滚动重建时只改偏移/透明度，不重建子树。
      child: widget.child,
    );
  }
}
