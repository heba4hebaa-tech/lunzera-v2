import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

/// Customer <-> assigned courier chat for one active order.
class LnmOrderChatPage extends StatefulWidget {
  const LnmOrderChatPage({super.key, required this.apiBaseUrl, required this.token, required this.orderId});
  final String apiBaseUrl;
  final String? token;
  final String orderId;

  @override
  State<LnmOrderChatPage> createState() => _LnmOrderChatPageState();
}

class _LnmOrderChatPageState extends State<LnmOrderChatPage> {
  final TextEditingController _text = TextEditingController();
  List<Map<String, dynamic>> _messages = [];
  Map<String, dynamic> _info = {};
  bool _loading = true;
  String? _error;
  Timer? _timer;

  Map<String, String> get _headers => {
        'Authorization': 'Bearer ${widget.token ?? ''}',
        'Content-Type': 'application/json',
      };

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 8), (_) => _load(quiet: true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    _text.dispose();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    try {
      final r = await http.get(Uri.parse('${widget.apiBaseUrl}/orders/${widget.orderId}/chat'), headers: _headers).timeout(const Duration(seconds: 12));
      final d = jsonDecode(r.body) as Map<String, dynamic>;
      if (r.statusCode >= 400) throw Exception(d['message'] ?? 'تعذر تحميل المحادثة.');
      if (!mounted) return;
      setState(() {
        _info = d;
        _messages = (d['messages'] as List? ?? []).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (mounted && !quiet) setState(() { _loading = false; _error = e.toString().replaceFirst('Exception: ', ''); });
    }
  }

  Future<void> _send() async {
    final value = _text.text.trim();
    if (value.isEmpty) return;
    _text.clear();
    try {
      final r = await http.post(
        Uri.parse('${widget.apiBaseUrl}/orders/${widget.orderId}/chat'),
        headers: _headers,
        body: jsonEncode({'text': value}),
      ).timeout(const Duration(seconds: 12));
      final d = jsonDecode(r.body) as Map<String, dynamic>;
      if (r.statusCode >= 400) throw Exception(d['message'] ?? 'تعذر إرسال الرسالة.');
      await _load(quiet: true);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _call(String? phone) async {
    if (phone == null || phone.isEmpty) return;
    final uri = Uri.parse('tel:${phone.replaceAll(RegExp(r'[^0-9+]'), '')}');
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final otherPhone = _info['courierPhone']?.toString();
    final otherName = _info['courierName']?.toString() ?? _info['customerName']?.toString() ?? 'الطرف الآخر';
    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('محادثة الطلب #${_info['orderNumber'] ?? ''}', style: const TextStyle(fontSize: 16)),
          Text(otherName, style: TextStyle(fontSize: 11, color: c.onPrimary.withOpacity(.8))),
        ]),
        actions: [IconButton(tooltip: 'اتصال', onPressed: () => _call(otherPhone), icon: const Icon(Icons.phone))],
      ),
      body: Column(children: [
        if (_error != null) Padding(padding: const EdgeInsets.all(8), child: Text(_error!, style: TextStyle(color: c.error, fontSize: 12))),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _messages.isEmpty
                  ? Center(child: Text('لا توجد رسائل بعد — أرسل أول رسالة.', style: TextStyle(color: c.onSurface.withOpacity(.6))))
                  : ListView.builder(
                      padding: const EdgeInsets.all(14),
                      itemCount: _messages.length,
                      itemBuilder: (context, i) {
                        final m = _messages[i];
                        final mine = m['mine'] == true;
                        return Align(
                          alignment: mine ? Alignment.centerLeft : Alignment.centerRight,
                          child: Container(
                            margin: const EdgeInsets.symmetric(vertical: 4),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                            constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * .75),
                            decoration: BoxDecoration(
                              color: mine ? c.primary.withOpacity(.85) : c.surfaceContainerHighest.withOpacity(.6),
                              borderRadius: BorderRadius.only(
                                topRight: Radius.circular(mine ? 14 : 4),
                                topLeft: Radius.circular(mine ? 4 : 14),
                                bottomRight: const Radius.circular(14),
                                bottomLeft: const Radius.circular(14),
                              ),
                            ),
                            child: Text(m['text'].toString(), style: TextStyle(color: mine ? c.onPrimary : c.onSurface)),
                          ),
                        );
                      },
                    ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(children: [
              Expanded(child: TextField(controller: _text, textInputAction: TextInputAction.send, onSubmitted: (_) => _send(), decoration: const InputDecoration(hintText: 'اكتب رسالة...', border: OutlineInputBorder()))),
              const SizedBox(width: 8),
              FilledButton(onPressed: _send, child: const Icon(Icons.send)),
            ]),
          ),
        ),
      ]),
    );
  }
}
