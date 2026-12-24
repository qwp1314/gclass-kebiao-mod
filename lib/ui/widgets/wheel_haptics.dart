import 'package:flutter/services.dart';

/// 滚轮轻震动统一入口。
///
/// Flutter 默认的 [HapticFeedback] 走 `View.performHapticFeedback`，部分机型
/// 关闭系统「触摸反馈」后完全不出震。这里直接调用原生 Vibrator 发一记短震，
/// 系统不支持或调用失败时再退回 [HapticFeedback.lightImpact]。
class WheelHaptics {
  static const MethodChannel _channel =
      MethodChannel('com.arousx.gdbtu_kebiao/native');

  static Future<void> tick() async {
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
