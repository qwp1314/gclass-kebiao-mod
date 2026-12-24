import 'dart:async';

import 'package:audioplayers/audioplayers.dart';

/// 棘轮轻响：播放 assets/sounds/ratchet.wav，极短「嗒」一声。
/// 用低延迟模式，滚轮每过一周调用一次 [tick] 不会排队卡顿。
class RatchetSound {
  RatchetSound._();

  static final AudioPlayer _player = AudioPlayer(playerId: 'gclass-ratchet');
  static Future<void>? _preloadFuture;
  static Future<void> _tickChain = Future<void>.value();
  static int _tickGeneration = 0;

  /// 打开选周弹层前预热：加载音频到低延迟通道，首次滚动即可发声。
  /// 并发调用共用同一个 Future，tick 不会与 setSource 抢跑。
  static Future<void> preload() {
    return _preloadFuture ??= () async {
      try {
        await _player.setPlayerMode(PlayerMode.lowLatency);
        await _player.setReleaseMode(ReleaseMode.stop);
        await _player.setSource(AssetSource('sounds/ratchet.wav'));
      } catch (_) {
        _preloadFuture = null; // 失败后下次打开弹层可重试
      }
    }();
  }

  /// 响一声「嗒」：从头重放。快速滚动时串行执行，避免多个 stop/resume
  /// 交错把声音吞掉；还没轮到就被更新的 tick 覆盖的旧 tick 直接跳过。
  static void tick() {
    final generation = ++_tickGeneration;
    _tickChain = _tickChain.then((_) async {
      if (generation != _tickGeneration) return;
      try {
        await preload();
        if (generation != _tickGeneration) return;
        await _player.stop();
        await _player.resume();
      } catch (_) {
        // 声音失败不影响选周交互。
      }
    });
  }
}
