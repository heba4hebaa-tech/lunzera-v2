import 'package:flutter/material.dart';

/// Shared page transition (fade + slight upward slide) for new LUNZERA screens.
Route<T> lnmPageTransition<T extends Object?>(Widget page) {
  return PageRouteBuilder<T>(
    pageBuilder: (_, __, ___) => page,
    transitionDuration: const Duration(milliseconds: 320),
    reverseTransitionDuration: const Duration(milliseconds: 240),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(begin: const Offset(0, .06), end: Offset.zero)
              .animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// Navigate with the shared fade+slide transition.
Future<T?> lnmPush<T extends Object?>(BuildContext context, Widget page) {
  return Navigator.of(context).push<T>(lnmPageTransition(page));
}

/// Stable hero tag shared by product list cards and the detail gallery.
String lnmProductHeroTag(String productId) => 'lnm_product_hero_$productId';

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

/// Animated favorite (heart) button used on product cards and detail screens.
class LnmAnimatedFavoriteButton extends StatelessWidget {
  const LnmAnimatedFavoriteButton({
    super.key,
    required this.active,
    required this.onPressed,
    this.size = 24,
    this.activeColor = const Color(0xFFFF7AA8),
    this.background,
    this.icon,
  });

  final bool active;
  final VoidCallback onPressed;
  final double size;
  final Color activeColor;
  final Color? background;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final child = AnimatedSwitcher(
      duration: const Duration(milliseconds: 260),
      switchInCurve: Curves.easeOutBack,
      transitionBuilder: (child, animation) => ScaleTransition(
        scale: animation,
        child: FadeTransition(opacity: animation, child: child),
      ),
      child: Icon(
        key: ValueKey<bool>(active),
        active ? (icon ?? Icons.favorite_rounded) : (icon ?? Icons.favorite_border_rounded),
        size: size,
        color: active ? activeColor : null,
      ),
    );
    final button = IconButton(
      onPressed: onPressed,
      visualDensity: VisualDensity.compact,
      splashRadius: 22,
      icon: child,
    );
    if (background == null) return button;
    return DecoratedBox(
      decoration: BoxDecoration(color: background, shape: BoxShape.circle),
      child: button,
    );
  }
}
