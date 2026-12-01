import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:lunzera_common/lnm_ui.dart';
import 'package:lunzera_common/lnm_animations.dart';
import 'main.dart';

/// S13 — تسجيل الدخول برمز OTP: طلب كود → إدخال 6 أرقام → تحقق.
/// يعيد نفس استجابة تسجيل الدخول (توكن + مستخدم) ويحفظ الجلسة بنفس النمط.
class OtpLoginPage extends StatefulWidget {
  const OtpLoginPage({super.key, this.initialPhone = '', this.apiBaseUrl = ''});

  final String initialPhone;
  final String apiBaseUrl;

  @override
  State<OtpLoginPage> createState() => _OtpLoginPageState();
}

class _OtpLoginPageState extends State<OtpLoginPage> {
  final _phone = TextEditingController();
  final _code = TextEditingController();
  bool _codeStep = false;
  bool _busy = false;
  String? _error;
  String? _devCode;
  int _resendSeconds = 0;
  int _attempts = 0;
  Timer? _timer;

  static const int _maxAttempts = 5;

  @override
  void initState() {
    super.initState();
    _phone.text = widget.initialPhone;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _phone.dispose();
    _code.dispose();
    super.dispose();
  }

  Map<String, String> get _headers => {'Content-Type': 'application/json'};

  void _startResendTimer() {
    _timer?.cancel();
    setState(() => _resendSeconds = 60);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      if (_resendSeconds <= 1) {
        t.cancel();
        setState(() => _resendSeconds = 0);
      } else {
        setState(() => _resendSeconds--);
      }
    });
  }

  Future<void> _requestCode() async {
    final phone = _phone.text.trim();
    if (phone.length < 8) {
      setState(() => _error = 'أدخلي رقم هاتف صحيح.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _devCode = null;
    });
    try {
      final r = await http
          .post(
            Uri.parse('${widget.apiBaseUrl}/auth/otp/request'),
            headers: _headers,
            body: jsonEncode({'phone': phone}),
          )
          .timeout(const Duration(seconds: 30));
      final data = _json(r);
      if (r.statusCode < 200 || r.statusCode >= 300) {
        throw Exception(
            (data['message'] ?? 'تعذر إرسال الرمز').toString());
      }
      if (mounted) {
        setState(() {
          _codeStep = true;
          _devCode = data['devCode']?.toString();
          _attempts = 0;
          _code.clear();
        });
        _startResendTimer();
      }
    } catch (e) {
      if (mounted) {
        setState(() =>
            _error = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verify() async {
    final code = _code.text.trim();
    if (code.length != 6) {
      setState(() => _error = 'أدخلي الرمز المكوّن من 6 أرقام.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await http
          .post(
            Uri.parse('${widget.apiBaseUrl}/auth/otp/verify'),
            headers: _headers,
            body: jsonEncode({'phone': _phone.text.trim(), 'code': code}),
          )
          .timeout(const Duration(seconds: 30));
      final data = _json(r);
      if (r.statusCode < 200 || r.statusCode >= 300) {
        _attempts++;
        final remaining = _maxAttempts - _attempts;
        throw Exception(
            '${(data['message'] ?? 'رمز غير صحيح').toString()}'
            '${remaining > 0 ? ' ($remaining محاولات متبقية)' : ''}');
      }
      if (data['token'] == null || data['user'] == null) {
        throw Exception('تعذر تسجيل الدخول بالرمز.');
      }
      // حفظ الجلسة بنفس نمط تسجيل الدخول العادي.
      await CustomerSession.save(
        data['token'].toString(),
        Map<String, dynamic>.from(data['user'] as Map),
      );
      registerPushToken(
          apiBaseUrl, data['token'].toString(), null);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString().replaceFirst('Exception: ', '');
          _code.clear();
        });
        if (_attempts >= _maxAttempts) {
          _timer?.cancel();
          setState(() => _resendSeconds = 0);
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Map<String, dynamic> _json(http.Response r) {
    try {
      final d = jsonDecode(utf8.decode(r.bodyBytes));
      if (d is Map<String, dynamic>) return d;
    } catch (_) {}
    return <String, dynamic>{};
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('الدخول برمز')),
        body: ListView(
          padding: const EdgeInsets.all(22),
          children: [
            Icon(Icons.sms_outlined, size: 66, color: scheme.primary),
            const SizedBox(height: 10),
            Text(
              _codeStep ? 'أدخلي رمز التحقق' : 'تسجيل الدخول برقم الهاتف',
              textAlign: TextAlign.center,
              style:
                  const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 6),
            Text(
              _codeStep
                  ? 'أرسلنا رمزاً إلى ${_phone.text.trim()}'
                  : 'سنرسل لك رمز تحقق صالح لمدة 5 دقائق.',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 12.5,
                  color: scheme.onSurface.withValues(alpha: .65)),
            ),
            const SizedBox(height: 22),
            if (!_codeStep) ...[
              TextField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'رقم الهاتف',
                  prefixIcon: Icon(Icons.phone_android),
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (_) => _requestCode(),
              ),
            ] else ...[
              TextField(
                controller: _code,
                maxLength: 6,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 26, letterSpacing: 16, fontWeight: FontWeight.w900),
                decoration: const InputDecoration(
                  counterText: '',
                  labelText: 'الرمز (6 أرقام)',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() => _error = null),
                onSubmitted: (_) => _verify(),
              ),
              const SizedBox(height: 12),
              // صناديق الرمز الستة (تطابق الحقل المخفي أعلاه).
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(6, (i) {
                  final text = _code.text;
                  final filled = i < text.length;
                  return Container(
                    width: 40,
                    height: 48,
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: scheme.primary.withValues(alpha: .06),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: filled
                            ? scheme.primary
                            : scheme.outline.withValues(alpha: .5),
                        width: filled ? 2 : 1,
                      ),
                    ),
                    child: Text(
                      filled ? text[i] : '',
                      style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.w900),
                    ),
                  );
                }),
              ),
              if (_devCode != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    'وضع التطوير — الرمز: $_devCode',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontSize: 12, color: Color(0xFF2E7D32)),
                  ),
                ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  TextButton(
                    onPressed: _resendSeconds > 0 || _busy
                        ? null
                        : _requestCode,
                    child: Text(_resendSeconds > 0
                        ? 'إعادة الإرسال بعد $_resendSeconds ث'
                        : 'إعادة إرسال الرمز'),
                  ),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                              _codeStep = false;
                              _error = null;
                              _timer?.cancel();
                              _resendSeconds = 0;
                            }),
                    child: const Text('تغيير الرقم'),
                  ),
                ],
              ),
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.red)),
              ),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: _busy
                  ? null
                  : (_codeStep ? _verify : _requestCode),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(_busy
                    ? 'جارٍ التنفيذ...'
                    : _codeStep
                        ? 'تأكيد ودخول'
                        : 'إرسال الرمز'),
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'الرمز صالح لمدة 5 دقائق وبحد أقصى 5 محاولات.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11.5, color: Colors.black45),
            ),
            const SizedBox(height: 24),
            LnmFadeIn(
              child: Text(
                'لديك حساب بكلمة المرور؟ استخدمي عودة الشاشة السابقة.',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurface.withValues(alpha: .55)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
