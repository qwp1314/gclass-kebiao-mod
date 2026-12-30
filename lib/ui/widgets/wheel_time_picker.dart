import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'wheel_haptics.dart';

/// 确认前冻结滚轮：惯性滚动未停时 jumpToItem 到当前选中项，
/// 否则确认值已冻结、滚轮却继续转，卡面与已确认值对不上。
void _freezeWheel(FixedExtentScrollController controller, int index) {
  if (controller.hasClients) controller.jumpToItem(index);
}

/// 窄屏/分屏时把滚轮行整体等比缩小塞进可用宽度，避免 Row 溢出裁字。
Widget _fitWheel(Widget child) {
  return Center(
    child: FittedBox(fit: BoxFit.scaleDown, child: child),
  );
}

/// 通用滚轮选项。
class WheelOption<T> {
  final T value;
  final String label;

  const WheelOption({required this.value, required this.label});
}

/// 滚轮时间选择器：24 小时制，分钟按 5 分钟一档。
/// 弹窗外壳沿用 Flutter 原生 showTimePicker 的 Material 3 Dialog 样式
/// （居中、圆角 28、surfaceContainerHigh 底色、24 内边距）；
/// 内部参考 DawnUI Wheel Picker：双列曲面滚轮与中间高亮带。
Future<TimeOfDay?> showWheelTimePicker(
  BuildContext context, {
  required TimeOfDay initialTime,
  String title = '选择时间',
  bool minuteStepFive = true,
}) {
  return showDialog<TimeOfDay>(
    context: context,
    barrierColor: Colors.black54,
    builder: (_) => WheelTimePickerDialog(
      initialTime: initialTime,
      title: title,
      minuteStepFive: minuteStepFive,
    ),
  );
}

/// 单列滚轮选项选择器（星期、开始节、结束节等），弹窗样式与时间选择器一致。
Future<T?> showWheelOptionPicker<T>(
  BuildContext context, {
  required String title,
  required List<WheelOption<T>> options,
  required int initialIndex,
}) {
  assert(options.isNotEmpty);
  return showDialog<T>(
    context: context,
    barrierColor: Colors.black54,
    builder: (_) => WheelOptionPickerDialog<T>(
      title: title,
      options: options,
      initialIndex: initialIndex,
    ),
  );
}

/// 开始节 → 结束节 叠卡选择的结果。
class WheelPeriodSelection {
  final int start;
  final int end;

  const WheelPeriodSelection({required this.start, required this.end});
}

/// 开始节 → 结束节 叠卡选择器。
///
/// 外观与普通滚轮选项弹窗一致；开始页为前卡，结束页压在后面露出底部边缘。
/// 点开始页「确定」后前卡沿左侧弧线完全滑出屏幕，再沿原路返回底部栈尾，
/// 结束页同时上移、放大补位到最前；全程 800ms，遮罩与弹窗位置不动。
Future<WheelPeriodSelection?> showWheelPeriodRangePicker(
  BuildContext context, {
  required int initialStart,
  required int initialEnd,
}) {
  return showGeneralDialog<WheelPeriodSelection>(
    context: context,
    barrierDismissible: false,
    barrierLabel: '切换节次',
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 150),
    pageBuilder: (context, animation, secondaryAnimation) =>
        WheelPeriodRangePickerDialog(
      initialStart: initialStart,
      initialEnd: initialEnd,
    ),
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      return FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
        child: child,
      );
    },
  );
}

class WheelPeriodRangePickerDialog extends StatefulWidget {
  final int initialStart;
  final int initialEnd;

  const WheelPeriodRangePickerDialog({
    super.key,
    required this.initialStart,
    required this.initialEnd,
  });

  @override
  State<WheelPeriodRangePickerDialog> createState() =>
      _WheelPeriodRangePickerDialogState();
}

