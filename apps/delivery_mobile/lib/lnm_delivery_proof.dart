import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

class CompleteDeliveryButton extends StatefulWidget {
  const CompleteDeliveryButton({super.key, required this.apiBaseUrl, required this.job, required this.token, required this.onChanged, required this.onMessage});
  final String apiBaseUrl;
  final Map<String, dynamic> job;
  final String token;
  final VoidCallback onChanged;
  final void Function(String) onMessage;

  @override
  State<CompleteDeliveryButton> createState() => _CompleteDeliveryButtonState();
}

class _CompleteDeliveryButtonState extends State<CompleteDeliveryButton> {
  final controller = TextEditingController();
  bool busy = false;

  Future<void> complete() async {
    if (controller.text.trim().length != 6) { widget.onMessage('أدخل رمز التسليم المكوّن من 6 أرقام.'); return; }
    setState(() => busy = true);
    try {
      final r = await http.post(
        Uri.parse('${widget.apiBaseUrl}/delivery/jobs/${widget.job['id'] ?? widget.job['assignmentId']}/complete'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer ${widget.token}'},
        body: jsonEncode({'otp': controller.text.trim()}),
      ).timeout(const Duration(seconds: 15));
      final d = jsonDecode(r.body) as Map<String, dynamic>;
      if (r.statusCode < 200 || r.statusCode >= 300) throw Exception(d['message'] ?? 'تعذر إتمام التسليم.');
      widget.onMessage('تم تأكيد التسليم بنجاح.');
      widget.onChanged();
    } catch (e) {
      widget.onMessage(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    TextField(controller: controller, keyboardType: TextInputType.number, maxLength: 6, decoration: const InputDecoration(labelText: 'رمز التسليم من العميل', border: OutlineInputBorder())),
    const SizedBox(height: 8),
    FilledButton.icon(onPressed: busy ? null : complete, icon: const Icon(Icons.check_circle_outline), label: Text(busy ? 'جارٍ التأكيد...' : 'إتمام التسليم')),
  ]);
}
