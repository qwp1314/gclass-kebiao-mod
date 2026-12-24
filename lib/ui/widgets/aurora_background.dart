import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// Impeller-safe, ultra-lightweight, zero-flicker Flutter Aurora curtain
/// with smooth color-palette morphing (e.g. adapting dynamically to the active
/// Hero course card color).
class AuroraBackground extends StatefulWidget {
  final List<Color> colorStops;
  final double amplitude;
  final double blend;
  final double heightFraction;
  final double speed;
  final double glow;
  final double opacity;
  final bool lightMode;
  final bool intro;

  const AuroraBackground({
    super.key,
    this.colorStops = const [
      Color(0xFF10B981),
      Color(0xFF3B82F6),
      Color(0xFF8B5CF6),
    ],
    this.amplitude = 1.0,
    this.blend = 0.5,
    this.heightFraction = 0.45,
    this.speed = 1.0,
    this.glow = 0.6,
    this.opacity = 0.9,
    this.lightMode = false,
    this.intro = true,
  });

  /// Curated multi-color Northern Lights combinations keyed by our 10 course
  /// accent colors so every Hero card drives a vivid 3-hue aurora (never flat monochrome).
  static const List<(Color, List<Color>)> _curatedPalettes = [
    // 0: Ocean Blue -> Emerald + Cobalt + Electric Violet
    (
      Color(0xFF3B82F6),
      [Color(0xFF10B981), Color(0xFF3B82F6), Color(0xFFA855F7)]
    ),
    // 1: Emerald Green -> Cyan + Emerald + Cobalt Blue
    (
      Color(0xFF10B981),
      [Color(0xFF06B6D4), Color(0xFF10B981), Color(0xFF3B82F6)]
    ),
    // 2: Warm Amber -> Coral Rose + Amber Gold + Neon Magenta
    (
      Color(0xFFF59E0B),
      [Color(0xFFF43F5E), Color(0xFFF59E0B), Color(0xFFEC4899)]
    ),
    // 3: Soft Violet -> Cyber Cyan + Violet + Cherry Pink
    (
      Color(0xFF8B5CF6),
      [Color(0xFF06B6D4), Color(0xFF8B5CF6), Color(0xFFEC4899)]
    ),
    // 4: Coral Rose -> Sunset Orange + Coral Rose + Electric Purple
    (
      Color(0xFFF43F5E),
      [Color(0xFFF97316), Color(0xFFF43F5E), Color(0xFFA855F7)]
    ),
    // 5: Cyan Teal -> Aurora Green + Cyan Teal + Indigo Violet
    (
      Color(0xFF06B6D4),
      [Color(0xFF10B981), Color(0xFF06B6D4), Color(0xFF6366F1)]
    ),
    // 6: Lime Olive -> Sunlit Gold + Lime Green + Aqua Cyan
    (
      Color(0xFF84CC16),
      [Color(0xFFFACC15), Color(0xFF84CC16), Color(0xFF06B6D4)]
    ),
    // 7: Magenta Pink -> Royal Violet + Magenta Pink + Sunset Orange
    (
      Color(0xFFEC4899),
      [Color(0xFF8B5CF6), Color(0xFFEC4899), Color(0xFFF97316)]
    ),
    // 8: Warm Terracotta -> Amber Gold + Tangerine + Crimson Rose
    (
      Color(0xFFF97316),
      [Color(0xFFFACC15), Color(0xFFF97316), Color(0xFFE11D48)]
    ),
    // 9: Indigo Slate -> Electric Cyan + Indigo + Neon Pink
    (
      Color(0xFF6366F1),
      [Color(0xFF06B6D4), Color(0xFF6366F1), Color(0xFFEC4899)]
    ),
  ];

  /// Derives a vivid 3-color multi-hue aurora combination anchored on a Hero
  /// card's accent color (wide hue spread so left/mid/right form distinct bands).
  static List<Color> paletteFromAccent(Color accent) {
    for (final entry in _curatedPalettes) {
      if (entry.$1 == accent) return entry.$2;
    }

    final hsl = HSLColor.fromColor(accent);
    final left = hsl
        .withHue((hsl.hue - 66 + 360) % 360)
        .withSaturation((hsl.saturation * 1.05).clamp(0.72, 0.94))
        .withLightness(0.52)
        .toColor();
    final mid = hsl
        .withSaturation((hsl.saturation * 1.05).clamp(0.74, 0.96))
        .withLightness(0.56)
        .toColor();
    final right = hsl
        .withHue((hsl.hue + 64) % 360)
        .withSaturation((hsl.saturation * 1.02).clamp(0.72, 0.94))
        .withLightness(0.58)
        .toColor();
    return [left, mid, right];
  }

  @override
  State<AuroraBackground> createState() => _AuroraBackgroundState();
}

