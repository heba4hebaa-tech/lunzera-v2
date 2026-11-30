import 'dart:async';
import 'package:flutter/material.dart';

/// Image-first, auto-scrolling carousel of product categories.
class LnmCategoryCarousel extends StatefulWidget {
  const LnmCategoryCarousel({
    super.key,
    required this.categories,
    required this.imageUrl,
    required this.onOpen,
    this.viewportFraction = 0.42,
  });
  final List<Map<String, dynamic>> categories;
  final String Function(String url) imageUrl;
  final void Function(String categoryId) onOpen;
  final double viewportFraction;

  @override
  State<LnmCategoryCarousel> createState() => _LnmCategoryCarouselState();
}

class _LnmCategoryCarouselState extends State<LnmCategoryCarousel> {
  late final PageController _controller;
  Timer? _timer;
  int _current = 0;

  @override
  void initState() {
    super.initState();
    _controller = PageController(viewportFraction: widget.viewportFraction);
    _timer = Timer.periodic(const Duration(seconds: 3), (_) {
      final n = widget.categories.length;
      if (n < 2 || !_controller.positions.isNotEmpty) return;
      try {
        final current = _controller.page?.round() ?? 0;
        if (current >= n - 1) {
          _controller.animateToPage(0, duration: const Duration(milliseconds: 500), curve: Curves.easeInOutCubic);
        } else {
          _controller.nextPage(duration: const Duration(milliseconds: 350), curve: Curves.easeInOutCubic);
        }
      } catch (_) {}
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  Widget _animated(int index, Widget child) => AnimatedBuilder(
        animation: _controller,
        builder: (context, built) {
          final page = _controller.positions.isNotEmpty ? (_controller.page ?? index.toDouble()) : index.toDouble();
          final dist = (page - index).abs().clamp(0.0, 1.0);
          return Transform.scale(scale: 1 - 0.06 * dist, child: built);
        },
        child: child,
      );

  @override
  Widget build(BuildContext context) {
    final items = widget.categories;
    if (items.isEmpty) return const SizedBox.shrink();
    final c = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
        child: Row(children: [
          const Icon(Icons.category_outlined, size: 17, color: Color(0xFFC21868)),
          const SizedBox(width: 6),
          const Text('تسوق حسب القسم', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
        ]),
      ),
      SizedBox(
        height: 116,
        child: PageView.builder(
          controller: _controller,
          itemCount: items.length,
          onPageChanged: (i) => setState(() => _current = i),
          itemBuilder: (context, i) {
            final cat = items[i];
            final raw = (cat['imageUrl'] ?? '').toString();
            final name = (cat['nameAr'] ?? 'قسم').toString();
            return _animated(i, Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
              child: GestureDetector(
                onTap: () => widget.onOpen(cat['id'].toString()),
                child: Container(
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: c.primary.withOpacity(.25))),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(fit: StackFit.expand, children: [
                    raw.isNotEmpty
                      ? Image.network(widget.imageUrl(raw), fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(color: c.surface, child: Icon(Icons.category, color: c.primary, size: 36)))
                      : Container(color: c.surface, child: Icon(Icons.category, color: c.primary, size: 36)),
                    const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0xBB000000), Colors.transparent], begin: Alignment.bottomCenter, end: Alignment.topCenter))),
                    Positioned(bottom: 10, right: 8, left: 8, child: Text(name, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12))),
                  ]),
                ),
              ),
            ));
          },
        ),
      ),
      if (items.length > 1)
        Row(mainAxisAlignment: MainAxisAlignment.center, children: List.generate(items.length, (i) => AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          margin: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
          width: i == _current ? 14 : 5, height: 5,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), color: i == _current ? c.primary : c.onSurface.withOpacity(.25)),
        ))),
    ]);
  }
}
