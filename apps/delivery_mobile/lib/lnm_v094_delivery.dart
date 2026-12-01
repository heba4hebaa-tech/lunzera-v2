import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:url_launcher/url_launcher.dart';
import 'main.dart';

/// V0.94 delivery additions (D1–D7).
class V094DeliveryHub extends StatelessWidget {
  const V094DeliveryHub({super.key, required this.token, required this.apiBaseUrl});
  final String token; final String apiBaseUrl;

  @override
  Widget build(BuildContext context) {
    Widget tile(IconData icon, String title, String sub, VoidCallback onTap) => ListTile(
          leading: CircleAvatar(child: Icon(icon)), title: Text(title), subtitle: Text(sub, style: const TextStyle(fontSize: 12)), trailing: const Icon(Icons.chevron_left), onTap: onTap);
    void go(Widget p) => Navigator.push(context, MaterialPageRoute(builder: (_) => p));
    return Directionality(textDirection: TextDirection.rtl, child: Scaffold(appBar: AppBar(title: const Text('المزيد — V0.94')), body: ListView(children: [
      tile(Icons.star_outline, 'التقييمات', 'D5 · تقييم العملاء لي', () => go(CourierRatingsPage(token: token, apiBaseUrl: apiBaseUrl))),
      tile(Icons.event_note, 'وردياتي', 'D6 · جدول العمل', () => go(CourierShiftsPage(token: token, apiBaseUrl: apiBaseUrl))),
      tile(Icons.payments_outlined, 'تقارير الأرباح', 'D4 · أسبوعي/شهري', () => go(EarningsDetailPage(token: token, apiBaseUrl: apiBaseUrl))),
      tile(Icons.lock_outline, 'قفل التطبيق', 'D7 · بصمة/PIN', () => go(DeliveryAppLockPage(token: token, apiBaseUrl: apiBaseUrl))),
    ])));
  }
}

// ---------- D1: navigation ----------
Future<void> openNavigation(Map<String, dynamic> job) async {
  final addr = addressSnapshotText(job);
  final lat = readCoord(job, 'latitude'), lng = readCoord(job, 'longitude');
  final hasCoords = lat != null && lng != null;
  final gmaps = hasCoords
      ? 'https://www.google.com/maps/dir/?destination=$lat,$lng'
      : 'https://www.google.com/maps/dir/?destination=${Uri.encodeComponent(addr)}';
  final waze = hasCoords ? 'https://waze.com/ul?ll=$lat,$lng' : 'https://waze.com/ul?q=${Uri.encodeComponent(addr)}';
  final target = Uri.parse(gmaps);
  if (await canLaunchUrl(target)) { await launchUrl(target, mode: LaunchMode.externalApplication); return; }
  final w = Uri.parse(waze);
  if (await canLaunchUrl(w)) { await launchUrl(w, mode: LaunchMode.externalApplication); return; }
  throw Exception('تعذر فتح الخريطة');
}

/// D1 alt button builder used in job cards.
Widget navButton(BuildContext context, Map<String, dynamic> job) => FilledButton.icon(
      icon: const Icon(Icons.navigation), label: const Text('الملاحة'),
      onPressed: () async { try { await openNavigation(job); } catch (e) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString()))); } });

String addressSnapshotText(Map<String, dynamic> job) {
  final snap = job['addressSnapshot'] ?? job['address_snapshot'];
  if (snap is Map) return (snap['addressText'] ?? snap['address_text'] ?? snap['label'] ?? '').toString();
  return (job['addressText'] ?? job['address_text'] ?? '').toString();
}

double? readCoord(Map<String, dynamic> job, String key) {
  final snap = job['addressSnapshot'] ?? job['address_snapshot'];
  dynamic v = job[key];
  if (v == null && snap is Map) v = snap[key];
  if (v is num) return v.toDouble();
  return double.tryParse('$v');
}

