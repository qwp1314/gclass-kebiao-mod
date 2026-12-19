import 'package:audioplayers/audioplayers.dart';

/// 棘轮轻响：播放 assets/sounds/ratchet.wav，极短「嗒」一声。
/// 用低延迟模式，滚轮每过一周调用一次 [tick] 不会排队卡顿。
class RatchetSound {
  RatchetSound._();

  static final AudioPlayer _player = AudioPlayer(playerId: 'gclass-ratchet');
  static bool _inited = false;
  static bool _sourceReady = false;

  /// 打开选周弹层前预热：加载音频到低延迟通道，首次滚动即可发声。
  static Future<void> preload() async {
    if (_inited) return;
    _inited = true;
    try {
      await _player.setPlayerMode(PlayerMode.lowLatency);
      await _player.setReleaseMode(ReleaseMode.stop);
      await _player.setSource(AssetSource('sounds/ratchet.wav'));
      _sourceReady = true;
    } catch (_) {
      _inited = false;
    }
  }

  /// 响一声「嗒」：从头重放，叠在下一次滚动之前不等待上一声播完。
  static Future<void> tick() async {
    try {
      if (!_inited) await preload();
      await _player.stop();
      if (_sourceReady) {
        await _player.resume();
      } else {
        await _player.play(
          AssetSource('sounds/ratchet.wav'),
          mode: PlayerMode.lowLatency,
        );
      }
    } catch (_) {
      // 声音失败不影响选周交互。
    }
  }
}