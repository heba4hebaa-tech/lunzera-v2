import 'package:flutter/material.dart';

/// كتالوج القوالب واللوحات الجاهزة لتطبيقات LUNZERA ولوحة الإدارة.
///
/// المصدر المرجعي للقيم في نسخة الويب هو
/// `apps/admin_web/src/lib/palettes.ts` — يجب أن تبقى المعرّفات متطابقة.
@immutable
class LunzeraPalette {
  const LunzeraPalette({
    required this.id,
    required this.nameAr,
    required this.mode,
    required this.primary,
    required this.secondary,
    required this.background,
    required this.surface,
    required this.text,
    required this.muted,
    this.success = const Color(0xFF2FBF8F),
    this.warning = const Color(0xFFE0A03A),
    this.danger = const Color(0xFFE04F5F),
    this.radius = 18,
  });

  final String id;
  final String nameAr;

  /// `light` أو `dark`
  final String mode;
  final Color primary;
  final Color secondary;
  final Color background;
  final Color surface;
  final Color text;
  final Color muted;
  final Color success;
  final Color warning;
  final Color danger;
  final double radius;

  bool get isLight => mode == 'light';

  /// ألوان مشتقة تُستخدم في الزجاج والحدود والتوهّج.
  Color get outline => isLight
      ? Color.alphaBlend(text.withValues(alpha: .16), surface)
      : Color.alphaBlend(Colors.white.withValues(alpha: .16), surface);

  Color get primarySoft => Color.alphaBlend(primary.withValues(alpha: isLight ? .12 : .18), surface);

  Color get onPrimary => primary.computeLuminance() > .52 ? const Color(0xFF1A1206) : Colors.white;

  /// التدرّج الأساسي (أزرار، صور بارزة، بطاقات الولاء).
  LinearGradient get brandGradient => LinearGradient(
        colors: [primary, secondary],
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
      );

  /// تدرّج هادئ لخلفية الشاشات الكبيرة.
  LinearGradient get surfaceGradient => LinearGradient(
        colors: [
          background,
          Color.alphaBlend(primary.withValues(alpha: isLight ? .06 : .10), background),
        ],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      );

  Map<String, dynamic> toConfig() => {
        'template': id,
        'mode': mode,
        'radius': radius,
        'colors': {
          'primary': _hex(primary),
          'secondary': _hex(secondary),
          'background': _hex(background),
          'surface': _hex(surface),
          'text': _hex(text),
          'muted': _hex(muted),
          'success': _hex(success),
          'warning': _hex(warning),
          'danger': _hex(danger),
        },
      };

  static String _hex(Color c) =>
      '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

  static LunzeraPalette? byId(String id) {
    for (final p in all) {
      if (p.id == id) return p;
    }
    return null;
  }

  static const fallback = roseGoldLuxe;

  // ── الهوية الأساسية (وردي + ذهب) ─────────────────────────────────────────
  static const roseGoldLuxe = LunzeraPalette(
    id: 'rose_gold_luxe',
    nameAr: 'وردي وذهبي — ليلي',
    mode: 'dark',
    primary: Color(0xFFE9CB77),
    secondary: Color(0xFFE23A7F),
    background: Color(0xFF14101A),
    surface: Color(0xFF1E1826),
    text: Color(0xFFF7F1F8),
    muted: Color(0xFFA99CB8),
    radius: 20,
  );

  static const roseDaylight = LunzeraPalette(
    id: 'rose_daylight',
    nameAr: 'وردي وذهبي — نهاري',
    mode: 'light',
    primary: Color(0xFFC21868),
    secondary: Color(0xFFB0802F),
    background: Color(0xFFFFF8FB),
    surface: Color(0xFFFFFFFF),
    text: Color(0xFF2B1620),
    muted: Color(0xFF8C7280),
  );

  static const champagneDark = LunzeraPalette(
    id: 'champagne_dark',
    nameAr: 'شمبانيا فاخرة',
    mode: 'dark',
    primary: Color(0xFFD4AF37),
    secondary: Color(0xFF8B45C5),
    background: Color(0xFF0F0F14),
    surface: Color(0xFF1A1822),
    text: Color(0xFFF8F8F8),
    muted: Color(0xFFA79EB0),
  );

  // ── قوالب داكنة ──────────────────────────────────────────────────────────
  static const darkModern = LunzeraPalette(
    id: 'dark_modern',
    nameAr: 'عصري بنفسجي',
    mode: 'dark',
    primary: Color(0xFFB56BFF),
    secondary: Color(0xFF6C4BD8),
    background: Color(0xFF171321),
    surface: Color(0xFF211B2E),
    text: Color(0xFFF8F5FF),
    muted: Color(0xFFA79DBB),
  );

  static const emeraldLuxe = LunzeraPalette(
    id: 'emerald_luxe',
    nameAr: 'زمردي فاخر',
    mode: 'dark',
    primary: Color(0xFF20A879),
    secondary: Color(0xFFD4AF37),
    background: Color(0xFF0C1915),
    surface: Color(0xFF132520),
    text: Color(0xFFF2FFF9),
    muted: Color(0xFF9FBBB0),
  );

  static const modernNavy = LunzeraPalette(
    id: 'modern_navy',
    nameAr: 'كحلي عصري',
    mode: 'dark',
    primary: Color(0xFF7FB2E5),
    secondary: Color(0xFFE0A96D),
    background: Color(0xFF101826),
    surface: Color(0xFF182233),
    text: Color(0xFFF4F7FB),
    muted: Color(0xFF9DAEC4),
  );

