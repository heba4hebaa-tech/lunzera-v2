import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'lnm_brand.dart';

/// Floating contact button with WhatsApp and configurable social media links.
/// Numbers and links are managed from the admin site → Settings → General.
class LnmSocialFab extends StatefulWidget {
  const LnmSocialFab({super.key});
  @override
  State<LnmSocialFab> createState() => _LnmSocialFabState();
}

class _LnmSocialFabState extends State<LnmSocialFab> with SingleTickerProviderStateMixin {
  bool _open = false;
  late final AnimationController _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 220));

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _launch(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) return;
    try {
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication) && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر فتح الرابط.')));
      }
    } catch (_) {}
  }

  void _toggle() {
    setState(() {
      _open = !_open;
      _open ? _ctrl.forward() : _ctrl.reverse();
    });
  }

  @override
  Widget build(BuildContext context) {
    final wa = AppBrand.whatsappNumber;
    final links = AppBrand.socialLinks;
    final icons = AppBrand.socialIcons;
    final items = <(String, IconData, Color, String, String?)>[];
    if (wa != null && wa.isNotEmpty && AppBrand.socialEnabled['whatsapp'] != false) {
      final digits = wa.replaceAll(RegExp(r'[^0-9]'), '');
      items.add(('واتساب', Icons.chat_bubble, const Color(0xFF25D366), 'https://wa.me/$digits', icons['iconWhatsapp']));
    }
    const social = [
      ('socialFacebook', 'فيسبوك', Icons.public, Color(0xFF1877F2), 'iconFacebook'),
      ('socialInstagram', 'إنستغرام', Icons.camera_alt, Color(0xFFE1306C), 'iconInstagram'),
      ('socialTiktok', 'تيك توك', Icons.music_note, Color(0xFF111111), 'iconTiktok'),
      ('socialX', 'إكس', Icons.alternate_email, Color(0xFF1DA1F2), 'iconX'),
      ('socialYoutube', 'يوتيوب', Icons.play_circle_fill, Color(0xFFFF0000), 'iconYoutube'),
      ('socialTelegram', 'تليجرام', Icons.send, Color(0xFF229ED9), 'iconTelegram'),
      ('socialSnapchat', 'سناب شات', Icons.camera_front, Color(0xFFFFD600), 'iconSnapchat'),
    ];
    for (final s in social) {
      final url = links[s.$1];
      final key = s.$1.replaceFirst('social', '').toLowerCase();
      if (url != null && url.isNotEmpty && AppBrand.socialEnabled[key] != false) items.add((s.$2, s.$3, s.$4, url, icons[s.$5]));
    }
    if (items.isEmpty) return const SizedBox.shrink();

    return Column(mainAxisSize: MainAxisSize.min, verticalDirection: VerticalDirection.up, children: [
      FloatingActionButton.small(
        heroTag: 'lnmSocialMain',
        onPressed: _toggle,
        backgroundColor: Theme.of(context).colorScheme.primary,
        child: AnimatedRotation(turns: _open ? 0.125 : 0, duration: const Duration(milliseconds: 220), child: const Icon(Icons.add)),
      ),
      for (var i = 0; i < items.length; i++)
        ScaleTransition(
          scale: CurvedAnimation(parent: _ctrl, curve: Interval(i * 0.05, 1, curve: Curves.easeOutBack)),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: FloatingActionButton.small(
              heroTag: 'lnmSocial$i',
              tooltip: items[i].$1,
              onPressed: () => _launch(items[i].$4),
              backgroundColor: items[i].$3,
              child: (items[i].$5 ?? '').isNotEmpty
                ? Image.network(items[i].$5!, width: 22, height: 22, fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => Icon(items[i].$2, color: Colors.white))
                : Icon(items[i].$2, color: items[i].$3 == const Color(0xFFFFD600) ? Colors.black87 : Colors.white),
            ),
          ),
        ),
    ]);
  }
}
