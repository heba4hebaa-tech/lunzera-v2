import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

/// سجل التحصيل والأرباح للمندوب — يقرأ من GET /courier/stats.
class EarningsPage extends StatefulWidget {
  const EarningsPage({super.key, required this.token, required this.apiBaseUrl});
  final String token;
  final String apiBaseUrl;

  @override
  State<EarningsPage> createState() => _EarningsPageState();
}

class _EarningsPageState extends State<EarningsPage> {
  Map<String, dynamic>? _stats;
  bool _loading = true;
  String? _error;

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
      final res = await http.get(
        Uri.parse('${widget.apiBaseUrl}/courier/stats'),
        headers: {'Authorization': 'Bearer ${widget.token}'},
      );
      final payload = jsonDecode(res.body);
      if (res.statusCode >= 400) {
        throw Exception(payload is Map ? (payload['message'] ?? 'تعذر تحميل الإحصاءات.') : 'تعذر تحميل الإحصاءات.');
      }
      final data = payload is Map ? payload['stats'] : null;
      if (data is! Map<String, dynamic>) throw const FormatException('بيانات الإحصاء غير مكتملة.');
      if (mounted) setState(() => _stats = data);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pc = Theme.of(context).colorScheme;
    final s = _stats ?? <String, dynamic>{};
    final series = (s['series'] as List?)?.whereType<Map>().toList() ?? <Map<dynamic, dynamic>>[];
    final vals = series.map((r) => double.tryParse('${r['delivered']}') ?? 0.0).toList();
    while (vals.length < 7) {
      vals.add(0);
    }
    final maxV = vals.fold<double>(0, (a, b) => a > b ? a : b);
    const dayNames = ['أحد', 'إثنين', 'ثلاثاء', 'أربعاء', 'خميس', 'جمعة', 'سبت'];

    return Scaffold(
      appBar: AppBar(
        title: const Text('سجل التحصيل'),
        backgroundColor: pc.primary,
        foregroundColor: pc.onPrimary,
        actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh))],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_error != null)
              Card(
                color: pc.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(children: [
                    Text(_error!, style: TextStyle(color: pc.onErrorContainer)),
                    TextButton(onPressed: _load, child: const Text('إعادة المحاولة')),
                  ]),
                ),
              ),
            if (_loading && _stats == null)
              const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator())),
            if (_stats != null) ...[
              Card(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Icon(Icons.account_balance_wallet_outlined, color: pc.primary),
                      const SizedBox(width: 8),
                      const Text('ملخص الأداء', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                    ]),
                    const SizedBox(height: 16),
                    GridView.count(
                      crossAxisCount: 2,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      crossAxisSpacing: 10,
                      mainAxisSpacing: 10,
                      childAspectRatio: 1.5,
                      children: [
                        _stat('طلبات اليوم', '${s['deliveredToday'] ?? 0}', Icons.today, pc),
                        _stat('إجمالي المُسلَّم', '${s['delivered'] ?? 0}', Icons.check_circle_outline, pc),
                        _stat('قيمة اليوم', '${_num(s['todayValueLyd']).toStringAsFixed(0)} د.ل', Icons.monetization_on_outlined, pc),
                        _stat('قيمة مُعالَجة', '${_num(s['handledValueLyd']).toStringAsFixed(0)} د.ل', Icons.account_balance_outlined, pc),
                      ],
                    ),
                  ]),
                ),
              ),
              const SizedBox(height: 16),
              Card(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('التسليم خلال آخر 7 أيام', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 16),
                    SizedBox(
                      height: 120,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          for (var i = 0; i < vals.length; i++)
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 3),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    if (vals[i] > 0)
                                      Text('${vals[i].toInt()}', style: TextStyle(fontSize: 10, color: pc.primary)),
                                    Container(
                                      height: maxV <= 0 ? 4.0 : 6 + (vals[i] / maxV) * 82,
                                      decoration: BoxDecoration(
                                        color: pc.primary.withOpacity(0.45 + (vals[i] / (maxV <= 0 ? 1 : maxV)) * 0.55),
                                        borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(_firstDay(series), style: TextStyle(fontSize: 10, color: pc.onSurface.withOpacity(.6))),
                        Text(dayNames[DateTime.now().weekday % 7], style: TextStyle(fontSize: 10, color: pc.primary)),
                      ],
                    ),
                  ]),
                ),
              ),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(children: [
                    Icon(Icons.info_outline, color: pc.primary),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'يُحتسب الرقم من الطلبات المسلّمة التي تمّ إسنادها إليك. القيمة هي قيمة الطلب وليست عمولة.',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ]),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _stat(String label, String value, IconData icon, ColorScheme pc) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: pc.primary.withOpacity(.07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: pc.primary.withOpacity(.2)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(icon, size: 18, color: pc.primary),
        const SizedBox(height: 6),
        Text(value, style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: pc.primary)),
        Text(label, style: TextStyle(fontSize: 11, color: pc.onSurface.withOpacity(.6))),
      ]),
    );
  }

  static double _num(dynamic v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;

  static String _firstDay(List<dynamic> series) {
    if (series.isEmpty) return '';
    final d = DateTime.tryParse('${series.first['day']}');
    if (d == null) return '';
    const names = ['أحد', 'إثنين', 'ثلاثاء', 'أربعاء', 'خميس', 'جمعة', 'سبت'];
    return names[d.weekday % 7];
  }
}
