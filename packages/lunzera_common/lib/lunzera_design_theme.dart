import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'lunzera_palettes.dart';

/// رموز التصميم المشتركة لكل شاشات LUNZERA (زجاج، عمق، تدرّجات، حالات).
@immutable
class LunzeraTokens extends ThemeExtension<LunzeraTokens> {
  const LunzeraTokens({
    required this.primary,
    required this.secondary,
    required this.success,
    required this.warning,
    required this.danger,
    required this.muted,
    required this.radius,
    required this.gradient,
    required this.surfaceGradient,
    required this.isLight,
  });

  final Color primary, secondary, success, warning, danger, muted;
  final double radius;
  final LinearGradient gradient, surfaceGradient;
  final bool isLight;

  @override
  LunzeraTokens copyWith({Color? primary, Color? secondary, Color? success, Color? warning, Color? danger, Color? muted, double? radius, LinearGradient? gradient, LinearGradient? surfaceGradient, bool? isLight}) =>
      LunzeraTokens(
        primary: primary ?? this.primary,
        secondary: secondary ?? this.secondary,
        success: success ?? this.success,
        warning: warning ?? this.warning,
        danger: danger ?? this.danger,
        muted: muted ?? this.muted,
        radius: radius ?? this.radius,
        gradient: gradient ?? this.gradient,
        surfaceGradient: surfaceGradient ?? this.surfaceGradient,
        isLight: isLight ?? this.isLight,
      );

  @override
  LunzeraTokens lerp(ThemeExtension<LunzeraTokens>? other, double t) {
    if (other is! LunzeraTokens) return this;
    return LunzeraTokens(
      primary: Color.lerp(primary, other.primary, t)!,
      secondary: Color.lerp(secondary, other.secondary, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      radius: radius + (other.radius - radius) * t,
      gradient: LinearGradient.lerp(gradient, other.gradient, t)!,
      surfaceGradient: LinearGradient.lerp(surfaceGradient, other.surfaceGradient, t)!,
      isLight: t < .5 ? isLight : other.isLight,
    );
  }

  /// بطاقة زجاجية موحّدة: حد ضوئي + ظل داخلي + ظل خارجي.
  BoxDecoration get card => BoxDecoration(
        color: isLight ? Colors.white : primary.withValues(alpha: .06),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: primary.withValues(alpha: isLight ? .16 : .20)),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: isLight ? .06 : .45), blurRadius: 24, offset: const Offset(0, 14), spreadRadius: -14),
          BoxShadow(color: Colors.white.withValues(alpha: isLight ? .7 : .06), blurRadius: 1, offset: const Offset(0, 1)),
        ],
      );

  /// بطاقة بارزة بتدرّج العلامة (عروض، محفظة، ولاء).
  BoxDecoration get hero => BoxDecoration(
        gradient: gradient,
        borderRadius: BorderRadius.circular(radius + 4),
        boxShadow: [
          BoxShadow(color: primary.withValues(alpha: .34), blurRadius: 30, offset: const Offset(0, 18), spreadRadius: -16),
        ],
      );

  static LunzeraTokens of(BuildContext context) =>
      Theme.of(context).extension<LunzeraTokens>() ??
      const LunzeraTokens(
        primary: Color(0xFFE9CB77),
        secondary: Color(0xFFE23A7F),
        success: Color(0xFF2FBF8F),
        warning: Color(0xFFE0A03A),
        danger: Color(0xFFE04F5F),
        muted: Color(0xFFA99CB8),
        radius: 18,
        gradient: LinearGradient(colors: [Color(0xFFE9CB77), Color(0xFFE23A7F)]),
        surfaceGradient: LinearGradient(colors: [Color(0xFF14101A), Color(0xFF1E1826)]),
        isLight: false,
      );
}

/// يقرأ فقط إعدادات التصميم المنشورة من الخادم. المسودات لا تُطلب من تطبيقات المستخدمين.
class LunzeraDesignTheme {
  const LunzeraDesignTheme({
    required this.template,
    required this.primary,
    required this.secondary,
    required this.background,
    required this.text,
    Color? surface,
    Color? muted,
    this.mode = 'dark',
    this.radius = 18,
    this.success = const Color(0xFF2FBF8F),
    this.warning = const Color(0xFFE0A03A),
    this.danger = const Color(0xFFE04F5F),
  })  : surface = surface ?? background,
        muted = muted ?? text;

  final String template;
  final String mode;
  final double radius;
  final Color primary, secondary, background, surface, text, muted, success, warning, danger;