class _WheelPeriodRangePickerDialogState
    extends State<WheelPeriodRangePickerDialog>
    with SingleTickerProviderStateMixin {
  static const int _loopCycles = 500;
  static const Duration _transitionDuration = Duration(milliseconds: 800);

  late final AnimationController _animController;
  late final FixedExtentScrollController _startController;
  late final FixedExtentScrollController _endController;

  late int _startLoopIndex;
  late int _endLoopIndex;
  int _endRangeStart = 1;
  int _committedEnd = 2;
  bool _animating = false;
  bool _showingEnd = false;
  bool _popped = false;

  static const List<String> _allPeriods = [
    '第1节',
    '第2节',
    '第3节',
    '第4节',
    '第5节',
    '第6节',
    '第7节',
    '第8节',
    '第9节',
    '第10节',
    '第11节',
  ];

  int get _startValue => 1 + (_startLoopIndex % 11);
  int get _endOptionCount => 12 - _endRangeStart;
  int get _endValue => _endRangeStart + (_endLoopIndex % _endOptionCount);
  List<String> get _endLabels => _allPeriods.sublist(_endRangeStart - 1);

  @override
  void initState() {
    super.initState();
    final start = widget.initialStart.clamp(1, 11);
    _endRangeStart = start;
    _committedEnd = math.max(widget.initialEnd.clamp(1, 11), start);
    _startLoopIndex = _loopCycles ~/ 2 * 11 + (start - 1);
    _startController =
        FixedExtentScrollController(initialItem: _startLoopIndex);
    final endCount = 12 - _endRangeStart;
    _endLoopIndex =
        _loopCycles ~/ 2 * endCount + (_committedEnd - _endRangeStart);
    _endController = FixedExtentScrollController(initialItem: _endLoopIndex);
    _animController = AnimationController(
      vsync: this,
      duration: _transitionDuration,
    );
  }

  @override
  void dispose() {
    _animController.dispose();
    _startController.dispose();
    _endController.dispose();
    super.dispose();
  }

  void _onStartChanged(int index) {
    if (_animating || _showingEnd || index == _startLoopIndex) return;
    WheelHaptics.tick();
    setState(() => _startLoopIndex = index);
  }

  void _onEndChanged(int index) {
    if (_animating || !_showingEnd || index == _endLoopIndex) return;
    WheelHaptics.tick();
    setState(() => _endLoopIndex = index);
  }

  /// 防连点多 pop：退场动画期间按钮/遮罩仍可命中，第二次 pop
  /// 会把下面的编辑 sheet 一并关掉、丢掉刚填的内容。
  void _popOnce(WheelPeriodSelection? result) {
    if (_popped) return;
    _popped = true;
    Navigator.of(context).pop(result);
  }

  void _confirmStart() {
    if (_animating || _showingEnd) return;
    _freezeWheel(_startController, _startLoopIndex);
    WheelHaptics.tick();
    final startValue = _startValue;
    final nextEnd = math.max(_committedEnd, startValue);
    setState(() {
      _committedEnd = nextEnd;
      _endRangeStart = startValue;
      final count = 12 - _endRangeStart;
      _endLoopIndex = _loopCycles ~/ 2 * count + (nextEnd - _endRangeStart);
      _animating = true;
    });
    // 不换 controller：换 controller 时 Scrollable 会保留旧滚动位置像素，
    // 新 initialItem 不生效，结束节会停在错误格。直接跳到新 index；
    // _animating 已置位，jump 触发的 onChanged 会被 guard 吞掉。
    _freezeWheel(_endController, _endLoopIndex);
    _animController.forward(from: 0).whenComplete(() {
      if (!mounted) return;
      setState(() {
        _animating = false;
        _showingEnd = true;
      });
    });
  }

  void _confirmEnd() {
    if (_animating || !_showingEnd) return;
    _freezeWheel(_endController, _endLoopIndex);
    WheelHaptics.tick();
    _popOnce(WheelPeriodSelection(start: _startValue, end: _endValue));
  }

  void _handleDismiss() {
    if (_animating) return;
    if (_showingEnd) {
      // 与旧流程一致：已确认开始节后取消结束节，仅保留开始节与夹紧后的原结束节。
      _popOnce(WheelPeriodSelection(start: _startValue, end: _committedEnd));
      return;
    }
    _popOnce(null);
  }

  Widget _wheelStack({
    required _WheelStyle style,
    required Key wheelKey,
    required FixedExtentScrollController controller,
    required List<String> items,
    required int selectedIndex,
    required String semanticsLabel,
    required ValueChanged<int> onChanged,
  }) {
    return _fitWheel(Stack(
      alignment: Alignment.center,
      children: [
        Container(
          width: 190,
          height: 52,
          decoration: BoxDecoration(
            color: style.bandColor,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: style.bandBorder, width: 1),
          ),
        ),
        _WheelColumn(
          key: wheelKey,
          width: 150,
          controller: controller,
          items: items,
          loopCycles: _loopCycles,
          selectedIndex: selectedIndex,
          selectedColor: style.selectedColor,
          idleColor: style.idleColor,
          semanticsLabel: semanticsLabel,
          onChanged: onChanged,
        ),
      ],
    ));
  }

  @override
  Widget build(BuildContext context) {
    final style = _WheelStyle.of(context);
    Widget buildStartCard(double width, double elevation, bool active) {
      return _StackedPickerCard(
        width: width,
        title: '开始节',
        confirmKey: const ValueKey('period_confirm_start'),
        onConfirm: active ? _confirmStart : null,
        elevation: elevation,
        wheelContent: _wheelStack(
          style: style,
          wheelKey: const ValueKey('period_start_wheel'),
          controller: _startController,
          items: _allPeriods,
          selectedIndex: _startLoopIndex,
          semanticsLabel: '开始节',
          onChanged: _onStartChanged,
        ),
      );
    }

    Widget buildEndCard(double width, double elevation, bool active) {
      return _StackedPickerCard(
        width: width,
        title: '结束节',
        confirmKey: const ValueKey('period_confirm_end'),
        onConfirm: active ? _confirmEnd : null,
        elevation: elevation,
        wheelContent: _wheelStack(
          style: style,
          wheelKey: const ValueKey('period_end_wheel'),
          controller: _endController,
          items: _endLabels,
          selectedIndex: _endLoopIndex,
          semanticsLabel: '结束节',
          onChanged: _onEndChanged,
        ),
      );
    }

    return _StackedPickerShell<WheelPeriodSelection>(
      animating: _animating,
      showingEnd: _showingEnd,
      animation: _animController,
      canPop: !_animating && !_showingEnd,
      onDismiss: _handleDismiss,
      onRoutePopped: () => _popped = true,
      buildStartCard: buildStartCard,
      buildEndCard: buildEndCard,
    );
  }
}

