import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

/// Two-step verification challenge screen shown after password login.
class MfaChallengePage extends StatefulWidget {
  const MfaChallengePage({
    super.key,
    required this.apiBaseUrl,
    required this.challengeId,
    required this.onAuthenticated,
  });

  final String apiBaseUrl;
  final String challengeId;
  final Future<void> Function(Map<String, dynamic> auth) onAuthenticated;

  @override
  State<MfaChallengePage> createState() => _MfaChallengePageState();
}

class _MfaChallengePageState extends State<MfaChallengePage> {
  final code = TextEditingController();
  bool busy = false;
  String? error;

  @override
  void dispose() {
    code.dispose();
    super.dispose();
  }

  Future<void> verify() async {
    final value = code.text.trim();
    if (value.length != 6) {
      setState(() => error = 'الرمز مكوّن من 6 أرقام.');
      return;
    }
    setState(() { busy = true; error = null; });
    try {
      final response = await http.post(
        Uri.parse('${widget.apiBaseUrl}/auth/mfa/verify'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'challengeId': widget.challengeId, 'code': value}),
      ).timeout(const Duration(seconds: 15));
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode < 200 || response.statusCode >= 300 || data['token'] == null) {
        throw Exception((data['message'] ?? 'رمز التحقق غير صحيح.').toString());
      }
      await widget.onAuthenticated(data);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = e.toString().replaceFirst('Exception: ', ''));
    }
    if (mounted) setState(() { busy = false; });
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(title: const Text('رمز التحقق')),
      body: ListView(padding: const EdgeInsets.all(22), children: [
        const Icon(Icons.shield_outlined, size: 70, color: Color(0xFFC21868)),
        const SizedBox(height: 12),
        const Text('تحقق بخطوتين', textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        const Text('أرسلنا رمزاً من 6 أرقام إلى تطبيقك أو إشعاراتك. أدخله للمتابعة.', textAlign: TextAlign.center, style: TextStyle(color: Colors.black54)),
        const SizedBox(height: 22),
        TextField(
          controller: code,
          keyboardType: TextInputType.number,
          maxLength: 6,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 24, letterSpacing: 8),
          decoration: const InputDecoration(labelText: 'رمز التحقق', border: OutlineInputBorder(), counterText: ''),
          onSubmitted: (_) => verify(),
        ),
        if (error != null) Padding(padding: const EdgeInsets.only(top: 14), child: Text(error!, style: const TextStyle(color: Colors.red))),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: busy ? null : verify,
          child: Padding(padding: const EdgeInsets.all(12), child: Text(busy ? 'جارٍ التحقق...' : 'تأكيد')),
        ),
      ]),
    ),
  );
}
