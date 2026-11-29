import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

/// Banner shown inside the app, loaded from /api/banners?placement=...
class LnmBanner extends StatefulWidget {
  const LnmBanner({super.key, required this.apiBaseUrl, required this.placement});
  final String apiBaseUrl;
  final String placement;

  @override
  State<LnmBanner> createState() => _LnmBannerState();
}

class _LnmBannerState extends State<LnmBanner> {
  List<Map<String, dynamic>> _items = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await http.get(Uri.parse('${widget.apiBaseUrl}/banners?placement=${widget.placement}')).timeout(const Duration(seconds: 10));
      if (r.statusCode != 200 || !mounted) return;
      final d = jsonDecode(r.body) as Map<String, dynamic>;
      setState(() => _items = (d['banners'] as List? ?? []).map((x) => Map<String, dynamic>.from(x as Map)).toList());
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty) return const SizedBox.shrink();
    final b = _items.first;
    final image = (b['image_url'] ?? '').toString();
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 10, 14, 4),
      height: 150,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), color: const Color(0xFF1C1A17)),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (image.isNotEmpty) Image.network(image, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(color: const Color(0xFF2A2020))),
          Container(decoration: const BoxDecoration(gradient: LinearGradient(colors: [Colors.black54, Colors.transparent], begin: Alignment.bottomCenter, end: Alignment.topCenter))),
          Positioned(
            bottom: 12,
            right: 14,
            left: 14,
            child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text((b['title_ar'] ?? '').toString(), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 17), textAlign: TextAlign.right),
              if ((b['subtitle_ar'] ?? '').toString().isNotEmpty)
                Text(b['subtitle_ar'].toString(), style: const TextStyle(color: Colors.white70, fontSize: 12), textAlign: TextAlign.right),
            ]),
          ),
        ],
      ),
    );
  }
}

/// Notification bell with unread badge and a simple inbox.
class LnmNotificationsButton extends StatefulWidget {
  const LnmNotificationsButton({super.key, required this.apiBaseUrl, this.token, this.tokenProvider, this.color});
  final String apiBaseUrl;
  final String? token;
  final String? Function()? tokenProvider;
  final Color? color;

  @override
  State<LnmNotificationsButton> createState() => _LnmNotificationsButtonState();
}

class _LnmNotificationsButtonState extends State<LnmNotificationsButton> {
  int _unread = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<Map<String, String>> _headers() async {
    final t = widget.tokenProvider?.call() ?? widget.token;
    return {
      'Accept': 'application/json',
      if (t != null && t.isNotEmpty) 'Authorization': 'Bearer $t',
    };
  }

  Future<void> _load() async {
    try {
      final r = await http.get(Uri.parse('${widget.apiBaseUrl}/notifications'), headers: await _headers()).timeout(const Duration(seconds: 10));
      if (r.statusCode != 200 || !mounted) return;
      final d = jsonDecode(r.body) as Map<String, dynamic>;
      setState(() => _unread = d['unread'] is int ? d['unread'] : 0);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        IconButton(
          color: widget.color,
          icon: const Icon(Icons.notifications_none),
          onPressed: () async {
            final t = widget.tokenProvider?.call() ?? widget.token;
            await Navigator.of(context).push(MaterialPageRoute(builder: (_) => LnmNotificationsPage(apiBaseUrl: widget.apiBaseUrl, token: t)));
            await _load();
          },
        ),
        if (_unread > 0)
          Positioned(
            right: 6,
            top: 6,
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle),
              child: Text('$_unread', style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold)),
            ),
          ),
      ],
    );
  }
}

class LnmNotificationsPage extends StatefulWidget {
  const LnmNotificationsPage({super.key, required this.apiBaseUrl, this.token});
  final String apiBaseUrl;
  final String? token;

  @override
  State<LnmNotificationsPage> createState() => _LnmNotificationsPageState();
}

class _LnmNotificationsPageState extends State<LnmNotificationsPage> {
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;

  Future<Map<String, String>> _headers() async => {
        'Accept': 'application/json',
        if (widget.token != null && widget.token!.isNotEmpty) 'Authorization': 'Bearer ${widget.token}',
      };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final r = await http.get(Uri.parse('${widget.apiBaseUrl}/notifications'), headers: await _headers()).timeout(const Duration(seconds: 12));
      if (r.statusCode == 200 && mounted) {
        final d = jsonDecode(r.body) as Map<String, dynamic>;
        setState(() => _items = (d['notifications'] as List? ?? []).map((x) => Map<String, dynamic>.from(x as Map)).toList());
      }
    } catch (_) {}
    finally { if (mounted) setState(() => _loading = false); }
  }

  Future<void> _markRead(String id) async {
    try {
      await http.post(Uri.parse('${widget.apiBaseUrl}/notifications/$id/read'), headers: await _headers()).timeout(const Duration(seconds: 10));
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('التنبيهات')),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    if (_items.isEmpty) const Padding(padding: EdgeInsets.all(40), child: Center(child: Text('لا توجد تنبيهات حالياً.'))),
                    ..._items.map((n) => Card(
                          child: ListTile(
                            leading: const Icon(Icons.campaign_outlined, color: Color(0xFFC21868)),
                            title: Text((n['title_ar'] ?? '').toString(), style: TextStyle(fontWeight: n['is_read'] == true ? FontWeight.normal : FontWeight.bold)),
                            subtitle: Text((n['body_ar'] ?? '').toString()),
                            trailing: n['is_read'] == true ? const Icon(Icons.check, size: 16, color: Colors.green) : null,
                            onTap: () {
                              if (n['is_read'] != true) { _markRead((n['id'] ?? '').toString()); }
                            },
                          ),
                        )),
                  ],
                ),
              ),
      ),
    );
  }
}
