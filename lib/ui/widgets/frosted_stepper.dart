import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class StepperStepData {
  final String title;
  final Widget child;
  final IconData? icon;

  const StepperStepData({
    required this.title,
    required this.child,
    this.icon,
  });
}

/// Native Flutter port of React Bits `<Stepper />`:
/// - Frosted glass panel with subtle top rim highlight
/// - Top horizontal step track with sliding glider tile & animated checkmark badges
/// - Directional horizontal slide + smooth `AnimatedSize` height morph
/// - Back / Continue / Complete footer buttons
class FrostedStepper extends StatefulWidget {
  final List<StepperStepData> steps;
  final int initialStep; // 1-based
  final ValueChanged<int>? onStepChange;
  final VoidCallback onFinalStepCompleted;
  final String backButtonText;
  final String nextButtonText;
  final String completeButtonText;
  final Color? accentColor;
  final double radius;

  const FrostedStepper({
    super.key,
    required this.steps,
    this.initialStep = 1,
    this.onStepChange,
    required this.onFinalStepCompleted,
    this.backButtonText = '上一步',
    this.nextButtonText = '下一步',
    this.completeButtonText = '开始同步',
    this.accentColor,
    this.radius = 24,
  });

  @override
  State<FrostedStepper> createState() => _FrostedStepperState();
}

class _FrostedStepperState extends State<FrostedStepper> {
  late int _currentStep; // 1..steps.length
  int _direction = 1;

  @override
  void initState() {
    super.initState();
    _currentStep = widget.initialStep.clamp(1, widget.steps.length);
  }

