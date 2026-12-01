import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:lunzera_common/lnm_animations.dart';

/// S6 — قفل التطبيق: PIN رباعي (يُخزَّن كبصمة sha256 في التخزين الآمن)
/// مع دعم البصمة عبر local_auth عند توفرها.
class AppLock {
  AppLock._();

  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _pinHashKey = 'lunzera_app_pin_hash';
  static const String _enabledKey = 'lunzera_app_lock_enabled';
  static const String _biometricKey = 'lunzera_app_lock_biometric';

  static String hashPin(String pin) =>
      sha256.convert(utf8.encode('lunzera_pin:$pin')).toString();

  static Future<bool> isEnabled() async {
    try {
      return await _storage.read(key: _enabledKey) == 'true';
    } catch (_) {
      return false;
    }
  }

  static Future<bool> hasPin() async {
    try {
      final hash = await _storage.read(key: _pinHashKey);
      return hash != null && hash.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static Future<void> setPin(String pin) async {
    await _storage.write(key: _pinHashKey, value: hashPin(pin));
    await _storage.write(key: _enabledKey, value: 'true');
  }

  static Future<void> disable() async {
    await _storage.write(key: _enabledKey, value: 'false');
    await _storage.delete(key: _pinHashKey);
    await _storage.write(key: _biometricKey, value: 'false');
  }

  static Future<bool> verify(String pin) async {
    try {
      final stored = await _storage.read(key: _pinHashKey);
      if (stored == null || stored.isEmpty) return false;
      return stored == hashPin(pin);
    } catch (_) {
      return false;
    }
  }

  static Future<bool> get biometricEnabled async {
    try {
      return await _storage.read(key: _biometricKey) == 'true';
    } catch (_) {
      return false;
    }
  }

  static Future<void> setBiometricEnabled(bool value) async {
    await _storage.write(key: _biometricKey, value: value ? 'true' : 'false');
  }

  /// هل البصمة متاحة فعلياً على الجهاز؟
  static Future<bool> get biometricAvailable async {
    try {
      final auth = LocalAuthentication();
      return await auth.isDeviceSupported() &&
          await auth.canCheckBiometrics;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> authenticateBiometric() async {
    try {
      final auth = LocalAuthentication();
      return await auth.authenticate(
        localizedReason: 'افتحي تطبيق LUNZERA',
        biometricOnly: true,
      );
    } catch (_) {
      return false;
    }
  }
}

/// شاشة الفتح: PIN + بصمة (إن كانت مفعّلة).
class AppLockScreen extends StatefulWidget {
  const AppLockScreen({super.key, required this.onUnlocked});

  final VoidCallback onUnlocked;

  @override
  State<AppLockScreen> createState() => _AppLockScreenState();
}

class _AppLockScreenState extends State<AppLockScreen>
    with WidgetsBindingObserver {
  String _entered = '';
  String? _error;
  int _failedAttempts = 0;
  bool _showBiometric = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tryBiometric();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // العودة إلى التطبيق تعني إعادة القفل وفق متطلب S6.
    if (state == AppLifecycleState.resumed && mounted) {
      setState(() {
        _entered = '';
        _error = null;
      });
      _tryBiometric();
    }
  }

  Future<void> _tryBiometric() async {
    final enabled = await AppLock.biometricEnabled;
    final available = enabled && await AppLock.biometricAvailable;
    if (!mounted) return;
    setState(() => _showBiometric = available);
    if (available) {
      final ok = await AppLock.authenticateBiometric();
      if (ok && mounted) widget.onUnlocked();
    }
  }

  void _tap(String digit) {
    if (_entered.length >= 4) return;
    setState(() {
      _entered += digit;
      _error = null;
    });
    if (_entered.length == 4) _verify();
  }

  void _backspace() {
    if (_entered.isEmpty) return;
    setState(() => _entered = _entered.substring(0, _entered.length - 1));
  }

  Future<void> _verify() async {
    final ok = await AppLock.verify(_entered);
    if (!mounted) return;
    if (ok) {
      widget.onUnlocked();
      return;
    }
    setState(() {
      _failedAttempts++;
      _entered = '';
      _error = _failedAttempts >= 5
          ? 'محاولات كثيرة. حاولي بعد قليل.'
          : 'رمز غير صحيح. (${_failedAttempts}/5)';
    });
  }

  Widget _dot(bool filled) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: 16,
      height: 16,
      margin: const EdgeInsets.symmetric(horizontal: 5),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: filled ? scheme.primary : Colors.transparent,
        border: Border.all(
            color: filled ? scheme.primary : scheme.outline, width: 2),
      ),
    );
  }

