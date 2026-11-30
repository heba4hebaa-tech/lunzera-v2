import 'dart:convert';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:http/http.dart' as http;

Future<void> initFirebase() async {
  try {
    await Firebase.initializeApp();
    await FirebaseAnalytics.instance.logAppOpen();
    await FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(true);
    FlutterError.onError = (details) => FirebaseCrashlytics.instance.recordFlutterFatalError(details);
    final messaging = FirebaseMessaging.instance;
    await messaging.requestPermission(alert: true, badge: true, sound: true, provisional: false);
    await messaging.setForegroundNotificationPresentationOptions(alert: true, badge: true, sound: true);
    messaging.onTokenRefresh.listen((token) => registerPushToken(_apiBase, _tokenProvider?.call(), token));
    FirebaseMessaging.onBackgroundMessage(_backgroundHandler);
  } catch (e) {
    // FCM is optional: the app keeps working with in-app notifications only.
  }
}

String _apiBase = '';
String? Function()? _tokenProvider;

void configurePush({required String apiBaseUrl, String? Function()? tokenProvider}) {
  _apiBase = apiBaseUrl;
  _tokenProvider = tokenProvider;
}

Future<void> _backgroundHandler(RemoteMessage message) async {
  // Background notifications are displayed by the system tray.
}

Future<void> registerPushToken([String? apiBase, String? authToken, String? token]) async {
  try {
    final base = apiBase ?? _apiBase;
    final auth = authToken ?? _tokenProvider?.call();
    if (base.isEmpty || auth == null || auth.isEmpty) return;
    final fcm = token ?? await FirebaseMessaging.instance.getToken();
    if (fcm == null || fcm.isEmpty) return;
    await http.post(
      Uri.parse('$base/push-tokens'),
      headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $auth'},
      body: jsonEncode({'token': fcm, 'platform': 'android'}),
    ).timeout(const Duration(seconds: 12));
  } catch (_) {}
}
