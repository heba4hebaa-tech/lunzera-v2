import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

/// Two-step password recovery: request a code (delivered by push / in-app
/// inbox), then confirm it with the new password.
Future<void> showForgotPasswordDialog(BuildContext context, String apiBaseUrl) async {
  await showDialog<void>(
    context: context,
    builder: (_) => _ForgotPasswordDialog(apiBaseUrl: apiBaseUrl),
  );
}

class _ForgotPasswordDialog extends StatefulWidget {
  const _ForgotPasswordDialog({required this.apiBaseUrl});
  final String apiBaseUrl;

  @override
  State<_ForgotPasswordDialog> createState() => _ForgotPasswordDialogState();
}

class _ForgotPasswordDialogState extends State<_ForgotPasswordDialog> {
  final identifier = TextEditingController();
  final code = TextEditingController();
  final newPassword = TextEditingController();
  bool sent = false, busy = false;
  String? error, info;

  @override
  void dispose() {
    identifier.dispose();
    code.dispose();
    newPassword.dispose();
    super.dispose();
  }

  Future<void> _post(String path, Map<String, dynamic> body) async {
    setState(() { busy = true; error = null; info = null; });
    try {
      final r = await http.post(
        Uri.parse('${widget.apiBaseUrl}$path'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(body),
      ).timeout(const Duration(seconds: 20));
      final data = jsonDecode(r.body) as Map<String, dynamic>;
      if (r.statusCode < 200 || r.statusCode >= 300) throw Exception((data['message'] ?? 'تعذر تنفيذ الطلب').toString());
      setState(() => info = (data['message'] ?? '').toString());
      if (data['success'] == true && path.contains('forgot')) setState(() => sent = true);
      if (data['success'] == true && path.contains('reset')) {
        if (mounted) Navigator.pop(context);
        return;
      }
    } catch (e) {
      setState(() => error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _request() async {
    if (identifier.text.trim().isEmpty) return;
    await _post('/auth/forgot-password', {'identifier': identifier.text.trim()});
  }

  Future<void> _confirm() async {
    if (code.text.trim().length != 6 || newPassword.text.length < 10) {
      setState(() => error = 'أدخلي الرمز المكوّن من 6 أرقام وكلمة مرور جديدة (10 أحرف على الأقل).');
      return;
    }
    await _post('/auth/reset-password', {
      'identifier': identifier.text.trim(),
      'code': code.text.trim(),
      'newPassword': newPassword.text,
    });
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: const Text('استعادة كلمة المرور'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: identifier,
                enabled: !sent,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'البريد الإلكتروني أو رقم الهاتف', border: OutlineInputBorder()),
              ),
              if (sent) ...[
                const SizedBox(height: 14),
                TextField(
                  controller: code,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  decoration: const InputDecoration(labelText: 'رمز التحقق (6 أرقام)', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: newPassword,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'كلمة المرور الجديدة', helperText: '10 أحرف على الأقل', border: OutlineInputBorder()),
                ),
              ],
              if (error != null) Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(error!, style: const TextStyle(color: Colors.red, fontSize: 13)),
              ),
              if (info != null && error == null) Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(info!, style: const TextStyle(color: Colors.green, fontSize: 13)),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: busy ? null : () => Navigator.pop(context), child: const Text('إلغاء')),
          FilledButton(
            onPressed: busy ? null : (sent ? _confirm : _request),
            child: Text(busy ? 'جارٍ التنفيذ...' : (sent ? 'تعيين كلمة المرور' : 'إرسال الرمز')),
          ),
        ],
      ),
    );
  }
}
