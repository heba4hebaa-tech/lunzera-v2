import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:lunzera_common/lnm_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter/services.dart';

/// U5 — شاشة الفاتورة: تجلب `GET /orders/:id/invoice` بترسالة Bearer
/// و تعرض محتوى HTML كنص مقروء داخل التطبيق (بدون حزم جديدة).
class OrderInvoicePage extends StatefulWidget {
  const OrderInvoicePage({
    super.key,
    required this.apiBaseUrl,
    required this.token,
    required this.orderId,
  });

  final String apiBaseUrl;
  final String? token;
  final String orderId;

  @override
  State<OrderInvoicePage> createState() => _OrderInvoicePageState();
}

class _OrderInvoicePageState extends State<OrderInvoicePage> {
  String? _html;
  String? _text;
  String? _title;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await http
          .get(
            Uri.parse('${widget.apiBaseUrl}/orders/${widget.orderId}/invoice'),
            headers: {
              if (widget.token != null && widget.token!.isNotEmpty)
                'Authorization': 'Bearer ${widget.token}',
              'Accept': 'text/html, application/json',
            },
          )
          .timeout(const Duration(seconds: 30));
      if (r.statusCode == 401) {
        throw Exception('انتهت جلسة الدخول. سجّلي الدخول لعرض الفاتورة.');
      }
      if (r.statusCode == 403) {
        throw Exception('ليس لديك صلاحية عرض فاتورة هذا الطلب.');
      }
      if (r.statusCode < 200 || r.statusCode >= 300) {
        String message = 'تعذر تحميل الفاتورة.';
        try {
          final d = jsonDecode(utf8.decode(r.bodyBytes));
          if (d is Map && d['message'] != null) {
            message = d['message'].toString();
          }
        } catch (_) {}
        throw Exception(message);
      }
      final raw = utf8.decode(r.bodyBytes);
      final isHtml = raw.trimLeft().toLowerCase().startsWith('<!doctype') ||
          raw.trimLeft().toLowerCase().startsWith('<html') ||
          raw.contains('<html');
      if (isHtml) {
        setState(() {
          _html = raw;
          _title = _extractTitle(raw);
          _text = _htmlToText(raw);
        });
      } else {
        // استجابة JSON غير متوقعة: نعرضها كما هي.
        setState(() => _text = raw);
      }
      setState(() => _loading = false);
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  static String? _extractTitle(String html) {
    final match = RegExp(r'<title[^>]*>(.*?)</title>',
            caseSensitive: false, dotAll: true)
        .firstMatch(html);
    final t = match?.group(1)?.trim();
    return (t == null || t.isEmpty) ? null : t;
  }

  /// تحويل HTML إلى نص مقروء (بدون حزمة عرض HTML).
  static String _htmlToText(String html) {
    var s = html;
    s = s.replaceAll(RegExp(r'<script[^>]*>.*?</script>',
            caseSensitive: false, dotAll: true),
        '');
    s = s.replaceAll(RegExp(r'<style[^>]*>.*?</style>',
            caseSensitive: false, dotAll: true),
        '');
    s = s.replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '');
    s = s.replaceAll(RegExp(r'</(tr|div|p|h[1-6]|li|table|section)>',
            caseSensitive: false),
        '\n');
    s = s.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
    s = s.replaceAll(RegExp(r'</t[dh]>', caseSensitive: false), ' | ');
    s = s.replaceAll(RegExp(r'<[^>]+>'), ' ');
    // كيانات HTML الشائعة.
    const entities = {
      '&nbsp;': ' ',
      '&amp;': '&',
      '&lt;': '<',
      '&gt;': '>',
      '&quot;': '"',
      '&#39;': "'",
      '&hellip;': '…',
    };
    entities.forEach((k, v) => s = s.replaceAll(k, v));
    s = s.replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
      final code = int.tryParse(m.group(1) ?? '');
      return code != null && code >= 32 && code < 0x110000
          ? String.fromCharCode(code)
          : '';
    });
    s = s.replaceAll(RegExp(r'[ \t]+'), ' ');
    s = s.replaceAll(RegExp(r'\n\s*\n\s*\n+'), '\n\n');
    return s.trim();
  }

  Future<void> _share() async {
    final text = _text ?? '';
    if (text.isEmpty) return;
    try {
      await Share.share(text, subject: _title ?? 'فاتورة LUNZERA');
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('تم نسخ الفاتورة.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text(_title ?? 'فاتورة الطلب'),
          actions: [
            IconButton(
              tooltip: 'نسخ الفاتورة',
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: _text ?? ''));
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text('تم نسخ نص الفاتورة')));
                }
              },
              icon: const Icon(Icons.copy_rounded),
            ),
            IconButton(
              tooltip: 'مشاركة الفاتورة',
              onPressed: _text == null ? null : _share,
              icon: const Icon(Icons.share_outlined),
            ),
          ],
        ),
        body: _loading
            ? const LnmLoadingState(message: 'جارٍ تحميل الفاتورة...')
            : _error != null
                ? LnmErrorState(message: _error!, onRetry: _load)
                : RefreshIndicator(
                    onRefresh: _load,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(18),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: scheme.surface,
                          borderRadius: BorderRadius.circular(16),
                          border:
                              Border.all(color: scheme.outline.withValues(alpha: .4)),
                        ),
                        child: SelectableText(
                          _text ?? 'لا يوجد محتوى.',
                          style: const TextStyle(
                              fontSize: 13.5,
                              height: 1.8,
                              fontFamilyFallback: ['monospace']),
                        ),
                      ),
                    ),
                  ),
      ),
    );
  }
}
