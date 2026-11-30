import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'lunzera_design_theme.dart';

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
      scaffoldBackgroundColor: bg,
      canvasColor: bg,
      cardTheme: CardThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: primary.withValues(alpha: .25)),
        ),
      ),
      dialogTheme: DialogThemeData(backgroundColor: surface),
      bottomSheetTheme: BottomSheetThemeData(backgroundColor: surface, modalBackgroundColor: surface),
      navigationBarTheme: NavigationBarThemeData(backgroundColor: surface, indicatorColor: primary.withValues(alpha: .2)),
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
