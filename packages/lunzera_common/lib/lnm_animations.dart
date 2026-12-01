import 'package:flutter/material.dart';

/// Simple, reusable entrance animation: fade + slight upward slide.
class LnmFadeIn extends StatelessWidget {
  const LnmFadeIn({super.key, required this.child, this.delay = Duration.zero});
  final Widget child;
  final Duration delay;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 420) + delay,
      curve: Curves.easeOutCubic,
      builder: (context, value, child) => Opacity(
        opacity: value.clamp(0.0, 1.0),
        child: Transform.translate(offset: Offset(0, (1 - value) * 14), child: child),
      ),
      child: child,
    );
  }
}

class LnmStaggerFadeIn extends StatelessWidget {
  const LnmStaggerFadeIn({
    super.key,
    required this.index,
    required this.child,
  });

  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final delay = Duration(milliseconds: index.clamp(0, 8) * 45);
    return LnmFadeIn(delay: delay, child: child);
  }
}
