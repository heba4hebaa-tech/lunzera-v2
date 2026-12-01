import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:lunzera_common/lnm_ui.dart';
import 'main.dart';

/// S10 — شاشة البحث: اقتراحات `GET /search/suggest` مع تأخير قصير،
/// ونتائج كاملة من `GET /products?q=` مع فلاتر (سعر/تقييم/متوفر/ترتيب).
class SearchProductsPage extends StatefulWidget {
  const SearchProductsPage({
    super.key,
    required this.apiBaseUrl,
    required this.isFavorite,
    required this.onToggle,
    required this.onAdd,
    required this.onOpen,
  });

  final String apiBaseUrl;
  final bool Function(String id) isFavorite;
  final Future<void> Function(String id) onToggle;
  final Future<void> Function(Product product) onAdd;
  final void Function(Product product) onOpen;

  @override
  State<SearchProductsPage> createState() => _SearchProductsPageState();
}

class _SuggestItem {
  _SuggestItem({required this.label, this.productId, this.categoryId});
  final String label;
  final String? productId;
  final String? categoryId;
}

class _SearchProductsPageState extends State<SearchProductsPage> {
  final _controller = TextEditingController();
  Timer? _debounce;

  List<_SuggestItem> _suggestions = [];
  List<Product> _results = [];
  bool _showingSuggestions = false;
  bool _loading = false;
  String? _error;

  // الفلاتر
  double _minPrice = 0;
  double _maxPrice = 1000;
  bool _priceTouched = false;
  double _minRating = 0;
  bool _inStockOnly = false;
  String _sort = 'newest';
  bool _filtersOpen = false;

