import 'package:flutter/material.dart';
import '../../models/app_config.dart';

class BellScheduleEditResult {
  final List<BellPeriod>? customSchedule; // null => reset to campus default
  final bool resetToDefault;

  const BellScheduleEditResult({
    required this.customSchedule,
    this.resetToDefault = false,
  });
}

Future<BellScheduleEditResult?> showBellScheduleEditorSheet(
  BuildContext context, {
  required String campusId,
  required List<BellPeriod> currentSchedule,
  required List<BellPeriod> campusDefaultSchedule,
  required bool isCustomized,
}) {
  return showModalBottomSheet<BellScheduleEditResult>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _BellScheduleEditorSheet(
      campusId: campusId,
      currentSchedule: currentSchedule,
      campusDefaultSchedule: campusDefaultSchedule,
      isCustomized: isCustomized,
    ),
  );
}

class _BellScheduleEditorSheet extends StatefulWidget {
  final String campusId;
  final List<BellPeriod> currentSchedule;
  final List<BellPeriod> campusDefaultSchedule;
  final bool isCustomized;

  const _BellScheduleEditorSheet({
    required this.campusId,
    required this.currentSchedule,
    required this.campusDefaultSchedule,
    required this.isCustomized,
  });

  @override
  State<_BellScheduleEditorSheet> createState() =>
      _BellScheduleEditorSheetState();
}

class _BellScheduleEditorSheetState extends State<_BellScheduleEditorSheet> {
  late List<BellPeriod> _draft;
  bool _matchesDefault = false;

  @override
  void initState() {
    super.initState();
    _draft = widget.currentSchedule.map((e) => e.copyWith()).toList();
    _matchesDefault = !widget.isCustomized;
  }

  TimeOfDay _parseTime(String hhmm) {
    final parts = hhmm.split(':');
    final h = (parts.isNotEmpty ? int.tryParse(parts[0]) : null) ?? 8;
    final m = (parts.length > 1 ? int.tryParse(parts[1]) : null) ?? 0;
    return TimeOfDay(hour: h.clamp(0, 23), minute: m.clamp(0, 59));
  }

  String _formatTime(TimeOfDay t) {
    return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _pickTime(int index, {required bool isStart}) async {
    final item = _draft[index];
    final initial = _parseTime(isStart ? item.start : item.end);
    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
      helpText: '${item.section} ${item.label} · ${isStart ? "上课时间" : "下课时间"}',
      builder: (ctx, child) {
        return MediaQuery(
          data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
          child: child!,
        );
      },
    );
    if (picked == null || !mounted) return;

    final nextStr = _formatTime(picked);
    final nextStart = isStart ? nextStr : item.start;
    final nextEnd = isStart ? item.end : nextStr;
    final startMin = BellPeriod.fromJson({
      'period': item.period,
      'start': nextStart,
      'end': nextEnd,
    }).startMinutes;
    final endMin = BellPeriod.fromJson({
      'period': item.period,
      'start': nextStart,
      'end': nextEnd,
    }).endMinutes;

    if (endMin <= startMin) {
      // Auto-adjust end to start + 45min if user picked start >= end, or warn if picking end
      if (isStart) {
        final autoEnd = (startMin + 45).clamp(0, 23 * 60 + 59);
        final endFormatted =
            '${(autoEnd ~/ 60).toString().padLeft(2, '0')}:${(autoEnd % 60).toString().padLeft(2, '0')}';
        setState(() {
          _draft[index] = item.copyWith(start: nextStart, end: endFormatted);
          _matchesDefault = false;
        });
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('下课时间必须晚于上课时间')),
        );
      }
      return;
    }

    setState(() {
      _draft[index] = item.copyWith(start: nextStart, end: nextEnd);
      _matchesDefault = false;
    });
  }

  Future<void> _deletePeriod(int index) async {
    if (_draft.length <= 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('至少保留一节')),
      );
      return;
    }
    final item = _draft[index];
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除这一节？'),
        content: Text(
          '${item.section} ${item.label}  ${item.start} – ${item.end}\n'
          '删除后，后面的节次会自动前移编号。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _draft.removeAt(index);
      _draft = [
        for (var i = 0; i < _draft.length; i++)
          _draft[i].copyWith(period: i + 1, label: '第${i + 1}节'),
      ];
      _matchesDefault = false;
    });
  }

  void _resetToCampusDefault() {
    setState(() {
      _draft = widget.campusDefaultSchedule.map((e) => e.copyWith()).toList();
      _matchesDefault = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final campusName = AppRemoteConfig.campusDisplayName(widget.campusId);

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.85,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '作息时间表 · $campusName',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '点击时间可单独微调 · 长按整行可删除该节，保存后自动同步小组件与课前提醒',
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: _resetToCampusDefault,
                    child: const Text('恢复默认'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _draft.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, idx) {
                    final b = _draft[idx];
                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onLongPress: () => _deletePeriod(idx),
                      child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 14,
                            backgroundColor:
                                scheme.primary.withValues(alpha: 0.14),
                            child: Text(
                              '${b.period}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: scheme.primary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              '${b.section} ${b.label}',
                              style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          _timePill(
                            context,
                            b.start,
                            () => _pickTime(idx, isStart: true),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: Text(
                              '-',
                              style: TextStyle(
                                color: scheme.onSurfaceVariant,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          _timePill(
                            context,
                            b.end,
                            () => _pickTime(idx, isStart: false),
                          ),
                        ],
                      ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop(
                      BellScheduleEditResult(
                        customSchedule: _matchesDefault ? null : _draft,
                        resetToDefault: _matchesDefault,
                      ),
                    );
                  },
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  icon: const Icon(Icons.check_rounded, size: 18),
                  label: Text(
                    _matchesDefault ? '使用$campusName默认作息' : '保存自定义作息并同步提醒',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _timePill(BuildContext context, String text, VoidCallback onTap) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.65),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          child: Text(
            text,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }
}