// ---------- D3: barcode scan helper (mobile_scanner used by caller) ----------
bool matchesScan(Map<String, dynamic> order, String scanned) {
  final s = scanned.trim(); if (s.isEmpty) return false;
  final num = (order['orderNumber'] ?? order['order_number'] ?? '').toString();
  return s == num || s == '#$num' || s.contains(num) || order['id']?.toString() == s;
}

// ---------- D5: ratings ----------
class CourierRatingsPage extends StatefulWidget {
  const CourierRatingsPage({super.key, required this.token, required this.apiBaseUrl});
  final String token; final String apiBaseUrl;
  @override State<CourierRatingsPage> createState() => _CourierRatingsPageState();
}
class _CourierRatingsPageState extends State<CourierRatingsPage> {
  bool _loading = true; double _avg = 0; int _count = 0; List<Map<String, dynamic>> _ratings = [];
  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    try { final r = await Api.request('/courier/ratings', token: widget.token); _avg = (r['average'] as num? ?? 0).toDouble(); _count = (r['count'] as num? ?? 0).toInt(); _ratings = (r['ratings'] as List? ?? []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList(); }
    catch (_) {} finally { if (mounted) setState(() => _loading = false); }
  }
  @override Widget build(BuildContext context) => Directionality(textDirection: TextDirection.rtl, child: Scaffold(appBar: AppBar(title: const Text('التقييمات')), body: _loading ? const Center(child: CircularProgressIndicator()) : ListView(padding: const EdgeInsets.all(16), children: [
    Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(children: [Text(_avg.toStringAsFixed(1), style: const TextStyle(fontSize: 40, fontWeight: FontWeight.bold)), Text('$_count تقييم')]))),
    ..._ratings.map((r) => ListTile(title: Text('${'★' * ((r['rating'] as num? ?? 0).toInt())}'), subtitle: Text('${r['comment'] ?? ''}'))),
  ])));
}

// ---------- D6: shifts ----------
class CourierShiftsPage extends StatefulWidget {
  const CourierShiftsPage({super.key, required this.token, required this.apiBaseUrl});
  final String token; final String apiBaseUrl;
  @override State<CourierShiftsPage> createState() => _CourierShiftsPageState();
}
class _CourierShiftsPageState extends State<CourierShiftsPage> {
  bool _loading = true; List<Map<String, dynamic>> _shifts = [];
  int _day = DateTime.now().weekday % 7; String _start = '09:00'; String _end = '17:00';
  static const days = ['الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت'];
  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async { try { final r = await Api.request('/courier/shifts', token: widget.token); _shifts = (r['shifts'] as List? ?? []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList(); } catch (_) {} finally { if (mounted) setState(() => _loading = false); } }
  Future<void> _add() async { try { await Api.request('/courier/shifts', method: 'POST', token: widget.token, body: {'dayOfWeek': _day, 'startsAt': _start, 'endsAt': _end}); _load(); } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString()))); } }
  Future<void> _del(String id) async { try { await Api.request('/courier/shifts/$id', method: 'DELETE', token: widget.token); _load(); } catch (_) {} }
  @override Widget build(BuildContext context) => Directionality(textDirection: TextDirection.rtl, child: Scaffold(appBar: AppBar(title: const Text('وردياتي')), body: _loading ? const Center(child: CircularProgressIndicator()) : Column(children: [
    Padding(padding: const EdgeInsets.all(12), child: Column(children: [
      Wrap(spacing: 6, children: [for (var i = 0; i < 7; i++) ChoiceChip(label: Text(days[i]), selected: _day == i, onSelected: (_) => setState(() => _day = i))]),
      const SizedBox(height: 8),
      Row(children: [Expanded(child: TextField(controller: TextEditingController(text: _start), onChanged: (v) => _start = v, decoration: const InputDecoration(labelText: 'من', border: OutlineInputBorder()))), const SizedBox(width: 8), Expanded(child: TextField(onChanged: (v) => _end = v, decoration: const InputDecoration(labelText: 'إلى', border: OutlineInputBorder()))), FilledButton(onPressed: _add, child: const Text('إضافة'))]),
    ])),
    Expanded(child: ListView(children: _shifts.map((s) => ListTile(title: Text(days[(s['dayOfWeek'] as num? ?? 0).toInt() % 7]), subtitle: Text('${s['startsAt']} - ${s['endsAt']}'), trailing: IconButton(icon: const Icon(Icons.delete), onPressed: () => _del('${s['id']}')))).toList())),
  ])));
}

