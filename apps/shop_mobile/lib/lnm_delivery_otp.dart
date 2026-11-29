import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

class DeliveryOtpCard extends StatefulWidget {
  const DeliveryOtpCard({super.key, required this.apiBaseUrl, required this.orderId, this.token});
  final String apiBaseUrl;
  final String orderId;
  final String? token;

  @override
  State<DeliveryOtpCard> createState() => _DeliveryOtpCardState();
}

class _DeliveryOtpCardState extends State<DeliveryOtpCard> {
  String? _otp;
  @override
  void initState() {
    super.initState();
    if (widget.token != null && widget.token!.isNotEmpty) {
      http.get(Uri.parse('${widget.apiBaseUrl}/orders/${widget.orderId}/delivery-otp'), headers: {'Authorization': 'Bearer ${widget.token}'})
        .timeout(const Duration(seconds: 10))
        .then((r) { if (r.statusCode == 200 && mounted) setState(() => _otp = jsonDecode(r.body)['otp']?.toString()); })
        .catchError((_) {});
    }
  }
  @override
  Widget build(BuildContext context) {
    final otp = _otp;
    if (otp == null || otp.isEmpty) return const SizedBox.shrink();
    return Card(color: const Color(0xFFFFF4D6), child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('رمز تسليم الطلب', style: TextStyle(fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      Text(otp, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900, letterSpacing: 10, color: Color(0xFF8A5A00))),
      const SizedBox(height: 4),
      const Text('أعطي هذا الرمز للمندوب عند استلام الطلب.', style: TextStyle(color: Colors.black54, fontSize: 12)),
    ])));
  }
}
