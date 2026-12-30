import 'package:flutter/services.dart';

/// 滚轮轻震动统一入口。
///
/// Flutter 默认的 [HapticFeedback] 走 `View.performHapticFeedback`，部分机型
/// 关闭系统「触摸反馈」后完全不出震。这里直接调用原生 Vibrator 发一记短震，
/// 系统不支持或调用失败时再退回 [HapticFeedback.lightImpact]。
class WheelHaptics {
  static const MethodChannel _channel =
      MethodChannel('com.arousx.gdbtu_kebiao/native');

  /// 最小震动间隔：快速甩动滚轮时格子通过间隔可小于单次震动时长，
  /// 不节流会连续重启马达变成持续嗡鸣、且平台通道调用堆积。
  static const Duration _minInterval = Duration(milliseconds: 35);

  /// 用单调时钟节流：墙钟被 NTP/手动回拨时差值为负，
  /// 会把震动吞掉直到墙钟追上上次 tick 时刻。
  static final Stopwatch _clock = Stopwatch()..start();
  static Duration? _lastTickAt;

  static Future<void> tick() async {
    final now = _clock.elapsed;
    final last = _lastTickAt;
    if (last != null && now - last < _minInterval) return;
    _lastTickAt = now;
    try {
      final ok = await _channel.invokeMethod<bool>(
        'vibrate',
        {'durationMs': 18, 'amplitude': 96},
      );
      if (ok == true) return;
    } catch (_) {
      // 测试环境或非 Android 平台没有原生通道，走 Flutter 兜底。
    }
    await HapticFeedback.lightImpact();
  }
}