  bool get isLight => mode == 'light';
  Color get onPrimary => primary.computeLuminance() > .52 ? const Color(0xFF17130B) : Colors.white;
  Color get outline => isLight ? text.withValues(alpha: .14) : text.withValues(alpha: .18);
  LinearGradient get gradient => LinearGradient(colors: [primary, secondary], begin: Alignment.topRight, end: Alignment.bottomLeft);
  LinearGradient get surfaceGradient => LinearGradient(
        colors: [background, Color.alphaBlend(primary.withValues(alpha: isLight ? .05 : .09), background)],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      );

  static const gold = LunzeraDesignTheme(
    template: 'rose_gold_luxe',
    primary: Color(0xFFE9CB77),
    secondary: Color(0xFFE23A7F),
    background: Color(0xFF14101A),
    surface: Color(0xFF1E1826),
    text: Color(0xFFF7F1F8),
    muted: Color(0xFFA99CB8),
    radius: 20,
  );

  /// الاتجاه المعتمد في لوحات «نبض»: عصري بنفسجي داكن.
  static const pulse = LunzeraDesignTheme(
    template: 'dark_modern',
    primary: Color(0xFFB56BFF),
    secondary: Color(0xFF6C4BD8),
    background: Color(0xFF171321),
    surface: Color(0xFF211B2E),
    text: Color(0xFFF8F5FF),
    muted: Color(0xFFA79DBB),
    radius: 18,
    success: Color(0xFF3ED9BF),
    danger: Color(0xFFFF6B81),
  );

  factory LunzeraDesignTheme.fromPalette(LunzeraPalette p) => LunzeraDesignTheme(
        template: p.id,
        mode: p.mode,
        radius: p.radius,
        primary: p.primary,
        secondary: p.secondary,
        background: p.background,
        surface: p.surface,
        text: p.text,
        muted: p.muted,
        success: p.success,
        warning: p.warning,
        danger: p.danger,
      );

  static Color _color(dynamic value, Color fallback) {
    if (value is! String || !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(value)) return fallback;
    return Color(int.parse(value.substring(1), radix: 16) | 0xFF000000);
  }

  static double _radius(dynamic value, double fallback) {
    if (value is num) return value.toDouble().clamp(0, 32);
    return fallback;
  }

  factory LunzeraDesignTheme.fromJson(Map<String, dynamic> json) {
    final template = json['template'] is String ? json['template'] as String : LunzeraPalette.fallback.id;
    final base = LunzeraPalette.byId(template) ?? LunzeraPalette.fallback;
    final c = json['colors'] is Map ? json['colors'] as Map : const {};
    return LunzeraDesignTheme(
      template: template,
      mode: json['mode'] is String && json['mode'] == 'light' ? 'light' : base.mode,
      radius: _radius(json['radius'], base.radius),
      primary: _color(c['primary'], base.primary),
      secondary: _color(c['secondary'], base.secondary),
      background: _color(c['background'], base.background),
      surface: _color(c['surface'], base.surface),
      text: _color(c['text'], base.text),
      muted: _color(c['muted'], base.muted),
      success: _color(c['success'], base.success),
      warning: _color(c['warning'], base.warning),
      danger: _color(c['danger'], base.danger),
    );
  }

  static Future<LunzeraDesignTheme> load({required String apiBaseUrl, required String scope, http.Client? client}) async {
    final c = client ?? http.Client();
    try {
      final response = await c.get(Uri.parse('$apiBaseUrl/design-settings'), headers: const {'Accept': 'application/json'}).timeout(const Duration(seconds: 8));
      if (response.statusCode < 200 || response.statusCode >= 300) return gold;
      final payload = jsonDecode(response.body);
      if (payload is! Map || payload['settings'] is! List) return gold;
      final settings = payload['settings'] as List;
      Map<String, dynamic>? globalConfig, scopedConfig;
      for (final item in settings) {
        if (item is! Map) continue;
        final config = item['config'];
        if (config is! Map) continue;
        if (item['scope'] == 'global') globalConfig = Map<String, dynamic>.from(config);
        if (item['scope'] == scope) scopedConfig = Map<String, dynamic>.from(config);
      }
      return LunzeraDesignTheme.fromJson(scopedConfig ?? globalConfig ?? const {});
    } catch (_) {
      return gold; // بلا اتصال أو واجهة أقدم: نبقى على الافتراضي المحلي الآمن.
    } finally {
      if (client == null) c.close();
    }
  }