class _AuroraBackgroundState extends State<AuroraBackground>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final ValueNotifier<int> _repaintTick = ValueNotifier<int>(0);

  double _phase = 0.0;
  double _reveal = 1.0;
  Duration _lastPaint = Duration.zero;
  Duration _lastTick = Duration.zero;

  late List<Color> _fromStops;
  late List<Color> _toStops;
  double _colorMix = 1.0;

  static const int _idleFrameUs = 33000; // ~30fps calm background drift
  static const int _morphFrameUs = 16000; // ~60fps during 0.55s color morph

  List<Color> _normalizeStops(List<Color> raw) {
    if (raw.length >= 3) return raw.sublist(0, 3);
    if (raw.length == 2) return [raw[0], raw[1], raw[1]];
    if (raw.length == 1) return [raw[0], raw[0], raw[0]];
    return const [Color(0xFF10B981), Color(0xFF3B82F6), Color(0xFF8B5CF6)];
  }

  bool _stopsEqual(List<Color> a, List<Color> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  List<Color> _currentStops() {
    if (_colorMix >= 1.0) return _toStops;
    final t = 1.0 - math.pow(1.0 - _colorMix, 3).toDouble();
    return List<Color>.generate(
      3,
      (i) => Color.lerp(_fromStops[i], _toStops[i], t) ?? _toStops[i],
    );
  }

  @override
  void initState() {
    super.initState();
    _reveal = widget.intro ? 0.0 : 1.0;
    _fromStops = _normalizeStops(widget.colorStops);
    _toStops = _fromStops;
    _colorMix = 1.0;
    _ticker = createTicker(_onTick)..start();
  }

  @override
  void didUpdateWidget(covariant AuroraBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = _normalizeStops(widget.colorStops);
    if (!_stopsEqual(_toStops, next)) {
      _fromStops = _currentStops();
      _toStops = next;
      _colorMix = 0.0;
      _repaintTick.value++;
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _repaintTick.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    final dtUs = _lastTick == Duration.zero
        ? 16667
        : (elapsed - _lastTick).inMicroseconds;
    _lastTick = elapsed;

    final isMorphing = _colorMix < 1.0 || _reveal < 1.0;
    final minUs = isMorphing ? _morphFrameUs : _idleFrameUs;
    if (_lastPaint != Duration.zero &&
        (elapsed - _lastPaint).inMicroseconds < minUs) {
      return;
    }
    _lastPaint = elapsed;

    final dt = (dtUs / 1e6).clamp(0.004, 0.08);
    if (_reveal < 1.0) {
      _reveal = (_reveal + dt / 1.2).clamp(0.0, 1.0);
    }
    if (_colorMix < 1.0) {
      _colorMix = (_colorMix + dt / 0.55).clamp(0.0, 1.0);
    }
    _phase = (_phase + dt * 0.32 * widget.speed) % (math.pi * 2);
    _repaintTick.value++;
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.of(context).disableAnimations;
    if (reduce && _ticker.isActive) {
      _ticker.stop();
      _reveal = 1.0;
      _colorMix = 1.0;
    } else if (!reduce && !_ticker.isActive) {
      _ticker.start();
    }

    final effectiveOpacity =
        widget.lightMode ? widget.opacity * 0.54 : widget.opacity;

    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _AuroraPainter(
            repaint: _repaintTick,
            phaseGetter: () => reduce ? 0.6 : _phase,
            revealGetter: () => reduce ? 1.0 : _reveal,
            stopsGetter: _currentStops,
            amplitude: widget.amplitude,
            blend: widget.blend,
            heightFraction: widget.heightFraction,
            glow: widget.glow,
            opacity: effectiveOpacity,
            lightMode: widget.lightMode,
          ),
        ),
      ),
    );
  }
}

class _AuroraPainter extends CustomPainter {
  final double Function() phaseGetter;
  final double Function() revealGetter;
  final List<Color> Function() stopsGetter;
  final double amplitude;
  final double blend;
  final double heightFraction;
  final double glow;
  final double opacity;
  final bool lightMode;

  _AuroraPainter({
    required super.repaint,
    required this.phaseGetter,
    required this.revealGetter,
    required this.stopsGetter,
    required this.amplitude,
    required this.blend,
    required this.heightFraction,
    required this.glow,
    required this.opacity,
    required this.lightMode,
  });

  Color _sampleStop(List<Color> stops, double t) {
    final clamped = t.clamp(0.0, 1.0);
    final scaled = clamped * (stops.length - 1);
    final i = scaled.floor().clamp(0, stops.length - 2);
    final f = scaled - i;
    final eased = f * f * (3 - 2 * f);
    return Color.lerp(stops[i], stops[i + 1], eased)!;
  }

