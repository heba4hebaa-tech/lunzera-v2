import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:lunzera_common/lnm_ui.dart';
import 'package:lunzera_common/lnm_animations.dart';
import 'package:lunzera_common/lnm_brand.dart';
import 'main.dart';

/// S5 — اختيار المنتجات للمقارنة (حتى 4) ومشاركة الاختيار بين الشاشات.
class ProductCompareSelection {
  ProductCompareSelection._();

  static const int maxItems = 4;
  static final ValueNotifier<List<Product>> items = ValueNotifier<List<Product>>([]);

  static bool contains(String id) => items.value.any((p) => p.id == id);

  /// يضيف أو يحذف المنتج؛ يعيد false عند رفض الإضافة (الحد الأقصى 4).
  static bool toggle(Product product) {
    final current = List<Product>.from(items.value);
    final index = current.indexWhere((p) => p.id == product.id);
    if (index >= 0) {
      current.removeAt(index);
      items.value = current;
      return true;
    }
    if (current.length >= maxItems) return false;
    current.add(product);
    items.value = current;
    return true;
  }

  static void clear() => items.value = [];
}

/// شاشة المقارنة: جدول مواصفات (الاسم، السعر، التقييم، المخزون، التصنيف، الوصف).
class ProductComparePage extends StatefulWidget {
  const ProductComparePage({super.key, required this.apiBaseUrl});

  final String apiBaseUrl;

  @override
  State<ProductComparePage> createState() => _ProductComparePageState();
}

class _ProductComparePageState extends State<ProductComparePage> {
  final List<Product> _products = List<Product>.from(
      ProductCompareSelection.items.value);
  final Map<String, Map<String, dynamic>> _details = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadDetails();
  }

  Future<void> _loadDetails() async {
    setState(() => _loading = true);
    await Future.wait(_products.map((p) async {
      try {
        final r = await http
            .get(Uri.parse('${widget.apiBaseUrl}/products/${p.id}'))
            .timeout(const Duration(seconds: 20));
        if (r.statusCode == 200) {
          final d = jsonDecode(utf8.decode(r.bodyBytes));
          final map = d is Map<String, dynamic>
              ? (d['product'] is Map
                  ? Map<String, dynamic>.from(d['product'] as Map)
                  : d)
              : <String, dynamic>{};
          if (mounted) setState(() => _details[p.id] = map);
        }
      } catch (_) {
        // نعرض ما لدينا من بيانات أساسية عند فشل التفاصيل.
      }
    }));
    if (mounted) setState(() => _loading = false);
  }

  String _cell(int column, String field) {
    final p = _products[column];
    final d = _details[p.id] ?? const <String, dynamic>{};
    switch (field) {
      case 'name':
        return p.name;
      case 'price':
        return '${AppBrand.offerPrice(p.id, p.price).toStringAsFixed(3)} د.ل';
      case 'rating':
        final rating = (d['rating'] ?? d['averageRating'] ?? d['avgRating']);
        if (rating is num) return '${rating.toStringAsFixed(1)} ★';
        return '—';
      case 'stock':
        final stock = d['stockQuantity'] ?? d['stock'] ?? d['totalStock'];
        if (stock is num) return stock <= 0 ? 'نفد المخزون' : '$stock';
        return '—';
      case 'category':
        return (d['categoryName'] ??
                (p.categoryId != null ? 'قسم' : '—'))
            .toString();
      case 'description':
        final text = p.description.trim();
        return text.isEmpty
            ? '—'
            : (text.length > 90 ? '${text.substring(0, 90)}…' : text);
    }
    return '—';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const rows = <MapEntry<String, String>>[
      MapEntry('name', 'الاسم'),
      MapEntry('price', 'السعر'),
      MapEntry('rating', 'التقييم'),
      MapEntry('stock', 'المخزون'),
      MapEntry('category', 'التصنيف'),
      MapEntry('description', 'الوصف'),
    ];
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('مقارنة المنتجات'),
          actions: [
            TextButton(
              onPressed: () {
                ProductCompareSelection.clear();
                Navigator.pop(context);
              },
              child: const Text('مسح'),
            ),
          ],
        ),
        body: _products.isEmpty
            ? const LnmEmptyState(
                message: 'لم تختر أي منتجات للمقارنة بعد.',
                icon: Icons.compare_arrows,
              )
            : _loading && _details.isEmpty
                ? const LnmLoadingState(message: 'جارٍ تحميل المواصفات...')
                : ListView(
                    padding: const EdgeInsets.all(14),
                    children: [
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: DataTable(
                          columnSpacing: 18,
                          headingRowHeight: 118,
                          columns: [
                            const DataColumn(label: Text('المواصفة')),
                            ..._products.map((p) => DataColumn(
                                  label: SizedBox(
                                    width: 120,
                                    child: Column(
                                      children: [
                                        SizedBox(
                                          height: 58,
                                          width: 58,
                                          child: ClipRRect(
                                            borderRadius:
                                                BorderRadius.circular(12),
                                            child: p.image == null
                                                ? Container(
                                                    color: scheme.primary
                                                        .withValues(alpha: .08),
                                                    child: Icon(
                                                        Icons
                                                            .shopping_bag_outlined,
                                                        color: scheme.primary),
                                                  )
                                                : Image.network(
                                                    mediaUrlOf(p.image!),
                                                    fit: BoxFit.cover,
                                                    errorBuilder:
                                                        (_, __, ___) =>
                                                            const Icon(Icons
                                                                .image_not_supported),
                                                  ),
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          p.name,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w800),
                                        ),
                                      ],
                                    ),
                                  ),
                                )),
                          ],
                          rows: [
                            for (final row in rows)
                              DataRow(cells: [
                                DataCell(Text(row.value,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w800))),
                                ...List.generate(
                                  _products.length,
                                  (i) => DataCell(SizedBox(
                                      width: 120,
                                      child: Text(_cell(i, row.key),
                                          style: const TextStyle(fontSize: 12)))),
                                ),
                              ]),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      OutlinedButton.icon(
                        onPressed: () {
                          ProductCompareSelection.clear();
                          Navigator.pop(context);
                        },
                        icon: const Icon(Icons.close),
                        label: const Text('إنهاء المقارنة'),
                      ),
                    ],
                  ),
      ),
    );
  }
}

/// شريط عائم يظهر عند اختيار منتجين فأكثر لفتح شاشة المقارنة.
class CompareBar extends StatelessWidget {
  const CompareBar({super.key, required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<Product>>(
      valueListenable: ProductCompareSelection.items,
      builder: (context, selected, _) {
        if (selected.length < 2) return const SizedBox.shrink();
        final scheme = Theme.of(context).colorScheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: onOpen,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [
                      scheme.primary,
                      scheme.secondary,
                    ]),
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: [
                      BoxShadow(
                          color: scheme.primary.withValues(alpha: .35),
                          blurRadius: 18,
                          offset: const Offset(0, 8)),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.compare_arrows,
                          color: Colors.white, size: 20),
                      const SizedBox(width: 8),
                      Text(
                        'مقارنة ${selected.length} منتجات',
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 13),
                      ),
                      const SizedBox(width: 8),
                      const Icon(Icons.chevron_left,
                          color: Colors.white, size: 18),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// مساعد فتح شاشة المقارنة بالانتقال الموحّد (fade+slide).
void openProductCompare(BuildContext context, {required String apiBaseUrl}) {
  lnmPush(context, ProductComparePage(apiBaseUrl: apiBaseUrl));
}