  Widget _key(String label, {VoidCallback? onTap, IconData? icon}) {
    return InkWell(
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: Container(
        width: 66,
        height: 66,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Theme.of(context).colorScheme.primary.withValues(alpha: .07),
        ),
        child: icon != null
            ? Icon(icon, size: 24)
            : Text(label,
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        color: Theme.of(context).scaffoldBackgroundColor,
        alignment: Alignment.center,
        child: LnmFadeIn(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lock_outline_rounded, size: 54, color: scheme.primary),
              const SizedBox(height: 10),
              const Text('تطبيق LUNZERA مقفل',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
              const SizedBox(height: 4),
              Text('أدخلي رمز الوصول المكوّن من 4 أرقام',
                  style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurface.withValues(alpha: .6))),
              const SizedBox(height: 18),
              Row(mainAxisSize: MainAxisSize.min, children: [
                for (var i = 0; i < 4; i++) _dot(i < _entered.length),
              ]),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(_error!,
                      style: TextStyle(color: scheme.error, fontSize: 12)),
                ),
              const SizedBox(height: 16),
              for (final row in const [
                ['1', '2', '3'],
                ['4', '5', '6'],
                ['7', '8', '9'],
              ])
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    for (var i = 0; i < row.length; i++) ...[
                      if (i > 0) const SizedBox(width: 14),
                      _key(row[i], onTap: () => _tap(row[i])),
                    ],
                  ]),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (_showBiometric)
                    _key('', icon: Icons.fingerprint, onTap: () async {
                      final ok = await AppLock.authenticateBiometric();
                      if (ok && mounted) widget.onUnlocked();
                    }),
                  if (_showBiometric) const SizedBox(width: 14),
                  _key('0', onTap: () => _tap('0')),
                  const SizedBox(width: 14),
                  _key('', icon: Icons.backspace_outlined, onTap: _backspace),
                ]),
              ),
              const SizedBox(height: 14),
              if (_failedAttempts >= 5)
                TextButton(
                  onPressed: () => setState(() => _failedAttempts = 0),
                  child: const Text('إعادة المحاولة الآن'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// حوار إعداد/تعطيل القفل من صفحة الحساب (يشمل البصمة إن توفّرت).
Future<void> showAppLockSettings(BuildContext context) async {
  await showDialog<void>(
    context: context,
    builder: (ctx) => const _AppLockSettingsDialog(),
  );
}

class _AppLockSettingsDialog extends StatefulWidget {
  const _AppLockSettingsDialog();

  @override
  State<_AppLockSettingsDialog> createState() => _AppLockSettingsDialogState();
}

class _AppLockSettingsDialogState extends State<_AppLockSettingsDialog> {
  bool _enabled = false;
  bool _hasPin = false;
  bool _biometric = false;
  bool _biometricAvailable = false;
  bool _busy = true;
  String? _message;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final enabled = await AppLock.isEnabled();
    final hasPin = await AppLock.hasPin();
    final biometric = await AppLock.biometricEnabled;
    final available = await AppLock.biometricAvailable;
    if (mounted) {
      setState(() {
        _enabled = enabled;
        _hasPin = hasPin;
        _biometric = biometric;
        _biometricAvailable = available;
        _busy = false;
      });
    }
  }

  Future<void> _setupPin() async {
    final first = TextEditingController();
    final confirm = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تعيين رمز الوصول'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: first,
              maxLength: 4,
              obscureText: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                  labelText: 'رمز من 4 أرقام', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: confirm,
              maxLength: 4,
              obscureText: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                  labelText: 'تأكيد الرمز', border: OutlineInputBorder()),
            ),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('إلغاء')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('حفظ')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final pin = first.text.trim();
    if (pin.length != 4 || !RegExp(r'^\d{4}$').hasMatch(pin)) {
      setState(() => _message = 'الرمز يجب أن يكون 4 أرقام.');
      return;
    }
    if (pin != confirm.text.trim()) {
      setState(() => _message = 'الرمزان غير متطابقين.');
      return;
    }
    await AppLock.setPin(pin);
    if (mounted) {
      setState(() {
        _enabled = true;
        _hasPin = true;
        _message = 'تم تفعيل قفل التطبيق.';
      });
    }
  }

  Future<void> _setEnabled(bool value) async {
    if (value && !_hasPin) {
      await _setupPin();
      return;
    }
    if (!value) {
      await AppLock.disable();
      if (mounted) {
        setState(() {
          _enabled = false;
          _biometric = false;
          _message = 'تم إيقاف قفل التطبيق.';
        });
      }
      return;
    }
    await AppLock.setBiometricEnabled(_biometric);
    if (mounted) setState(() => _enabled = true);
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: const Text('قفل التطبيق'),
        content: _busy
            ? const SizedBox(
                height: 60, child: Center(child: CircularProgressIndicator()))
            : Column(mainAxisSize: MainAxisSize.min, children: [
                SwitchListTile(
                  value: _enabled,
                  onChanged: _setEnabled,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('تفعيل القفل عند فتح التطبيق'),
                  subtitle: const Text('رمز وصول رباعي (sha256 في التخزين الآمن)'),
                ),
                if (_hasPin)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.pin_outlined),
                    title: const Text('تغيير رمز الوصول'),
                    onTap: () async {
                      await AppLock.disable();
                      if (mounted) {
                        setState(() {
                          _enabled = false;
                          _hasPin = false;
                          _biometric = false;
                        });
                      }
                      await _setupPin();
                    },
                  ),
                if (_biometricAvailable)
                  SwitchListTile(
                    value: _biometric,
                    onChanged: _enabled
                        ? (v) async {
                            await AppLock.setBiometricEnabled(v);
                            if (mounted) setState(() => _biometric = v);
                          }
                        : null,
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.fingerprint),
                    title: const Text('فتح بالبصمة'),
                    subtitle: Text(_biometricAvailable
                        ? 'يُستخدم إن كان مفعّلاً، مع بقاء الرمز بديلاً'
                        : 'غير متاحة على هذا الجهاز'),
                  ),
                if (_message != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(_message!,
                        style: const TextStyle(
                            fontSize: 12, color: Color(0xFF2E7D32))),
                  ),
              ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('إغلاق')),
        ],
      ),
    );
  }
}