  void _drawEllipticalGlow(
    Canvas canvas, {
    required Offset center,
    required double radiusX,
    required double radiusY,
    required Color color,
    required double peakAlpha,
    double angle = 0.0,
  }) {
    if (peakAlpha <= 0.002 || radiusX <= 1 || radiusY <= 1) return;
    final a = peakAlpha.clamp(0.0, 1.0);
    final paint = Paint()
      ..shader = ui.Gradient.radial(
        Offset.zero,
        1.0,
        [
          color.withValues(alpha: a),
          color.withValues(alpha: a * 0.56),
          color.withValues(alpha: a * 0.16),
          color.withValues(alpha: 0.0),
        ],
        const [0.0, 0.38, 0.74, 1.0],
      );

    canvas.save();
    canvas.translate(center.dx, center.dy);
    if (angle != 0.0) {
      canvas.rotate(angle);
    }
    canvas.scale(radiusX, radiusY);
    canvas.drawCircle(Offset.zero, 1.0, paint);
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final rRaw = revealGetter();
    final reveal = 1.0 - math.pow(1.0 - rRaw, 3).toDouble();
    if (reveal <= 0.001) return;

    final theta = phaseGetter();
    final stops = stopsGetter();
    final curtainH = size.height * heightFraction * (0.45 + 0.55 * reveal);
    final softness = 0.86 + blend * 0.22 + glow * 0.16;
    final sway = 0.11 * amplitude.clamp(0.2, 1.8);

    final cLeft = stops[0];
    final cMid = stops[1];
    final cRight = stops[2];
    final cLeftMid = _sampleStop(stops, 0.30);
    final cMidRight = _sampleStop(stops, 0.72);

    canvas.save();
    canvas.clipRect(
      Rect.fromLTWH(0, 0, size.width, math.min(size.height, curtainH * 1.28)),
    );

    // 1. Distinct left color lobe (Stop 0)
    _drawEllipticalGlow(
      canvas,
      center: Offset(
        size.width * (0.08 + math.sin(theta) * sway),
        -curtainH * 0.02,
      ),
      radiusX: size.width * 0.48 * softness,
      radiusY: curtainH * 0.86 * softness,
      color: cLeft,
      peakAlpha: opacity * reveal * 0.50,
      angle: -0.18 + math.sin(theta) * 0.06,
    );

    // 2. Hero center-top curtain lobe (Stop 1)
    _drawEllipticalGlow(
      canvas,
      center: Offset(
        size.width * (0.50 + math.cos(theta * 0.9) * sway),
        -curtainH * 0.06,
      ),
      radiusX: size.width * 0.46 * softness,
      radiusY: curtainH * 0.92 * (0.94 + 0.08 * math.sin(theta * 2)) * softness,
      color: cMid,
      peakAlpha: opacity * reveal * 0.46,
      angle: math.cos(theta) * 0.08,
    );

    // 3. Contrasting right jewel lobe (Stop 2)
    _drawEllipticalGlow(
      canvas,
      center: Offset(
        size.width * (0.94 + math.sin(theta + 2.1) * sway * 0.9),
        curtainH * 0.02,
      ),
      radiusX: size.width * 0.50 * softness,
      radiusY: curtainH * 0.88 * softness,
      color: cRight,
      peakAlpha: opacity * reveal * 0.50,
      angle: 0.22 + math.cos(theta * 1.1) * 0.06,
    );

    // 4. Sweeping tilted aurora ribbon A (left -> center shimmer)
    _drawEllipticalGlow(
      canvas,
      center: Offset(
        size.width * (0.30 + math.sin(theta * 1.25 + 0.6) * sway * 1.25),
        curtainH * (0.18 + math.cos(theta * 1.1) * 0.05),
      ),
      radiusX: size.width * 0.44 * softness,
      radiusY: curtainH * 0.36 * softness,
      color: cLeftMid,
      peakAlpha: opacity * reveal * (lightMode ? 0.30 : 0.36),
      angle: -0.26 + math.sin(theta * 0.8) * 0.07,
    );

    // 5. Sweeping tilted aurora ribbon B (center -> right shimmer)
    _drawEllipticalGlow(
      canvas,
      center: Offset(
        size.width * (0.72 + math.cos(theta * 1.15 + 1.4) * sway * 1.25),
        curtainH * (0.20 + math.sin(theta * 1.05) * 0.05),
      ),
      radiusX: size.width * 0.42 * softness,
      radiusY: curtainH * 0.34 * softness,
      color: cMidRight,
      peakAlpha: opacity * reveal * (lightMode ? 0.30 : 0.36),
      angle: 0.24 + math.cos(theta * 0.9) * 0.07,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _AuroraPainter oldDelegate) =>
      oldDelegate.lightMode != lightMode ||
      oldDelegate.opacity != opacity ||
      oldDelegate.heightFraction != heightFraction;
}
