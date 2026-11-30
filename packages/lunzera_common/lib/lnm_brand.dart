import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

/// Brand name/logo managed from the admin web settings (general).
class AppBrand {
  static String name = 'LUNZERA';
  /// شعار الحزمة الاحتياطي (أيقونة التطبيق) عندما لا يوجد شعار منشور من الإدارة.
  static String? bundledLogo;
  static String? logoUrl;
  static String? appLogoUrl;
  static String? whatsappNumber;
  static Map<String, String> socialLinks = {};
  static Map<String, String> socialIcons = {};
  static Map<String, bool> socialEnabled = {};
  static double deliveryFeeLyd = 0;
  static double courierFeeLyd = 0;
  static List<Map<String, dynamic>> deliveryZones = [];
  static bool deliveryGeoEnabled = false;
  static bool showDeliveryPriceInCart = false;
  static Map<String, Map<String, dynamic>> offerByProduct = {};
  static String offersPlacement = 'after_categories';
  static String launcherIcon = 'default';

  static Future<void> load(String apiBaseUrl, {String app = 'shop'}) async {
    final assetName = switch (app) {
      'admin' => 'admin',
      'courier' => 'delivery',
      _ => 'shop',
    };
    bundledLogo = 'assets/branding/$assetName-logo.png';
    try {
      final r = await http.get(Uri.parse('$apiBaseUrl/settings/general')).timeout(const Duration(seconds: 45));
      if (r.statusCode != 200) return;
      final v = (jsonDecode(r.body) as Map)['value'] as Map?;
      final n = v?['storeName']?.toString().trim();
      if (n != null && n.isNotEmpty) name = n;
      final l = v?['logoUrl']?.toString().trim();
      if (l != null && l.isNotEmpty) logoUrl = l;
      final perApp = v?['${app}AppLogoUrl']?.toString().trim();
      final al = (perApp != null && perApp.isNotEmpty) ? perApp : v?['appLogoUrl']?.toString().trim();
      if (al != null && al.isNotEmpty) appLogoUrl = al;
      final wa = v?['whatsappNumber']?.toString().trim();
      if (wa != null && wa.isNotEmpty) whatsappNumber = wa;
      final links = <String, String>{};
      for (final key in ['socialFacebook', 'socialInstagram', 'socialTiktok', 'socialX', 'socialYoutube', 'socialTelegram', 'socialSnapchat']) {
        final u = v?[key]?.toString().trim();
        if (u != null && u.isNotEmpty) links[key] = u;
      }
      socialLinks = links;
      final icons = <String, String>{};
      for (final key in ['iconWhatsapp', 'iconFacebook', 'iconInstagram', 'iconTiktok', 'iconX', 'iconYoutube', 'iconTelegram', 'iconSnapchat']) {
        final u = v?[key]?.toString().trim();
        if (u != null && u.isNotEmpty) icons[key] = u;
      }
      socialIcons = icons;
      final enabled = <String, bool>{};
      for (final key in ['whatsapp', 'facebook', 'instagram', 'tiktok', 'x', 'youtube', 'telegram', 'snapchat']) {
        final raw = v?['socialShow${key[0].toUpperCase()}${key.substring(1)}'];
        enabled[key] = raw == null ? true : raw == true || raw == 'true';
      }
      socialEnabled = enabled;
      deliveryFeeLyd = (v?['deliveryFeeLyd'] as num?)?.toDouble() ?? 0;
      courierFeeLyd = (v?['courierFeeLyd'] as num?)?.toDouble() ?? 0;
      deliveryZones = (v?['deliveryZones'] as List? ?? []).whereType<Map>().map((z) {
        final m = Map<String, dynamic>.from(z);
        final kws = (m['keywords'] as List? ?? []).map((k) => k.toString().toLowerCase().trim()).where((k) => k.isNotEmpty).toList();
        return {
          'name': m['name']?.toString() ?? '',
          'fee': (m['feeLyd'] as num?)?.toDouble() ?? (m['fee'] as num?)?.toDouble() ?? 0.0,
          'keywords': kws,
          'lat': (m['lat'] as num?)?.toDouble() ?? (m['latitude'] as num?)?.toDouble() ?? 0.0,
          'lng': (m['lng'] as num?)?.toDouble() ?? (m['longitude'] as num?)?.toDouble() ?? 0.0,
          'radiusKm': (m['radiusKm'] as num?)?.toDouble() ?? (m['radius'] as num?)?.toDouble() ?? 0.0,
        };
      }).where((z) => z['name'].toString().isNotEmpty).toList();
      deliveryGeoEnabled = v?['deliveryGeoEnabled'] == true;
      showDeliveryPriceInCart = v?['showDeliveryPriceInCart'] == true;
      final placement = v?['offersPlacement']?.toString().trim();
      if (placement != null && placement.isNotEmpty) offersPlacement = placement;
      final iconKey = '${app}LauncherIcon';
      final icon = v?[iconKey]?.toString().trim();
      if (icon != null && icon.isNotEmpty) launcherIcon = icon;
      try {
        final ro = await http.get(Uri.parse('$apiBaseUrl/offers')).timeout(const Duration(seconds: 45));
        if (ro.statusCode == 200) {
          final od = jsonDecode(ro.body) as Map<String, dynamic>;
          final map = <String, Map<String, dynamic>>{};
          for (final o in (od['offers'] as List? ?? [])) {
            final m = o is Map ? Map<String, dynamic>.from(o) : null;
            final id = m?['productId']?.toString();
            if (id == null) continue;
            map[id] = {
              'type': m!['discountType']?.toString() ?? 'percent',
              'value': (m['discountValue'] as num?)?.toDouble() ?? 0.0,
              'imageUrl': m['imageUrl']?.toString() ?? '',
              'title': m['titleAr']?.toString() ?? '',
            };
          }
          offerByProduct = map;
        }
      } catch (_) {}
    } catch (_) {}
  }

