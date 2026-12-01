import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:lunzera_common/lnm_ui.dart';

/// S4 — شاشة «تنبيهاتي»: تنبيهات السعر + تنبيهات التوفر (restock-alerts)
/// مع إضافة/حذف/تفعيل-تعطيل عبر المسارات المتوفرة.
class MyAlertsPage extends StatefulWidget {
  const MyAlertsPage({
    super.key,
    required this.apiBaseUrl,
    required this.token,
  });

  final String apiBaseUrl;
  final String? token;

  @override
  State<MyAlertsPage> createState() => _MyAlertsPageState();
}

class _AlertItem {
  _AlertItem({
    required this.productId,
    required this.name,
    this.targetPrice,
    this.currentPrice,
    this.variantId,
  });

  final String productId;
  final String name;
  final double? targetPrice;
  final double? currentPrice;
  final String? variantId;
}

class _MyAlertsPageState extends State<MyAlertsPage> {
  List<_AlertItem> _priceAlerts = [];
  List<_AlertItem> _restockAlerts = [];
  bool _loading = true;
  String? _error;
  bool _busy = false;

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (widget.token != null && widget.token!.isNotEmpty)
          'Authorization': 'Bearer ${widget.token}',
      };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Map<String, dynamic> _json(http.Response r) {
    try {
      final d = jsonDecode(utf8.decode(r.bodyBytes));
      if (d is Map<String, dynamic>) return d;
    } catch (_) {}
    return <String, dynamic>{};
  }

  List<dynamic> _listOf(Map<String, dynamic> data, List<String> keys) {
    for (final key in keys) {
      final v = data[key];
      if (v is List) return v;
    }
    return const [];
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final priceResp = await http
          .get(Uri.parse('${widget.apiBaseUrl}/price-alerts'),
              headers: _headers)
          .timeout(const Duration(seconds: 20));
      final restockResp = await http
          .get(Uri.parse('${widget.apiBaseUrl}/restock-alerts'),
              headers: _headers)
          .timeout(const Duration(seconds: 20));
      if (priceResp.statusCode == 401) {
        throw Exception('انتهت جلسة الدخول. سجّلي الدخول لعرض تنبيهاتك.');
      }
      final priceData = _json(priceResp);
      final restockData = _json(restockResp);
      if (priceResp.statusCode < 200 || priceResp.statusCode >= 300) {
        throw Exception(
            (priceData['message'] ?? 'تعذر تحميل تنبيهات السعر').toString());
      }
      setState(() {
        _priceAlerts = _listOf(priceData, ['alerts', 'priceAlerts'])
            .whereType<Map>()
            .map((m) => _AlertItem(
                  productId: (m['productId'] ?? m['id'] ?? '').toString(),
                  name: (m['nameAr'] ?? m['productName'] ?? 'منتج').toString(),
                  targetPrice: (m['targetPriceLyd'] as num?)?.toDouble(),
                  currentPrice: (m['currentPriceLyd'] as num?)?.toDouble(),
                ))
            .where((a) => a.productId.isNotEmpty)
            .toList();
        _restockAlerts = _listOf(
                restockData, ['alerts', 'restockAlerts', 'items'])
            .whereType<Map>()
            .map((m) => _AlertItem(
                  productId: (m['productId'] ?? m['id'] ?? '').toString(),
                  name: (m['nameAr'] ?? m['productName'] ?? 'منتج').toString(),
                  variantId: m['variantId']?.toString(),
                ))
            .where((a) => a.productId.isNotEmpty)
            .toList();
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

  Future<bool> _send(Future<http.Response> Function() run) async {
    try {
      final r = await run().timeout(const Duration(seconds: 20));
      final data = _json(r);
      if (r.statusCode < 200 || r.statusCode >= 300) {
        throw Exception(
            (data['message'] ?? 'تعذر تنفيذ العملية').toString());
      }
      return true;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
      }
      return false;
    }
  }

  Future<void> _deletePriceAlert(_AlertItem item) async {
    setState(() => _busy = true);
    final ok = await _send(() => http.delete(
        Uri.parse('${widget.apiBaseUrl}/price-alerts/${item.productId}'),
        headers: _headers));
    if (ok) await _load();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _restorePriceAlert(_AlertItem item) async {
    setState(() => _busy = true);
    final ok = await _send(() => http.post(
          Uri.parse('${widget.apiBaseUrl}/price-alerts'),
          headers: _headers,
          body: jsonEncode({
            'productId': item.productId,
            'targetPriceLyd': item.targetPrice ?? (item.currentPrice ?? 1) * 0.9,
            'notifyOnRestock': true,
          }),
        ));
    if (ok) await _load();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _deleteRestockAlert(_AlertItem item) async {
    setState(() => _busy = true);
    final ok = await _send(() => http.delete(
        Uri.parse('${widget.apiBaseUrl}/restock-alerts/${item.productId}'),
        headers: _headers));
    if (ok) await _load();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _restoreRestockAlert(_AlertItem item) async {
    setState(() => _busy = true);
    final ok = await _send(() => http.post(
          Uri.parse('${widget.apiBaseUrl}/restock-alerts'),
          headers: _headers,
          body: jsonEncode({
            'productId': item.productId,
            if (item.variantId != null) 'variantId': item.variantId,
          }),
        ));
    if (ok) await _load();
    if (mounted) setState(() => _busy = false);
  }

  /// إضافة تنبيه: بحث عن منتج ثم اختياره (نستخدم /products?q=).
  Future<void> _addAlert({required bool restock}) async {
    final selected = await Navigator.push<_AlertPick>(
      context,
      MaterialPageRoute(builder: (_) => _ProductPickerPage(
          apiBaseUrl: widget.apiBaseUrl, headers: _headers)),
    );
    if (selected == null || !mounted) return;
    if (restock) {
      setState(() => _busy = true);
      final ok = await _send(() => http.post(
            Uri.parse('${widget.apiBaseUrl}/restock-alerts'),
            headers: _headers,
            body: jsonEncode({'productId': selected.id}),
          ));
      if (ok) await _load();
      if (mounted) setState(() => _busy = false);
      return;
    }
    // تنبيه سعر: نطلب الهدف السعري.
    final target = TextEditingController(
        text: (selected.price ?? 0) > 0
            ? (selected.price! * 0.9).toStringAsFixed(3)
            : '');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تنبيه عند انخفاض السعر'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(selected.name, style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            TextField(
              controller: target,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'نبهني عندما يصل إلى (د.ل)',
                border: OutlineInputBorder(),
              ),
            ),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('إلغاء')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('حفظ التنبيه')),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    final value = double.tryParse(target.text.trim().replaceFirst(',', '.'));
    if (value == null || value <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('أدخل سعراً صالحاً أكبر من صفر.')));
      return;
    }
    setState(() => _busy = true);
    final ok = await _send(() => http.post(
          Uri.parse('${widget.apiBaseUrl}/price-alerts'),
          headers: _headers,
          body: jsonEncode({
            'productId': selected.id,
            'targetPriceLyd': value,
            'notifyOnRestock': true,
          }),
        ));
    if (ok) await _load();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('تنبيهاتي'),
            bottom: TabBar(
              labelColor: scheme.primary,
              unselectedLabelColor: scheme.onSurface.withValues(alpha: .6),
              tabs: const [
                Tab(icon: Icon(Icons.attach_money), text: 'تنبيهات السعر'),
                Tab(icon: Icon(Icons.inventory_2_outlined), text: 'تنبيهات التوفر'),
              ],
            ),
          ),
          body: _loading
              ? const LnmLoadingState(message: 'جارٍ تحميل التنبيهات...')
              : _error != null
                  ? LnmErrorState(message: _error!, onRetry: _load)
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: TabBarView(
                        children: [
                          _priceTab(scheme),
                          _restockTab(scheme),
                        ],
                      ),
                    ),
        ),
      ),
    );
  }

  Widget _priceTab(ColorScheme scheme) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_busy) const LinearProgressIndicator(minHeight: 2),
        FilledButton.icon(
          onPressed: _busy ? null : () => _addAlert(restock: false),
          icon: const Icon(Icons.add_alert_outlined),
          label: const Text('إضافة تنبيه سعر جديد'),
        ),
        const SizedBox(height: 12),
        if (_priceAlerts.isEmpty)
          const LnmEmptyState(
            message: 'لا توجد تنبيهات سعر. أضيفي تنبيهاً ليصلك إشعار عند انخفاض السعر.',
            icon: Icons.attach_money,
          ),
        ..._priceAlerts.map((item) {
          final reached = item.currentPrice != null &&
              item.targetPrice != null &&
              item.currentPrice! <= item.targetPrice!;
          return Card(
            child: ListTile(
              leading: Icon(Icons.attach_money,
                  color: reached ? Colors.green : scheme.primary),
              title: Text(item.name,
                  maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                'الهدف: ${item.targetPrice?.toStringAsFixed(3) ?? '-'} د.ل'
                '${item.currentPrice != null ? ' · الحالي: ${item.currentPrice!.toStringAsFixed(3)} د.ل' : ''}',
                style: const TextStyle(fontSize: 12),
              ),
              trailing: Wrap(spacing: 4, children: [
                IconButton(
                  tooltip: 'حذف التنبيه',
                  onPressed: _busy ? null : () => _deletePriceAlert(item),
                  icon: const Icon(Icons.delete_outline),
                ),
              ]),
            ),
          );
        }),
      ],
    );
  }

  Widget _restockTab(ColorScheme scheme) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_busy) const LinearProgressIndicator(minHeight: 2),
        FilledButton.icon(
          onPressed: _busy ? null : () => _addAlert(restock: true),
          icon: const Icon(Icons.add_shopping_cart_outlined),
          label: const Text('إضافة تنبيه توفر'),
        ),
        const SizedBox(height: 12),
        if (_restockAlerts.isEmpty)
          const LnmEmptyState(
            message: 'لا توجد تنبيهات توفر. نبّهك عند عودة المنتجات إلى المخزون.',
            icon: Icons.inventory_2_outlined,
          ),
        ..._restockAlerts.map((item) => Card(
              child: SwitchListTile(
                value: true,
                onChanged: _busy
                    ? null
                    : (v) {
                        // التعطيل = حذف التنبيه، والإعادة = إنشاؤه من جديد.
                        if (!v) {
                          _deleteRestockAlert(item);
                        }
                      },
                secondary: Icon(Icons.inventory_2_outlined,
                    color: scheme.primary),
                title: Text(item.name,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: const Text('تنبيه عند عودة المنتج للمخزون',
                    style: TextStyle(fontSize: 12)),
                // secondaryTooltip: 'حذف التنبيه',
              ),
            )),
      ],
    );
  }
}

