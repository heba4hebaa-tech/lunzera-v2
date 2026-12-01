import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'package:lunzera_common/lnm_ui.dart';

/// S1 — شاشة الانتظار للدفع الإلكتروني:
/// POST /payments/intent ثم فحص GET /payments/:id كل 3 ثوانٍ
/// حتى paid/failed (مهلة دقيقتين) مع زر إلغاء وفتح بوابة الدفع إن أعادها الخادم.
class OnlinePaymentPage extends StatefulWidget {
  const OnlinePaymentPage({
    super.key,
    required this.apiBaseUrl,
    required this.token,
    required this.orderId,
    this.amountLyd,
  });

  final String apiBaseUrl;
  final String? token;
  final String orderId;
  final double? amountLyd;

  @override
  State<OnlinePaymentPage> createState() => _OnlinePaymentPageState();
}

class _PaymentPhase { _PaymentPhase._(); static const creating='creating'; static const waiting='waiting'; static const paid='paid'; static const failed='failed'; static const timeout='timeout'; static const error='error'; }

class _OnlinePaymentPageState extends State<OnlinePaymentPage> {
  String _phase = _PaymentPhase.creating;
  String? _message;
  String? _paymentIntentId;
  String? _checkoutUrl;
  double? _amountLyd;
  int _elapsedSeconds = 0;
  Timer? _pollTimer;
  Timer? _ticker;
  bool _requestInFlight = false;

