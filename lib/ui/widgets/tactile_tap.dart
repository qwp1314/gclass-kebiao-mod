import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Restrained press-scale micro-interaction (0.97 on press, instant release,
/// respects MediaQuery.disableAnimations).
class TactileTap extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  final double pressedScale;
  final bool haptic;

  const TactileTap({
    super.key,
    required this.child,
    required this.onTap,
    this.pressedScale = 0.97,
    this.haptic = false,
  });

  @override
  State<TactileTap> createState() => _TactileTapState();
}

class _TactileTapState extends State<TactileTap> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: () {
        if (widget.haptic) {
          HapticFeedback.selectionClick();
        }
        widget.onTap();
      },
      child: AnimatedScale(
        scale: (!reduceMotion && _pressed) ? widget.pressedScale : 1.0,
        duration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 70),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}
