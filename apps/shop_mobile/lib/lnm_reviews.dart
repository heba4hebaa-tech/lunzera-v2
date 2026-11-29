import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

class ProductReviewsSection extends StatefulWidget {
  const ProductReviewsSection({super.key, required this.apiBaseUrl, required this.productId, this.token});
  final String apiBaseUrl;
  final String productId;
  final String? token;

  @override
  State<ProductReviewsSection> createState() => _ProductReviewsSectionState();
}

class _ProductReviewsSectionState extends State<ProductReviewsSection> {
  List<Map<String, dynamic>> _items = [];

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    try {
      final r = await http.get(Uri.parse('${widget.apiBaseUrl}/products/${widget.productId}/reviews')).timeout(const Duration(seconds: 10));
      if (r.statusCode == 200 && mounted) setState(() => _items = (jsonDecode(r.body)['reviews'] as List? ?? []).map((x) => Map<String, dynamic>.from(x)).toList());
    } catch (_) {}
  }

  Future<void> _add(String body, int rating) async {
    if (widget.token == null || widget.token!.isEmpty) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('سجّلي الدخول أولاً لتكتب مراجعة.'))); return; }
    final r = await http.post(
      Uri.parse('${widget.apiBaseUrl}/products/${widget.productId}/reviews'),
      headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer ${widget.token}'},
      body: jsonEncode({'rating': rating, 'bodyAr': body}),
    ).timeout(const Duration(seconds: 12));
    if (r.statusCode == 200 && mounted) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('شكراً لك، مراجعتك قيد المراجعة.'))); Navigator.pop(context); }
  }

  void _openDialog() {
    int rating = 5;
    final controller = TextEditingController();
    showDialog(context: context, builder: (_) => Directionality(textDirection: TextDirection.rtl, child: AlertDialog(
      title: const Text('أضيفي مراجعة'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        StatefulBuilder(builder: (_, setS) => Row(
          children: List.generate(5, (i) => IconButton(
            icon: Icon(i < rating ? Icons.star : Icons.star_border, color: Colors.amber),
            onPressed: () => setS(() => rating = i + 1),
          )),
        )),
        TextField(controller: controller, maxLines: 3, decoration: const InputDecoration(labelText: 'رأيك في المنتج')),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')), FilledButton(onPressed: () => _add(controller.text.trim(), rating), child: const Text('إرسال'))],
    )));
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 20),
      Row(children: [const Text('تقييمات العملاء', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)), const Spacer(), TextButton.icon(onPressed: _openDialog, icon: const Icon(Icons.add_comment_outlined), label: const Text('أضيفي تقييماً'))]),
      if (_items.isEmpty) const Text('لا توجد تقييمات بعد.'),
      ..._items.map((r) => Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Text('⭐' * (r['rating'] is int ? r['rating'] : 0)), const SizedBox(width: 8), Text((r['full_name'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.bold))]),
        const SizedBox(height: 6), Text((r['body_ar'] ?? '').toString()),
      ])))),
    ]);
  }
}
