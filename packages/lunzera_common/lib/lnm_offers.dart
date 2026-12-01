import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'lunzera_design_theme.dart';

/// Limited-time offers strip loaded from the public /offers endpoint.
class LnmOffersSection extends StatefulWidget {
  const LnmOffersSection({super.key, required this.apiBaseUrl});
  final String apiBaseUrl;

  @override
  State<LnmOffersSection> createState() => _LnmOffersSectionState();
}

class _LnmOffersSectionState extends State<LnmOffersSection> {
  List<Map<String, dynamic>> _offers = [];
  Timer? _timer;
  int _tick = 0;
  int _current = 0;
  final PageController _pageController = PageController(viewportFraction: 0.82);

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _tick++);
      if (_offers.length > 1 && _pageController.positions.isNotEmpty) {
        try {
          final current = _pageController.page?.round() ?? 0;
          if (current >= _offers.length - 1) {
            _pageController.animateToPage(0, duration: const Duration(milliseconds: 500), curve: Curves.easeInOutCubic);
          } else {
            _pageController.nextPage(duration: const Duration(milliseconds: 300), curve: Curves.easeInOutCubic);
          }
        } catch (_) {}
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await http.get(Uri.parse('${widget.apiBaseUrl}/offers')).timeout(const Duration(seconds: 45));
      if (r.statusCode != 200 || !mounted) return;
      final d = jsonDecode(r.body) as Map<String, dynamic>;
      setState(() => _offers = (d['offers'] as List? ?? []).whereType<Map>().map((x) => Map<String, dynamic>.from(x)).toList());
    } catch (_) {}
  }

  String _remaining(Map<String, dynamic> offer) {
    final raw = offer['endsAt']?.toString();
    if (raw == null) return '';
    final end = DateTime.tryParse(raw);
    if (end == null) return '';
    final diff = end.difference(DateTime.now());
    if (diff.isNegative) return 'انتهى';
    final days = diff.inDays;
    final hours = diff.inHours % 24;
    final minutes = diff.inMinutes % 60;
    if (days > 0) return 'ينتهي خلال $days يوم و $hours ساعة';
    if (hours > 0) return 'ينتهي خلال $hours ساعة و $minutes دقيقة';
    return 'ينتهي خلال $minutes دقيقة';
  }

  Widget _animated(int index, Widget child) => AnimatedBuilder(
        animation: _pageController,
        builder: (context, built) {
          final page = _pageController.positions.isNotEmpty ? (_pageController.page ?? index.toDouble()) : index.toDouble();
          final dist = (page - index).abs().clamp(0.0, 1.0);
          return Transform.scale(scale: 1 - 0.05 * dist, child: built);
        },
        child: child,
      );

  @override
  Widget build(BuildContext context) {
    final tokens = LunzeraTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    if (_offers.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Row(children: [
          Icon(Icons.local_offer, size: 17, color: tokens.primary),
          const SizedBox(width: 6),
          const Text('العروض المحدودة', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
          const Spacer(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: scheme.errorContainer,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text('ينتهي قريباً', style: TextStyle(fontSize: 10, color: scheme.onErrorContainer)),
          ),
        ]),
      ),
      SizedBox(
        height: 148,
        child: PageView.builder(
          controller: _pageController,
          onPageChanged: (i) => setState(() => _current = i),
          itemCount: _offers.length,
          itemBuilder: (context, i) {
            final o = _offers[i];
            final bannerUrl = (o['imageUrl'] ?? '').toString();
            if (bannerUrl.isNotEmpty) {
              return _animated(i, Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: Stack(fit: StackFit.expand, children: [
                    if (bannerUrl.isNotEmpty)
                      Image.network(bannerUrl, fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(color: scheme.surface)),
                    const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0xCC000000), Color(0x20000000)], begin: Alignment.bottomCenter, end: Alignment.topCenter))),
                    Positioned(bottom: 12, right: 14, child: Text((o['titleAr'] ?? '').toString(), style: TextStyle(color: scheme.onSurface, fontWeight: FontWeight.bold, fontSize: 14))),
                  ]),
                ),
              ));
            }
            final p = (o['product'] as Map?) ?? {};
            final images = (p['images'] as List? ?? []).whereType<Map>();
            final image = images.isEmpty ? '' : images.first['url']?.toString() ?? '';
            final discount = o['discountValue']?.toString() ?? '0';
            final unit = o['discountType'] == 'percent' ? '%' : ' د.ل';
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Container(
                width: 230,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  gradient: LinearGradient(colors: [tokens.primary.withOpacity(.13), scheme.surface], begin: Alignment.topRight, end: Alignment.bottomLeft),
                  border: Border.all(color: tokens.primary.withOpacity(.3)),
                ),
                clipBehavior: Clip.antiAlias,
                child: Row(children: [
                  SizedBox(
                    width: 92,
                    height: 148,
                    child: image.isNotEmpty
                        ? Image.network(image, fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Container(color: scheme.surface))
                        : Container(
                            color: scheme.surface,
                            child: Icon(Icons.local_offer, color: tokens.primary, size: 28),
                          ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text((p['nameAr'] ?? 'منتج').toString(),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                  color: scheme.onSurface)),
                          const SizedBox(height: 4),
                          Text('خصم $discount$unit',
                              style: TextStyle(
                                  color: tokens.primary,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12)),
                          const SizedBox(height: 4),
                          Text('${p['priceLyd'] ?? 0} د.ل',
                              style: TextStyle(
                                  fontSize: 11, color: scheme.onSurface)),
                          const SizedBox(height: 8),
                          Row(children: [
                            Icon(Icons.access_time, size: 12, color: scheme.error),
                            const SizedBox(width: 3),
                            Expanded(
                                child: Text(_remaining(o),
                                    style: TextStyle(
                                        fontSize: 9,
                                        color: scheme.error))),
                          ]),
                        ],
                      ),
                    ),
                  ),
                ]),
              ),
            );
          },
        ),
      ),
      if (_offers.length > 1)
        Row(mainAxisAlignment: MainAxisAlignment.center, children: List.generate(_offers.length, (i) => AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          margin: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
          width: i == _current ? 14 : 5, height: 5,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), color: i == _current ? tokens.primary : scheme.onSurface.withOpacity(.25)),
        ))),
    ]);
  }
}