/// 开始时间 → 结束时间 叠卡选择的结果。
///
/// [end] 为 null 表示在结束时间页取消：约定只保留已确认的开始时间。
class WheelTimeRangeSelection {
  final TimeOfDay start;
  final TimeOfDay? end;

  const WheelTimeRangeSelection({required this.start, this.end});
}

/// 开始时间 → 结束时间 叠卡选择器，动画与「开始节 → 结束节」一致。
Future<WheelTimeRangeSelection?> showWheelTimeRangePicker(
  BuildContext context, {
  required TimeOfDay initialStart,
  required TimeOfDay initialEnd,
  String startTitle = '开始时间',
  String endTitle = '结束时间',
  bool minuteStepFive = true,
}) {
  return showGeneralDialog<WheelTimeRangeSelection>(
    context: context,
    barrierDismissible: false,
    barrierLabel: '切换时间',
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 150),
    pageBuilder: (context, animation, secondaryAnimation) =>
        WheelTimeRangePickerDialog(
      initialStart: initialStart,
      initialEnd: initialEnd,
      startTitle: startTitle,
      endTitle: endTitle,
      minuteStepFive: minuteStepFive,
    ),
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      return FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
        child: child,
      );
    },
  );
}

class WheelTimeRangePickerDialog extends StatefulWidget {
  final TimeOfDay initialStart;
  final TimeOfDay initialEnd;
  final String startTitle;
  final String endTitle;
  final bool minuteStepFive;

  const WheelTimeRangePickerDialog({
    super.key,
    required this.initialStart,
    required this.initialEnd,
    this.startTitle = '开始时间',
    this.endTitle = '结束时间',
    this.minuteStepFive = true,
  });

  @override
  State<WheelTimeRangePickerDialog> createState() =>
      _WheelTimeRangePickerDialogState();
}

