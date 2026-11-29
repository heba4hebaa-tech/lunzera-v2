import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

const Map<String, String> _statusLabels = {
  'pending': 'قيد المراجعة',
  'approved': 'تمت الموافقة',
  'rejected': 'مرفوض',
  'completed': 'تم التنفيذ',
};

/// Ask the store to take an order back or exchange it.
Future<void> showReturnRequestDialog(BuildContext context, String apiBaseUrl, String token, String orderId) async {
  final reason = TextEditingController();
  String type = 'return';
  String? error;
  bool busy = false;

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('طلب إرجاع / استبدال'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<String>(
                  value: type,
                  decoration: const InputDecoration(labelText: 'نوع الطلب', border: OutlineInputBorder()),
                  items: const [
                    DropdownMenuItem(value: 'return', child: Text('إرجاع واسترداد')),
                    DropdownMenuItem(value: 'exchange', child: Text('استبدال بمنتج آخر')),
                  ],
                  onChanged: (v) => setLocal(() => type = v ?? 'return'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: reason,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'سبب الإرجاع',
                    hintText: 'مثال: المقاس غير مناسب',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (error != null) Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(error!, style: const TextStyle(color: Colors.red, fontSize: 13)),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: busy ? null : () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      if (reason.text.trim().length < 3) {
                        setLocal(() => error = 'اكتبي سبب الإرجاع.');
                        return;
                      }
                      setLocal(() { busy = true; error = null; });
                      try {
                        final r = await http.post(
                          Uri.parse('$apiBaseUrl/orders/$orderId/returns'),
                          headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
                          body: jsonEncode({'type': type, 'reason': reason.text.trim()}),
                        ).timeout(const Duration(seconds: 20));
                        final d = jsonDecode(r.body) as Map<String, dynamic>;
                        if (r.statusCode < 200 || r.statusCode >= 300) throw Exception((d['message'] ?? 'تعذر إرسال الطلب').toString());
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text((d['message'] ?? 'تم الإرسال').toString())));
                        }
                      } catch (e) {
                        setLocal(() => error = e.toString().replaceFirst('Exception: ', ''));
                      } finally {
                        setLocal(() => busy = false);
                      }
                    },
              child: Text(busy ? 'جارٍ الإرسال...' : 'إرسال الطلب'),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The customer's return requests and their statuses.
class ReturnsPage extends StatefulWidget {
  const ReturnsPage({super.key, required this.apiBaseUrl, required this.token});
  final String apiBaseUrl;
  final String token;

  @override
  State<ReturnsPage> createState() => _ReturnsPageState();
}

class _ReturnsPageState extends State<ReturnsPage> {
  List<dynamic> _items = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final r = await http.get(
        Uri.parse('${widget.apiBaseUrl}/orders/my/returns'),
        headers: {'Authorization': 'Bearer ${widget.token}'},
      ).timeout(const Duration(seconds: 15));
      final d = jsonDecode(r.body) as Map<String, dynamic>;
      if (r.statusCode != 200) throw Exception((d['message'] ?? 'تعذر جلب الطلبات').toString());
      setState(() => _items = (d['returns'] as List? ?? []));
    } catch (e) {
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('طلبات الإرجاع')),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(child: Text(_error!, textAlign: TextAlign.center))
                : RefreshIndicator(
                    onRefresh: _load,
                    child: _items.isEmpty
                        ? ListView(children: const [
                            SizedBox(height: 120),
                            Icon(Icons.keyboard_return, size: 60, color: Colors.black26),
                            SizedBox(height: 12),
                            Center(child: Text('لا توجد طلبات إرجاع بعد.', style: TextStyle(color: Colors.black54))),
                          ])
                        : ListView.builder(
                            padding: const EdgeInsets.all(14),
                            itemCount: _items.length,
                            itemBuilder: (context, i) {
                              final it = Map<String, dynamic>.from(_items[i] as Map);
                              final status = (it['status'] ?? '').toString();
                              final color = status == 'approved' || status == 'completed'
                                  ? const Color(0xFF2E7D32)
                                  : status == 'rejected'
                                      ? Colors.red
                                      : Colors.orange.shade800;
                              return Card(
                                child: ListTile(
                                  leading: Icon(Icons.receipt_long_outlined, color: color),
                                  title: Text('طلب #${it['orderNumber'] ?? ''} · ${it['type'] == 'exchange' ? 'استبدال' : 'إرجاع'}'),
                                  subtitle: Text('${it['reason'] ?? ''}\n${_statusLabels[status] ?? status}'),
                                  isThreeLine: true,
                                ),
                              );
                            },
                          ),
                  ),
      ),
    );
  }
}
