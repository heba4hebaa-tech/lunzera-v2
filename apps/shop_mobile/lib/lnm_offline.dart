import 'package:shared_preferences/shared_preferences.dart';

/// Tiny offline cache for last-known API payloads (Arabic/English app content).
class OfflineStore {
  static const _prefix = 'lnm_offline_';

  static Future<void> save(String key, String payload) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefix + key, payload);
  }

  static Future<String?> load(String key) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_prefix + key);
  }
}