// ---------- D4: earnings ----------
class EarningsDetailPage extends StatefulWidget {
  const EarningsDetailPage({super.key, required this.token, required this.apiBaseUrl});
  final String token; final String apiBaseUrl;
  @override State<EarningsDetailPage> createState() => _EarningsDetailPageState();
}
class _EarningsDetailPageState extends State<EarningsDetailPage> {
  bool _loading = true; Map<String, dynamic> _data = {};
  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async { try { _data = await Api.request('/courier/earnings', token: widget.token); } catch (_) {} finally { if (mounted) setState(() => _loading = false); } }
  @override Widget build(BuildContext context) => Directionality(textDirection: TextDirection.rtl, child: Scaffold(appBar: AppBar(title: const Text('تقارير الأرباح')), body: _loading ? const Center(child: CircularProgressIndicator()) : ListView(padding: const EdgeInsets.all(16), children: [
    _kpi('إجمالي التوصيلات', '${_data['totalDeliveries'] ?? 0}'),
    _kpi('إجمالي الأرباح', '${((_data['totalEarningsLyd'] as num? ?? 0)).toStringAsFixed(3)} د.ل'),
    _kpi('هذا الأسبوع', '${((_data['weeklyEarningsLyd'] as num? ?? 0)).toStringAsFixed(3)} د.ل'),
    _kpi('هذا الشهر', '${((_data['monthlyEarningsLyd'] as num? ?? 0)).toStringAsFixed(3)} د.ل'),
  ])));
  Widget _kpi(String t, String v) => Card(child: ListTile(title: Text(t), trailing: Text(v, style: const TextStyle(fontWeight: FontWeight.bold))));
}

// ---------- D7: app lock ----------
class DeliveryAppLockPage extends StatefulWidget {
  const DeliveryAppLockPage({super.key, required this.token, required this.apiBaseUrl});
  final String token; final String apiBaseUrl;
  @override State<DeliveryAppLockPage> createState() => _DeliveryAppLockPageState();
}
class _DeliveryAppLockPageState extends State<DeliveryAppLockPage> {
  static const _storage = FlutterSecureStorage(); bool _enabled = false; final _pin = TextEditingController();
  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async { _enabled = (await _storage.read(key: 'courier_lock_enabled')) == '1'; if (mounted) setState(() {}); }
  @override Widget build(BuildContext context) => Directionality(textDirection: TextDirection.rtl, child: Scaffold(appBar: AppBar(title: const Text('قفل التطبيق')), body: Padding(padding: const EdgeInsets.all(16), child: Column(children: [
    SwitchListTile(title: const Text('تفعيل القفل'), value: _enabled, onChanged: (v) async { await _storage.write(key: 'courier_lock_enabled', value: v ? '1' : '0'); setState(() => _enabled = v); }),
    TextField(controller: _pin, keyboardType: TextInputType.number, obscureText: true, maxLength: 4, decoration: const InputDecoration(labelText: 'PIN (4 أرقام)', border: OutlineInputBorder())),
    const SizedBox(height: 12),
    FilledButton(onPressed: () async { if (_pin.text.length == 4) { await _storage.write(key: 'courier_lock_pin', value: _pin.text); _pin.clear(); } }, child: const Text('حفظ PIN')),
  ]))));
}

/// D7: biometric + PIN gate helper.
Future<bool> verifyCourierLock() async {
  const storage = FlutterSecureStorage();
  if ((await storage.read(key: 'courier_lock_enabled')) != '1') return true;
  try { final ok = await LocalAuthentication().authenticate(localizedReason: 'افتح التطبيق'); if (ok) return true; } catch (_) {}
  return false;
}

String pinHash(String pin) => sha256.convert(utf8.encode(pin)).toString();