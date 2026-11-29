import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;

/// Google social login. Returns null when provider not configured / cancelled.
Future<Map<String, dynamic>?> googleSocialLogin(String apiBaseUrl) async {
  // provider must be enabled server-side
  try {
    final p = await http.get(Uri.parse('$apiBaseUrl/auth/social/providers')).timeout(const Duration(seconds: 12));
    final providers = (jsonDecode(p.body)['providers'] as Map?) ?? {};
    if (providers['google'] != true) return null;
  } catch (_) { return null; }

  final google = GoogleSignIn(scopes: const ['email', 'profile'], serverClientId: const String.fromEnvironment('SOCIAL_GOOGLE_CLIENT_ID'));
  try {
    final account = await google.signIn();
    if (account == null) return null;
    final auth = await account.authentication;
    final idToken = auth.idToken;
    if (idToken == null) return null;
    final r = await http.post(
      Uri.parse('$apiBaseUrl/auth/social'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'provider': 'google', 'idToken': idToken}),
    ).timeout(const Duration(seconds: 20));
    if (r.statusCode >= 200 && r.statusCode < 300) return jsonDecode(r.body) as Map<String, dynamic>;
    return null;
  } catch (_) { return null; }
}
