import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// Native Flutter port of React Bits `<MetaBalls />` with compact proportions and
/// a physical fluid-coalesce state: when [completed] becomes true, all orbiting
/// metaballs smoothly spring onto a checkmark path and merge into a glowing
/// emerald green liquid checkmark.
class MetaBallsCanvas extends StatefulWidget {
  final Color color;
  final Color successColor;
  final bool completed;
  final int ballCount;
  final double speed;
  final double animationSize;
  final double clumpFactor;
  final double stickiness;
  final double stretch;
  final double wobble;
  final double cursorBallSize;
  final bool clickBurst;
  final bool intro;

  const MetaBallsCanvas({
    super.key,
    this.color = Colors.white,
    this.successColor = const Color(0xFF22C55E),
    this.completed = false,
    this.ballCount = 15,
    this.speed = 0.34,
    this.animationSize = 44.0,
    this.clumpFactor = 0.78,
    this.stickiness = 0.5,
    this.stretch = 0.5,
    this.wobble = 0.5,
    this.cursorBallSize = 2.4,
    this.clickBurst = true,
    this.intro = true,
  });

  @override
  State<MetaBallsCanvas> createState() => _MetaBallsCanvasState();
}

class _MetaBallBody {
  final double start;
  final double rate;
  final double reach;
  final int toggle;
  final double radius;
  final double delay;

  double x = 0, y = 0;
  double vx = 0, vy = 0;
  double fx = 0, fy = 0;
  double ax = 0, ay = 0;
  double avx = 0, avy = 0;
  double a = 0, b = 0;
  double va = 0, vb = 0;

  _MetaBallBody({
    required this.start,
    required this.rate,
    required this.reach,
    required this.toggle,
    required this.radius,
    required this.delay,
  });
}

