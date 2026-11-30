import 'package:flutter/services.dart';

const _channel = MethodChannel('lunzera/launcher_icon');

/// Switches the Android launcher icon to the variant chosen in admin settings.
/// Falls back silently on unsupported platforms.
Future<void> applyLauncherIcon(String key) async {
  try {
    await _channel.invokeMethod<bool>('setIcon', {'key': key});
  } catch (_) {}
}
