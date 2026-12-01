import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:share_plus/share_plus.dart';
import 'package:flutter/services.dart';

/// Loyalty balance, earning rules, history and point redemption into a coupon.
class LoyaltyPage extends StatefulWidget {
  const LoyaltyPage({super.key, required this.apiBaseUrl, required this.token});
  final String apiBaseUrl;
  final String token;

  @override
  State<LoyaltyPage> createState() => _LoyaltyPageState();
}

class _LoyaltyPageState extends State<LoyaltyPage> {
  Map<String, dynamic>? _data;
  String? _error;
  bool _busy = false;
  String? _redeemed;
  Map<String, dynamic>? _referral;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await http.get(
        Uri.parse('${widget.apiBaseUrl}/loyalty/me'),
        headers: {'Authorization': 'Bearer ${widget.token}'},
      ).timeout(const Duration(seconds: 15));
      final d = jsonDecode(r.body) as Map<String, dynamic>;
      if (r.statusCode != 200)
        throw Exception((d['message'] ?? 'تعذر جلب الرصيد').toString());
      if (mounted)
        setState(() {
          _data = d;
          _error = null;
        });
      await _loadReferral();
    } catch (e) {
      if (mounted)
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _loadReferral() async {
    try {
      final r = await http.get(
        Uri.parse('${widget.apiBaseUrl}/loyalty/referral/me'),
        headers: {'Authorization': 'Bearer ${widget.token}'},
      ).timeout(const Duration(seconds: 15));
      final d = jsonDecode(r.body) as Map<String, dynamic>;
      if (r.statusCode == 200 && mounted) setState(() => _referral = d);
    } catch (_) {}
  }

  Future<void> _redeem() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await http
          .post(
            Uri.parse('${widget.apiBaseUrl}/loyalty/redeem'),
            headers: {
              'Authorization': 'Bearer ${widget.token}',
              'Content-Type': 'application/json'
            },
            body: '{}',
          )
          .timeout(const Duration(seconds: 20));
      final d = jsonDecode(r.body) as Map<String, dynamic>;
      if (r.statusCode != 200)
        throw Exception((d['message'] ?? 'تعذر الاستبدال').toString());
      setState(() => _redeemed = d['code']?.toString());
      await _load();
    } catch (e) {
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    final history = (d?['history'] as List? ?? []).cast<Map<String, dynamic>>();
    final settings = (d?['settings'] as Map<String, dynamic>? ?? {});

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('نقاط الولاء')),
        body: d == null
            ? Center(
                child: _error == null
                    ? const CircularProgressIndicator()
                    : Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.cloud_off_outlined,
                                size: 44, color: Colors.redAccent),
                            const SizedBox(height: 12),
                            Text(_error!, textAlign: TextAlign.center),
                            const SizedBox(height: 10),
                            FilledButton.icon(
                              onPressed: _load,
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text('إعادة المحاولة'),
                            ),
                          ],
                        ),
                      ),
              )
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: [
                        Theme.of(context).colorScheme.primary,
                        Theme.of(context).colorScheme.secondary,
                      ]),
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('رصيدك الحالي',
                                      style: TextStyle(
                                          color: Colors.white
                                              .withValues(alpha: .82))),
                                  const SizedBox(height: 6),
                                  Text(
                                    '${d['balance'] ?? 0} نقطة',
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 32,
                                        fontWeight: FontWeight.w900),
                                  ),
                                ],
                              ),
                            ),
                            CircleAvatar(
                              radius: 25,
                              backgroundColor:
                                  Colors.white.withValues(alpha: .18),
                              child: const Icon(Icons.stars_rounded,
                                  color: Colors.white, size: 27),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'اكسب ${settings['pointsPer100Lyd'] ?? 1} نقطة لكل 100 د.ل · استبدل ${settings['redeemPoints'] ?? 100} نقطة بقسيمة ${settings['redeemValueLyd'] ?? 10} د.ل',
                          style: TextStyle(
                              color: Colors.white.withValues(alpha: .82),
                              fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (_redeemed != null)
                    Card(
                      child: ListTile(
                        leading: Icon(Icons.confirmation_number_outlined,
                            color: Theme.of(context).colorScheme.primary),
                        title: Text('قسيمتك: $_redeemed'),
                        subtitle: const Text(
                            'استخدميها في الدفع (حقل كود القسيمة) وستُخصم قيمتها من الإجمالي.'),
                      ),
                    ),
                  FilledButton.icon(
                    onPressed: _busy ? null : _redeem,
                    icon: const Icon(Icons.redeem),
                    label: Text(
                        _busy ? 'جارٍ الاستبدال...' : 'استبدال النقاط بقسيمة'),
                  ),
                  const SizedBox(height: 18),
                  if (_referral != null)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(children: [
                                Icon(Icons.card_giftcard,
                                    color:
                                        Theme.of(context).colorScheme.primary),
                                const SizedBox(width: 8),
                                const Expanded(
                                    child: Text('ادعُ صديقاً واربح 20 نقطة',
                                        style: TextStyle(
                                            fontWeight: FontWeight.w900,
                                            fontSize: 16)))
                              ]),
                              const SizedBox(height: 8),
                              Text('كود الدعوة: ${_referral!['code']}',
                                  style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w900,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .primary)),
                              Text(
                                  'أصدقاء انضموا عبر كودك: ${_referral!['invited'] ?? 0}',
                                  style: const TextStyle(
                                      fontSize: 12, color: Colors.black54)),
                              const SizedBox(height: 10),
                              Row(children: [
                                OutlinedButton.icon(
                                  onPressed: () {
                                    Clipboard.setData(ClipboardData(
                                        text: _referral!['code'].toString()));
                                    ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(
                                            content:
                                                Text('تم نسخ كود الدعوة')));
                                  },
                                  icon: const Icon(Icons.copy_all, size: 17),
                                  label: const Text('نسخ'),
                                ),
                                const SizedBox(width: 8),
                                OutlinedButton.icon(
                                  onPressed: () => Share.share(
                                      'انضم إلى متجر LUNZERA واستخدم كود الدعوة ${_referral!['code']}'),
                                  icon: const Icon(Icons.share, size: 17),
                                  label: const Text('مشاركة'),
                                ),
                              ]),
                            ]),
                      ),
                    ),
                  const Text('سجل النقاط',
                      style:
                          TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  if (history.isEmpty)
                    const Text(
                        'لا توجد حركات بعد. اربحي نقاطاً عند تسليم طلباتك.',
                        style: TextStyle(color: Colors.black54)),
                  ...history.map((h) => ListTile(
                        dense: true,
                        leading: Icon(
                          ((h['points'] ?? 0) as num) >= 0
                              ? Icons.add_circle_outline
                              : Icons.remove_circle_outline,
                          color: ((h['points'] ?? 0) as num) >= 0
                              ? const Color(0xFF2E7D32)
                              : Colors.red,
                        ),
                        title: Text('${h['points']} نقطة'),
                        subtitle: Text('${h['reason'] ?? ''}'),
                        trailing: Text('${h['balance_after'] ?? ''}'),
                      )),
                ],
              ),
      ),
    );
  }
}
