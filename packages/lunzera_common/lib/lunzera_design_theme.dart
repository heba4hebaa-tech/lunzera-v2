import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

/// Reads only the public, published design settings endpoint.
/// Drafts are never requested by mobile applications.
class LunzeraDesignTheme {
  const LunzeraDesignTheme({required this.template, required this.primary, required this.secondary, required this.background, required this.text});
  final String template;
  final Color primary, secondary, background, text;

  static const gold = LunzeraDesignTheme(template: 'gold_luxe', primary: Color(0xFFD4AF37), secondary: Color(0xFF8B45C5), background: Color(0xFF0F0F14), text: Color(0xFFF8F8F8));
  static Color _color(dynamic value, Color fallback) {
    if (value is! String || !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(value)) return fallback;
    return Color(int.parse(value.substring(1), radix: 16) | 0xFF000000);
  }

  factory LunzeraDesignTheme.fromJson(Map<String, dynamic> json) => LunzeraDesignTheme(
    template: json['template'] is String ? json['template'] as String : 'gold_luxe',
    primary: _color((json['colors'] as Map?)?['primary'], gold.primary),
    secondary: _color((json['colors'] as Map?)?['secondary'], gold.secondary),
    background: _color((json['colors'] as Map?)?['background'], gold.background),
    text: _color((json['colors'] as Map?)?['text'], gold.text),
  );

  static Future<LunzeraDesignTheme> load({required String apiBaseUrl, required String scope, http.Client? client}) async {
    final c = client ?? http.Client();
    try {
      final response = await c.get(Uri.parse('$apiBaseUrl/design-settings'), headers: const {'Accept':'application/json'}).timeout(const Duration(seconds: 8));
      if (response.statusCode < 200 || response.statusCode >= 300) return gold;
      final payload = jsonDecode(response.body);
      if (payload is! Map || payload['settings'] is! List) return gold;
      final settings = payload['settings'] as List;
      Map<String, dynamic>? globalConfig, scopedConfig;
      for (final item in settings) {
        if (item is! Map) continue;
        final config = item['config'];
        if (config is! Map) continue;
        if (item['scope'] == 'global') globalConfig = Map<String,dynamic>.from(config);
        if (item['scope'] == scope) scopedConfig = Map<String,dynamic>.from(config);
      }
      return LunzeraDesignTheme.fromJson(scopedConfig ?? globalConfig ?? const {});
    } catch (_) {
      return gold; // Offline or older API: retain a safe local default.
    } finally {
      if (client == null) c.close();
    }
  }

  ThemeData toThemeData() {
    final brightness = background.computeLuminance() > .5 ? Brightness.light : Brightness.dark;
    final scheme = ColorScheme.fromSeed(seedColor: primary, brightness: brightness).copyWith(
      primary: primary, secondary: secondary, surface: background, onSurface: text,
    );
    final onPrimary = primary.computeLuminance() > .48 ? const Color(0xFF17130B) : Colors.white;
    final outline = text.withOpacity(brightness == Brightness.dark ? .22 : .18);
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      appBarTheme: AppBarTheme(backgroundColor: background, foregroundColor: text, elevation: 0, surfaceTintColor: Colors.transparent),
      cardTheme: CardThemeData(color: scheme.surface, surfaceTintColor: Colors.transparent, elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: outline))),
      inputDecorationTheme: InputDecorationTheme(
        filled: true, fillColor: scheme.surface,
        labelStyle: TextStyle(color: text.withOpacity(.78)),
        prefixIconColor: secondary,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: outline)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: outline)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: primary, width: 1.6)),
      ),
      navigationBarTheme: NavigationBarThemeData(backgroundColor: scheme.surface, indicatorColor: primary.withOpacity(.18), labelTextStyle: MaterialStatePropertyAll(TextStyle(color: text))),
      dividerTheme: DividerThemeData(color: outline, thickness: 1),
      elevatedButtonTheme: ElevatedButtonThemeData(style: ElevatedButton.styleFrom(backgroundColor: primary, foregroundColor: onPrimary, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)), padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14))),
      filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(backgroundColor: primary, foregroundColor: onPrimary, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)))),
      textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: primary)),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: primary),
      checkboxTheme: CheckboxThemeData(fillColor: MaterialStateProperty.resolveWith((states) => states.contains(MaterialState.selected) ? primary : null)),
    );
  }
}