class _WheelTimeRangePickerDialogState extends State<WheelTimeRangePickerDialog>
    with SingleTickerProviderStateMixin {
  static const int _loopCycles = 500;
  static const Duration _transitionDuration = Duration(milliseconds: 800);

  late final List<String> _hours;
  late final List<String> _minutes;
  late FixedExtentScrollController _startHourController;
  late FixedExtentScrollController _startMinuteController;
  late FixedExtentScrollController _endHourController;
  late FixedExtentScrollController _endMinuteController;
  late int _startHourLoopIndex;
  late int _startMinuteLoopIndex;
  late int _endHourLoopIndex;
  late int _endMinuteLoopIndex;
  late final AnimationController _animController;
  bool _animating = false;
  bool _showingEnd = false;
  bool _popped = false;

  /// 已有时间分钟不是 5 的倍数（如同步考试 09:02、自定义作息 08:42）时
  /// 退回 1 分钟粒度：5 分钟取整会不操作也改值，23:58 还会回绕成 00:00。
  int get _minuteStep => widget.minuteStepFive &&
          widget.initialStart.minute % 5 == 0 &&
          widget.initialEnd.minute % 5 == 0
      ? 5
      : 1;
  int get _startHour => _startHourLoopIndex % 24;
  int get _startMinute =>
      (_startMinuteLoopIndex % _minutes.length) * _minuteStep;
  int get _endHour => _endHourLoopIndex % 24;
  int get _endMinute => (_endMinuteLoopIndex % _minutes.length) * _minuteStep;
  TimeOfDay get _selectedStart =>
      TimeOfDay(hour: _startHour, minute: _startMinute);
  TimeOfDay get _selectedEnd => TimeOfDay(hour: _endHour, minute: _endMinute);

  void _assignInitial(TimeOfDay input, bool forEnd) {
    var hour = input.hour.clamp(0, 23);
    var minute = input.minute.clamp(0, 59);
    var minuteIndex = (minute / _minuteStep).round();
    if (minuteIndex >= _minutes.length) {
      // 不跨午夜回绕：夹到最后一档。
      minuteIndex = _minutes.length - 1;
    }
    final hourLoop = _loopCycles ~/ 2 * _hours.length + hour;
    final minuteLoop = _loopCycles ~/ 2 * _minutes.length + minuteIndex;
    if (forEnd) {
      _endHourLoopIndex = hourLoop;
      _endMinuteLoopIndex = minuteLoop;
      _endHourController = FixedExtentScrollController(initialItem: hourLoop);
      _endMinuteController =
          FixedExtentScrollController(initialItem: minuteLoop);
    } else {
      _startHourLoopIndex = hourLoop;
      _startMinuteLoopIndex = minuteLoop;
      _startHourController = FixedExtentScrollController(initialItem: hourLoop);
      _startMinuteController =
          FixedExtentScrollController(initialItem: minuteLoop);
    }
  }

  @override
  void initState() {
    super.initState();
    _hours = List.generate(24, (i) => i.toString().padLeft(2, '0'));
    _minutes = List.generate(
      60 ~/ _minuteStep,
      (i) => (i * _minuteStep).toString().padLeft(2, '0'),
    );
    _assignInitial(widget.initialStart, false);
    _assignInitial(widget.initialEnd, true);
    _animController = AnimationController(
      vsync: this,
      duration: _transitionDuration,
    );
  }

  @override
  void dispose() {
    _animController.dispose();
    _startHourController.dispose();
    _startMinuteController.dispose();
    _endHourController.dispose();
    _endMinuteController.dispose();
    super.dispose();
  }

  void _onStartHourChanged(int index) {
    if (_animating || _showingEnd || index == _startHourLoopIndex) return;
    WheelHaptics.tick();
    setState(() => _startHourLoopIndex = index);
  }

  void _onStartMinuteChanged(int index) {
    if (_animating || _showingEnd || index == _startMinuteLoopIndex) return;
    WheelHaptics.tick();
    setState(() => _startMinuteLoopIndex = index);
  }

  void _onEndHourChanged(int index) {
    if (_animating || !_showingEnd || index == _endHourLoopIndex) return;
    WheelHaptics.tick();
    setState(() => _endHourLoopIndex = index);
  }

  void _onEndMinuteChanged(int index) {
    if (_animating || !_showingEnd || index == _endMinuteLoopIndex) return;
    WheelHaptics.tick();
    setState(() => _endMinuteLoopIndex = index);
  }

  /// 防连点多 pop：退场动画期间按钮/遮罩仍可命中，第二次 pop
  /// 会把下面的编辑 sheet 一并关掉、丢掉刚填的内容。
  void _popOnce(WheelTimeRangeSelection? result) {
    if (_popped) return;
    _popped = true;
    Navigator.of(context).pop(result);
  }

  void _confirmStart() {
    if (_animating || _showingEnd) return;
    _freezeWheel(_startHourController, _startHourLoopIndex);
    _freezeWheel(_startMinuteController, _startMinuteLoopIndex);
    WheelHaptics.tick();
    setState(() => _animating = true);
    _animController.forward(from: 0).whenComplete(() {
      if (!mounted) return;
      setState(() {
        _animating = false;
        _showingEnd = true;
      });
    });
  }

  void _confirmEnd() {
    if (_animating || !_showingEnd) return;
    _freezeWheel(_endHourController, _endHourLoopIndex);
    _freezeWheel(_endMinuteController, _endMinuteLoopIndex);
    WheelHaptics.tick();
    _popOnce(WheelTimeRangeSelection(start: _selectedStart, end: _selectedEnd));
  }

  void _handleDismiss() {
    if (_animating) return;
    if (_showingEnd) {
      _popOnce(WheelTimeRangeSelection(start: _selectedStart));
      return;
    }
    _popOnce(null);
  }

  Widget _timeWheelStack({required _WheelStyle style, required bool isEnd}) {
    final hourController = isEnd ? _endHourController : _startHourController;
    final minuteController =
        isEnd ? _endMinuteController : _startMinuteController;
    final hourIndex = isEnd ? _endHourLoopIndex : _startHourLoopIndex;
    final minuteIndex = isEnd ? _endMinuteLoopIndex : _startMinuteLoopIndex;
    final hourKey = ValueKey(
      isEnd ? 'time_end_hour_wheel' : 'time_start_hour_wheel',
    );
    final minuteKey = ValueKey(
      isEnd ? 'time_end_minute_wheel' : 'time_start_minute_wheel',
    );
    return _fitWheel(Stack(
      alignment: Alignment.center,
      children: [
        Container(
          width: 250,
          height: 52,
          decoration: BoxDecoration(
            color: style.bandColor,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: style.bandBorder, width: 1),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _WheelColumn(
              key: hourKey,
              width: 96,
              controller: hourController,
              items: _hours,
              loopCycles: _loopCycles,
              selectedIndex: hourIndex,
              selectedColor: style.selectedColor,
              idleColor: style.idleColor,
              semanticsLabel: isEnd ? '结束小时' : '开始小时',
              onChanged: isEnd ? _onEndHourChanged : _onStartHourChanged,
            ),
            SizedBox(
              width: 26,
              child: Center(
                child: Text(
                  ':',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    color: style.selectedColor,
                    height: 1,
                  ),
                ),
              ),
            ),
            _WheelColumn(
              key: minuteKey,
              width: 96,
              controller: minuteController,
              items: _minutes,
              loopCycles: _loopCycles,
              selectedIndex: minuteIndex,
              selectedColor: style.selectedColor,
              idleColor: style.idleColor,
              semanticsLabel: isEnd ? '结束分钟' : '开始分钟',
              onChanged: isEnd ? _onEndMinuteChanged : _onStartMinuteChanged,
            ),
          ],
        ),
      ],
    ));
  }

  @override
  Widget build(BuildContext context) {
    final style = _WheelStyle.of(context);
    Widget buildStartCard(double width, double elevation, bool active) {
      return _StackedPickerCard(
        width: width,
        title: widget.startTitle,
        confirmKey: const ValueKey('time_confirm_start'),
        onConfirm: active ? _confirmStart : null,
        elevation: elevation,
        wheelContent: _timeWheelStack(style: style, isEnd: false),
      );
    }

    Widget buildEndCard(double width, double elevation, bool active) {
      return _StackedPickerCard(
        width: width,
        title: widget.endTitle,
        confirmKey: const ValueKey('time_confirm_end'),
        onConfirm: active ? _confirmEnd : null,
        elevation: elevation,
        wheelContent: _timeWheelStack(style: style, isEnd: true),
      );
    }

    return _StackedPickerShell<WheelTimeRangeSelection>(
      animating: _animating,
      showingEnd: _showingEnd,
      animation: _animController,
      canPop: !_animating && !_showingEnd,
      onDismiss: _handleDismiss,
      onRoutePopped: () => _popped = true,
      buildStartCard: buildStartCard,
      buildEndCard: buildEndCard,
    );
  }
}