  ThemeData toThemeData() {
    final brightness = isLight ? Brightness.light : Brightness.dark;
    final scheme = ColorScheme.fromSeed(seedColor: primary, brightness: brightness).copyWith(
      primary: primary,
      secondary: secondary,
      surface: surface,
      onSurface: text,
      onPrimary: onPrimary,
      error: danger,
      outline: outline,
    );
    final r = BorderRadius.circular(radius);
    final tokens = LunzeraTokens(
      primary: primary,
      secondary: secondary,
      success: success,
      warning: warning,
      danger: danger,
      muted: muted,
      radius: radius,
      gradient: gradient,
      surfaceGradient: surfaceGradient,
      isLight: isLight,
    );
    final textTheme = Typography.material2021(colorScheme: scheme).black.apply(bodyColor: text, displayColor: text);
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: CupertinoPageTransitionsBuilder(),
        },
      ),
      scaffoldBackgroundColor: background,
      canvasColor: background,
      extensions: <ThemeExtension<dynamic>>[tokens],
      textTheme: isLight ? textTheme : Typography.material2021(colorScheme: scheme).white.apply(bodyColor: text, displayColor: text),
      iconTheme: IconThemeData(color: text.withValues(alpha: .86), size: 22),
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: text,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        titleTextStyle: TextStyle(color: text, fontSize: 18, fontWeight: FontWeight.w800),
      ),
      cardTheme: CardThemeData(
        color: isLight ? surface : Color.alphaBlend(primary.withValues(alpha: .06), surface),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shadowColor: primary.withValues(alpha: isLight ? .12 : .28),
        shape: RoundedRectangleBorder(borderRadius: r, side: BorderSide(color: primary.withValues(alpha: isLight ? .16 : .20))),
      ),
      dividerTheme: DividerThemeData(color: outline, thickness: 1, space: 1),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isLight ? surface : Color.alphaBlend(Colors.white.withValues(alpha: .04), surface),
        hintStyle: TextStyle(color: muted.withValues(alpha: .9), fontSize: 13),
        labelStyle: TextStyle(color: muted),
        prefixIconColor: secondary,
        suffixIconColor: muted,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(radius - 4), borderSide: BorderSide(color: outline)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(radius - 4), borderSide: BorderSide(color: outline)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(radius - 4), borderSide: BorderSide(color: primary, width: 1.6)),
        errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(radius - 4), borderSide: BorderSide(color: danger)),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: onPrimary,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius - 4)),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
          textStyle: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: onPrimary,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius - 4)),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
          textStyle: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primary,
          side: BorderSide(color: primary.withValues(alpha: .5)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius - 4)),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        ),
      ),
      textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: primary)),
      chipTheme: ChipThemeData(
        backgroundColor: isLight ? primary.withValues(alpha: .08) : Colors.white.withValues(alpha: .06),
        selectedColor: primary.withValues(alpha: .18),
        side: BorderSide(color: primary.withValues(alpha: .28)),
        labelStyle: TextStyle(color: text, fontSize: 12, fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: isLight ? surface.withValues(alpha: .97) : Color.alphaBlend(primary.withValues(alpha: .06), surface).withValues(alpha: .97),
        indicatorColor: primary.withValues(alpha: .16),
        indicatorShape: const StadiumBorder(),
        elevation: 0,
        height: 72,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            color: states.contains(WidgetState.selected) ? text : muted,
            fontSize: 11,
            fontWeight: states.contains(WidgetState.selected) ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected) ? primary : text.withValues(alpha: .66),
            size: 23,
          ),
        ),
      ),
      dialogTheme: DialogThemeData(backgroundColor: surface, surfaceTintColor: Colors.transparent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius + 2))),
      bottomSheetTheme: BottomSheetThemeData(backgroundColor: surface, modalBackgroundColor: surface, surfaceTintColor: Colors.transparent, showDragHandle: true, dragHandleColor: muted.withValues(alpha: .35), shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(radius + 8)))),
      snackBarTheme: SnackBarThemeData(backgroundColor: isLight ? text : surface, contentTextStyle: TextStyle(color: isLight ? surface : text), behavior: SnackBarBehavior.floating, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius - 4))),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: primary),
      checkboxTheme: CheckboxThemeData(fillColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? primary : null)),
      switchTheme: SwitchThemeData(thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? primary : muted), trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? primary.withValues(alpha: .35) : outline)),
      listTileTheme: ListTileThemeData(iconColor: secondary, textColor: text),
      popupMenuTheme: PopupMenuThemeData(color: surface, surfaceTintColor: Colors.transparent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius - 2))),
    );
  }
}