  static const _sortOptions = <MapEntry<String, String>>[
    MapEntry('newest', 'الأحدث'),
    MapEntry('price_asc', 'السعر: الأقل أولاً'),
    MapEntry('price_desc', 'السعر: الأعلى أولاً'),
    MapEntry('rating', 'الأعلى تقييماً'),
  ];

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (CustomerSession.token != null)
          'Authorization': 'Bearer ${CustomerSession.token}',
      };

  void _onQueryChanged(String q) {
    _debounce?.cancel();
    if (q.trim().isEmpty) {
      setState(() {
        _suggestions = [];
        _showingSuggestions = false;
        _results = [];
        _error = null;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 350), () {
      _fetchSuggestions(q.trim());
    });
  }

  Future<void> _fetchSuggestions(String q) async {
    try {
      final r = await http
          .get(Uri.parse('${widget.apiBaseUrl}/search/suggest').replace(
              queryParameters: {'q': q}))
          .timeout(const Duration(seconds: 12));
      if (r.statusCode != 200 || !mounted) return;
      final d = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      final items = <_SuggestItem>[];
      void addRow(Map m, {bool category = false}) {
        final name =
            (m['nameAr'] ?? m['name'] ?? m['label'] ?? '').toString();
        if (name.isEmpty) return;
        items.add(_SuggestItem(
          label: name,
          productId: category ? null : (m['productId'] ?? m['id'])?.toString(),
          categoryId: category ? (m['id'] ?? m['categoryId'])?.toString() : null,
        ));
      }

      final suggestions = d['suggestions'];
      if (suggestions is List) {
        for (final row in suggestions.whereType<Map>()) {
          addRow(row, category: row['type'] == 'category');
        }
      }
      final products = d['products'];
      if (products is List) {
        for (final row in products.whereType<Map>()) {
          addRow(row);
        }
      }
      final categories = d['categories'];
      if (categories is List) {
        for (final row in categories.whereType<Map>()) {
          addRow(row, category: true);
        }
      }
      if (mounted) {
        setState(() {
          _suggestions = items.take(10).toList();
          _showingSuggestions = true;
        });
      }
    } catch (_) {
      // الاقتراحات اختيارية؛ نتابع بالبحث الكامل.
    }
  }

  Future<void> _search(String q) async {
    _debounce?.cancel();
    if (q.trim().isEmpty) {
      setState(() {
        _results = [];
        _showingSuggestions = false;
        _error = null;
      });
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
      _showingSuggestions = false;
    });
    try {
      final params = <String, String>{
        'q': q.trim(),
        'limit': '60',
        if (_priceTouched) 'minPrice': _minPrice.toStringAsFixed(0),
        if (_priceTouched) 'maxPrice': _maxPrice.toStringAsFixed(0),
        if (_minRating > 0) 'minRating': _minRating.toStringAsFixed(0),
        if (_inStockOnly) 'inStock': 'true',
        'sort': _sort,
      };
      final r = await http
          .get(Uri.parse('${widget.apiBaseUrl}/products')
              .replace(queryParameters: params))
          .timeout(const Duration(seconds: 30));
      if (r.statusCode != 200) throw Exception('تعذر البحث حالياً.');
      final d = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      final items = (d['products'] as List? ?? [])
          .whereType<Map>()
          .map((m) => Product.fromJson(Map<String, dynamic>.from(m)))
          .toList();
      if (!mounted) return;
      setState(() {
        _results = items;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  void _openFilters() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setSheet) => Directionality(
          textDirection: TextDirection.rtl,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
                20, 16, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  const Expanded(
                      child: Text('فلاتر البحث',
                          style: TextStyle(
                              fontSize: 18, fontWeight: FontWeight.w900))),
                  IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close)),
                ]),
                const SizedBox(height: 8),
                Text('النطاق السعري (د.ل): '
                    '${_minPrice.toStringAsFixed(0)} — ${_maxPrice.toStringAsFixed(0)}'),
                RangeSlider(
                  values: RangeValues(_minPrice, _maxPrice),
                  min: 0,
                  max: 1000,
                  divisions: 100,
                  labels: RangeLabels(
                      _minPrice.toStringAsFixed(0), _maxPrice.toStringAsFixed(0)),
                  onChanged: (v) => setSheet(() {
                    _minPrice = v.start;
                    _maxPrice = v.end;
                    _priceTouched = true;
                  }),
                ),
                const SizedBox(height: 6),
                Text('أقل تقييم: ${_minRating == 0 ? 'الكل' : '${_minRating.toStringAsFixed(0)} ★'}'),
                Slider(
                  value: _minRating,
                  min: 0,
                  max: 5,
                  divisions: 5,
                  label: _minRating == 0 ? 'الكل' : '${_minRating.toStringAsFixed(0)} ★',
                  onChanged: (v) => setSheet(() => _minRating = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _inStockOnly,
                  onChanged: (v) => setSheet(() => _inStockOnly = v),
                  title: const Text('المتوفر فقط'),
                ),
                const SizedBox(height: 4),
                DropdownButtonFormField<String>(
                  initialValue: _sort,
                  decoration: const InputDecoration(
                      labelText: 'الترتيب', border: OutlineInputBorder()),
                  items: _sortOptions
                      .map((o) =>
                          DropdownMenuItem(value: o.key, child: Text(o.value)))
                      .toList(),
                  onChanged: (v) => setSheet(() => _sort = v ?? 'newest'),
                ),
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => setSheet(() {
                        _minPrice = 0;
                        _maxPrice = 1000;
                        _priceTouched = false;
                        _minRating = 0;
                        _inStockOnly = false;
                        _sort = 'newest';
                      }),
                      child: const Text('إعادة الضبط'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: () {
                        Navigator.pop(ctx);
                        setState(() => _filtersOpen = true);
                        _search(_controller.text);
                      },
                      child: const Text('تطبيق'),
                    ),
                  ),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('البحث')),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
              child: Row(children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    textInputAction: TextInputAction.search,
                    onChanged: _onQueryChanged,
                    onSubmitted: _search,
                    decoration: InputDecoration(
                      hintText: 'ابحثي عن منتج أو تصنيف…',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _controller.text.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () {
                                _controller.clear();
                                _onQueryChanged('');
                              },
                            ),
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Material(
                  color: _filtersOpen
                      ? scheme.primary.withValues(alpha: .14)
                      : scheme.surface,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                          color: scheme.primary.withValues(alpha: .3))),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: _openFilters,
                    child: SizedBox(
                      width: 46,
                      height: 46,
                      child: Icon(Icons.tune_rounded,
                          size: 20, color: scheme.primary),
                    ),
                  ),
                ),
              ]),
            ),
            if (_loading) const LinearProgressIndicator(minHeight: 2),
            Expanded(
              child: _showingSuggestions && _suggestions.isNotEmpty
                  ? _suggestionsList(scheme)
                  : _resultsBody(scheme),
            ),
          ],
        ),
      ),
    );
  }

  Widget _suggestionsList(ColorScheme scheme) {
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 6),
      children: _suggestions.map((s) {
        return ListTile(
          leading: Icon(
              s.categoryId != null ? Icons.grid_view_rounded : Icons.search,
              size: 19,
              color: scheme.primary),
          title: Text(s.label, style: const TextStyle(fontSize: 14)),
          trailing: const Icon(Icons.north_west, size: 16),
          onTap: () {
            _controller.text = s.label;
            _search(s.label);
          },
        );
      }).toList(),
    );
  }

  Widget _resultsBody(ColorScheme scheme) {
    if (_error != null && _results.isEmpty) {
      return LnmErrorState(
          message: _error!, onRetry: () => _search(_controller.text));
    }
    if (_results.isEmpty) {
      if (_controller.text.trim().isEmpty) {
        return const LnmEmptyState(
            message: 'اكتبي ما تبحثين عنه للوصول إلى المنتجات.',
            icon: Icons.search);
      }
      if (_loading) return const LnmLoadingState();
      return const LnmEmptyState(
          message: 'لا توجد نتائج مطابقة لبحثك.', icon: Icons.search_off);
    }
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 1.1,
      ),
      itemCount: _results.length,
      itemBuilder: (_, i) {
        final p = _results[i];
        return PulseProductCard(
          product: p,
          favorite: widget.isFavorite(p.id),
          onFavorite: () => widget.onToggle(p.id),
          onAdd: () => widget.onAdd(p),
          onOpen: () => widget.onOpen(p),
        );
      },
    );
  }
}
