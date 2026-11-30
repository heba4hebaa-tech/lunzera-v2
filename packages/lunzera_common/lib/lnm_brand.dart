import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

/// Brand name/logo managed from the admin web settings (general).
class AppBrand {
  static String name = 'LUNZERA';
  static String? logoUrl;

  static Future<void> load(String apiBaseUrl) async {
    try {
      final r = await http.get(Uri.parse('$apiBaseUrl/settings/general')).timeout(const Duration(seconds: 6));
      if (r.statusCode != 200) return;
      final v = (jsonDecode(r.body) as Map)['value'] as Map?;
      final n = v?['storeName']?.toString().trim();
      if (n != null && n.isNotEmpty) name = n;
      final l = v?['logoUrl']?.toString().trim();
      if (l != null && l.isNotEmpty) logoUrl = l;
    } catch (_) {}
  }

  static String media(String url, String apiBaseUrl) =>
      url.startsWith('http') ? url : apiBaseUrl.replaceFirst(RegExp(r'/api$'), '') + url;
}

class BrandTitle extends StatelessWidget {
  const BrandTitle({super.key, this.suffix = '', this.apiBaseUrl = ''});
  final String suffix, apiBaseUrl;
  @override Widget build(BuildContext context) {
    final logo = AppBrand.logoUrl;
    if (logo != null && logo.isNotEmpty) {
      return Image.network(AppBrand.media(logo, apiBaseUrl), height: 28, errorBuilder: (_, __, ___) => Text(AppBrand.name + suffix));
    }
    return Text(AppBrand.name + suffix);
  }
}
