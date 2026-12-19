import 'package:flutter/material.dart';
import '../../models/exam.dart';
import '../theme/app_theme.dart';

class ExamEditorResult {
  final ExamItem? exam;
  final bool deleted;

  const ExamEditorResult({this.exam, this.deleted = false});
}

class ExamEditorSheet extends StatefulWidget {
  final ExamItem? existing;
  final bool embedded;
  final int initialColorIndex;

  const ExamEditorSheet({
    super.key,
    this.existing,
    this.embedded = false,
    this.initialColorIndex = 0,
  });

  @override
  State<ExamEditorSheet> createState() => _ExamEditorSheetState();
}

class _ExamEditorSheetState extends State<ExamEditorSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _subjectCtrl;
  late final TextEditingController _dateCtrl;
  late final TextEditingController _startCtrl;
  late final TextEditingController _endCtrl;
  late final TextEditingController _locationCtrl;
  late final TextEditingController _seatCtrl;
  late final TextEditingController _noteCtrl;
  late DateTime _date;
  late int _colorIndex;
  bool _colorTouched = false;

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _subjectCtrl = TextEditingController(text: e?.subject ?? '');
    _locationCtrl = TextEditingController(text: e?.location ?? '');
    _seatCtrl = TextEditingController(text: e?.seat ?? '');
    _noteCtrl = TextEditingController(text: e?.note ?? '');
    _startCtrl = TextEditingController(text: e?.startTime ?? '');
    _endCtrl = TextEditingController(text: e?.endTime ?? '');
    final parsed = e?.dateOnly;
    _date = parsed ?? DateTime.now();
    _dateCtrl = TextEditingController(text: ExamItem.formatDate(_date));
    _colorIndex = (e?.colorIndex ?? widget.initialColorIndex).abs() %
        CoursePalette.presets.length;
    _colorTouched = e?.colorPinned ?? false;
  }

  @override
  void dispose() {
    _subjectCtrl.dispose();
    _dateCtrl.dispose();
    _startCtrl.dispose();
    _endCtrl.dispose();
    _locationCtrl.dispose();
    _seatCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime(2100, 12, 31),
      helpText: '选择考试日期',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _date = DateTime(picked.year, picked.month, picked.day);
      _dateCtrl.text = ExamItem.formatDate(_date);
    });
  }

  Future<void> _pickTime(TextEditingController ctrl, String fallback) async {
    final cur = ExamItem.normalizeTime(ctrl.text);
    final initParts = (cur.isEmpty ? fallback : cur).split(':');
    final initial = TimeOfDay(
      hour: int.tryParse(initParts[0]) ?? 8,
      minute: initParts.length > 1 ? int.tryParse(initParts[1]) ?? 0 : 0,
    );
    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
      helpText: '选择考试时间',
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked == null || !mounted) return;
    ctrl.text =
        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    final start = ExamItem.normalizeTime(_startCtrl.text);
    final end = ExamItem.normalizeTime(_endCtrl.text);
    if (start.isNotEmpty && end.isNotEmpty && end.compareTo(start) <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('结束时间需晚于开始时间')),
      );
      return;
    }
    final existing = widget.existing;
    final subject = _subjectCtrl.text.trim();
    final exam = ExamItem(
      id: existing?.id ??
          'exam_${DateTime.now().microsecondsSinceEpoch}',
      subject: subject,
      date: ExamItem.formatDate(_date),
      startTime: start,
      endTime: end,
      location: _locationCtrl.text.trim(),
      seat: _seatCtrl.text.trim(),
      note: _noteCtrl.text.trim(),
      colorIndex: _colorIndex,
      colorPinned: _colorTouched,
      source: existing?.source ?? ExamSource.manual,
    );
    Navigator.of(context).pop(ExamEditorResult(exam: exam));
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除这场考试？'),
        content: Text('将删除「${widget.existing!.subject}」的考试安排与对应提醒。'),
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
    if (ok != true || !mounted) return;
    Navigator.of(context).pop(const ExamEditorResult(deleted: true));
  }

  InputDecoration _outlined({
    required String label,
    String? hint,
    Widget? suffixIcon,
    EdgeInsetsGeometry? contentPadding,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      border: const OutlineInputBorder(),
      suffixIcon: suffixIcon,
      isDense: contentPadding != null,
      contentPadding: contentPadding,
    );
  }

  List<Widget> _fieldWidgets(BuildContext context, bool isEdit) {
    final theme = Theme.of(context);
    final subColor = theme.colorScheme.onSurfaceVariant;
    return [              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  '手动添加的考试仅保存在本机，与教务同步的考试互不影响。',
                  style: TextStyle(fontSize: 12, color: subColor),
                ),
              ),
              TextFormField(
                controller: _subjectCtrl,
                textInputAction: TextInputAction.next,
                decoration: _outlined(
                  label: '考试科目 *',
                  hint: '例如：高等数学A（一）',
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? '请输入考试科目' : null,
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 155,
                    child: TextFormField(
                      controller: _dateCtrl,
                      readOnly: true,
                      onTap: _pickDate,
                      decoration: _outlined(
                        label: '考试日期 *',
                        suffixIcon: const Icon(Icons.arrow_drop_down),
                        contentPadding:
                            const EdgeInsets.fromLTRB(12, 16, 4, 14),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 100,
                    child: TextFormField(
                      controller: _startCtrl,
                      readOnly: true,
                      onTap: () => _pickTime(_startCtrl, '08:30'),
                      decoration: _outlined(
                        label: '开始时间',
                        suffixIcon: const Icon(Icons.arrow_drop_down),
                        contentPadding:
                            const EdgeInsets.fromLTRB(10, 16, 2, 14),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 100,
                    child: TextFormField(
                      controller: _endCtrl,
                      readOnly: true,
                      onTap: () => _pickTime(_endCtrl, '10:30'),
                      decoration: _outlined(
                        label: '结束时间',
                        suffixIcon: const Icon(Icons.arrow_drop_down),
                        contentPadding:
                            const EdgeInsets.fromLTRB(10, 16, 2, 14),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    flex: 140,
                    child: TextFormField(
                      controller: _locationCtrl,
                      textInputAction: TextInputAction.next,
                      decoration: _outlined(
                        label: '考场',
                        hint: '如 致知楼410',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 100,
                    child: TextFormField(
                      controller: _seatCtrl,
                      textInputAction: TextInputAction.next,
                      decoration: _outlined(
                        label: '座位号',
                        hint: '如 23',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _noteCtrl,
                maxLines: 2,
                minLines: 1,
                decoration: _outlined(
                  label: '备注（可选）',
                  hint: '例如：需带计算器 / 含听力',
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                '卡片色系',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: List.generate(CoursePalette.presets.length, (idx) {
                  final p = CoursePalette.presets[idx];
                  final selected = _colorIndex == idx;
                  return GestureDetector(
                    onTap: () => setState(() {
                      _colorIndex = idx;
                      _colorTouched = true;
                    }),
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: p.accent,
                        shape: BoxShape.circle,
                        border: selected
                            ? Border.all(
                                color: Theme.of(context).colorScheme.onSurface,
                                width: 2.5,
                              )
                            : null,
                      ),
                      child: selected
                          ? const Icon(
                              Icons.check,
                              size: 16,
                              color: Colors.white,
                            )
                          : null,
                    ),
                  );
                }),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _save,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: Text(_isEdit ? '保存修改' : '添加到考试安排'),
                ),
              ),
              if (_isEdit) ...[
                const SizedBox(height: 6),
                SizedBox(
                  width: double.infinity,
                  child: TextButton(
                    onPressed: _delete,
                    style: TextButton.styleFrom(
                      foregroundColor: theme.colorScheme.error,
                    ),
                    child: const Text('删除这场考试'),
                  ),
                ),
              ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final inset = MediaQuery.of(context).viewInsets.bottom;
    final isEdit = widget.existing != null;
    if (widget.embedded) {
      return Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: _fieldWidgets(context, isEdit),
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + inset),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    _isEdit ? '编辑考试' : '添加考试',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              ..._fieldWidgets(context, isEdit),
            ],
          ),
        ),
      ),
    );
  }
}