  static const _pollInterval = Duration(seconds: 3);
  static const _maxSeconds = 120; // مهلة دقيقتين

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (widget.token != null && widget.token!.isNotEmpty)
          'Authorization': 'Bearer ${widget.token}',
      };

  @override
  void initState() {
    super.initState();
    _createIntent();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _createIntent() async {
    setState(() {
      _phase = _PaymentPhase.creating;
      _message = null;
      _elapsedSeconds = 0;
    });
    _ticker?.cancel();
    try {
      final r = await http
          .post(
            Uri.parse('${widget.apiBaseUrl}/payments/intent'),
            headers: _headers,
            body: jsonEncode({'orderId': widget.orderId}),
          )
          .timeout(const Duration(seconds: 30));
      final data = _json(r);
      if (r.statusCode < 200 || r.statusCode >= 300) {
        throw Exception((data['message'] ?? 'تعذر إنشاء عملية الدفع').toString());
      }
      _paymentIntentId =
          (data['paymentIntentId'] ?? data['id'] ?? '').toString();
      _amountLyd = (data['amountLyd'] as num?)?.toDouble() ?? widget.amountLyd;
      final url = (data['checkoutUrl'] ?? data['paymentUrl'] ?? '').toString();
      _checkoutUrl = url.isEmpty ? null : url;
      if (_paymentIntentId == null || _paymentIntentId!.isEmpty) {
        throw Exception('لم يُرجع الخادم معرّف عملية الدفع.');
      }
      if (mounted) setState(() => _phase = _PaymentPhase.waiting);
      _startTicker();
      _pollNow();
      // فتح بوابة الدفع تلقائياً إن أعادها الخادم.
      if (_checkoutUrl != null) _openCheckoutUrl();
    } catch (e) {
      if (mounted)
        setState(() {
          _phase = _PaymentPhase.error;
          _message = e.toString().replaceFirst('Exception: ', '');
        });
    }
  }

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _elapsedSeconds++);
      if (_elapsedSeconds >= _maxSeconds) {
        _pollTimer?.cancel();
        _ticker?.cancel();
        setState(() => _phase = _PaymentPhase.timeout);
      }
    });
  }

  void _schedulePoll() {
    _pollTimer?.cancel();
    if (_phase != _PaymentPhase.waiting) return;
    _pollTimer = Timer(_pollInterval, _pollNow);
  }

  Future<void> _pollNow() async {
    if (!mounted || _requestInFlight) return;
    if (_phase != _PaymentPhase.waiting) return;
    _requestInFlight = true;
    try {
      final r = await http
          .get(
            Uri.parse('${widget.apiBaseUrl}/payments/$_paymentIntentId'),
            headers: _headers,
          )
          .timeout(const Duration(seconds: 15));
      final data = _json(r);
      if (r.statusCode >= 200 && r.statusCode < 300) {
        final intent = data['paymentIntent'] is Map
            ? Map<String, dynamic>.from(data['paymentIntent'] as Map)
            : data;
        final status = (intent['status'] ?? '').toString();
        if (status == 'paid' || status == 'succeeded') {
          _pollTimer?.cancel();
          _ticker?.cancel();
          setState(() => _phase = _PaymentPhase.paid);
          await _onPaid();
          return;
        }
        if (status == 'failed' || status == 'cancelled') {
          _pollTimer?.cancel();
          _ticker?.cancel();
          setState(() {
            _phase = _PaymentPhase.failed;
            _message = (intent['message'] ?? 'فشلت عملية الدفع.').toString();
          });
          return;
        }
      } else if (r.statusCode == 401) {
        _pollTimer?.cancel();
        _ticker?.cancel();
        setState(() {
          _phase = _PaymentPhase.error;
          _message = 'انتهت جلسة الدخول. سجّلي الدخول من جديد لإكمال الدفع.';
        });
        return;
      }
    } catch (_) {
      // مؤقت: نكمل المحاولة ضمن المهلة المسموحة.
    } finally {
      _requestInFlight = false;
    }
    _schedulePoll();
  }

  Future<void> _onPaid() async {
    // جلب الطلب لعرض شاشة النجاح بنفس نمط الدفع عند الاستلام.
    Map<String, dynamic>? order;
    try {
      final r = await http
          .get(
            Uri.parse('${widget.apiBaseUrl}/orders/my/${widget.orderId}'),
            headers: _headers,
          )
          .timeout(const Duration(seconds: 20));
      final data = _json(r);
      if (r.statusCode == 200 && data['order'] is Map) {
        order = Map<String, dynamic>.from(data['order'] as Map);
      }
    } catch (_) {}
    order ??= {
      'id': widget.orderId,
      'paymentStatus': 'paid',
      'paymentMethod': 'online',
      if (_amountLyd != null) 'totalLyd': _amountLyd,
    };
    if (!mounted) return;
    // إرجاع النجاح للشاشة السابقة لتكمل نفس مسار تأكيد الطلب.
    Navigator.pop(context, order);
  }

  Map<String, dynamic> _json(http.Response r) {
    try {
      final d = jsonDecode(utf8.decode(r.bodyBytes));
      if (d is Map<String, dynamic>) return d;
    } catch (_) {}
    return <String, dynamic>{};
  }

  Future<void> _openCheckoutUrl() async {
    final url = _checkoutUrl;
    if (url == null) return;
    try {
      final uri = Uri.parse(url);
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) _copyFallback(url);
    } catch (_) {
      if (mounted) _copyFallback(url);
    }
  }

  void _copyFallback(String url) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('تعذر فتح بوابة الدفع — الرابط: $url'),
      duration: const Duration(seconds: 4),
    ));
  }

  void _cancel() {
    _pollTimer?.cancel();
    _ticker?.cancel();
    Navigator.pop(context, null);
  }

  String get _elapsedLabel {
    final m = (_elapsedSeconds ~/ 60).toString().padLeft(2, '0');
    final s = (_elapsedSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('الدفع الإلكتروني')),
        body: Padding(
          padding: const EdgeInsets.all(22),
          child: Center(
            child: switch (_phase) {
              _PaymentPhase.creating => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: const [
                    LnmLoadingState(message: 'جارٍ إنشاء عملية الدفع...'),
                  ],
                ),
              _PaymentPhase.waiting => _waiting(scheme),
              _PaymentPhase.paid => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: const [
                    Icon(Icons.check_circle, size: 72, color: Color(0xFF2E7D32)),
                    SizedBox(height: 12),
                    Text('تم تأكيد الدفع ✓',
                        style: TextStyle(
                            fontSize: 20, fontWeight: FontWeight.w900)),
                    SizedBox(height: 8),
                    Text('جارٍ فتح تفاصيل الطلب...'),
                  ],
                ),
              _PaymentPhase.failed => _statusBlock(
                  scheme,
                  icon: Icons.cancel,
                  color: scheme.error,
                  title: 'فشلت عملية الدفع',
                  body: _message ?? 'حاولي مرة أخرى أو اختاري الدفع عند الاستلام.',
                  actions: [
                    FilledButton.icon(
                      onPressed: _createIntent,
                      icon: const Icon(Icons.refresh),
                      label: const Text('إعادة المحاولة'),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: _cancel,
                      child: const Text('إلغاء'),
                    ),
                  ],
                ),
              _PaymentPhase.timeout => _statusBlock(
                  scheme,
                  icon: Icons.timer_outlined,
                  color: scheme.secondary,
                  title: 'انتهت مهلة الانتظار',
                  body: 'لم يصل تأكيد الدفع خلال دقيقتين. يمكنك إعادة الفحص أو إلغاء العملية.',
                  actions: [
                    FilledButton.icon(
                      onPressed: () {
                        setState(() {
                          _phase = _PaymentPhase.waiting;
                          _elapsedSeconds = 0;
                        });
                        _startTicker();
                        _pollNow();
                      },
                      icon: const Icon(Icons.refresh),
                      label: const Text('إعادة الفحص'),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: _cancel,
                      child: const Text('إلغاء'),
                    ),
                  ],
                ),
              _ => _statusBlock(
                  scheme,
                  icon: Icons.error_outline,
                  color: scheme.error,
                  title: 'تعذر بدء عملية الدفع',
                  body: _message ?? 'حدث خطأ غير متوقع.',
                  actions: [
                    FilledButton.icon(
                      onPressed: _createIntent,
                      icon: const Icon(Icons.refresh),
                      label: const Text('إعادة المحاولة'),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: _cancel,
                      child: const Text('إلغاء'),
                    ),
                  ],
                ),
            },
          ),
        ),
      ),
    );
  }

  Widget _waiting(ColorScheme scheme) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(
            width: 54,
            height: 54,
            child: CircularProgressIndicator(strokeWidth: 4)),
        const SizedBox(height: 18),
        const Text('بانتظار تأكيد الدفع...',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
        const SizedBox(height: 8),
        if (_amountLyd != null)
          Text(formatAmount(_amountLyd!),
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: scheme.primary)),
        const SizedBox(height: 6),
        Text('المهلة المتبقية: $_elapsedLabel من 02:00',
            style: TextStyle(
                fontSize: 12, color: scheme.onSurface.withValues(alpha: .6))),
        const SizedBox(height: 8),
        Text('نفحص حالة العملية كل 3 ثوانٍ تلقائياً.',
            style: TextStyle(
                fontSize: 11, color: scheme.onSurface.withValues(alpha: .5))),
        if (_checkoutUrl != null) ...[
          const SizedBox(height: 18),
          FilledButton.tonalIcon(
            onPressed: _openCheckoutUrl,
            icon: const Icon(Icons.open_in_new),
            label: const Text('فتح بوابة الدفع'),
          ),
        ],
        const SizedBox(height: 22),
        OutlinedButton.icon(
          onPressed: _cancel,
          icon: const Icon(Icons.close),
          label: const Text('إلغاء العملية'),
        ),
      ],
    );
  }

  Widget _statusBlock(
    ColorScheme scheme, {
    required IconData icon,
    required Color color,
    required String title,
    required String body,
    required List<Widget> actions,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 66, color: color),
        const SizedBox(height: 12),
        Text(title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
        const SizedBox(height: 8),
        Text(body,
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 13, color: scheme.onSurface.withValues(alpha: .7))),
        const SizedBox(height: 20),
        Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: actions),
      ],
    );
  }

  static String formatAmount(double v) => '${v.toStringAsFixed(3)} د.ل';
}