  static String media(String url, String apiBaseUrl) =>
      url.startsWith('http') ? url : apiBaseUrl.replaceFirst(RegExp(r'/api$'), '') + url;

  static Map<String, dynamic>? offerFor(String productId) => offerByProduct[productId];

  static double offerPrice(String productId, double price) {
    final o = offerByProduct[productId];
    if (o == null) return price;
    final value = (o['value'] as num?)?.toDouble() ?? 0;
    if (value <= 0) return price;
    final discounted = o['type'] == 'percent' ? price - (price * value / 100) : price - value;
    return discounted < 0 ? 0 : double.parse(discounted.toStringAsFixed(3));
  }

  static double _distanceKm(double lat1, double lng1, double lat2, double lng2) {
    const r = 6371.0;
    final dLat = (lat2 - lat1) * math.pi / 180;
    final dLng = (lng2 - lng1) * math.pi / 180;
    final a = math.pow(math.sin(dLat / 2), 2) +
        math.cos(lat1 * math.pi / 180) * math.cos(lat2 * math.pi / 180) * math.pow(math.sin(dLng / 2), 2);
    return 2 * r * math.asin(math.sqrt(a));
  }

  static ({double fee, String zone}) priceDelivery(String addressText, {double? lat, double? lng}) {
    if (deliveryGeoEnabled && lat != null && lng != null) {
      for (final z in deliveryZones) {
        final zLat = (z['lat'] as num).toDouble();
        final zLng = (z['lng'] as num).toDouble();
        final radius = (z['radiusKm'] as num).toDouble();
        if (zLat != 0 && zLng != 0 && radius > 0 && _distanceKm(lat, lng, zLat, zLng) <= radius) {
          return (fee: (z['fee'] as num).toDouble(), zone: z['name'].toString());
        }
      }
    }
    final text = addressText.toLowerCase();
    for (final z in deliveryZones) {
      final kws = (z['keywords'] as List).cast<String>();
      if (kws.isNotEmpty && kws.any(text.contains)) {
        return (fee: (z['fee'] as num).toDouble(), zone: z['name'].toString());
      }
    }
    for (final z in deliveryZones) {
      final kws = (z['keywords'] as List).cast<String>();
      if (kws.isEmpty) return (fee: (z['fee'] as num).toDouble(), zone: z['name'].toString());
    }
    return (fee: deliveryFeeLyd, zone: '');
  }
}

class BrandTitle extends StatelessWidget {
  const BrandTitle({super.key, this.suffix = '', this.apiBaseUrl = ''});
  final String suffix, apiBaseUrl;
  @override Widget build(BuildContext context) {
    final logo = AppBrand.appLogoUrl ?? AppBrand.logoUrl;
    final label = Text(AppBrand.name + suffix, style: const TextStyle(fontWeight: FontWeight.bold, letterSpacing: .4));
    if (logo != null && logo.isNotEmpty) {
      return Row(mainAxisSize: MainAxisSize.min, children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Image.network(AppBrand.media(logo, apiBaseUrl), height: 28,
              errorBuilder: (_, __, ___) => const Icon(Icons.storefront_outlined, size: 22)),
        ),
        const SizedBox(width: 8), label,
      ]);
    }
    final bundled = AppBrand.bundledLogo;
    if (bundled != null && bundled.isNotEmpty) {
      return Row(mainAxisSize: MainAxisSize.min, children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Image.asset(bundled, height: 30,
              errorBuilder: (_, __, ___) => const Icon(Icons.storefront_outlined, size: 22)),
        ),
        const SizedBox(width: 8), label,
      ]);
    }
    return label;
  }
}
