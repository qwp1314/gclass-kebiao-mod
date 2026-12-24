import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/course.dart';
import '../theme/app_theme.dart';

/// Morphs the bottom-sheet area into a course bubble displaying the new course
/// info, flies it along a curved arc directly into [targetRect] on the week
/// timetable grid, and finishes with a tactile landing settle.
Future<void> playCourseFlyToGridAnimation({
  required BuildContext context,
  required CourseItem course,
  required Rect startRect,
  required Rect targetRect,
}) async {
  if (MediaQuery.of(context).disableAnimations) {
    HapticFeedback.mediumImpact();
    return;
  }

  final overlay = Overlay.of(context);
  final completer = Completer<void>();

  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (ctx) => _FlyingCourseBubbleOverlay(
      course: course,
      startRect: startRect,
      targetRect: targetRect,
      onComplete: () {
        entry.remove();
        if (!completer.isCompleted) {
          completer.complete();
        }
      },
    ),
  );

  overlay.insert(entry);
  await completer.future;
}

class _FlyingCourseBubbleOverlay extends StatefulWidget {
  final CourseItem course;
  final Rect startRect;
  final Rect targetRect;
  final VoidCallback onComplete;

  const _FlyingCourseBubbleOverlay({
    required this.course,
    required this.startRect,
    required this.targetRect,
    required this.onComplete,
  });

  @override
  State<_FlyingCourseBubbleOverlay> createState() =>
      _FlyingCourseBubbleOverlayState();
}

class _FlyingCourseBubbleOverlayState extends State<_FlyingCourseBubbleOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 760),
    );
    _ctrl.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        HapticFeedback.mediumImpact();
        widget.onComplete();
      }
    });
    _ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = CoursePalette.of(widget.course.colorIndex);
    final sheetColor = isDark ? const Color(0xFF171C26) : Colors.white;
    final bubbleBg = isDark ? palette.bgDark : palette.bgLight;
    final bubbleFg = isDark ? palette.fgDark : palette.fgLight;
    final shortRoom = widget.course.shortLocation;

    // Intermediate floating bubble size (compact pill floating above center-bottom)
    final midWidth = math.max(widget.targetRect.width * 1.65, 132.0);
    final midHeight = math.max(widget.targetRect.height * 1.08, 108.0);
    final midRect = Rect.fromCenter(
      center: Offset(
        widget.startRect.center.dx,
        widget.startRect.center.dy - 48,
      ),
      width: midWidth,
      height: midHeight,
    );

    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) {
          final v = _ctrl.value;

          // Phase 1 (0.0 -> 0.34): Sheet morphs & compresses into a plump floating bubble
          // Phase 2 (0.34 -> 0.90): Parabolic arc flight directly into targetRect
          // Phase 3 (0.90 -> 1.00): Elastic landing settle
          final Rect currentRect;
          final double radius;
          final Color currentBg;
          final double bubbleTextOpacity;
          final double shadowAlpha;
          final double scale;

          if (v < 0.34) {
            final t = Curves.easeOutCubic.transform(v / 0.34);
            currentRect = Rect.lerp(widget.startRect, midRect, t)!;
            radius = 24.0 + (22.0 - 24.0) * t;
            currentBg = Color.lerp(sheetColor, bubbleBg, t)!;
            bubbleTextOpacity = Curves.easeIn.transform(t);
            shadowAlpha = 0.22 * t;
            scale = 1.0;
          } else if (v < 0.90) {
            final rawT = (v - 0.34) / 0.56;
            final t = Curves.easeInOutCubic.transform(rawT);
            final base = Rect.lerp(midRect, widget.targetRect, t)!;
            // Graceful upward parabolic arc lift during flight
            final arcLift = -42.0 * math.sin(math.pi * rawT);
            currentRect = base.shift(Offset(0, arcLift));
            radius = 22.0 + (15.0 - 22.0) * t;
            currentBg = bubbleBg;
            bubbleTextOpacity = 1.0;
            shadowAlpha = 0.22 * (1.0 - rawT * 0.7);
            scale = 1.0 + 0.06 * math.sin(math.pi * rawT);
          } else {
            final t = (v - 0.90) / 0.10;
            currentRect = widget.targetRect;
            radius = 15.0;
            currentBg = bubbleBg;
            bubbleTextOpacity = 1.0;
            shadowAlpha = 0.05 * (1.0 - t);
            scale = 1.0 + 0.05 * math.sin(math.pi * t);
          }

          return Stack(
            children: [
              Positioned(
                left: currentRect.left,
                top: currentRect.top,
                width: currentRect.width,
                height: currentRect.height,
                child: Transform.scale(
                  scale: scale,
                  child: Material(
                    color: Colors.transparent,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: currentBg,
                        borderRadius: BorderRadius.circular(radius),
                        border: Border.all(
                          color: palette.accent.withValues(alpha: 0.45),
                          width: 1.2,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color:
                                palette.accent.withValues(alpha: shadowAlpha),
                            blurRadius: 20,
                            offset: const Offset(0, 10),
                          ),
                        ],
                      ),
                      child: Opacity(
                        opacity: bubbleTextOpacity,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              widget.course.name,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: bubbleFg,
                                height: 1.24,
                              ),
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (shortRoom.isNotEmpty)
                              Text(
                                shortRoom,
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w600,
                                  color: bubbleFg.withValues(alpha: 0.8),
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
