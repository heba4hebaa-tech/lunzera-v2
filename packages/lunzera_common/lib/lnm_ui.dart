import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'lunzera_design_theme.dart';

class LnmGlassCard extends StatelessWidget {
  const LnmGlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = LunzeraTokens.of(context);
    return Container(
      margin: margin,
      padding: padding,
      decoration: tokens.card.copyWith(
        color: scheme.surface.withValues(alpha: tokens.isLight ? .96 : .88),
        boxShadow: [
          BoxShadow(
            color: scheme.primary.withValues(alpha: tokens.isLight ? .10 : .20),
            blurRadius: 28,
            offset: const Offset(0, 14),
            spreadRadius: -18,
          ),
        ],
      ),
      child: child,
    );
  }
}

class LnmPrimaryButton extends StatelessWidget {
  const LnmPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final tokens = LunzeraTokens.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: tokens.gradient,
        borderRadius: BorderRadius.circular(tokens.radius - 4),
        boxShadow: [
          BoxShadow(
            color: tokens.primary.withValues(alpha: .30),
            blurRadius: 20,
            offset: const Offset(0, 10),
            spreadRadius: -12,
          ),
        ],
      ),
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: Colors.transparent,
          foregroundColor: tokens.primary.computeLuminance() > .52 ? const Color(0xFF17130B) : Colors.white,
          elevation: 0,
          shadowColor: Colors.transparent,
        ),
        onPressed: onPressed,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[Icon(icon, size: 18), const SizedBox(width: 8)],
            Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
          ],
        ),
      ),
    );
  }
}

class LnmPageHeader extends StatelessWidget {
  const LnmPageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: TextStyle(fontSize: 22, height: 1.15, fontWeight: FontWeight.w900, color: scheme.onSurface)),
              if (subtitle != null) ...[
                const SizedBox(height: 5),
                Text(subtitle!, style: TextStyle(fontSize: 12, height: 1.5, color: scheme.onSurface.withValues(alpha: .62))),
              ],
            ],
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

class LnmShopHero extends StatelessWidget {
  const LnmShopHero({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onAction,
  });

  final String title;
  final String subtitle;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final tokens = LunzeraTokens.of(context);
    return Container(
      height: 176,
      margin: const EdgeInsets.fromLTRB(16, 14, 16, 4),
      padding: const EdgeInsets.all(18),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            tokens.primary.withValues(alpha: tokens.isLight ? .92 : .82),
            tokens.secondary.withValues(alpha: tokens.isLight ? .90 : .70),
          ],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
        borderRadius: BorderRadius.circular(tokens.radius + 6),
        border: Border.all(color: Colors.white.withValues(alpha: .30)),
        boxShadow: [
          BoxShadow(
            color: tokens.secondary.withValues(alpha: .28),
            blurRadius: 30,
            offset: const Offset(0, 16),
            spreadRadius: -18,
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            left: -28,
            bottom: -68,
            child: Container(
              width: 140,
              height: 140,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: .12),
                border: Border.all(color: Colors.white.withValues(alpha: .18)),
              ),
            ),
          ),
          Positioned(
            left: 22,
            top: 12,
            child: Icon(
              Icons.auto_awesome,
              size: 52,
              color: Colors.white.withValues(alpha: .22),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 20,
                        height: 1.18,
                        fontWeight: FontWeight.w900,
                        color: tokens.primary.computeLuminance() > .52
                            ? const Color(0xFF17130B)
                            : Colors.white,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.35,
                        color: (tokens.primary.computeLuminance() > .52
                                ? const Color(0xFF17130B)
                                : Colors.white)
                            .withValues(alpha: .82),
                      ),
                    ),
                  ],
                ),
              ),
              Align(
                alignment: Alignment.bottomRight,
                child: FilledButton(
                  onPressed: onAction,
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white.withValues(alpha: .94),
                    foregroundColor: tokens.secondary,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                  ),
                  child: const Text('تسوّقي الآن', style: TextStyle(fontWeight: FontWeight.w900)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class LnmSectionHeader extends StatelessWidget {
  const LnmSectionHeader({
    super.key,
    required this.title,
    required this.onSeeAll,
  });

  final String title;
  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: .10),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: scheme.primary.withValues(alpha: .20)),
            ),
            child: Icon(Icons.grid_view_rounded, size: 19, color: scheme.primary),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(title, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: scheme.onSurface))),
          TextButton.icon(
            onPressed: onSeeAll,
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 13),
            label: const Text('عرض الكل'),
          ),
        ],
      ),
    );
  }
}

/// مكوّنات واجهة موحّدة لكل تطبيقات LUNZERA.
/// تعتمد على ثيم التطبيق ولا تستخدم ألواناً ثابتة.
class LnmEmptyState extends StatelessWidget {
  const LnmEmptyState({
    super.key,
    required this.message,
    this.icon = Icons.inbox_outlined,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: c.primary.withValues(alpha: .08),
                borderRadius: BorderRadius.circular(22),
              ),
              child: Icon(icon, size: 34, color: c.primary),
            ),
            const SizedBox(height: 14),
            Text(message, textAlign: TextAlign.center, style: TextStyle(color: c.onSurface.withValues(alpha: .7), fontSize: 14)),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 14),
              FilledButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}

