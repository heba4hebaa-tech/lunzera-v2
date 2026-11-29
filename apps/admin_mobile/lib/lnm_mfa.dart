import 'package:flutter/material.dart';

/// Two-step verification challenge screen shown after password login.
class MfaChallengePage extends StatefulWidget {
  const MfaChallengePage({
    super.key,
    required this.challengeId,
    required this.verify,
    required this.onAuthenticated,
  });

  final String challengeId;

  /// Calls POST /auth/mfa/verify with {challengeId, code}.
  final Future<Map<String, dynamic>> Function(String challengeId, String code) verify;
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

  Future<void> submit() async {
    final value = code.text.trim();
    if (value.length != 6) {
      setState(() => error = 'الرمز مكوّن من 6 أرقام.');
      return;
    }
    setState(() { busy = true; error = null; });
    try {
      final data = await widget.verify(widget.challengeId, value);
      await widget.onAuthenticated(data);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
    if (mounted) setState(() { busy = false; });
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(title: const Text('رمز التحقق')),
      body: Center(child: SingleChildScrollView(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.shield_outlined, size: 64), const SizedBox(height: 12),
        const Text('تحقق بخطوتين', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)), const SizedBox(height: 8),
        const Text('أرسلنا رمزاً من 6 أرقام إلى إشعاراتك. أدخله للمتابعة.', textAlign: TextAlign.center), const SizedBox(height: 22),
        TextField(
          controller: code, keyboardType: TextInputType.number, maxLength: 6, textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 24, letterSpacing: 8),
          decoration: const InputDecoration(labelText: 'رمز التحقق', border: OutlineInputBorder(), counterText: ''),
          onSubmitted: (_) => submit(),
        ),
        if (error != null) Padding(padding: const EdgeInsets.only(top: 14), child: Text(error!, style: const TextStyle(color: Colors.red))),
        const SizedBox(height: 20),
        FilledButton(onPressed: busy ? null : submit, child: Padding(padding: const EdgeInsets.all(12), child: Text(busy ? 'جارٍ التحقق...' : 'تأكيد'))),
      ]))),
    ),
  );
}
