import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

class SupportChatPage extends StatefulWidget {
  const SupportChatPage({super.key, required this.apiBaseUrl, required this.token});
  final String apiBaseUrl;
  final String token;

  @override
  State<SupportChatPage> createState() => _SupportChatPageState();
}

class _SupportChatPageState extends State<SupportChatPage> {
  final controller = TextEditingController();
  List<Map<String, dynamic>> _messages = [];
  List<String> _canned = [];
  String? _threadId;
  Timer? _timer;

  Map<String, String> get _h => {'Content-Type': 'application/json', 'Authorization': 'Bearer ${widget.token}'};

  @override
  void initState() {
    super.initState();
    _start();
    _timer = Timer.periodic(const Duration(seconds: 10), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    controller.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    try {
      final t = await http.post(Uri.parse('${widget.apiBaseUrl}/support/threads'), headers: _h).timeout(const Duration(seconds: 12));
      _threadId = jsonDecode(t.body)['threadId']?.toString();
      await _load();
    } catch (_) {}
    try {
      final c = await http.get(Uri.parse('${widget.apiBaseUrl}/support/canned'), headers: _h).timeout(const Duration(seconds: 12));
      if (c.statusCode == 200 && mounted) {
        setState(() => _canned = (jsonDecode(c.body)['items'] as List? ?? []).map((x) => x.toString()).toList());
      }
    } catch (_) {}
  }

  Future<void> _load() async {
    try {
      final r = await http.get(Uri.parse('${widget.apiBaseUrl}/support/messages'), headers: _h).timeout(const Duration(seconds: 12));
      if (r.statusCode == 200 && mounted) {
        setState(() => _messages = (jsonDecode(r.body)['messages'] as List? ?? []).map((x) => Map<String, dynamic>.from(x)).toList());
      }
    } catch (_) {}
  }

  Future<void> _send() async {
    final text = controller.text.trim();
    if (text.isEmpty) return;
    try {
      await http.post(Uri.parse('${widget.apiBaseUrl}/support/messages'), headers: _h, body: jsonEncode({'body': text})).timeout(const Duration(seconds: 12));
      controller.clear();
      await _load();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('الدعم والمساعدة')),
        body: Column(children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(14),
              children: _messages.map((m) => Align(
                alignment: m['is_staff'] == true ? Alignment.centerLeft : Alignment.centerRight,
                child: Container(
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: m['is_staff'] == true ? const Color(0xFFE8F5E9) : const Color(0xFFFCE7F3),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text((m['body'] ?? '').toString()),
                ),
              )).toList(),
            ),
          ),
          if (_canned.isNotEmpty)
            SizedBox(
              height: 42,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                children: _canned.map((c) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: ActionChip(
                    label: Text(c, style: const TextStyle(fontSize: 12)),
                    onPressed: () => controller.text = c,
                  ),
                )).toList(),
              ),
            ),
          Row(children: [
            Expanded(child: TextField(controller: controller, decoration: const InputDecoration(labelText: 'اكتب رسالتك', border: OutlineInputBorder()))),
            IconButton(onPressed: _send, icon: const Icon(Icons.send, color: Color(0xFFC21868))),
          ]),
          const SizedBox(height: 6),
        ]),
      ),
    );
  }
}
