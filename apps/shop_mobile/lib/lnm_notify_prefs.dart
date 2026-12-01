import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:lunzera_common/lnm_ui.dart';

/// S2 — شاشة تفضيلات الإشعارات من الخادم:
/// GET/PUT /notifications/prefs للفئات الأربع (orders, delivery, payment, promotions).
class ServerNotificationPreferencesPage extends StatefulWidget {
  const ServerNotificationPreferencesPage({
    super.key,
    required this.apiBaseUrl,
    required this.token,
  });

  final String apiBaseUrl;
  final String? token;

  @override
  State<ServerNotificationPreferencesPage> createState() =>
      _ServerNotificationPreferencesPageState();
}

class _ServerNotificationPreferencesPageState
    extends State<ServerNotificationPreferencesPage> {
  static const _categories = <String, Map<String, String>>{
    'orders': {
      'label': 'الطلبات',
      'subtitle': 'تأكيد الطلب وتحديثات حالته',
      'icon': 'shopping_bag',
    },
    'delivery': {
      'label': 'التوصيل',
      'subtitle': 'خروج المندوب وحالات التوصيل',
      'icon': 'local_shipping',
    },
    'payment': {
      'label': 'الدفع',
      'subtitle': 'عمليات الدفع والفواتير',
      'icon': 'payments',
    },
    'promotions': {
      'label': 'العروض والتسويق',
      'subtitle': 'الخصومات والعروض الجديدة',
      'icon': 'campaign',
    },
  };

  final Map<String, bool> _enabled = {
    for (final key in _categories.keys) key: true,
  };
  bool _loading = true;
  bool _saving = false;
  String? _error;

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (widget.token != null && widget.token!.isNotEmpty)
          'Authorization': 'Bearer ${widget.token}',
      };

  IconData _iconOf(String name) => switch (name) {
        'shopping_bag' => Icons.shopping_bag_outlined,
        'local_shipping' => Icons.local_shipping_outlined,
        'payments' => Icons.payments_outlined,
        'campaign' => Icons.campaign_outlined,
        _ => Icons.notifications_none,
      };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await http
          .get(
            Uri.parse('${widget.apiBaseUrl}/notifications/prefs'),
            headers: _headers,
          )
          .timeout(const Duration(seconds: 20));
      final data = _json(r);
      if (r.statusCode < 200 || r.statusCode >= 300) {
        throw Exception(
            (data['message'] ?? 'تعذر تحميل تفضيلات الإشعارات').toString());
      }
      // تطبيع مرن لاستجابات الخادم المحتملة.
      final Map<String, bool> parsed = {};
      final list = data['prefs'] ?? data['preferences'];
      if (list is List) {
        for (final row in list.whereType<Map>()) {
          final cat = (row['category'] ?? row['name'] ?? '').toString();
          if (cat.isEmpty) continue;
          parsed[cat] = row['enabled'] != false;
        }
      } else if (list is Map) {
        list.forEach((k, v) => parsed[k.toString()] = v != false);
      } else {
        for (final key in _categories.keys) {
          if (data.containsKey(key)) parsed[key] = data[key] != false;
        }
      }
      if (mounted) {
        setState(() {
          for (final entry in parsed.entries) {
            if (_enabled.containsKey(entry.key)) {
              _enabled[entry.key] = entry.value;
            }
          }
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  Future<void> _toggle(String category, bool value) async {
    final previous = _enabled[category] ?? true;
    setState(() => _enabled[category] = value);
    setState(() => _saving = true);
    try {
      final prefsRows = _enabled.entries
          .map((e) => {'category': e.key, 'enabled': e.value})
          .toList();
      final r = await http
          .put(
            Uri.parse('${widget.apiBaseUrl}/notifications/prefs'),
            headers: _headers,
            // نرسل الشكلين معاً؛ zod يتجاهل الحقول غير المعرّفة في المخطط.
            body: jsonEncode({
              'category': category,
              'enabled': value,
              'prefs': prefsRows,
            }),
          )
          .timeout(const Duration(seconds: 20));
      if (r.statusCode < 200 || r.statusCode >= 300) {
        throw Exception(
            (_json(r)['message'] ?? 'تعذر حفظ التفضيل').toString());
      }
    } catch (e) {
      if (mounted) {
        setState(() => _enabled[category] = previous);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content:
                Text(e.toString().replaceFirst('Exception: ', ''))));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Map<String, dynamic> _json(http.Response r) {
    try {
      final d = jsonDecode(utf8.decode(r.bodyBytes));
      if (d is Map<String, dynamic>) return d;
    } catch (_) {}
    return <String, dynamic>{};
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('تفضيلات الإشعارات')),
        body: _loading
            ? const LnmLoadingState(message: 'جارٍ تحميل التفضيلات...')
            : _error != null
                ? LnmErrorState(message: _error!, onRetry: _load)
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(Icons.tune, color: scheme.primary),
                                const SizedBox(width: 10),
                                const Expanded(
                                  child: Text(
                                    'اختاري الفئات التي تودّ استقبال إشعاراتها عبر Push في تطبيق LUNZERA.',
                                    style: TextStyle(fontSize: 12.5),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        if (_saving)
                          const Padding(
                            padding: EdgeInsets.only(bottom: 8),
                            child: LinearProgressIndicator(minHeight: 2),
                          ),
                        ..._categories.entries.map((entry) {
                          final meta = entry.value;
                          return Card(
                            child: SwitchListTile(
                              value: _enabled[entry.key] ?? true,
                              onChanged: (v) => _toggle(entry.key, v),
                              secondary: Icon(_iconOf(meta['icon']!),
                                  color: scheme.primary),
                              title: Text(meta['label']!,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800)),
                              subtitle: Text(meta['subtitle']!,
                                  style: const TextStyle(fontSize: 12)),
                            ),
                          );
                        }),
                        const SizedBox(height: 8),
                        Text(
                          'تعكس هذه التفضيلات جدول الفئات الأربع: orders · delivery · payment · promotions.',
                          style: TextStyle(
                              fontSize: 11,
                              color: scheme.onSurface.withValues(alpha: .55)),
                        ),
                      ],
                    ),
                  ),
      ),
    );
  }
}