class LnmErrorState extends StatelessWidget {
  const LnmErrorState({super.key, required this.message, this.onRetry});
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 42, color: c.error),
            const SizedBox(height: 10),
            Text(message, textAlign: TextAlign.center, style: TextStyle(color: c.error)),
            if (onRetry != null) ...[
              const SizedBox(height: 12),
              FilledButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة')),
            ],
          ],
        ),
      ),
    );
  }
}

/// مكوّن حالة تحميل موحّد (U2) — يُستخدم في الشاشات الجديدة.
class LnmLoadingState extends StatelessWidget {
  const LnmLoadingState({super.key, this.message});
  final String? message;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(width: 34, height: 34, child: CircularProgressIndicator(strokeWidth: 3)),
            if (message != null) ...[
              const SizedBox(height: 14),
              Text(message!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: c.onSurface.withValues(alpha: .65), fontSize: 13)),
            ],
          ],
        ),
      ),
    );
  }
}

class LnmSkeletonList extends StatelessWidget {
  const LnmSkeletonList({super.key, this.count = 4});
  final int count;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return ListView.separated(
      physics: const NeverScrollableScrollPhysics(),
      shrinkWrap: true,
      itemCount: count,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (_, __) => Container(
        height: 76,
        decoration: BoxDecoration(
          color: c.surfaceVariant.withValues(alpha: .35),
          borderRadius: BorderRadius.circular(16),
        ),
      ),
    );
  }
}

/// تفضيل الوضع الليلي — مستقل عن ثيم الموقع المنشور.
class AppThemePrefs {
  AppThemePrefs._();
  static const _storage = FlutterSecureStorage();
  static const _key = 'lunzera_dark_mode';
  static final ValueNotifier<bool> notifier = ValueNotifier<bool>(false);

  static bool get dark => notifier.value;

  static Future<void> load() async {
    try {
      notifier.value = await _storage.read(key: _key) == 'true';
    } catch (_) {
      notifier.value = false;
    }
  }

  static Future<void> set(bool value) async {
    notifier.value = value;
    try {
      await _storage.write(key: _key, value: value ? 'true' : 'false');
    } catch (_) {}
  }

  static Future<void> toggle() => set(!notifier.value);

  /// يبني ثيمًا داكنًا من ثيم التطبيق المنشور مع الحفاظ على ألوان العلامة.
  static ThemeData darkTheme(ThemeData base, {required Color primary, required Color secondary}) {
    const bg = Color(0xFF121017);
    final surface = Color.alphaBlend(primary.withValues(alpha: .07), const Color(0xFF1D1926));
    const onSurface = Color(0xFFF5F1F8);
    final scheme = ColorScheme.dark(
      primary: primary,
      secondary: secondary,
      surface: surface,
      onSurface: onSurface,
      error: const Color(0xFFFF8A80),
    );
    final tokens = LunzeraTokens(
      primary: primary,
      secondary: secondary,
      success: const Color(0xFF2FBF8F),
      warning: const Color(0xFFE0A03A),
      danger: const Color(0xFFFF8A80),
      muted: const Color(0xFFA99CB8),
      radius: 18,
      gradient: LinearGradient(colors: [primary, secondary], begin: Alignment.topRight, end: Alignment.bottomLeft),
      surfaceGradient: LinearGradient(colors: [bg, surface], begin: Alignment.topCenter, end: Alignment.bottomCenter),
      isLight: false,
    );
    return base.copyWith(
      extensions: <ThemeExtension<dynamic>>[tokens],
      brightness: Brightness.dark,
      colorScheme: scheme,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: CupertinoPageTransitionsBuilder(),
        },
      ),
      scaffoldBackgroundColor: bg,
      canvasColor: bg,
      cardTheme: CardThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shadowColor: primary.withValues(alpha: .28),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: primary.withValues(alpha: .25)),
        ),
      ),
      dialogTheme: DialogThemeData(backgroundColor: surface),
      bottomSheetTheme: BottomSheetThemeData(backgroundColor: surface, modalBackgroundColor: surface),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: surface.withValues(alpha: .97),
        indicatorColor: primary.withValues(alpha: .16),
        indicatorShape: const StadiumBorder(),
        elevation: 0,
        height: 72,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: surface,
        foregroundColor: onSurface,
        iconTheme: const IconThemeData(color: onSurface),
      ),
      textTheme: base.textTheme.apply(bodyColor: onSurface, displayColor: onSurface),
      iconTheme: const IconThemeData(color: onSurface),
      dividerTheme: const DividerThemeData(color: Color(0x33FFFFFF)),
    );
  }
}
