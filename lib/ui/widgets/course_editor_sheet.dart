import 'package:flutter/material.dart';
import '../../models/course.dart';
import '../theme/app_theme.dart';
import 'rubber_segment.dart';

class CourseEditorSheet extends StatefulWidget {
  final CourseItem? existing;
  final int defaultDayOfWeek;
  final int totalWeeks;
  final bool embedded;

  const CourseEditorSheet({
    super.key,
    this.existing,
    this.defaultDayOfWeek = 1,
    this.totalWeeks = 20,
    this.embedded = false,
  });

  @override
  State<CourseEditorSheet> createState() => _CourseEditorSheetState();
}

class _CourseEditorSheetState extends State<CourseEditorSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _locationCtrl;
  late final TextEditingController _teacherCtrl;
  late final TextEditingController _weeksCtrl;
  late final TextEditingController _noteCtrl;

  late int _dayOfWeek;
  late int _startPeriod;
  late int _endPeriod;
  late int _colorIndex;
  String _parity = 'all'; // all | odd | even

  static const _weekdays = ['', '周一', '周二', '周三', '周四', '周五', '周六', '周日'];

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _locationCtrl = TextEditingController(text: e?.location ?? '');
    _teacherCtrl = TextEditingController(text: e?.teacher ?? '');
    _noteCtrl = TextEditingController(text: e?.note ?? '');
    _dayOfWeek = e?.dayOfWeek ?? widget.defaultDayOfWeek.clamp(1, 7);
    _startPeriod = e?.startPeriod ?? 1;
    _endPeriod = e?.endPeriod ?? 2;
    _colorIndex = e?.colorIndex ?? 0;

    final rawWeeks = e != null
        ? CourseItem.formatWeeksLabel(e.weeks).replaceAll('周', '')
        : '1-${widget.totalWeeks}';
    _weeksCtrl = TextEditingController(text: rawWeeks);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _locationCtrl.dispose();
    _teacherCtrl.dispose();
    _weeksCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  List<int> _parseWeeksInput(String input) {
    final cleaned = input.replaceAll('周', '').trim();
    final set = <int>{};
    for (final part in cleaned.split(RegExp(r'[,，、\s]+'))) {
      if (part.isEmpty) continue;
      if (part.contains('-')) {
        final segs = part.split('-');
        if (segs.length == 2) {
          final a = int.tryParse(segs[0]);
          final b = int.tryParse(segs[1]);
          if (a != null && b != null && a <= b) {
            for (var w = a; w <= b; w++) {
              if (w >= 1 && w <= 30) set.add(w);
            }
          }
        }
      } else {
        final v = int.tryParse(part);
        if (v != null && v >= 1 && v <= 30) set.add(v);
      }
    }
    var list = set.toList()..sort();
    if (_parity == 'odd') {
      list = list.where((w) => w.isOdd).toList();
    } else if (_parity == 'even') {
      list = list.where((w) => w.isEven).toList();
    }
    return list;
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    final weeks = _parseWeeksInput(_weeksCtrl.text);
    if (weeks.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('周次格式无效，请输入例如 1-16 或 1-4,7-15')),
      );
      return;
    }

    final existing = widget.existing;
    final name = _nameCtrl.text.trim();
    final weeksText = CourseItem.formatWeeksLabel(weeks);

    final result = existing != null
        ? existing.copyWith(
            name: name,
            teacher: _teacherCtrl.text.trim(),
            location: _locationCtrl.text.trim(),
            dayOfWeek: _dayOfWeek,
            startPeriod: _startPeriod,
            endPeriod: _endPeriod < _startPeriod ? _startPeriod : _endPeriod,
            weeks: weeks,
            weeksText: weeksText,
            note: _noteCtrl.text.trim(),
            colorIndex: _colorIndex,
            isEditedByUser: existing.source == CourseSource.synced,
          )
        : CourseItem(
            id: 'manual_${DateTime.now().microsecondsSinceEpoch}',
            name: name,
            teacher: _teacherCtrl.text.trim(),
            location: _locationCtrl.text.trim(),
            dayOfWeek: _dayOfWeek,
            startPeriod: _startPeriod,
            endPeriod: _endPeriod < _startPeriod ? _startPeriod : _endPeriod,
            weeks: weeks,
            weeksText: weeksText,
            note: _noteCtrl.text.trim(),
            source: CourseSource.manual,
            colorIndex: _colorIndex,
          );

    Navigator.of(context).pop(result);
  }

  List<Widget> _fieldWidgets(BuildContext context, bool isEdit) {
    return [              if (isEdit && widget.existing!.source == CourseSource.synced)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    '提示：微调后的教务课在下次「刷新课表」时会自动保留你的修改。',
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ),
              const SizedBox(height: 6),
              TextFormField(
                controller: _nameCtrl,
                decoration: const InputDecoration(
                  labelText: '课程名称 *',
                  hintText: '例如：高等数学 / 选修蹭课',
                  border: OutlineInputBorder(),
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? '请输入课程名称' : null,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _locationCtrl,
                      decoration: const InputDecoration(
                        labelText: '上课教室',
                        hintText: '如 明辨楼302',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: _teacherCtrl,
                      decoration: const InputDecoration(
                        labelText: '任课教师',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      value: _dayOfWeek,
                      decoration: const InputDecoration(
                        labelText: '星期',
                        border: OutlineInputBorder(),
                      ),
                      items: List.generate(
                        7,
                        (i) => DropdownMenuItem(
                          value: i + 1,
                          child: Text(_weekdays[i + 1]),
                        ),
                      ),
                      onChanged: (v) {
                        if (v != null) setState(() => _dayOfWeek = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      value: _startPeriod,
                      decoration: const InputDecoration(
                        labelText: '开始节',
                        border: OutlineInputBorder(),
                      ),
                      items: List.generate(
                        11,
                        (i) => DropdownMenuItem(
                          value: i + 1,
                          child: Text('第${i + 1}节'),
                        ),
                      ),
                      onChanged: (v) {
                        if (v != null) {
                          setState(() {
                            _startPeriod = v;
                            if (_endPeriod < _startPeriod) {
                              _endPeriod = _startPeriod;
                            }
                          });
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      value: _endPeriod,
                      decoration: const InputDecoration(
                        labelText: '结束节',
                        border: OutlineInputBorder(),
                      ),
                      items: List.generate(
                        11,
                        (i) => DropdownMenuItem(
                          value: i + 1,
                          child: Text('第${i + 1}节'),
                        ),
                      ),
                      onChanged: (v) {
                        if (v != null) {
                          setState(() {
                            _endPeriod = v < _startPeriod ? _startPeriod : v;
                          });
                        }
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _weeksCtrl,
                decoration: const InputDecoration(
                  labelText: '上课周次 *',
                  hintText: '如 1-16 或 1-4,7-17',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              RubberSegment<String>(
                expand: true,
                height: 38,
                fontSize: 13,
                radius: 11,
                inset: 3,
                items: const [
                  RubberSegmentItem(value: 'all', label: '全部周'),
                  RubberSegmentItem(value: 'odd', label: '仅单周'),
                  RubberSegmentItem(value: 'even', label: '仅双周'),
                ],
                value: _parity,
                onChanged: (val) => setState(() => _parity = val),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _noteCtrl,
                decoration: const InputDecoration(
                  labelText: '备注（可选）',
                  hintText: '例如：第8周临时换到A301',
                  border: OutlineInputBorder(),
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
                    onTap: () => setState(() => _colorIndex = idx),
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
                  child: Text(isEdit ? '保存修改' : '添加到课表'),
                ),
              ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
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
      padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + bottomInset),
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
                    isEdit ? '微调课程' : '手动添加课程',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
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
