import 'dart:convert';
import 'dart:math' as math;
import 'package:http/http.dart' as http;

/// M1 — fire-and-forget analytics events (`POST /api/analytics/events`).
/// Failures are always ignored: analytics must never break the shopping flow.
class LnmAnalytics {
  LnmAnalytics._();

  static String _apiBase = '';
  static String? _sessionId;
  static final math.Random _random = math.Random.secure();

  /// Call once from `main()` with the resolved API base URL.
  static void configure(String apiBaseUrl) {
    _apiBase = apiBaseUrl;
    _sessionId ??= _newSessionId();
  }

  static String get sessionId => _sessionId ??= _newSessionId();

  static String _newSessionId() {
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  /// Logs one event. Never throws and never awaits network in the UI path.
  static void track(
    String eventType, {
    String? path,
    String? productId,
    String? orderId,
    Map<String, dynamic>? meta,
  }) {
    final base = _apiBase;
    if (base.isEmpty) return;
    final body = jsonEncode({
      'eventType': eventType,
      'sessionId': sessionId,
      if (path != null) 'path': path,
      if (productId != null) 'productId': productId,
      if (orderId != null) 'orderId': orderId,
      if (meta != null) 'meta': meta,
    });
    // Unawaited on purpose — fire-and-forget; `.ignore()` swallows failures.
    http
        .post(
          Uri.parse('$base/analytics/events'),
          headers: {'Content-Type': 'application/json'},
          body: body,
        )
        .timeout(const Duration(seconds: 8))
        .ignore();
  }
}