class WheelTimePickerDialog extends StatefulWidget {
  final TimeOfDay initialTime;
  final String title;
  final bool minuteStepFive;

  const WheelTimePickerDialog({
    super.key,
    required this.initialTime,
    this.title = '选择时间',
    this.minuteStepFive = true,
  });

  @override
  State<WheelTimePickerDialog> createState() => _WheelTimePickerDialogState();
}

class _WheelTimePickerDialogState extends State<WheelTimePickerDialog> {
  static const int _loopCycles = 500;

  late final List<String> _hours;
  late final List<String> _minutes;
  late final FixedExtentScrollController _hourController;
  late final FixedExtentScrollController _minuteController;
  late int _hourLoopIndex;
  late int _minuteLoopIndex;
  bool _popped = false;

  /// 同叠卡版：已有分钟非 5 倍数时用 1 分钟粒度，不静默取整。
  int get _minuteStep =>
      widget.minuteStepFive && widget.initialTime.minute % 5 == 0 ? 5 : 1;

  int get _selectedHour => _hourLoopIndex % _hours.length;
  int get _selectedMinuteIndex => _minuteLoopIndex % _minutes.length;
  int get _selectedMinute => _selectedMinuteIndex * _minuteStep;

  @override
  void initState() {
    super.initState();
    _hours = List.generate(24, (i) => i.toString().padLeft(2, '0'));
    _minutes = List.generate(
      60 ~/ _minuteStep,
      (i) => (i * _minuteStep).toString().padLeft(2, '0'),
    );

    var hour = widget.initialTime.hour.clamp(0, 23);
    var minute = widget.initialTime.minute.clamp(0, 59);
    var minuteIndex = (minute / _minuteStep).round();
    if (minuteIndex >= _minutes.length) {
      minuteIndex = _minutes.length - 1;
    }
    _hourLoopIndex = _loopCycles ~/ 2 * _hours.length + hour;
    _minuteLoopIndex = _loopCycles ~/ 2 * _minutes.length + minuteIndex;
    _hourController = FixedExtentScrollController(initialItem: _hourLoopIndex);
    _minuteController =
        FixedExtentScrollController(initialItem: _minuteLoopIndex);
  }

  @override
  void dispose() {
    _hourController.dispose();
    _minuteController.dispose();
    super.dispose();
  }

  void _onHourChanged(int index) {
    if (index == _hourLoopIndex) return;
    WheelHaptics.tick();
    setState(() => _hourLoopIndex = index);
  }

  void _onMinuteChanged(int index) {
    if (index == _minuteLoopIndex) return;
    WheelHaptics.tick();
    setState(() => _minuteLoopIndex = index);
  }

  void _confirm() {
    if (_popped) return;
    _popped = true;
    _freezeWheel(_hourController, _hourLoopIndex);
    _freezeWheel(_minuteController, _minuteLoopIndex);
    Navigator.of(context).pop(
      TimeOfDay(hour: _selectedHour, minute: _selectedMinute),
    );
  }