class _MetaBallsCanvasState extends State<MetaBallsCanvas>
    with SingleTickerProviderStateMixin {
  static const double _visibleScale = 0.877;

  late final Ticker _ticker;
  late final List<_MetaBallBody> _balls;
  late final List<Offset> _checkPoints;

  Duration _lastElapsed = Duration.zero;
  double _phase = 0;
  double _clock = 0;
  double _introAt = 0;
  double _completeProgress = 0; // 0 -> 1 smooth color & radius morph

  // Cursor / pointer ball state
  double _cx = 0, _cy = 0, _cvx = 0, _cvy = 0;
  double _ca = 0, _cb = 0, _cva = 0, _cvb = 0;
  double _pulse = 0, _pulseVel = 0;
  bool _cursorReady = false;
  bool _pointerInside = false;
  double _px = 0, _py = 0;
  Size _viewSize = const Size(260, 240);

  static double _fract(double x) => x - x.floorToDouble();

  static List<double> _hash31(double p) {
    final r0 = _fract(p * 0.1031);
    final r1 = _fract(p * 0.103);
    final r2 = _fract(p * 0.0973);
    final dot = r0 * (r1 + 33.33) + r1 * (r2 + 33.33) + r2 * (r0 + 33.33);
    return [_fract(r0 + dot), _fract(r1 + dot), _fract(r2 + dot)];
  }

  static List<double> _hash33(List<double> v) {
    final p0 = _fract(v[0] * 0.1031);
    final p1 = _fract(v[1] * 0.103);
    final p2 = _fract(v[2] * 0.0973);
    final dot = p0 * (p1 + 33.33) + p1 * (p0 + 33.33) + p2 * (p2 + 33.33);
    final q0 = _fract(p0 + dot);
    final q1 = _fract(p1 + dot);
    final q2 = _fract(p2 + dot);
    return [
      _fract((q0 + q1) * q2),
      _fract((q0 + q0) * q1),
      _fract((q1 + q0) * q0),
    ];
  }

  static double _smoothstep(double a, double b, double x) {
    final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  static double _easeOut(double t) {
    final c = t.clamp(0.0, 1.0);
    return 1.0 - math.pow(1.0 - c, 3).toDouble();
  }

  static double _easeInOut(double t) {
    final x = t.clamp(0.0, 1.0);
    return x < 0.5 ? 4 * x * x * x : 1 - math.pow(-2 * x + 2, 3).toDouble() / 2;
  }

  /// Generates [total] evenly spaced anchor points along a bold, crisp checkmark ✓.
  static List<Offset> _buildCheckmarkPoints(int total) {
    const a = Offset(-11.2, 0.8);
    const b = Offset(-3.2, -7.8);
    const c = Offset(11.6, 8.2);
    final len1 = (b - a).distance;
    final len2 = (c - b).distance;
    final totalLen = len1 + len2;

    return List.generate(total, (i) {
      final frac = total <= 1 ? 0.5 : i / (total - 1);
      final dist = frac * totalLen;
      if (dist <= len1) {
        final t = dist / len1;
        return Offset.lerp(a, b, t)!;
      } else {
        final t = (dist - len1) / len2;
        return Offset.lerp(b, c, t)!;
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _introAt = widget.intro ? 0.0 : -1.0;
    final count = widget.ballCount.clamp(1, 30);
    _checkPoints = _buildCheckmarkPoints(count + 1);
    _balls = List.generate(count, (index) {
      final h1 = _hash31((index + 1).toDouble());
      final h2 = _hash33(h1);
      return _MetaBallBody(
        start: h1[0] * math.pi * 2,
        rate: 0.1 * math.pi + h1[1] * 0.3 * math.pi,
        reach: 4.5 + h1[1] * 4.5,
        toggle: (h2[0] * 2).floor(),
        radius: 1.35 + h2[2] * 0.8,
        delay: 0.08 + _fract(h1[2] * 7.31 + h2[1] * 3.17) * 0.45,
      );
    });

    _ticker = createTicker(_onTick)..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    final dtRaw = _lastElapsed == Duration.zero
        ? 1 / 60
        : (elapsed - _lastElapsed).inMicroseconds / 1e6;
    _lastElapsed = elapsed;
    final dt = dtRaw.clamp(0.001, 0.045);

    _clock += dt;
    if (widget.completed) {
      _completeProgress = (_completeProgress + dt * 2.6).clamp(0.0, 1.0);
    } else {
      _completeProgress = (_completeProgress - dt * 3.0).clamp(0.0, 1.0);
    }

    final lookSize = _introAt < 0 ? 1.0 : _easeOut((_clock - _introAt) / 0.5);
    final lookTime = _introAt < 0 ? double.infinity : (_clock - _introAt);

    // Move cursor ball (to last checkmark tip when completed, otherwise orbit/pointer)
    double tx, ty;
    if (widget.completed) {
      final tip = _checkPoints.last;
      tx = tip.dx;
      ty = tip.dy;
    } else if (_pointerInside) {
      tx = _px;
      ty = _py;
    } else {
      final out =
          lookTime.isInfinite ? 1.0 : _easeInOut((lookTime - 0.35) / 0.8);
      final spinAngle = -_clock * 2.15;
      tx = math.cos(spinAngle) * 8.2 * out;
      ty = math.sin(spinAngle) * 8.2 * out;
    }

    if (!_cursorReady) {
      _cx = tx;
      _cy = ty;
      _cursorReady = true;
    }
    final follow = widget.completed
        ? (1.0 - math.pow(1.0 - 0.22, dt * 60).toDouble())
        : (1.0 - math.pow(1.0 - 0.12, dt * 60).toDouble());
    final nx = _cx + (tx - _cx) * follow;
    final ny = _cy + (ty - _cy) * follow;
    final blend = 1.0 - math.exp(-dt / 0.05);
    _cvx += ((nx - _cx) / dt - _cvx) * blend;
    _cvy += ((ny - _cy) / dt - _cvy) * blend;
    _cx = nx;
    _cy = ny;

    final subSteps = math.max(1, (dt / (1 / 180)).ceil());
    final h = dt / subSteps;
    for (var s = 0; s < subSteps; s++) {
      _stepPhysics(h, lookSize, lookTime);
    }

    _deformCursor(dt);
    _pulseVel += (-170 * _pulse - 2 * 0.42 * 13 * _pulseVel) * dt;
    _pulse = math.max(-0.4, _pulse + _pulseVel * dt);

    if (mounted) setState(() {});
  }

  void _stepPhysics(double h, double lookSize, double lookTime) {
    if (widget.completed) {
      // Pull every metaball crisply onto the bold checkmark spine
      for (var i = 0; i < _balls.length; i++) {
        final b = _balls[i];
        final target = _checkPoints[i];
        b.fx = 72.0 * (target.dx - b.x) - 13.0 * b.vx;
        b.fy = 72.0 * (target.dy - b.y) - 13.0 * b.vy;
        b.vx += b.fx * h;
        b.vy += b.fy * h;
        b.x += b.vx * h;
        b.y += b.vy * h;
        b.a *= (1.0 - 10.0 * h).clamp(0.0, 1.0);
        b.b *= (1.0 - 10.0 * h).clamp(0.0, 1.0);
      }
      return;
    }

    final pull = 36.0 * widget.stickiness.clamp(0.0, 1.0);
    const reachFactor = 1.414;
    final cursorR =
        widget.cursorBallSize * _visibleScale * lookSize * (1.0 + _pulse);
    _phase += h * 2.15; // Unified clockwise ring rotation speed

    final count = _balls.length;
    for (var i = 0; i < count; i++) {
      final ball = _balls[i];
      final spread =
          lookTime.isInfinite ? 1.0 : _easeInOut((lookTime - i * 0.025) / 0.65);
      // Cohesive spinning liquid ring with subtle organic wave & speed bunching
      final baseTheta = (i / count) * math.pi * 2;
      final theta =
          baseTheta - _phase + 0.16 * math.sin(_phase * 1.4 + baseTheta * 2);
      final ringR = (8.2 + 1.15 * math.sin(_phase * 1.8 + baseTheta * 3)) *
          widget.clumpFactor *
          spread;
      final x = math.cos(theta) * ringR;
      final y = math.sin(theta) * ringR;

      ball.avx = ((x - ball.ax) / h).clamp(-40.0, 40.0);
      ball.avy = ((y - ball.ay) / h).clamp(-40.0, 40.0);
      ball.ax = x;
      ball.ay = y;
      ball.fx = 26 * (x - ball.x) - 6.2 * (ball.vx - ball.avx);
      ball.fy = 26 * (y - ball.y) - 6.2 * (ball.vy - ball.avy);
    }

    for (var i = 0; i < _balls.length; i++) {
      final p = _balls[i];
      final rp = p.radius * _visibleScale * lookSize;
      for (var j = i + 1; j < _balls.length; j++) {
        final q = _balls[j];
        final rq = q.radius * _visibleScale * lookSize;
        final dx = q.x - p.x;
        final dy = q.y - p.y;
        final dist = math.sqrt(dx * dx + dy * dy);
        final d = dist < 1e-4 ? 1e-4 : dist;
        final far = (rp + rq) * reachFactor;
        if (d >= far) continue;

        final core = (rp + rq) * 0.62;
        final double force;
        if (d < core) {
          force = -60.0 * (core - d);
        } else {
          final t = (d - core) / (far - core);
          force = pull *
              math.min(rp, rq) *
              _smoothstep(0, 0.6, t) *
              (1.0 - _smoothstep(0.82, 1.0, t));
        }
        final nx = dx / d;
        final ny = dy / d;
        p.fx += (nx * force) / (rp * rp + 0.05);
        p.fy += (ny * force) / (rp * rp + 0.05);
        q.fx -= (nx * force) / (rq * rq + 0.05);
        q.fy -= (ny * force) / (rq * rq + 0.05);
      }

      final dx = _cx - p.x;
      final dy = _cy - p.y;
      final dist = math.sqrt(dx * dx + dy * dy);
      final d = dist < 1e-4 ? 1e-4 : dist;
      final far = (rp + cursorR) * reachFactor;
      if (d < far) {
        final core = (rp + cursorR) * 0.62;
        final double force;
        if (d < core) {
          force = -140.0 * (core - d);
        } else {
          final t = (d - core) / (far - core);
          force = pull *
              0.6 *
              rp *
              _smoothstep(0, 0.6, t) *
              (1.0 - _smoothstep(0.82, 1.0, t));
        }
        p.fx += ((dx / d) * force) / (rp * rp + 0.05);
        p.fy += ((dy / d) * force) / (rp * rp + 0.05);
      }
    }

    final zeta = 0.85 - 0.68 * widget.wobble.clamp(0.0, 1.0);
    const omega = 13.0;
    for (final b in _balls) {
      b.vx += b.fx * h;
      b.vy += b.fy * h;
      b.x += b.vx * h;
      b.y += b.vy * h;

      final spd = math.sqrt(b.vx * b.vx + b.vy * b.vy);
      final amt = 0.55 * widget.stretch * _tanh(spd / 14.0);
      var ta = 0.0, tb = 0.0;
      if (spd > 1e-4) {
        ta = amt * (b.vx * b.vx - b.vy * b.vy) / (spd * spd);
        tb = amt * 2 * b.vx * b.vy / (spd * spd);
      }
      b.va += (omega * omega * (ta - b.a) - 2 * zeta * omega * b.va) * h;
      b.vb += (omega * omega * (tb - b.b) - 2 * zeta * omega * b.vb) * h;
      b.a += b.va * h;
      b.b += b.vb * h;

      if (!b.x.isFinite || !b.y.isFinite) {
        b.x = b.ax;
        b.y = b.ay;
        b.vx = 0;
        b.vy = 0;
        b.a = 0;
        b.b = 0;
      }
    }
  }

  void _deformCursor(double h) {
    if (widget.completed) {
      _ca *= (1.0 - 8.0 * h).clamp(0.0, 1.0);
      _cb *= (1.0 - 8.0 * h).clamp(0.0, 1.0);
      return;
    }
    final spd = math.sqrt(_cvx * _cvx + _cvy * _cvy);
    final amt = 0.55 * widget.stretch * _tanh(spd / 14.0);
    var ta = 0.0, tb = 0.0;
    if (spd > 1e-4) {
      ta = amt * (_cvx * _cvx - _cvy * _cvy) / (spd * spd);
      tb = amt * 2 * _cvx * _cvy / (spd * spd);
    }
    final zeta = 0.85 - 0.68 * widget.wobble.clamp(0.0, 1.0);
    const omega = 13.0;
    _cva += (omega * omega * (ta - _ca) - 2 * zeta * omega * _cva) * h;
    _cvb += (omega * omega * (tb - _cb) - 2 * zeta * omega * _cvb) * h;
    _ca += _cva * h;
    _cb += _cvb * h;
  }

  static double _tanh(double x) {
    final e2x = math.exp(2 * x.clamp(-10.0, 10.0));
    return (e2x - 1) / (e2x + 1);
  }

  Offset _toWorld(Offset local) {
    final scale = widget.animationSize / math.max(1.0, _viewSize.height);
    return Offset(
      (local.dx - _viewSize.width / 2) * scale,
      (_viewSize.height / 2 - local.dy) * scale,
    );
  }

  void _triggerBurst(Offset local) {
    if (!widget.clickBurst || widget.completed) return;
    final w = _toWorld(local);
    final radius = widget.animationSize * 0.42;
    for (final b in _balls) {
      final dx = b.x - w.dx;
      final dy = b.y - w.dy;
      final d = math.sqrt(dx * dx + dy * dy);
      if (d > radius || d < 1e-4) continue;
      final falloff = math.pow(1.0 - d / radius, 1.2).toDouble();
      final kick = 68.0 * falloff;
      b.vx += (dx / d) * kick - (dy / d) * kick * 0.3;
      b.vy += (dy / d) * kick + (dx / d) * kick * 0.3;
    }
    _pulseVel += 8.5;
  }

  @override
  Widget build(BuildContext context) {
    final lookSize = _introAt < 0 ? 1.0 : _easeOut((_clock - _introAt) / 0.5);
    final currentColor = Color.lerp(
      widget.color,
      widget.successColor,
      _easeOut(_completeProgress),
    )!;

    return LayoutBuilder(
      builder: (context, constraints) {
        _viewSize = Size(
          constraints.maxWidth.isFinite ? constraints.maxWidth : 260,
          constraints.maxHeight.isFinite ? constraints.maxHeight : 240,
        );
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) {
            final w = _toWorld(d.localPosition);
            _px = w.dx;
            _py = w.dy;
            _pointerInside = true;
            _triggerBurst(d.localPosition);
          },
          onPanStart: (d) {
            final w = _toWorld(d.localPosition);
            _px = w.dx;
            _py = w.dy;
            _pointerInside = true;
          },
          onPanUpdate: (d) {
            final w = _toWorld(d.localPosition);
            _px = w.dx;
            _py = w.dy;
            _pointerInside = true;
          },
          onPanEnd: (_) => _pointerInside = false,
          onTapUp: (_) => _pointerInside = false,
          onTapCancel: () => _pointerInside = false,
          child: CustomPaint(
            size: _viewSize,
            painter: _MetaBallsPainter(
              balls: _balls,
              cursorX: _cx,
              cursorY: _cy,
              cursorA: _ca,
              cursorB: _cb,
              cursorRadius: widget.cursorBallSize * lookSize * (1.0 + _pulse),
              lookSize: lookSize,
              completeProgress: _completeProgress,
              animationSize: widget.animationSize,
              color: currentColor,
            ),
          ),
        );
      },
    );
  }
}

class _MetaBallsPainter extends CustomPainter {
  final List<_MetaBallBody> balls;
  final double cursorX;
  final double cursorY;
  final double cursorA;
  final double cursorB;
  final double cursorRadius;
  final double lookSize;
  final double completeProgress;
  final double animationSize;
  final Color color;

  _MetaBallsPainter({
    required this.balls,
    required this.cursorX,
    required this.cursorY,
    required this.cursorA,
    required this.cursorB,
    required this.cursorRadius,
    required this.lookSize,
    required this.completeProgress,
    required this.animationSize,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final pxPerUnit = size.height / animationSize;
    final cx = size.width / 2;
    final cy = size.height / 2;

    final r = (color.r * 255.0).roundToDouble();
    final g = (color.g * 255.0).roundToDouble();
    final b = (color.b * 255.0).roundToDouble();
    final thresholdPaint = Paint()
      ..colorFilter = ColorFilter.matrix(<double>[
        0,
        0,
        0,
        0,
        r,
        0,
        0,
        0,
        0,
        g,
        0,
        0,
        0,
        0,
        b,
        0,
        0,
        0,
        22,
        -9.0 * 255,
      ]);

    canvas.saveLayer(rect, thresholdPaint);

    final blurSigma = (pxPerUnit * 1.15).clamp(7.0, 18.0);
    final blobPaint = Paint()
      ..color = Colors.white
      ..maskFilter = ui.MaskFilter.blur(ui.BlurStyle.normal, blurSigma);

    const checkStrokeRadius = 1.95;
    for (final ball in balls) {
      final rawRad = ball.radius * lookSize;
      final blendedRad =
          rawRad + (checkStrokeRadius - rawRad) * completeProgress;
      final radPx = blendedRad * pxPerUnit * 1.15;
      if (radPx <= 0.5) continue;
      _drawDeformedBlob(
        canvas,
        blobPaint,
        cx + ball.x * pxPerUnit,
        cy - ball.y * pxPerUnit,
        radPx,
        ball.a,
        ball.b,
      );
    }

    final cBlendedRad =
        cursorRadius + (checkStrokeRadius - cursorRadius) * completeProgress;
    final cRadPx = cBlendedRad * pxPerUnit * 1.12;
    if (cRadPx > 0.5) {
      _drawDeformedBlob(
        canvas,
        blobPaint,
        cx + cursorX * pxPerUnit,
        cy - cursorY * pxPerUnit,
        cRadPx,
        cursorA,
        cursorB,
      );
    }

    canvas.restore();
  }

  void _drawDeformedBlob(
    Canvas canvas,
    Paint paint,
    double x,
    double y,
    double radius,
    double a,
    double b,
  ) {
    final mag = math.sqrt(a * a + b * b).clamp(0.0, 0.45);
    if (mag < 0.01) {
      canvas.drawCircle(Offset(x, y), radius, paint);
      return;
    }
    final angle = 0.5 * math.atan2(-b, a);
    final sx = math.exp(mag);
    final sy = math.exp(-mag);
    canvas.save();
    canvas.translate(x, y);
    canvas.rotate(angle);
    canvas.scale(sx, sy);
    canvas.drawCircle(Offset.zero, radius, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MetaBallsPainter oldDelegate) => true;
}
