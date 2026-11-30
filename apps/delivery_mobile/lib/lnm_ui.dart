import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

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
                color: c.primary.withOpacity(.08),
                borderRadius: BorderRadius.circular(22),
              ),
              child: Icon(icon, size: 34, color: c.primary),
            ),
            const SizedBox(height: 14),
            Text(message, textAlign: TextAlign.center, style: TextStyle(color: c.onSurface.withOpacity(.7), fontSize: 14)),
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
          color: c.surfaceVariant.withOpacity(.35),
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
    return base.copyWith(
      brightness: Brightness.dark,
      colorScheme: ColorScheme.dark(
        primary: primary,
        secondary: secondary,
        surface: const Color(0xFF171320),
        onSurface: const Color(0xFFF5F1F8),
        error: const Color(0xFFFF8A80),
      ),
      scaffoldBackgroundColor: const Color(0xFF100E16),
      canvasColor: const Color(0xFF100E16),
    );
  }
}
