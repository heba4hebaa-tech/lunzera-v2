import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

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
  final picker = ImagePicker();

  String _media(String url) {
    if (url.startsWith('http')) return url;
    return '${widget.apiBaseUrl}${url.replaceFirst('/api', '')}';
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await http.get(Uri.parse('${widget.apiBaseUrl}/products/${widget.productId}/reviews')).timeout(const Duration(seconds: 10));
      if (r.statusCode == 200 && mounted) {
        setState(() => _items = (jsonDecode(r.body)['reviews'] as List? ?? []).map((x) => Map<String, dynamic>.from(x)).toList());
      }
    } catch (_) {}
  }

  Future<void> _add(String body, int rating, List<String> images) async {
    if (widget.token == null || widget.token!.isEmpty) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('سجّلي الدخول أولاً لكتابة مراجعة.')));
      return;
    }
    try {
      final r = await http.post(
        Uri.parse('${widget.apiBaseUrl}/products/${widget.productId}/reviews'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer ${widget.token}'},
        body: jsonEncode({'rating': rating, 'bodyAr': body, 'imageUrls': images}),
      ).timeout(const Duration(seconds: 15));
      final data = jsonDecode(r.body) as Map<String, dynamic>;
      if (r.statusCode >= 200 && r.statusCode < 300) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text((data['message'] ?? 'تم إرسال المراجعة.').toString())));
          Navigator.pop(context);
          await _load();
        }
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text((data['message'] ?? 'تعذر إرسال المراجعة.').toString())));
      }
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر الاتصال بالخادم.')));
    }
  }

  Future<String?> _uploadPhoto() async {
    if (widget.token == null || widget.token!.isEmpty) return null;
    try {
      final picked = await picker.pickImage(source: ImageSource.gallery, maxWidth: 1600, maxHeight: 1600, imageQuality: 82);
      if (picked == null) return null;
      final Uint8List bytes = await picked.readAsBytes();
      if (bytes.length > 2 * 1024 * 1024) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('الصورة أكبر من 2 ميجابايت.')));
        return null;
      }
      final r = await http.post(
        Uri.parse('${widget.apiBaseUrl}/media/upload'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer ${widget.token}'},
        body: jsonEncode({
          'fileName': picked.name,
          'contentType': 'image/jpeg',
          'dataBase64': base64Encode(bytes),
        }),
      ).timeout(const Duration(seconds: 40));
      final data = jsonDecode(r.body) as Map<String, dynamic>;
      if (r.statusCode >= 200 && r.statusCode < 300 && data['url'] != null) return data['url'].toString();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text((data['message'] ?? 'تعذر رفع الصورة.').toString())));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر رفع الصورة.')));
    }
    return null;
  }

  void _openDialog() {
    int rating = 5;
    final controller = TextEditingController();
    final images = <String>[];
    bool busy = false;

    showDialog(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (_, setS) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('أضيفي مراجعة'),
            content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Row(
                  children: List.generate(5, (i) => IconButton(
                        icon: Icon(i < rating ? Icons.star : Icons.star_border, color: Colors.amber),
                        onPressed: () => setS(() => rating = i + 1),
                      )),
                ),
                TextField(controller: controller, maxLines: 3, decoration: const InputDecoration(labelText: 'رأيك في المنتج', border: OutlineInputBorder())),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: busy
                      ? null
                      : () async {
                          setS(() => busy = true);
                          final url = await _uploadPhoto();
                          if (url != null) setS(() => images.add(url!));
                          setS(() => busy = false);
                        },
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: Text(busy ? 'جارٍ الرفع...' : 'إضافة صورة (${images.length}/3)'),
                ),
                if (images.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Wrap(
                      spacing: 8,
                      children: images
                          .map((u) => Stack(children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: Image.network(_media(u), width: 64, height: 64, fit: BoxFit.cover),
                                ),
                                Positioned(
                                  top: 0,
                                  left: 0,
                                  child: InkWell(
                                    onTap: () => setS(() => images.remove(u)),
                                    child: const Icon(Icons.cancel, size: 20, color: Colors.red),
                                  ),
                                ),
                              ]))
                          .toList(),
                    ),
                  ),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
              FilledButton(
                onPressed: () {
                  final text = controller.text.trim();
                  if (text.length < 3) return;
                  _add(text, rating, images);
                },
                child: const Text('إرسال'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 20),
      Row(children: [
        const Text('تقييمات العملاء', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
        const Spacer(),
        TextButton.icon(
          onPressed: _openDialog,
          icon: const Icon(Icons.add_comment_outlined),
          label: const Text('أضيفي تقييماً'),
        ),
      ]),
      if (_items.isEmpty) const Text('لا توجد تقييمات بعد.'),
      ..._items.map((r) {
        final photos = ((r['imageUrls'] as List?) ?? []).map((x) => x.toString()).where((x) => x.isNotEmpty).toList();
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text('★' * (r['rating'] is int ? r['rating'] as int : 0), style: const TextStyle(color: Colors.amber)),
                const SizedBox(width: 8),
                Text((r['full_name'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
              ]),
              const SizedBox(height: 6),
              Text((r['body_ar'] ?? '').toString()),
              if (photos.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: photos
                        .map((u) => GestureDetector(
                              onTap: () => showDialog(
                                context: context,
                                builder: (_) => Dialog(
                                  child: InteractiveViewer(child: Image.network(_media(u))),
                                ),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: Image.network(_media(u), width: 72, height: 72, fit: BoxFit.cover),
                              ),
                            ))
                        .toList(),
                  ),
                ),
            ]),
          ),
        );
      }),
    ]);
  }
}