  @override
  Widget build(BuildContext context) {
    final style = _WheelStyle.of(context);
    return _PickerDialogFrame(
      title: widget.title,
      onConfirm: _confirm,
      onRoutePopped: () => _popped = true,
      wheelContent: _fitWheel(Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: 250,
            height: 52,
            decoration: BoxDecoration(
              color: style.bandColor,
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: style.bandBorder, width: 1),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _WheelColumn(
                width: 96,
                controller: _hourController,
                items: _hours,
                loopCycles: _loopCycles,
                selectedIndex: _hourLoopIndex,
                selectedColor: style.selectedColor,
                idleColor: style.idleColor,
                semanticsLabel: '小时',
                onChanged: _onHourChanged,
              ),
              SizedBox(
                width: 26,
                child: Center(
                  child: Text(
                    ':',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      color: style.selectedColor,
                      height: 1,
                    ),
                  ),
                ),
              ),
              _WheelColumn(
                width: 96,
                controller: _minuteController,
                items: _minutes,
                loopCycles: _loopCycles,
                selectedIndex: _minuteLoopIndex,
                selectedColor: style.selectedColor,
                idleColor: style.idleColor,
                semanticsLabel: '分钟',
                onChanged: _onMinuteChanged,
              ),
            ],
          ),
        ],
      )),
    );
  }
}

class WheelOptionPickerDialog<T> extends StatefulWidget {
  final String title;
  final List<WheelOption<T>> options;
  final int initialIndex;

  const WheelOptionPickerDialog({
    super.key,
    required this.title,
    required this.options,
    required this.initialIndex,
  });

  @override
  State<WheelOptionPickerDialog<T>> createState() =>
      _WheelOptionPickerDialogState<T>();
}

class _WheelOptionPickerDialogState<T>
    extends State<WheelOptionPickerDialog<T>> {
  static const int _loopCycles = 500;

  late final FixedExtentScrollController _controller;
  late final List<String> _labels;
  late int _selectedLoopIndex;
  bool _popped = false;

  int get _selectedIndex => _selectedLoopIndex % widget.options.length;

  @override
  void initState() {
    super.initState();
    _labels = widget.options.map((o) => o.label).toList();
    final initial = widget.initialIndex.clamp(0, widget.options.length - 1);
    _selectedLoopIndex = _loopCycles ~/ 2 * widget.options.length + initial;
    _controller = FixedExtentScrollController(initialItem: _selectedLoopIndex);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(int index) {
    if (index == _selectedLoopIndex) return;
    WheelHaptics.tick();
    setState(() => _selectedLoopIndex = index);
  }

  void _confirm() {
    if (_popped) return;
    _popped = true;
    _freezeWheel(_controller, _selectedLoopIndex);
    Navigator.of(context).pop(widget.options[_selectedIndex].value);
  }

  @override
  Widget build(BuildContext context) {
    final style = _WheelStyle.of(context);
    return _PickerDialogFrame(
      title: widget.title,
      onConfirm: _confirm,
      onRoutePopped: () => _popped = true,
      wheelContent: _fitWheel(Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: 190,
            height: 52,
            decoration: BoxDecoration(
              color: style.bandColor,
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: style.bandBorder, width: 1),
            ),
          ),
          _WheelColumn(
            width: 150,
            controller: _controller,
            items: _labels,
            loopCycles: _loopCycles,
            selectedIndex: _selectedLoopIndex,
            selectedColor: style.selectedColor,
            idleColor: style.idleColor,
            semanticsLabel: widget.title,
            onChanged: _onChanged,
          ),
        ],
      )),
    );
  }
}

class _WheelStyle {
  final Color dialogColor;
  final Color textColor;
  final Color wheelPanel;
  final Color bandColor;
  final Color bandBorder;
  final Color selectedColor;
  final Color idleColor;
  final bool isDark;

  const _WheelStyle({
    required this.dialogColor,
    required this.textColor,
    required this.wheelPanel,
    required this.bandColor,
    required this.bandBorder,
    required this.selectedColor,
    required this.idleColor,
    required this.isDark,
  });

  factory _WheelStyle.of(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final scheme = theme.colorScheme;
    // 弹窗底色与原生 showTimePicker 一致：surfaceContainerHigh。
    final dialogColor = scheme.surfaceContainerHigh;
    final wheelPanel = isDark
        ? Color.alphaBlend(Colors.black.withValues(alpha: 0.30), dialogColor)
        : Color.alphaBlend(Colors.white.withValues(alpha: 0.62), dialogColor);
    final bandColor = Color.alphaBlend(
      scheme.primaryContainer.withValues(alpha: isDark ? 0.50 : 0.78),
      wheelPanel,
    );
    final bandBorder = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : scheme.primary.withValues(alpha: 0.12);
    return _WheelStyle(
      dialogColor: dialogColor,
      textColor: scheme.onSurface,
      wheelPanel: wheelPanel,
      bandColor: bandColor,
      bandBorder: bandBorder,
      selectedColor: scheme.onSurface,
      idleColor: scheme.onSurfaceVariant.withValues(alpha: 0.72),
      isDark: isDark,
    );
  }
}

class _PickerDialogFrame extends StatelessWidget {
  final String title;
  final VoidCallback onConfirm;