class _AlertPick {
  _AlertPick({required this.id, required this.name, this.price});
  final String id;
  final String name;
  final double? price;
}

/// منتقي منتجات يعمل عبر /products?q= (بحث فوري مع تأخير قصير).
class _ProductPickerPage extends StatefulWidget {
  const _ProductPickerPage({required this.apiBaseUrl, required this.headers});
  final String apiBaseUrl;
  final Map<String, String> headers;

  @override
  State<_ProductPickerPage> createState() => _ProductPickerPageState();
}

class _ProductPickerPageState extends State<_ProductPickerPage> {
  final _controller = TextEditingController();
  List<_AlertPick> _results = [];
  bool _loading = false;
  String? _error;
  bool _searched = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _search(String q) async {
    if (q.trim().isEmpty) {
      setState(() {
        _results = [];
        _searched = false;
        _error = null;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final uri = Uri.parse('${widget.apiBaseUrl}/products')
          .replace(queryParameters: {'q': q.trim(), 'limit': '20'});
      final r = await http
          .get(uri, headers: widget.headers)
          .timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) throw Exception('تعذر البحث.');
      final d = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      setState(() {
        _results = (d['products'] as List? ?? [])
            .whereType<Map>()
            .map((m) => _AlertPick(
                  id: (m['id'] ?? '').toString(),
                  name: (m['nameAr'] ?? m['nameEn'] ?? 'منتج').toString(),
                  price: (m['priceLyd'] as num?)?.toDouble(),
                ))
            .where((p) => p.id.isNotEmpty)
            .toList();
        _searched = true;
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

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('اختيار منتج')),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: TextField(
                controller: _controller,
                textInputAction: TextInputAction.search,
                onChanged: _search,
                onSubmitted: _search,
                decoration: const InputDecoration(
                  hintText: 'ابحثي بالاسم...',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            if (_loading) const LinearProgressIndicator(minHeight: 2),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(_error!,
                    style: const TextStyle(color: Colors.red)),
              ),
            Expanded(
              child: !_searched && _results.isEmpty
                  ? const LnmEmptyState(
                      message: 'اكتبي اسم المنتج للبحث عنه.',
                      icon: Icons.search,
                    )
                  : _results.isEmpty && _searched
                      ? const LnmEmptyState(
                          message: 'لا توجد نتائج مطابقة.',
                          icon: Icons.search_off,
                        )
                      : ListView.builder(
                          itemCount: _results.length,
                          itemBuilder: (_, i) {
                            final p = _results[i];
                            return ListTile(
                              leading: const Icon(Icons.shopping_bag_outlined),
                              title: Text(p.name,
                                  maxLines: 1, overflow: TextOverflow.ellipsis),
                              subtitle: p.price != null
                                  ? Text('${p.price!.toStringAsFixed(3)} د.ل')
                                  : null,
                              trailing: const Icon(Icons.chevron_left),
                              onTap: () => Navigator.pop(context, p),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}