  static const luxuryBurgundy = LunzeraPalette(
    id: 'luxury_burgundy',
    nameAr: 'نبيتي فخم',
    mode: 'dark',
    primary: Color(0xFFD9A05B),
    secondary: Color(0xFF9B4A5C),
    background: Color(0xFF1B1116),
    surface: Color(0xFF261A20),
    text: Color(0xFFFBEFF0),
    muted: Color(0xFFC0A5AC),
  );

  static const graphiteTeal = LunzeraPalette(
    id: 'graphite_teal',
    nameAr: 'جرافيت وتركواز',
    mode: 'dark',
    primary: Color(0xFF3ED9BF),
    secondary: Color(0xFFE9CB77),
    background: Color(0xFF0D1116),
    surface: Color(0xFF161C24),
    text: Color(0xFFF0F6F8),
    muted: Color(0xFF94A7AE),
  );

  static const plumGlow = LunzeraPalette(
    id: 'plum_glow',
    nameAr: 'برقوقي متوهّج',
    mode: 'dark',
    primary: Color(0xFFFF8FB4),
    secondary: Color(0xFFC6A15B),
    background: Color(0xFF16101F),
    surface: Color(0xFF20182B),
    text: Color(0xFFF9F2FB),
    muted: Color(0xFFB5A4C2),
  );

  static const forestNight = LunzeraPalette(
    id: 'forest_night',
    nameAr: 'ليلي غابي',
    mode: 'dark',
    primary: Color(0xFF9ACB8A),
    secondary: Color(0xFFE2B15A),
    background: Color(0xFF101613),
    surface: Color(0xFF18201B),
    text: Color(0xFFF1F7F2),
    muted: Color(0xFFA3B5A8),
  );

  // ── قوالب فاتحة وهادئة ───────────────────────────────────────────────────
  static const ivoryEditorial = LunzeraPalette(
    id: 'ivory_editorial',
    nameAr: 'عاجي تحريري',
    mode: 'light',
    primary: Color(0xFFB88A4A),
    secondary: Color(0xFF765C43),
    background: Color(0xFFF5F0E7),
    surface: Color(0xFFFFFCF6),
    text: Color(0xFF241F1A),
    muted: Color(0xFF7E7264),
  );

  static const roseElegance = LunzeraPalette(
    id: 'rose_elegance',
    nameAr: 'وردي أنيق',
    mode: 'light',
    primary: Color(0xFFC45C7C),
    secondary: Color(0xFFB88A4A),
    background: Color(0xFFFDF6F3),
    surface: Color(0xFFFFFFFF),
    text: Color(0xFF3B2A2A),
    muted: Color(0xFF907B7B),
  );

  static const calmSage = LunzeraPalette(
    id: 'calm_sage',
    nameAr: 'مريمي هادئ',
    mode: 'light',
    primary: Color(0xFF5F8A70),
    secondary: Color(0xFFC7B7A3),
    background: Color(0xFFF4F7F4),
    surface: Color(0xFFFFFFFF),
    text: Color(0xFF27332E),
    muted: Color(0xFF7C8B83),
  );

  static const softMint = LunzeraPalette(
    id: 'soft_mint',
    nameAr: 'نعناعي ناعم',
    mode: 'light',
    primary: Color(0xFF1E9C8B),
    secondary: Color(0xFF7FB2A6),
    background: Color(0xFFF2FAF7),
    surface: Color(0xFFFFFFFF),
    text: Color(0xFF18322D),
    muted: Color(0xFF789189),
  );

  static const sandBeige = LunzeraPalette(
    id: 'sand_beige',
    nameAr: 'رملي دافئ',
    mode: 'light',
    primary: Color(0xFFA9762F),
    secondary: Color(0xFFC21868),
    background: Color(0xFFFBF6EF),
    surface: Color(0xFFFFFEFA),
    text: Color(0xFF33281C),
    muted: Color(0xFF8B7C6B),
  );

  static const skyMist = LunzeraPalette(
    id: 'sky_mist',
    nameAr: 'سماوي ضبابي',
    mode: 'light',
    primary: Color(0xFF2F6FED),
    secondary: Color(0xFF6FA8F5),
    background: Color(0xFFF3F7FE),
    surface: Color(0xFFFFFFFF),
    text: Color(0xFF1B2A44),
    muted: Color(0xFF7A8CA6),
  );

  static const cocoaCream = LunzeraPalette(
    id: 'cocoa_cream',
    nameAr: 'كاكاوي كريمي',
    mode: 'light',
    primary: Color(0xFF8A5A3B),
    secondary: Color(0xFFC9A66B),
    background: Color(0xFFFCF8F4),
    surface: Color(0xFFFFFDFB),
    text: Color(0xFF2E2118),
    muted: Color(0xFF8B7768),
  );

  static const paperWhite = LunzeraPalette(
    id: 'paper_white',
    nameAr: 'أبيض ورقي',
    mode: 'light',
    primary: Color(0xFF2B2B33),
    secondary: Color(0xFFC21868),
    background: Color(0xFFF7F7F9),
    surface: Color(0xFFFFFFFF),
    text: Color(0xFF1B1B21),
    muted: Color(0xFF7A7A88),
  );

  static const List<LunzeraPalette> all = [
    roseGoldLuxe,
    roseDaylight,
    champagneDark,
    darkModern,
    emeraldLuxe,
    modernNavy,
    luxuryBurgundy,
    graphiteTeal,
    plumGlow,
    forestNight,
    ivoryEditorial,
    roseElegance,
    calmSage,
    softMint,
    sandBeige,
    skyMist,
    cocoaCream,
    paperWhite,
  ];
}