  /// 遮罩/系统返回已 pop 路由时通知状态层置防重入标志，
  /// 退场动画期间再点确定不能多 pop 一层。
  final VoidCallback onRoutePopped;
  final Widget wheelContent;

  const _PickerDialogFrame({
    required this.title,
    required this.onConfirm,
    required this.onRoutePopped,
    required this.wheelContent,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = _WheelStyle.of(context);
    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) onRoutePopped();
      },
      child: Dialog(
        backgroundColor: style.dialogColor,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        child: LayoutBuilder(
          builder: (context, constraints) {
            // 原生 TimePickerDialog 内宽 310 + 左右 24 内边距 = 358，
            // 小屏时按可用宽度自适应。
            final width =
                constraints.maxWidth < 358 ? constraints.maxWidth : 358.0;
            return SizedBox(
              width: width,
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: style.textColor,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: onConfirm,
                          style: TextButton.styleFrom(
                            foregroundColor: scheme.primary,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 4,
                            ),
                          ),
                          child: const Text(
                            '确定',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Container(
                      height: 246,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: style.wheelPanel,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: style.isDark
                              ? Colors.white.withValues(alpha: 0.05)
                              : Colors.black.withValues(alpha: 0.04),
                        ),
                      ),
                      child: wheelContent,
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _StackedPickerShell<T> extends StatelessWidget {
  final bool animating;
  final bool showingEnd;
  final Animation<double> animation;
  final bool canPop;
  final VoidCallback onDismiss;

  /// 路由已被系统返回等路径 pop 时通知状态层置防重入标志，
  /// 退场动画期间再点确定/遮罩不能多 pop 一层。
  final VoidCallback onRoutePopped;
  final Widget Function(double width, double elevation, bool active)
      buildStartCard;
  final Widget Function(double width, double elevation, bool active)
      buildEndCard;

  const _StackedPickerShell({
    required this.animating,
    required this.showingEnd,
    required this.animation,
    required this.canPop,
    required this.onDismiss,
    required this.onRoutePopped,
    required this.buildStartCard,
    required this.buildEndCard,
  });

  // 叠卡静止时后卡完全藏在前卡后面，不露出底边；动画仍保留滑出与返回栈尾。
  static const double _tailScale = 1.0;
  static const double _tailOffset = 0.0;
  static const double _rearDim = 1.0;

  static double _clamp01(double v) => v < 0 ? 0.0 : (v > 1 ? 1.0 : v);

  static double _easeOutCubic(double t) {
    final x = _clamp01(t);
    final f = 1 - x;
    return 1 - f * f * f;
  }

  static double _easeInPow(double t, double p) =>
      math.pow(_clamp01(t), p).toDouble();

  static double _sinPi(double v) => math.sin(math.pi * _clamp01(v));

  static Widget _dimmed(Widget child, double factor) {
    final d = _clamp01(factor);
    // 始终保留 ColorFiltered 这一层：中途插入/移除会让子树 remount，
    // 滚轮 ScrollPosition 重置回 initialItem，卡面显示初始值。
    return ColorFiltered(
      colorFilter: ColorFilter.matrix(<double>[
        d,
        0,
        0,
        0,
        0,
        0,
        d,
        0,
        0,
        0,
        0,
        0,
        d,
        0,
        0,
        0,
        0,
        0,
        1,
        0,
      ]),
      child: child,
    );
  }

  static Widget _layer({
    required Key key,
    required Widget card,
    required bool active,
    required double dx,
    required double dy,
    required double scale,
    required double rotationDegrees,
    required double dim,
  }) {
    Widget content = IgnorePointer(
      ignoring: !active,
      child: ExcludeSemantics(
        excluding: !active,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {},
          child: RepaintBoundary(child: card),
        ),
      ),
    );
    content = _dimmed(content, dim);
    return Transform.translate(
      key: key,
      offset: Offset(dx, dy),
      child: Transform.rotate(
        angle: rotationDegrees * math.pi / 180,
        child: Transform.scale(scale: scale, child: content),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<T>(
      canPop: canPop,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) {
          onRoutePopped();
          return;
        }
        onDismiss();
      },
      child: Material(
        type: MaterialType.transparency,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final cardWidth =
                math.min(358.0, constraints.maxWidth - 32).clamp(240.0, 358.0);
            final exitDx = -(constraints.maxWidth / 2 + cardWidth * 0.5 + 100);
            return Stack(
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onDismiss,
                    child: const SizedBox.expand(),
                  ),
                ),
                Center(
                  child: AnimatedBuilder(
                    animation: animation,
                    builder: (context, _) {
                      final t = animating
                          ? animation.value
                          : (showingEnd ? 1.0 : 0.0);

                      // 结束页：从栈尾上移、放大并变亮到最前，最后轻轻收稳。
                      final endP = _easeOutCubic(_clamp01(t / 0.42));
                      final settle = _sinPi(_clamp01((t - 0.55) / 0.40));
                      final endScale =
                          _tailScale + (1 - _tailScale) * endP + 0.005 * settle;
                      final endDy = _tailOffset * (1 - endP);
                      final endDim =
                          _rearDim + (1 - _rearDim) * _easeOutCubic(endP);
                      final endElevation = 2.0 + 4.0 * endP + settle;

                      // 开始页前卡：沿左侧弧线完全滑出屏幕。
                      final outU = _clamp01(t / 0.36);
                      final outP = _easeInPow(outU, 1.35);

                      // 滑出后沿原路返回，从左侧绕回底部栈尾（在结束页后方）。
                      final inV = _easeOutCubic(_clamp01((t - 0.38) / 0.54));
                      final inS = 1 - inV;
                      final inP = _easeInPow(inS, 1.35);

                      final startActive = !animating && !showingEnd;
                      final endActive = !animating && showingEnd;

                      // 两张卡始终留在树中并带 key 换位：中途移出再插入
                      // 会销毁滚轮 ScrollableState，重新 attach 时按
                      // controller.initialItem 初始化，返回途中卡面
                      // 显示打开弹窗时的初始值而非用户刚选的值。
                      final returning = t >= 0.38;
                      final startLayer = _layer(
                        key: const ValueKey('stack_start_card'),
                        card: buildStartCard(
                          cardWidth,
                          returning ? 2.0 : 6.0,
                          startActive,
                        ),
                        active: startActive,
                        dx: exitDx * (returning ? inP : outP),
                        dy: returning
                            ? 130 * inP + _tailOffset * inV
                            : 130 * outP,
                        scale: 1 - 0.06 * (returning ? inP : outP),
                        rotationDegrees: 9 * (returning ? inP : outP),
                        dim: returning ? 1 - 0.14 * inP : 1 - 0.05 * outP,
                      );
                      final endLayer = _layer(
                        key: const ValueKey('stack_end_card'),
                        card: buildEndCard(cardWidth, endElevation, endActive),
                        active: endActive,
                        dx: 0,
                        dy: endDy,
                        scale: endScale,
                        rotationDegrees: 0,
                        dim: endDim,
                      );
                      // 滑出阶段开始卡在前，返回阶段藏到结束卡后面；
                      // 0.36~0.38 之间开始卡已完全滑出屏幕，换位不可见。
                      final layers = returning
                          ? [startLayer, endLayer]
                          : [endLayer, startLayer];

                      return Stack(
                        alignment: Alignment.center,
                        clipBehavior: Clip.none,
                        children: layers,
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _StackedPickerCard extends StatelessWidget {
  final double width;
  final String title;
  final VoidCallback? onConfirm;
  final Key? confirmKey;
  final Widget wheelContent;
  final double elevation;

  const _StackedPickerCard({
    required this.width,
    required this.title,
    required this.onConfirm,
    this.confirmKey,
    required this.wheelContent,
    required this.elevation,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = _WheelStyle.of(context);
    return SizedBox(
      width: width,
      child: Material(
        color: style.dialogColor,
        surfaceTintColor: Colors.transparent,
        elevation: elevation,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: style.textColor,
                      ),
                    ),
                  ),
                  TextButton(
                    key: confirmKey,
                    onPressed: onConfirm,
                    style: TextButton.styleFrom(
                      foregroundColor: scheme.primary,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                    ),
                    child: const Text(
                      '确定',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                height: 246,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: style.wheelPanel,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: style.isDark
                        ? Colors.white.withValues(alpha: 0.05)
                        : Colors.black.withValues(alpha: 0.04),
                  ),
                ),
                child: wheelContent,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WheelColumn extends StatelessWidget {
  final double width;
  final FixedExtentScrollController controller;
  final List<String> items;
  final int loopCycles;
  final int selectedIndex;
  final Color selectedColor;
  final Color idleColor;
  final String semanticsLabel;
  final ValueChanged<int> onChanged;

  const _WheelColumn({
    super.key,
    required this.width,
    required this.controller,
    required this.items,
    required this.loopCycles,
    required this.selectedIndex,
    required this.selectedColor,
    required this.idleColor,
    required this.semanticsLabel,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    const itemExtent = 46.0;
    return Semantics(
      label: semanticsLabel,
      child: SizedBox(
        width: width,
        height: 246,
        child: ListWheelScrollView.useDelegate(
          controller: controller,
          itemExtent: itemExtent,
          physics: const FixedExtentScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          diameterRatio: 1.38,
          perspective: 0.0045,
          squeeze: 1.0,
          overAndUnderCenterOpacity: 1.0,
          clipBehavior: Clip.none,
          onSelectedItemChanged: onChanged,
          childDelegate: ListWheelChildBuilderDelegate(
            childCount: items.length * loopCycles,
            builder: (context, index) {
              final selected = index == selectedIndex;
              final text = items[index % items.length];
              return Center(
                child: AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 140),
                  curve: Curves.easeOut,
                  style: TextStyle(
                    fontSize: selected ? 28 : 23,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    color: selected ? selectedColor : idleColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    height: 1,
                  ),
                  child: Text(text),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
