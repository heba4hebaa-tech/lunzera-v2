import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'main.dart';

/// V0.94 admin additions (A2–A9) as standalone screens reachable from a hub.
class V094HubPage extends StatelessWidget {
  const V094HubPage({super.key, required this.api, required this.token, this.onUnauthorized});
  final AdminApi api;
  final String token;
  final VoidCallback? onUnauthorized;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget tile(IconData icon, String title, String sub, VoidCallback onTap) => ListTile(
          leading: CircleAvatar(backgroundColor: scheme.primary.withValues(alpha: .12), child: Icon(icon, color: scheme.primary)),
          title: Text(title), subtitle: Text(sub, style: const TextStyle(fontSize: 12)),
          trailing: const Icon(Icons.chevron_left), onTap: onTap,
        );
    void go(Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('المزيد — V0.94')),
        body: ListView(children: [
          tile(Icons.local_offer_outlined, 'العروض والكوبونات', 'A2 · إدارة الكوبونات والعروض', () => go(OffersCouponsPage(api: api, token: token))),
          tile(Icons.qr_code_scanner, 'مسح الباركود', 'A3 · جرد سريع بالـSKU', () => go(BarcodeInventoryPage(api: api, token: token))),
          tile(Icons.notifications_outlined, 'الإشعارات', 'A1 · إشعارات الإدارة', () => go(AdminNotificationsPage(api: api, token: token))),
          tile(Icons.bar_chart_outlined, 'التقارير', 'A5 · تحليلات وتصدير', () => go(SalesReportPage(api: api, token: token))),
          tile(Icons.history, 'سجل التدقيق', 'A6 · audit logs', () => go(AuditBackupsPage(api: api, token: token))),
          tile(Icons.shield_outlined, 'الأدوار والصلاحيات', 'A7 · roles', () => go(RolesPage(api: api, token: token))),
          tile(Icons.lock_outline, 'قفل التطبيق', 'A8 · بصمة/PIN', () => go(AppLockSettingsPage(api: api, token: token))),
          tile(Icons.checklist, 'تحديث جماعي للطلبات', 'A9 · bulk status', () => go(BulkStatusPage(api: api, token: token))),
          tile(Icons.forum_outlined, 'صندوق التواصل الموحد', 'A4 · واتساب/ميسنجر/انستغرام', () => go(UnifiedInboxPage(api: api, token: token))),
        ]),
      ),
    );
  }
}

// ---------- A2: offers & coupons ----------
class OffersCouponsPage extends StatefulWidget {
  const OffersCouponsPage({super.key, required this.api, required this.token});
  final AdminApi api; final String token;
  @override State<OffersCouponsPage> createState() => _OffersCouponsPageState();
}
class _OffersCouponsPageState extends State<OffersCouponsPage> {
  bool _loading = true; String? _error; List<Map<String, dynamic>> _coupons = [];
  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try { final r = await widget.api.get('/admin/coupons', widget.token); setState(() { _coupons = (r['coupons'] as List? ?? []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList(); }); }
    catch (e) { setState(() { _error = e.toString(); }); }
    finally { if (mounted) setState(() => _loading = false); }
  }
  @override Widget build(BuildContext context) {
    return Directionality(textDirection: TextDirection.rtl, child: Scaffold(
      appBar: AppBar(title: const Text('العروض والكوبونات')),
      body: _loading ? const Center(child: CircularProgressIndicator()) : _error != null ? Center(child: Text(_error!)) : _coupons.isEmpty ? const Center(child: Text('لا كوبونات.')) : ListView.builder(itemCount: _coupons.length, itemBuilder: (_, i) {
        final c = _coupons[i]; final active = c['isActive'] == true || c['is_active'] == true;
        return ListTile(title: Text((c['code'] ?? '').toString()), subtitle: Text('${c['discountType'] ?? c['discount_type'] ?? ''} · ${c['discountValue'] ?? c['discount_value'] ?? ''}'), trailing: active ? const Icon(Icons.check_circle, color: Colors.green) : const Icon(Icons.cancel, color: Colors.grey));
      }),
    ));
  }
}