  void _goTo(int nextStep) {
    final total = widget.steps.length;
    if (nextStep > total) {
      HapticFeedback.mediumImpact();
      widget.onFinalStepCompleted();
      return;
    }
    final clamped = nextStep.clamp(1, total);
    if (clamped == _currentStep) return;
    HapticFeedback.selectionClick();
    setState(() {
      _direction = clamped > _currentStep ? 1 : -1;
      _currentStep = clamped;
    });
    widget.onStepChange?.call(clamped);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduce = MediaQuery.of(context).disableAnimations;
    final total = widget.steps.length;
    final isLast = _currentStep == total;

    final frameColor = isDark
        ? const Color(0xF5161B26)
        : const Color(0xFAF7F8FC);
    final frameBorder = isDark
        ? Colors.white.withValues(alpha: 0.14)
        : const Color(0xFF18181B).withValues(alpha: 0.10);
    final wellColor = isDark
        ? Colors.white.withValues(alpha: 0.07)
        : const Color(0xFF18181B).withValues(alpha: 0.05);
    final tileTop = isDark ? const Color(0xFF343B4D) : Colors.white;
    final tileBottom =
        isDark ? const Color(0xFF252A38) : const Color(0xFFF6F6F9);
    final ink = isDark ? const Color(0xFFF4F4F5) : const Color(0xFF18181B);
    final muted = isDark
        ? const Color(0xFFF4F4F5).withValues(alpha: 0.55)
        : const Color(0xFF18181B).withValues(alpha: 0.55);
    final faint = isDark
        ? Colors.white.withValues(alpha: 0.22)
        : const Color(0xFF18181B).withValues(alpha: 0.16);
    final solid = widget.accentColor ?? ink;
    final solidInk = ThemeData.estimateBrightnessForColor(solid) ==
            Brightness.light
        ? const Color(0xFF18181B)
        : Colors.white;

    final wellRadius = (widget.radius - 8).clamp(6.0, 20.0);
    final tileRadius = (wellRadius - 4).clamp(4.0, 16.0);

    return Container(
      constraints: const BoxConstraints(maxWidth: 420),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: frameColor,
        borderRadius: BorderRadius.circular(widget.radius),
        border: Border.all(color: frameBorder, width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.55 : 0.18),
            blurRadius: 32,
            offset: const Offset(0, 16),
          ),
        ],
      ),
      child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Top indicator track with sliding glider tile
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: wellColor,
                  borderRadius: BorderRadius.circular(wellRadius),
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final totalW = constraints.maxWidth;
                    const gap = 4.0;
                    final segW =
                        (totalW - gap * (total - 1)) / total;
                    final gliderLeft = (_currentStep - 1) * (segW + gap);

                    return SizedBox(
                      height: 40,
                      child: Stack(
                        children: [
                          // Animated spring glider tile
                          AnimatedPositioned(
                            duration: reduce
                                ? Duration.zero
                                : const Duration(milliseconds: 420),
                            curve: Curves.easeOutBack,
                            left: gliderLeft,
                            top: 0,
                            width: segW,
                            height: 40,
                            child: Container(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [tileTop, tileBottom],
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                ),
                                borderRadius:
                                    BorderRadius.circular(tileRadius),
                                border: Border.all(
                                  color: isDark
                                      ? Colors.white.withValues(alpha: 0.10)
                                      : Colors.black.withValues(alpha: 0.06),
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black
                                        .withValues(alpha: isDark ? 0.4 : 0.12),
                                    blurRadius: 8,
                                    offset: const Offset(0, 3),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          // Step indicator buttons
                          Row(
                            children: List.generate(total, (i) {
                              final stepNum = i + 1;
                              final isComplete = stepNum < _currentStep;
                              final isActive = stepNum == _currentStep;
                              final data = widget.steps[i];
                              final showTitle = totalW > 300;

                              return Expanded(
                                child: Padding(
                                  padding: EdgeInsets.only(
                                    right: i == total - 1 ? 0 : gap,
                                  ),
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => _goTo(stepNum),
                                    child: Center(
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          AnimatedContainer(
                                            duration: const Duration(
                                              milliseconds: 220,
                                            ),
                                            width: 22,
                                            height: 22,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: isComplete
                                                  ? solid
                                                  : Colors.transparent,
                                              border: isComplete
                                                  ? null
                                                  : Border.all(
                                                      color: isActive
                                                          ? ink
                                                          : faint,
                                                      width:
                                                          isActive ? 1.5 : 1.0,
                                                    ),
                                            ),
                                            child: Center(
                                              child: isComplete
                                                  ? Icon(
                                                      Icons.check_rounded,
                                                      size: 14,
                                                      color: solidInk,
                                                    )
                                                  : data.icon != null
                                                      ? Icon(
                                                          data.icon,
                                                          size: 12.5,
                                                          color: isActive
                                                              ? ink
                                                              : muted,
                                                        )
                                                      : Text(
                                                          '$stepNum',
                                                          style: TextStyle(
                                                            fontSize: 11.5,
                                                            fontWeight:
                                                                FontWeight.w700,
                                                            color: isActive
                                                                ? ink
                                                                : muted,
                                                          ),
                                                        ),
                                            ),
                                          ),
                                          if (showTitle) ...[
                                            const SizedBox(width: 6),
                                            Flexible(
                                              child: Text(
                                                data.title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                  color:
                                                      (isActive || isComplete)
                                                          ? ink
                                                          : muted,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),

              // Smooth height-morphing + directional slide body
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 22, 14, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AnimatedSize(
                      duration: reduce
                          ? Duration.zero
                          : const Duration(milliseconds: 360),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: ClipRect(
                        child: AnimatedSwitcher(
                          duration: reduce
                              ? Duration.zero
                              : const Duration(milliseconds: 300),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          transitionBuilder: (child, anim) {
                            final isIncoming =
                                child.key == ValueKey(_currentStep);
                            final dx = isIncoming
                                ? _direction * 0.14
                                : -_direction * 0.14;
                            return FadeTransition(
                              opacity: anim,
                              child: SlideTransition(
                                position: Tween<Offset>(
                                  begin: Offset(dx, 0),
                                  end: Offset.zero,
                                ).animate(anim),
                                child: child,
                              ),
                            );
                          },
                          child: KeyedSubtree(
                            key: ValueKey(_currentStep),
                            child: widget.steps[_currentStep - 1].child,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),

                    // Footer: Back & Next / Complete
                    Row(
                      children: [
                        AnimatedOpacity(
                          opacity: _currentStep > 1 ? 1.0 : 0.0,
                          duration: const Duration(milliseconds: 180),
                          child: IgnorePointer(
                            ignoring: _currentStep <= 1,
                            child: GestureDetector(
                              onTap: () => _goTo(_currentStep - 1),
                              child: Container(
                                height: 38,
                                padding: const EdgeInsets.only(
                                  left: 10,
                                  right: 14,
                                ),
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [tileTop, tileBottom],
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                  ),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: isDark
                                        ? Colors.white.withValues(alpha: 0.09)
                                        : Colors.black.withValues(alpha: 0.08),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.chevron_left_rounded,
                                      size: 18,
                                      color: ink,
                                    ),
                                    const SizedBox(width: 2),
                                    Text(
                                      widget.backButtonText,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                        color: ink,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        const Spacer(),
                        GestureDetector(
                          onTap: () => _goTo(_currentStep + 1),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            height: 38,
                            padding: const EdgeInsets.only(left: 15, right: 11),
                            decoration: BoxDecoration(
                              color: solid,
                              borderRadius: BorderRadius.circular(12),
                              boxShadow: [
                                BoxShadow(
                                  color: solid.withValues(alpha: 0.3),
                                  blurRadius: 12,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  isLast
                                      ? widget.completeButtonText
                                      : widget.nextButtonText,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: solidInk,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Icon(
                                  isLast
                                      ? Icons.check_rounded
                                      : Icons.chevron_right_rounded,
                                  size: 18,
                                  color: solidInk,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
  }
}