// ---------- A3: barcode / SKU inventory ----------
class BarcodeInventoryPage extends StatefulWidget {
  const BarcodeInventoryPage({super.key, required this.api, required this.token});
  final AdminApi api; final String token;
  @override State<BarcodeInventoryPage> createState() => _BarcodeInventoryPageState();
}
class _BarcodeInventoryPageState extends State<BarcodeInventoryPage> {
  final _sku = TextEditingController(); bool _loading = false; List<Map<String, dynamic>> _items = []; String? _error;
  Future<void> _search() async {
    final q = _sku.text.trim(); if (q.isEmpty) return; setState(() { _loading = true; _error = null; });
    try { final r = await widget.api.get('/admin/inventory', widget.token); final all = (r['items'] as List? ?? []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
      setState(() => _items = all.where((e) => '${e['sku'] ?? ''}'.toLowerCase().contains(q.toLowerCase()) || '${e['productName'] ?? ''}'.contains(q)).toList()); }
    catch (e) { setState(() => _error = e.toString()); } finally { if (mounted) setState(() => _loading = false); }
  }
  @override Widget build(BuildContext context) => Directionality(textDirection: TextDirection.rtl, child: Scaffold(appBar: AppBar(title: const Text('مسح باركود')), body: Padding(padding: const EdgeInsets.all(16), child: Column(children: [
    Row(children: [Expanded(child: TextField(controller: _sku, decoration: const InputDecoration(labelText: 'SKU / اسم', border: OutlineInputBorder()))), const SizedBox(width: 8), FilledButton(onPressed: _search, child: const Text('بحث'))]),
    const SizedBox(height: 12), Expanded(child: _loading ? const Center(child: CircularProgressIndicator()) : _error != null ? Text(_error!) : ListView(children: _items.map((e) => ListTile(title: Text('${e['productName']}'), subtitle: Text('SKU: ${e['sku'] ?? '-'} · مخزون: ${e['stock']}'))).toList())),
  ]))));
}

// ---------- A1: admin notifications ----------
class AdminNotificationsPage extends StatefulWidget {
  const AdminNotificationsPage({super.key, required this.api, required this.token});
  final AdminApi api; final String token;
  @override State<AdminNotificationsPage> createState() => _AdminNotificationsPageState();
}
class _AdminNotificationsPageState extends State<AdminNotificationsPage> {
  bool _loading = true; List<Map<String, dynamic>> _items = [];
  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    try { final r = await widget.api.get('/admin/notifications', widget.token); setState(() { _items = (r['notifications'] as List? ?? []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList(); }); }
    catch (_) {} finally { if (mounted) setState(() => _loading = false); }
  }
  @override Widget build(BuildContext context) => Directionality(textDirection: TextDirection.rtl, child: Scaffold(appBar: AppBar(title: const Text('الإشعارات')), body: _loading ? const Center(child: CircularProgressIndicator()) : _items.isEmpty ? const Center(child: Text('لا إشعارات.')) : ListView(children: _items.map((n) => ListTile(title: Text('${n['titleAr'] ?? n['title_ar'] ?? ''}'), subtitle: Text('${n['bodyAr'] ?? n['body_ar'] ?? ''}'))).toList())));
}

// ---------- A5: sales report ----------
class SalesReportPage extends StatefulWidget {
  const SalesReportPage({super.key, required this.api, required this.token});
  final AdminApi api; final String token;
  @override State<SalesReportPage> createState() => _SalesReportPageState();
}
class _SalesReportPageState extends State<SalesReportPage> {
  bool _loading = true; Map<String, dynamic> _data = {};
  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async { try { _data = await widget.api.get('/admin/analytics/overview?days=30', widget.token); } catch (_) {} finally { if (mounted) setState(() => _loading = false); } }
  @override Widget build(BuildContext context) => Directionality(textDirection: TextDirection.rtl, child: Scaffold(appBar: AppBar(title: const Text('تقارير المبيعات')), body: _loading ? const Center(child: CircularProgressIndicator()) : ListView(padding: const EdgeInsets.all(16), children: [
    Text('ملخص آخر 30 يوماً', style: Theme.of(context).textTheme.titleMedium),
    const SizedBox(height: 12),
    ...(_data.entries.where((e) => e.value is num || e.value is String).take(20).map((e) => ListTile(dense: true, title: Text(e.key), trailing: Text('${e.value}')))),
  ])));
}

// ---------- A6: audit + backups ----------
class AuditBackupsPage extends StatefulWidget {
  const AuditBackupsPage({super.key, required this.api, required this.token});
  final AdminApi api; final String token;
  @override State<AuditBackupsPage> createState() => _AuditBackupsPageState();
}
class _AuditBackupsPageState extends State<AuditBackupsPage> {
  bool _loading = true; List<Map<String, dynamic>> _logs = []; List<Map<String, dynamic>> _backups = [];
  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    try { final a = await widget.api.get('/admin/audit-logs', widget.token); _logs = (a['logs'] as List? ?? a['auditLogs'] as List? ?? []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList(); } catch (_) {}
    try { final b = await widget.api.get('/admin/backups', widget.token); _backups = (b['backups'] as List? ?? []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList(); } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }
  @override Widget build(BuildContext context) => Directionality(textDirection: TextDirection.rtl, child: Scaffold(appBar: AppBar(title: const Text('تدقيق + نسخ احتياطي'), actions: [IconButton(icon: const Icon(Icons.backup), onPressed: () async { try { await widget.api.post('/admin/backups/run', widget.token, {}); _load(); } catch (_) {} })]), body: _loading ? const Center(child: CircularProgressIndicator()) : ListView(children: [const ListTile(title: Text('سجل التدقيق', style: TextStyle(fontWeight: FontWeight.bold))), ..._logs.take(30).map((l) => ListTile(dense: true, title: Text('${l['action'] ?? ''}'), subtitle: Text('${l['entityType'] ?? l['entity_type'] ?? ''}'))), const Divider(), const ListTile(title: Text('النسخ الاحتياطية', style: TextStyle(fontWeight: FontWeight.bold))), ..._backups.take(30).map((b) => ListTile(dense: true, title: Text('${b['status'] ?? ''}'), subtitle: Text('${b['createdAt'] ?? b['created_at'] ?? ''}')))])));
}

// ---------- A7: roles ----------
class RolesPage extends StatefulWidget {
  const RolesPage({super.key, required this.api, required this.token});
  final AdminApi api; final String token;
  @override State<RolesPage> createState() => _RolesPageState();
}
class _RolesPageState extends State<RolesPage> {
  bool _loading = true; List<Map<String, dynamic>> _roles = [];
  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async { try { final r = await widget.api.get('/admin/roles', widget.token); _roles = (r['roles'] as List? ?? []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList(); } catch (_) {} finally { if (mounted) setState(() => _loading = false); } }
  @override Widget build(BuildContext context) => Directionality(textDirection: TextDirection.rtl, child: Scaffold(appBar: AppBar(title: const Text('الأدوار والصلاحيات')), body: _loading ? const Center(child: CircularProgressIndicator()) : ListView(children: _roles.map((r) => ListTile(title: Text('${r['name'] ?? r['key'] ?? ''}'))).toList())));
}

// ---------- A8: app lock ----------
class AppLockSettingsPage extends StatefulWidget {
  const AppLockSettingsPage({super.key, required this.api, required this.token});
  final AdminApi api; final String token;
  @override State<AppLockSettingsPage> createState() => _AppLockSettingsPageState();
}
class _AppLockSettingsPageState extends State<AppLockSettingsPage> {
  static const _storage = FlutterSecureStorage(); bool _enabled = false; final _pin = TextEditingController();
  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async { _enabled = (await _storage.read(key: 'admin_lock_enabled')) == '1'; if (mounted) setState(() {}); }
  @override Widget build(BuildContext context) => Directionality(textDirection: TextDirection.rtl, child: Scaffold(appBar: AppBar(title: const Text('قفل التطبيق')), body: Padding(padding: const EdgeInsets.all(16), child: Column(children: [
    SwitchListTile(title: const Text('تفعيل القفل (PIN/بصمة)'), value: _enabled, onChanged: (v) async { await _storage.write(key: 'admin_lock_enabled', value: v ? '1' : '0'); setState(() => _enabled = v); }),
    TextField(controller: _pin, keyboardType: TextInputType.number, obscureText: true, maxLength: 4, decoration: const InputDecoration(labelText: 'PIN جديد (4 أرقام)', border: OutlineInputBorder())),
    const SizedBox(height: 12),
    FilledButton(onPressed: () async { if (_pin.text.length == 4) { await _storage.write(key: 'admin_lock_pin', value: _pin.text); _pin.clear(); if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم حفظ PIN'))); } }, child: const Text('حفظ PIN')),
  ]))));
}

// ---------- A9: bulk order status ----------
class BulkStatusPage extends StatefulWidget {
  const BulkStatusPage({super.key, required this.api, required this.token});
  final AdminApi api; final String token;
  @override State<BulkStatusPage> createState() => _BulkStatusPageState();
}
class _BulkStatusPageState extends State<BulkStatusPage> {
  bool _loading = true; List<Map<String, dynamic>> _orders = []; final Set<String> _selected = {}; String _status = 'confirmed';
  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async { try { final r = await widget.api.get('/admin/orders', widget.token); _orders = (r['orders'] as List? ?? []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList(); } catch (_) {} finally { if (mounted) setState(() => _loading = false); } }
  Future<void> _apply() async {
    if (_selected.isEmpty) return;
    try { await widget.api.post('/admin/orders/bulk-status', widget.token, {'ids': _selected.toList(), 'status': _status}); _selected.clear(); _load(); } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString()))); }
  }
  @override Widget build(BuildContext context) => Directionality(textDirection: TextDirection.rtl, child: Scaffold(appBar: AppBar(title: const Text('تحديث جماعي')), body: _loading ? const Center(child: CircularProgressIndicator()) : Column(children: [
    Padding(padding: const EdgeInsets.all(8), child: Row(children: [Expanded(child: DropdownButton<String>(value: _status, isExpanded: true, items: const ['confirmed', 'preparing', 'ready_for_delivery', 'out_for_delivery', 'delivered', 'cancelled'].map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(), onChanged: (v) => setState(() => _status = v ?? _status))), FilledButton(onPressed: _selected.isEmpty ? null : _apply, child: const Text('تطبيق'))])),
    Expanded(child: ListView(children: _orders.map((o) { final id = '${o['id']}'; return CheckboxListTile(title: Text('#${o['orderNumber'] ?? o['order_number']}'), subtitle: Text('${o['status'] ?? ''}'), value: _selected.contains(id), onChanged: (v) => setState(() { if (v == true) { _selected.add(id); } else { _selected.remove(id); } })); }).toList())),
  ])));
}

// ---------- A4: unified inbox ----------
class UnifiedInboxPage extends StatefulWidget {
  const UnifiedInboxPage({super.key, required this.api, required this.token});
  final AdminApi api; final String token;
  @override State<UnifiedInboxPage> createState() => _UnifiedInboxPageState();
}
class _UnifiedInboxPageState extends State<UnifiedInboxPage> {
  String _channel = 'whatsapp'; bool _loading = false; List<Map<String, dynamic>> _convs = [];
  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    setState(() => _loading = true);
    final path = _channel == 'whatsapp' ? '/admin/whatsapp/conversations' : _channel == 'meta' ? '/admin/meta/conversations' : '/admin/instagram/conversations';
    try { final r = await widget.api.get(path, widget.token); _convs = (r['conversations'] as List? ?? []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList(); } catch (_) {} finally { if (mounted) setState(() => _loading = false); }
  }
  @override Widget build(BuildContext context) => Directionality(textDirection: TextDirection.rtl, child: Scaffold(appBar: AppBar(title: const Text('صندوق التواصل الموحد')), body: Column(children: [
    SegmentedButton<String>(segments: const [ButtonSegment(value: 'whatsapp', label: Text('WhatsApp')), ButtonSegment(value: 'meta', label: Text('Messenger')), ButtonSegment(value: 'instagram', label: Text('Instagram'))], selected: {_channel}, onSelectionChanged: (s) { setState(() => _channel = s.first); _load(); }),
    Expanded(child: _loading ? const Center(child: CircularProgressIndicator()) : ListView(children: _convs.map((c) => ListTile(title: Text('${c['participantPsid'] ?? c['participant_psid'] ?? c['name'] ?? 'محادثة'}'), subtitle: Text('${c['lastMessageText'] ?? c['last_message_text'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis))).toList())),
  ])));
}

/// Small helper for PIN lock screen (A8).
Future<bool> verifyPin(FlutterSecureStorage storage, String input) async {
  final saved = await storage.read(key: 'admin_lock_pin');
  return saved == null || saved == input;
}

String jsonPretty(Object? v) { try { return const JsonEncoder.withIndent('  ').convert(v); } catch (_) { return '$v'; } }
