import 'dart:async';
import 'dart:convert';
import 'package:lunzera_common/lnm_brand.dart';
import 'package:lunzera_common/lnm_launcher_icon.dart';

import 'package:flutter/material.dart';
import 'lnm_mfa.dart';
import 'lnm_v094_admin.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:lunzera_common/lunzera_design_theme.dart';
import 'package:lunzera_common/lnm_features.dart';
import 'package:lunzera_common/lnm_push.dart';
import 'package:lunzera_common/lnm_ui.dart';
import 'package:lunzera_common/lnm_animations.dart';

const apiBaseUrl = String.fromEnvironment('LUNZERA_API_URL', defaultValue: 'https://lunzera-api-v2.onrender.com/api');
const _tokenKey = 'lunzera_admin_access_token';
const _brand = Color(0xFFB56BFF);

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppThemePrefs.load();
  await AppBrand.load(apiBaseUrl, app: 'admin');
  await applyLauncherIcon(AppBrand.launcherIcon);
  configurePush(apiBaseUrl: apiBaseUrl);
  await initFirebase();
  runApp(const LunzeraAdminApp());
}

class LunzeraAdminApp extends StatefulWidget {
  const LunzeraAdminApp({super.key});
  @override State<LunzeraAdminApp> createState() => _LunzeraAdminAppState();
}
class _LunzeraAdminAppState extends State<LunzeraAdminApp> with WidgetsBindingObserver {
  LunzeraDesignTheme design = LunzeraDesignTheme.pulse;
  Timer? _designRefreshTimer;
  bool _designRequestInFlight = false;

  @override void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadDesign();
    // Pick up an administrator's published changes while the app is open.
    _designRefreshTimer = Timer.periodic(const Duration(minutes: 1), (_) => _loadDesign());
  }

  @override void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _loadDesign();
  }

  Future<void> _loadDesign() async {
    if (_designRequestInFlight) return;
    _designRequestInFlight = true;
    try {
      final loaded = await LunzeraDesignTheme.load(apiBaseUrl: apiBaseUrl, scope: 'admin');
      final resolved = loaded.template == 'dark_modern' ? loaded : LunzeraDesignTheme.pulse;
      if (!mounted) return;
      if (resolved.template != design.template || resolved.primary != design.primary || resolved.secondary != design.secondary || resolved.background != design.background || resolved.text != design.text) {
        setState(() => design = resolved);
      }
    } finally {
      _designRequestInFlight = false;
    }
  }

  @override void dispose() {
    _designRefreshTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
  @override Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: AppThemePrefs.notifier,
    builder: (_, dark, __) => MaterialApp(
      title: AppBrand.name + ' ADMIN', debugShowCheckedModeBanner: false,
      theme: design.toThemeData(),
      darkTheme: AppThemePrefs.darkTheme(design.toThemeData(), primary: design.primary, secondary: design.secondary),
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      home: const SessionGate(),
    ),
  );
}

class AdminApi {
  AdminApi({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;
  Uri _uri(String path) => Uri.parse('$apiBaseUrl$path');
  Map<String, String> _headers([String? token]) => {'Accept': 'application/json', 'Content-Type': 'application/json', if (token != null) 'Authorization': 'Bearer $token'};
  Map<String, dynamic> _decode(http.Response response) {
    dynamic decoded;
    try { decoded = jsonDecode(response.body); } on FormatException { throw AdminApiException('استجابة الخادم غير مفهومة.', response.statusCode); }
    if (decoded is! Map<String, dynamic>) throw AdminApiException('صيغة استجابة الخادم غير صحيحة.', response.statusCode);
    if (response.statusCode < 200 || response.statusCode >= 300 || decoded['success'] == false) {
      final message = decoded['message'];
      throw AdminApiException(message is String ? message : 'تعذر تنفيذ الطلب.', response.statusCode);
    }
    return decoded;
  }
  Future<Map<String, dynamic>> postPublic(String path, Map<String, dynamic> body) async => _decode(await _client.post(_uri(path), headers: _headers(), body: jsonEncode(body)).timeout(const Duration(seconds: 15)));
  Future<Map<String, dynamic>> login(String identifier, String password) async => _decode(await _client.post(_uri('/auth/login'), headers: _headers(), body: jsonEncode({'identifier': identifier, 'password': password})).timeout(const Duration(seconds: 15)));
  Future<Map<String, dynamic>> get(String path, String token) async => _decode(await _client.get(_uri(path), headers: _headers(token)).timeout(const Duration(seconds: 15)));
  Future<Map<String, dynamic>> patch(String path, String token, Map<String, dynamic> body) async => _decode(await _client.patch(_uri(path), headers: _headers(token), body: jsonEncode(body)).timeout(const Duration(seconds: 15)));
  Future<Map<String, dynamic>> post(String path, String token, Map<String, dynamic> body) async => _decode(await _client.post(_uri(path), headers: _headers(token), body: jsonEncode(body)).timeout(const Duration(seconds: 15)));
  Future<Map<String, dynamic>> put(String path, String token, Map<String, dynamic> body) async => _decode(await _client.put(_uri(path), headers: _headers(token), body: jsonEncode(body)).timeout(const Duration(seconds: 15)));
  Future<Map<String, dynamic>> delete(String path, String token) async => _decode(await _client.delete(_uri(path), headers: _headers(token)).timeout(const Duration(seconds: 15)));
  Future<void> putBytes(String url, String contentType, List<int> bytes) async {
    final response = await _client.put(Uri.parse(url), headers: {'Content-Type': contentType}, body: bytes).timeout(const Duration(seconds: 60));
    if (response.statusCode < 200 || response.statusCode >= 300) throw AdminApiException('فشل رفع الصورة إلى التخزين السحابي (${response.statusCode}).', response.statusCode);
  }
  void close() => _client.close();
}

class AdminApiException implements Exception {
  const AdminApiException(this.message, [this.statusCode]);
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

class SessionGate extends StatefulWidget {
  const SessionGate({super.key});
  @override
  State<SessionGate> createState() => _SessionGateState();
}
class _SessionGateState extends State<SessionGate> {
  static const _storage = FlutterSecureStorage();
  static const _rememberKey = 'lunzera_admin_remember';
  final _api = AdminApi();
  String? _token, _name, _userType;
  bool _loading = true;
  @override
  void initState() { super.initState(); _restoreSession(); }
  Future<void> _restoreSession() async {
    String? token;
    try {
      final remember = await _storage.read(key: _rememberKey) != 'false';
      token = await _storage.read(key: _tokenKey);
      if (!remember) { await _storage.delete(key: _tokenKey); token = null; }
      if (token != null && token.isNotEmpty) {
        final payload = await _api.get('/auth/me', token);
        final user = payload['user'];
        if (user is Map && ['admin', 'staff'].contains(user['userType'])) {
          _token = token; _name = user['fullName'] is String ? user['fullName'] as String : null; _userType = user['userType'] is String ? user['userType'] as String : null;
        } else { await _storage.delete(key: _tokenKey); }
      }
    } on AdminApiException catch (error) {
      if (error.statusCode == 401 || error.statusCode == 403) {
        await _storage.delete(key: _tokenKey);
      } else {
        _token = token; // Preserve a possibly valid session during temporary API outages.
      }
    } catch (_) {
      _token = token;
    }
    if (mounted) setState(() => _loading = false);
  }
  Future<void> _onLogin(String token, String? name, String? userType, {bool remember = true}) async {
    await registerPushToken(apiBaseUrl, token, null);
    await _storage.write(key: _rememberKey, value: remember ? 'true' : 'false');
    await _storage.write(key: _tokenKey, value: token);
    if (!mounted) return;
    setState(() { _token = token; _name = name; _userType = userType; });
  }
  Future<void> _logout() async {
    await _storage.delete(key: _tokenKey);
    if (!mounted) return;
    setState(() { _token = null; _name = null; _userType = null; });
  }
  @override
  Widget build(BuildContext context) {
    if (_loading) return const Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: Center(child: CircularProgressIndicator())));
    if (_token == null) return LoginPage(onLogin: _onLogin, api: _api);
    return AdminShell(token: _token!, userName: _name, userType: _userType, onLogout: _logout, api: _api);
  }
  @override
  void dispose() { _api.close(); super.dispose(); }
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key, required this.onLogin, required this.api});
  final Future<void> Function(String token, String? name, String? userType, {bool remember}) onLogin;
  final AdminApi api;
  @override
  State<LoginPage> createState() => _LoginPageState();
}
class _LoginPageState extends State<LoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _identifier = TextEditingController(), _password = TextEditingController();
  bool _busy = false, _hidePassword = true, _remember = true;
  String? _error;
  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final result = await widget.api.login(_identifier.text.trim(), _password.text);
      if (result['mfaRequired'] == true && result['challengeId'] != null) {
        if (!mounted) return;
        await Navigator.push(context, MaterialPageRoute(builder: (_) => MfaChallengePage(
          challengeId: result['challengeId'].toString(),
          verify: (id, code) => widget.api.postPublic('/auth/mfa/verify', {'challengeId': id, 'code': code}),
          onAuthenticated: (auth) async {
            final u = auth['user'], t = auth['token'];
            if (u is! Map || t is! String || t.isEmpty) throw const AdminApiException('بيانات الدخول المستلمة غير مكتملة.');
            if (u['userType'] != 'admin' && u['userType'] != 'staff') throw const AdminApiException('هذا الحساب لا يملك صلاحية دخول الإدارة.', 403);
            await widget.onLogin(t, u['fullName'] is String ? u['fullName'] as String : null, u['userType'] is String ? u['userType'] as String : null, remember: _remember);
          },
        )));
        return;
      }
      final user = result['user'], token = result['token'];
      if (user is! Map || token is! String || token.isEmpty) throw const AdminApiException('بيانات الدخول المستلمة غير مكتملة.');
      if (user['userType'] != 'admin' && user['userType'] != 'staff') throw const AdminApiException('هذا الحساب لا يملك صلاحية دخول الإدارة.', 403);
      await widget.onLogin(token, user['fullName'] is String ? user['fullName'] as String : null, user['userType'] is String ? user['userType'] as String : null, remember: _remember);
    } on TimeoutException { if (mounted) setState(() => _error = 'انتهت مهلة الاتصال. تحقق من الشبكة وحاول مجدداً.'); }
    catch (error) { if (mounted) setState(() => _error = error is AdminApiException ? error.message : 'تعذر تسجيل الدخول. تحقق من اتصال الخادم.'); }
    finally { if (mounted) setState(() => _busy = false); }
  }
  @override
  void dispose() { _identifier.dispose(); _password.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: Center(child: SingleChildScrollView(padding: const EdgeInsets.all(24), child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: Card(child: Padding(padding: const EdgeInsets.all(24), child: Form(key: _formKey, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    const Icon(Icons.shopping_bag_rounded, color: _brand, size: 58), const SizedBox(height: 12),
    const Text('LUNZERA ADMIN', textAlign: TextAlign.center, style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
    const SizedBox(height: 6), const Text('سجّل الدخول بحساب الإدارة أو الموظف', textAlign: TextAlign.center, style: TextStyle(color: Colors.black54)), const SizedBox(height: 26),
    TextFormField(controller: _identifier, keyboardType: TextInputType.emailAddress, textInputAction: TextInputAction.next, decoration: const InputDecoration(labelText: 'البريد الإلكتروني أو الهاتف', prefixIcon: Icon(Icons.person_outline), border: OutlineInputBorder()), validator: (v) => v == null || v.trim().length < 3 ? 'أدخل بيانات الدخول.' : null),
    const SizedBox(height: 14), TextFormField(controller: _password, obscureText: _hidePassword, onFieldSubmitted: (_) => _submit(), decoration: InputDecoration(labelText: 'كلمة المرور', prefixIcon: const Icon(Icons.lock_outline), border: const OutlineInputBorder(), suffixIcon: IconButton(onPressed: () => setState(() => _hidePassword = !_hidePassword), icon: Icon(_hidePassword ? Icons.visibility : Icons.visibility_off))), validator: (v) => v == null || v.isEmpty ? 'أدخل كلمة المرور.' : null),
    if (_error != null) ...[const SizedBox(height: 14), Text(_error!, style: const TextStyle(color: Colors.red), textAlign: TextAlign.center)],
    CheckboxListTile(value:_remember, onChanged:_busy?null:(v)=>setState(()=>_remember=v??true), title:const Text('حفظ تسجيل الدخول'), controlAffinity:ListTileControlAffinity.leading, contentPadding:EdgeInsets.zero),
    const SizedBox(height: 12), const SizedBox(height: 20), FilledButton(onPressed: _busy ? null : _submit, style: FilledButton.styleFrom(backgroundColor: _brand, padding: const EdgeInsets.symmetric(vertical: 15)), child: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Text('تسجيل الدخول')),
    const SizedBox(height: 12), const Text('الدخول متاح لحسابات admin و staff فقط.', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: Colors.black45)),
  ])))))))));
}

class MetaInboxPage extends StatefulWidget {
  const MetaInboxPage({super.key, required this.api, required this.token});
  final AdminApi api; final String token;
  @override State<MetaInboxPage> createState() => _MetaInboxPageState();
}
class _MetaInboxPageState extends State<MetaInboxPage> {
  List<Map<String,dynamic>> _convs=[]; List<Map<String,dynamic>> _msgs=[];
  Map<String,dynamic>? _sel; final _draft=TextEditingController(); bool _busy=false; String? _note;
  Future<void> _load() async { try { final d=await widget.api.get('/admin/meta/conversations?status=all', widget.token); if(mounted) setState(()=>_convs=(d['conversations'] as List? ?? []).map((x)=>Map<String,dynamic>.from(x)).toList()); } catch(e) { if(mounted) setState(()=>_note=e.toString()); } }
  Future<void> _open(Map<String,dynamic> c) async { setState(()=>_sel=c); try { final d=await widget.api.get('/admin/meta/conversations/${c['id']}/messages', widget.token); if(mounted) setState(()=>_msgs=(d['messages'] as List? ?? []).map((x)=>Map<String,dynamic>.from(x)).toList()); } catch(e) { if(mounted) setState(()=>_note=e.toString()); } }
  Future<void> _send() async { final t=_draft.text.trim(); if(t.isEmpty||_sel==null)return; setState(()=>_busy=true); try { await widget.api.post('/admin/meta/conversations/${_sel!['id']}/reply', widget.token, {'text':t}); _draft.clear(); await _open(_sel!); } catch(e) { if(mounted) setState(()=>_note=e.toString()); } finally { if(mounted) setState(()=>_busy=false); } }
  Future<void> _suggest() async { setState(()=>_busy=true); try { final last=[..._msgs].reversed.cast<Map<String,dynamic>>().firstWhere((m)=>m['direction']=='inbound', orElse:()=>{}); final d=await widget.api.post('/admin/ai/reply-suggestion', widget.token, {'text':(last['text']??'').toString()}); if(mounted) setState(()=>_draft.text=(d['draft']??'').toString()); } catch(e) { if(mounted) setState(()=>_note=e.toString()); } finally { if(mounted) setState(()=>_busy=false); } }
  @override void initState(){ super.initState(); _load(); }
  @override void dispose(){ _draft.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) => Directionality(textDirection:TextDirection.rtl, child:Scaffold(
    appBar:AppBar(title:const Text('صندوق Messenger'), actions:[IconButton(onPressed:_load, icon:const Icon(Icons.refresh))]),
    body:Column(children:[
      if(_note!=null) Padding(padding:const EdgeInsets.all(8), child:Text(_note!, style:const TextStyle(color:Colors.red))),
      SizedBox(height:110, child:ListView(children:_convs.map((c)=>ListTile(title:Text((c['participantName']??'عميل').toString()), subtitle:Text((c['lastMessage']??'').toString(), maxLines:1, overflow:TextOverflow.ellipsis), selected:_sel?['id']==c['id'], onTap:()=>_open(c))).toList())),
      if(_sel!=null) Expanded(child:Column(children:[
        Expanded(child:ListView(children:_msgs.map((m)=>Align(alignment:m['direction']=='outbound'?Alignment.centerLeft:Alignment.centerRight, child:Container(margin:const EdgeInsets.all(5), padding:const EdgeInsets.all(10), decoration:BoxDecoration(color:m['direction']=='outbound'?const Color(0xFFFCE7F3):const Color(0xFFF2F0F2), borderRadius:BorderRadius.circular(12)), child:Text((m['text']??'').toString())))).toList())),
        Row(children:[Expanded(child:TextField(controller:_draft, decoration:const InputDecoration(labelText:'اكتب ردك', border:OutlineInputBorder()))), IconButton(onPressed:_busy?null:_suggest, icon:const Icon(Icons.auto_awesome, color:Color(0xFFC21868))), IconButton(onPressed:_busy?null:_send, icon:const Icon(Icons.send, color:Color(0xFFC21868)))])
      ])) else const Expanded(child:Center(child:Text('اختر محادثة'))),
    ]),
  ));
}

class AdminShell extends StatefulWidget {
  const AdminShell({super.key, required this.token, required this.userName, required this.userType, required this.onLogout, required this.api});
  final String token; final String? userName; final String? userType; final Future<void> Function() onLogout; final AdminApi api;
  @override
  State<AdminShell> createState() => _AdminShellState();
}
class _AdminShellState extends State<AdminShell> {
  int _index = 0; bool _sessionExpired = false;
  void _handleUnauthorized() {
    if (_sessionExpired || !mounted) return;
    _sessionExpired = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async { if (mounted) await widget.onLogout(); });
  }
  Future<void> _changePassword() async {
    final cur=TextEditingController(), nw=TextEditingController(); String? err;
    await showDialog(context: context, builder:(ctx)=>StatefulBuilder(builder:(_,setS)=>Directionality(textDirection:TextDirection.rtl,child:AlertDialog(
      title:const Text('تغيير كلمة المرور'),
      content:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:cur,obscureText:true,decoration:const InputDecoration(labelText:'كلمة المرور الحالية',border:OutlineInputBorder())),
        const SizedBox(height:10),
        TextField(controller:nw,obscureText:true,decoration:const InputDecoration(labelText:'كلمة المرور الجديدة (10 أحرف)',border:OutlineInputBorder())),
        if(err!=null)Padding(padding:const EdgeInsets.only(top:10),child:Text(err!,style:const TextStyle(color:Colors.red))),
      ]),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('إلغاء')),FilledButton(onPressed:()async{
        if(nw.text.trim().length<10){setS(()=>err='10 أحرف على الأقل');return;}
        try{
          if(cur.text.isNotEmpty) await widget.api.post('/auth/change-password',widget.token,{'currentPassword':cur.text,'newPassword':nw.text});
          else await widget.api.post('/auth/set-password',widget.token,{'newPassword':nw.text});
          if(context.mounted) Navigator.pop(ctx);
          widget.onLogout();
        }catch(e){setS(()=>err=e.toString().replaceFirst('Exception: ',''));}
      },child:const Text('حفظ'))],
    ))));
  }
  void _openMore() {
    const items = [
      (3, Icons.shopping_bag_outlined, 'المنتجات', 'إضافة وتعديل المنتجات والصور'),
      (4, Icons.category_outlined, 'التصنيفات', 'تنظيم الأقسام والكوبونات'),
      (5, Icons.people_outline, 'العملاء', 'ملفات العملاء ونقاط الولاء'),
      (6, Icons.badge_outlined, 'الموظفون', 'الحسابات والصلاحيات'),
      (7, Icons.chat_bubble_outline, 'المسنجر', 'ردود الرسائل الواردة'),
    ];
    showModalBottomSheet(context: context, builder: (ctx) => Directionality(textDirection: TextDirection.rtl, child: SafeArea(child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 20), shrinkWrap: true, children: [
      const Padding(padding: EdgeInsets.symmetric(vertical: 10), child: Text('المزيد', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold))),
      ...items.map((it) => ListTile(
        leading: CircleAvatar(backgroundColor: const Color(0xFFFCE7F0), foregroundColor: const Color(0xFFC21868), child: Icon(it.$2)),
        title: Text(it.$3), subtitle: Text(it.$4, style: const TextStyle(fontSize: 12)),
        trailing: const Icon(Icons.chevron_left),
        onTap: () { Navigator.pop(ctx); setState(() { _index = it.$1; }); },
      )),
    ]))));
  }
  void _openQuickActions() {
    showModalBottomSheet(
        context: context,
        backgroundColor: Theme.of(context).colorScheme.surface,
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        builder: (ctx) => Directionality(
            textDirection: TextDirection.rtl,
            child: SafeArea(
                child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 14, 18, 22),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Container(
                          width: 38,
                          height: 4,
                          decoration: BoxDecoration(
                              color: Theme.of(ctx)
                                  .colorScheme
                                  .onSurface
                                  .withValues(alpha: .18),
                              borderRadius: BorderRadius.circular(4))),
                      const SizedBox(height: 16),
                      const Align(
                          alignment: Alignment.centerRight,
                          child: Text('إجراء سريع',
                              style: TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w900))),
                      const SizedBox(height: 10),
                      Row(children: [
                        _quickTile(ctx, Icons.add_box_outlined, 'إضافة منتج', 3),
                        _quickTile(ctx, Icons.category_outlined, 'التصنيفات', 4),
                        _quickTile(ctx, Icons.local_offer_outlined, 'العروض', 4),
                        _quickTile(ctx, Icons.chat_bubble_outline, 'المسنجر', 7),
                      ]),
                    ])))));
  }

  Widget _quickTile(
          BuildContext ctx, IconData icon, String label, int destination) =>
      Expanded(
          child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () {
          Navigator.pop(ctx);
          setState(() => _index = destination);
        },
        child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(children: [
              Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                      color: Theme.of(ctx)
                          .colorScheme
                          .primary
                          .withValues(alpha: .14),
                      borderRadius: BorderRadius.circular(14)),
                  child: Icon(icon,
                      color: Theme.of(ctx).colorScheme.primary, size: 21)),
              const SizedBox(height: 6),
              Text(label,
                  style: const TextStyle(
                      fontSize: 10, fontWeight: FontWeight.w700)),
            ])),
      ));

  Widget _pulseNav(BuildContext context) {
    final tokens = LunzeraTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    Widget item(int index, IconData icon, String label, VoidCallback onTap) {
      final active = index == 0
          ? _index == 0
          : index == 1
              ? _index == 1
              : index == 3
                  ? _index == 2
                  : _index >= 3;
      final color = active ? scheme.primary : tokens.muted;
      return Expanded(
          child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(14),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(icon, size: 19, color: color),
                const SizedBox(height: 3),
                Text(label,
                    maxLines: 1,
                    style: TextStyle(
                        color: color,
                        fontSize: 8.5,
                        fontWeight:
                            active ? FontWeight.w900 : FontWeight.w600)),
              ])));
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Container(
        height: 64,
        decoration: BoxDecoration(
          color: const Color(0xF2211B2E),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: Colors.white.withValues(alpha: .09)),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withValues(alpha: .45),
                blurRadius: 26,
                offset: const Offset(0, 12),
                spreadRadius: -12),
          ],
        ),
        child: Row(children: [
          item(0, Icons.grid_view_rounded, 'نظرة عامة',
              () => setState(() => _index = 0)),
          item(1, Icons.receipt_long_outlined, 'الطلبات',
              () => setState(() => _index = 1)),
          Expanded(
              child: Center(
                  child: GestureDetector(
            onTap: _openQuickActions,
            child: Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: tokens.gradient,
                  boxShadow: [
                    BoxShadow(
                        color: scheme.primary.withValues(alpha: .45),
                        blurRadius: 16,
                        offset: const Offset(0, 6)),
                  ]),
              child: const Icon(Icons.add_rounded,
                  color: Colors.white, size: 24),
            ),
          ))),
          item(3, Icons.inventory_2_outlined, 'المخزون',
              () => setState(() => _index = 2)),
          item(4, Icons.menu_rounded, 'المزيد', _openMore),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Directionality(textDirection: TextDirection.rtl, child: Scaffold(
    extendBody: true,
    appBar: _index == 0 ? null : AppBar(title: Text(['لوحة التحكم', 'الطلبات', 'المخزون', 'المنتجات', 'التصنيفات', 'العملاء', 'الموظفون', 'المسنجر'][_index]), backgroundColor: Theme.of(context).scaffoldBackgroundColor, surfaceTintColor: Colors.transparent, actions: [IconButton(tooltip:'V0.94',onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>V094HubPage(api:widget.api,token:widget.token))),icon:const Icon(Icons.auto_awesome)),LnmNotificationsButton(apiBaseUrl: apiBaseUrl, token: widget.token, color: Theme.of(context).colorScheme.onSurface), IconButton(tooltip:'الوضع الليلي',onPressed:()=>AppThemePrefs.toggle(),icon:const Icon(Icons.brightness_4)), IconButton(tooltip: 'كلمة المرور', onPressed: _changePassword, icon: const Icon(Icons.lock_outline)), IconButton(tooltip: 'تسجيل الخروج', onPressed: widget.onLogout, icon: const Icon(Icons.logout))]),
    body: _index == 0 ? SafeArea(bottom: false, child: DashboardPage(api: widget.api, token: widget.token, userName: widget.userName, onUnauthorized: _handleUnauthorized)) : _index == 1 ? OrdersPage(api: widget.api, token: widget.token, onUnauthorized: _handleUnauthorized) : _index == 2 ? InventoryPage(api: widget.api, token: widget.token, onUnauthorized: _handleUnauthorized) : _index == 3 ? ProductsPage(api: widget.api, token: widget.token, onUnauthorized: _handleUnauthorized) : _index == 4 ? CategoriesPage(api: widget.api, token: widget.token, onUnauthorized: _handleUnauthorized) : _index == 5 ? CustomersPage(api: widget.api, token: widget.token, onUnauthorized: _handleUnauthorized) : _index == 6 ? StaffPage(api: widget.api, token: widget.token, userType: widget.userType, onUnauthorized: _handleUnauthorized) : MetaInboxPage(api: widget.api, token: widget.token),
    bottomNavigationBar: SafeArea(top: false, minimum: const EdgeInsets.only(bottom: 8), child: _pulseNav(context)),
  ));
}

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key, required this.api, required this.token, required this.userName, required this.onUnauthorized});
  final AdminApi api; final String token; final String? userName; final VoidCallback onUnauthorized;
  @override
  State<DashboardPage> createState() => _DashboardPageState();
}
class _DashboardPageState extends State<DashboardPage> {
  Map<String, dynamic>? _data; bool _loading = true; String? _error;
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final payload = await widget.api.get('/admin/dashboard', widget.token), dashboard = payload['dashboard'];
      if (dashboard is! Map<String, dynamic>) throw const AdminApiException('بيانات لوحة التحكم غير مكتملة.');
      if (mounted) setState(() => _data = dashboard);
    } on AdminApiException catch (error) { if (error.statusCode == 401) widget.onUnauthorized(); if (mounted) setState(() => _error = error.message); }
    on TimeoutException { if (mounted) setState(() => _error = 'انتهت مهلة تحميل لوحة التحكم.'); }
    catch (_) { if (mounted) setState(() => _error = 'تعذر تحميل بيانات لوحة التحكم.'); }
    finally { if (mounted) setState(() => _loading = false); }
  }
  int _number(dynamic value) => value is num ? value.toInt() : int.tryParse('$value') ?? 0;
  double _money(dynamic value) => value is num ? value.toDouble() : double.tryParse('$value') ?? 0;
  Widget _salesSeries() {
    final raw = (_data?['salesSeries'] as List?) ?? const [];
    final dayNames = ['أحد', 'إثنين', 'ثلاثاء', 'أربعاء', 'خميس', 'جمعة', 'سبت'];
    final values = <double>[];
    final names = <String>[];
    for (final r in raw) {
      final m = r is Map ? r : const {};
      values.add(double.tryParse('${m['revenue']}') ?? 0);
      final d = DateTime.tryParse('${m['day']}');
      names.add(d == null ? '' : dayNames[d.weekday % 7]);
    }
    while (values.length < 7) { values.add(0); names.add(''); }
    final maxV = values.fold<double>(0, (a, b) => a > b ? a : b);
    return Column(children: [
      SizedBox(height: 92, child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (final v in values)
          Expanded(child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 3),
            height: maxV <= 0 ? 6.0 : 8 + (v / maxV) * 84,
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [Color(0xFFD4AF37), Color(0xFFC21868)], begin: Alignment.topCenter, end: Alignment.bottomCenter),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
            ),
          )),
      ])),
      const SizedBox(height: 6),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text(names.isEmpty ? '' : names.first, style: const TextStyle(color: Color(0xFFB09AA7), fontSize: 10)),
        if (maxV > 0) Text('ذروة ${maxV.toStringAsFixed(0)} د.ل', style: const TextStyle(color: Color(0xFFD4AF37), fontSize: 10)),
        Text(names.isEmpty ? '' : names.last, style: const TextStyle(color: Color(0xFFD4AF37), fontSize: 10)),
      ]),
    ]);
  }
  Widget _metric(String title, String value, IconData icon, Color color) => Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircleAvatar(
                radius: 16,
                backgroundColor: color.withValues(alpha: .14),
                foregroundColor: color,
                child: Icon(icon, size: 17)),
            const SizedBox(height: 7),
            Text(value,
                maxLines: 1,
                style: const TextStyle(
                    fontSize: 21, fontWeight: FontWeight.w800)),
            const SizedBox(height: 1),
            Text(title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 11,
                    color: Theme.of(context)
                        .colorScheme
                        .onSurface
                        .withValues(alpha: .58))),
          ],
        ),
      ));
  String get _arabicDate {
    final now = DateTime.now();
    const days = [
      '',
      'الاثنين',
      'الثلاثاء',
      'الأربعاء',
      'الخميس',
      'الجمعة',
      'السبت',
      'الأحد'
    ];
    const months = [
      '',
      'يناير',
      'فبراير',
      'مارس',
      'أبريل',
      'مايو',
      'يونيو',
      'يوليو',
      'أغسطس',
      'سبتمبر',
      'أكتوبر',
      'نوفمبر',
      'ديسمبر'
    ];
    return '${days[now.weekday]} · ${now.day} ${months[now.month]}';
  }

  Widget _livePill() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
            color: const Color(0xFF3ED9BF).withValues(alpha: .12),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
                color: const Color(0xFF3ED9BF).withValues(alpha: .28))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
              width: 5,
              height: 5,
              decoration: const BoxDecoration(
                  color: Color(0xFF3ED9BF), shape: BoxShape.circle)),
          const SizedBox(width: 5),
          const Text('مباشر',
              style: TextStyle(
                  color: Color(0xFF3ED9BF),
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800)),
        ]),
      );

  Widget _kpi(String label, String value, String note, IconData icon,
          Color color) =>
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: .045),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
                color: Theme.of(context).colorScheme.outline)),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(children: [
                Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                        color: color.withValues(alpha: .13),
                        borderRadius: BorderRadius.circular(10)),
                    child: Icon(icon, size: 16, color: color)),
                const Spacer(),
                if (note.isNotEmpty)
                  Text(note,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: color.withValues(alpha: .9),
                          fontSize: 8.5,
                          fontWeight: FontWeight.w700)),
              ]),
              const Spacer(),
              Text(value,
                  style: const TextStyle(
                      fontSize: 21, fontWeight: FontWeight.w900)),
              const SizedBox(height: 1),
              Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 10.5,
                      color: Theme.of(context)
                          .colorScheme
                          .onSurface
                          .withValues(alpha: .58))),
            ]),
      );

  Color _statusColor(String status) {
    if (status == 'delivered') return const Color(0xFF3ED9BF);
    if (status == 'cancelled') return const Color(0xFFFF6B81);
    if (status == 'pending') return const Color(0xFFE0A03A);
    return Theme.of(context).colorScheme.primary;
  }

  Widget _orderRow(Map order) {
    final name = (order['customerName'] ?? 'عميل').toString();
    final status = (order['status'] ?? '').toString();
    final color = _statusColor(status);
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .035),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Theme.of(context).colorScheme.outline)),
      child: Row(children: [
        CircleAvatar(
            radius: 15,
            backgroundColor: color.withValues(alpha: .15),
            foregroundColor: color,
            child: Text(name.isEmpty ? 'ع' : name.substring(0, 1),
                style: const TextStyle(
                    fontSize: 11, fontWeight: FontWeight.w800))),
        const SizedBox(width: 9),
        Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
              Text(name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 11.5, fontWeight: FontWeight.w700)),
              const SizedBox(height: 1),
              Text('#${order['orderNumber'] ?? '—'} · ${_money(order['totalLyd']).toStringAsFixed(0)} د.ل',
                  style: TextStyle(
                      color: Theme.of(context)
                          .colorScheme
                          .onSurface
                          .withValues(alpha: .5),
                      fontSize: 9.5)),
            ])),
        Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
                color: color.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(10)),
            child: Text(_statusLabel(status),
                style: TextStyle(
                    color: color,
                    fontSize: 8.5,
                    fontWeight: FontWeight.w800))),
      ]),
    );
  }

  Widget _pulseDashboard(ColorScheme scheme, LunzeraTokens tokens) {
    final orders = _data?['orders'] is Map
        ? _data!['orders'] as Map
        : <String, dynamic>{};
    final sales = _data?['sales'] is Map
        ? _data!['sales'] as Map
        : <String, dynamic>{};
    final recent = _data?['recentOrders'] is List
        ? _data!['recentOrders'] as List
        : <dynamic>[];
    final series = _data?['salesSeries'] is List
        ? _data!['salesSeries'] as List
        : <dynamic>[];
    final revenues = [
      for (final r in series)
        double.tryParse('${(r is Map ? r['revenue'] : 0)}') ?? 0
    ];
    while (revenues.length < 7) {
      revenues.insert(0, 0);
    }
    final today = revenues.isEmpty ? 0.0 : revenues.last;
    final yesterday = revenues.length > 1 ? revenues[revenues.length - 2] : 0.0;
    final delta = today - yesterday;
    final pctColor = delta >= 0
        ? const Color(0xFF3ED9BF)
        : const Color(0xFFFF6B81);
    final maxV = revenues.fold<double>(0, (a, b) => a > b ? a : b);
    final processing = _number(orders['processing']);
    final lowStock = _number(_data?['lowStockVariants']);
    return RefreshIndicator(
      onRefresh: _load,
      color: scheme.primary,
      backgroundColor: scheme.surface,
      child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 110),
          physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics()),
          children: [
            Row(children: [
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(_arabicDate,
                        style: TextStyle(color: tokens.muted, fontSize: 10)),
                    const SizedBox(height: 2),
                    Text('لوحة التحكم',
                        style: TextStyle(
                            color: scheme.onSurface,
                            fontSize: 18,
                            fontWeight: FontWeight.w900)),
                  ])),
              _livePill(),
              const SizedBox(width: 7),
              Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: .05),
                      shape: BoxShape.circle,
                      border: Border.all(color: scheme.outline)),
                  child: LnmNotificationsButton(
                      apiBaseUrl: apiBaseUrl,
                      token: widget.token,
                      color: scheme.onSurface)),
            ]),
            const SizedBox(height: 14),
            if (_loading && _data == null)
              const SizedBox(
                  height: 260,
                  child: Center(child: CircularProgressIndicator()))
            else if (_error != null && _data == null)
              LnmErrorState(message: _error!, onRetry: _load)
            else if (_data != null) ...[
              Container(
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                      colors: [
                        scheme.surface,
                        scheme.primary.withValues(alpha: .12)
                      ],
                      begin: Alignment.topRight,
                      end: Alignment.bottomLeft),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                      color: scheme.primary.withValues(alpha: .24)),
                ),
                child: Column(children: [
                  Row(children: [
                    Expanded(
                        child: Text('إيرادات اليوم',
                            style: TextStyle(
                                color: tokens.muted, fontSize: 10.5))),
                    Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                            color: pctColor.withValues(alpha: .12),
                            borderRadius: BorderRadius.circular(10)),
                        child: Text(
                            delta == 0
                                ? '—'
                                : '${delta > 0 ? '+' : ''}${(yesterday == 0 ? 100 : (delta / yesterday * 100)).toStringAsFixed(1)}%',
                            style: TextStyle(
                                color: pctColor,
                                fontSize: 8.5,
                                fontWeight: FontWeight.w800))),
                  ]),
                  const SizedBox(height: 2),
                  Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text('${today.toStringAsFixed(0)} د.ل',
                            style: const TextStyle(
                                fontSize: 23,
                                fontWeight: FontWeight.w900,
                                letterSpacing: -.6)),
                        const Spacer(),
                        SizedBox(
                            width: 104,
                            height: 34,
                            child: Row(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  for (var i = 0; i < revenues.length; i++)
                                    Expanded(
                                        child: Container(
                                      margin: const EdgeInsets.symmetric(
                                          horizontal: 2),
                                      height: maxV <= 0
                                          ? 3
                                          : 4 + (revenues[i] / maxV) * 30,
                                      decoration: BoxDecoration(
                                          gradient: LinearGradient(
                                              colors: [
                                                scheme.primary,
                                                scheme.secondary
                                              ],
                                              begin: Alignment.topCenter,
                                              end: Alignment.bottomCenter),
                                          borderRadius:
                                              const BorderRadius.vertical(
                                                  top: Radius.circular(3))),
                                      child: i == revenues.length - 1
                                          ? null
                                          : null,
                                    )),
                                ])),
                      ]),
                  const SizedBox(height: 6),
                  Row(children: [
                    Expanded(
                        child: Text('المقارنة بالأمس',
                            style: TextStyle(
                                color: tokens.muted, fontSize: 9.5))),
                    Text(
                        delta == 0
                            ? 'لا تغيير'
                            : '${delta > 0 ? '+' : ''}${delta.toStringAsFixed(0)} د.ل',
                        style: TextStyle(
                            color: delta >= 0
                                ? const Color(0xFF3ED9BF)
                                : const Color(0xFFFF6B81),
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800)),
                  ]),
                ]),
              ),
              const SizedBox(height: 10),
              GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 9,
                  crossAxisSpacing: 9,
                  childAspectRatio: 2.05,
                  children: [
                    _kpi('إجمالي الطلبات', '${_number(orders['total'])}',
                        '${_number(sales['todayOrders'])} اليوم', Icons.receipt_long_outlined, scheme.primary),
                    _kpi('قيد التجهيز', '$processing', '$processing تحتاج متابعة', Icons.local_shipping_outlined, const Color(0xFFE0A03A)),
                    _kpi('مخزون منخفض', '$lowStock', 'يحتاج إعادة طلب', Icons.warning_amber_rounded, const Color(0xFFFF6B81)),
                    _kpi('عملاء نشطون', '${_number(_data?['customers'])}', '${_number(_data?['activeProducts'])} منتجاً', Icons.people_outline_rounded, const Color(0xFF3ED9BF)),
                  ]),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(
                    child: Text('آخر الطلبات',
                        style: TextStyle(
                            color: scheme.onSurface,
                            fontSize: 15,
                            fontWeight: FontWeight.w900))),
                TextButton(
                    onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => OrdersPage(
                                api: widget.api,
                                token: widget.token,
                                onUnauthorized: widget.onUnauthorized))),
                    style: TextButton.styleFrom(
                        foregroundColor: tokens.muted,
                        visualDensity: VisualDensity.compact),
                    child: const Text('الكل ←', style: TextStyle(fontSize: 10.5))),
              ]),
              const SizedBox(height: 4),
              if (recent.isEmpty)
                Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: .03),
                        borderRadius: BorderRadius.circular(14)),
                    child: Text('لا توجد طلبات حتى الآن.',
                        style: TextStyle(color: tokens.muted, fontSize: 11)))
              else
                ...recent
                    .take(3)
                    .whereType<Map>()
                    .map((o) => _orderRow(o)),
              const SizedBox(height: 8),
              InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => InventoryPage(
                            api: widget.api,
                            token: widget.token,
                            onUnauthorized: widget.onUnauthorized))),
                child: Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                      color: const Color(0xFFE0A03A).withValues(alpha: .08),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                          color: const Color(0xFFE0A03A).withValues(alpha: .2))),
                  child: Row(children: [
                    const Icon(Icons.shield_outlined,
                        size: 16, color: Color(0xFFE0A03A)),
                    const SizedBox(width: 7),
                    Expanded(
                        child: Text(
                            '$lowStock منتجاً تحت حد الأمان — راجعي المخزون قبل عرضه.',
                            style: const TextStyle(
                                fontSize: 10,
                                color: Color(0xFFE0A03A)))),
                    const Icon(Icons.chevron_left_rounded,
                        size: 16, color: Color(0xFFE0A03A)),
                  ]),
                ),
              ),
            ],
          ]),
    );
  }

  @override
  Widget build(BuildContext context) => _pulseDashboard(
      Theme.of(context).colorScheme, LunzeraTokens.of(context));

  // ignore: unused_element
  Widget _legacyBuild(BuildContext context) {
    final orders = _data?['orders'] is Map ? _data!['orders'] as Map : <String, dynamic>{};
    final sales = _data?['sales'] is Map ? _data!['sales'] as Map : <String, dynamic>{};
    final recent = _data?['recentOrders'] is List ? _data!['recentOrders'] as List : <dynamic>[];
    return RefreshIndicator(onRefresh: _load, child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 100), children: [
      LnmFadeIn(child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          gradient: LunzeraTokens.of(context).surfaceGradient,
          borderRadius: BorderRadius.all(Radius.circular(20)),
          border: Border.all(color: LunzeraTokens.of(context).primary.withValues(alpha: .28)),
          boxShadow: [
            BoxShadow(
              color: LunzeraTokens.of(context).primary.withValues(alpha: .18),
              blurRadius: 32,
              offset: const Offset(0, 16),
              spreadRadius: -20,
            ),
          ],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [const Icon(Icons.auto_awesome, color: Color(0xFFD4AF37)), const SizedBox(width: 8), Text('مرحباً${widget.userName == null ? '' : '، ${widget.userName}'}', style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold))]),
          const SizedBox(height: 4), const Text('ملخص نشاط متجرك اليوم', style: TextStyle(color: Color(0xFFC9B7C4), fontSize: 12)),
          const SizedBox(height: 16),
          _salesSeries(),
        ]),
      )),
      const SizedBox(height: 14),
      if (_data != null) ...[
        const SizedBox(height: 18), GridView.count(crossAxisCount: 2, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 1.3, children: [
          _metric('إجمالي الطلبات', '${_number(orders['total'])}', Icons.receipt_long, _brand), _metric('طلبات اليوم', '${_number(sales['todayOrders'])}', Icons.today, Colors.deepPurple), _metric('قيد المعالجة', '${_number(orders['processing'])}', Icons.local_shipping_outlined, Colors.orange.shade800), _metric('عملاء نشطون', '${_number(_data!['customers'])}', Icons.people_outline, Colors.teal), _metric('منتجات نشطة', '${_number(_data!['activeProducts'])}', Icons.checkroom_outlined, Colors.indigo), _metric('متغيرات منخفضة المخزون', '${_number(_data!['lowStockVariants'])}', Icons.warning_amber, Colors.red),
        ]),
        const SizedBox(height: 14), Card(child: Padding(padding: const EdgeInsets.all(17), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('المبيعات', style: TextStyle(fontWeight: FontWeight.bold)), const SizedBox(height: 8), Text('${_money(sales['deliveredRevenueLyd']).toStringAsFixed(2)} د.ل', style: const TextStyle(fontSize: 25, fontWeight: FontWeight.bold, color: _brand)), Text('إيرادات الطلبات المسلّمة', style: TextStyle(color: Theme.of(context).colorScheme.onSurface.withValues(alpha: .55), fontSize: 12)), const Divider(height: 24), Text('قيمة طلبات الشهر: ${_money(sales['monthOrderValueLyd']).toStringAsFixed(2)} د.ل')]))),
        const SizedBox(height: 18), const Text('أحدث الطلبات', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)), const SizedBox(height: 8),
        if (recent.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(18), child: Text('لا توجد طلبات حتى الآن.'))),
        ...recent.take(8).whereType<Map>().map((order) => Card(child: ListTile(leading: const CircleAvatar(backgroundColor: Color(0xFFFCE7F0), foregroundColor: _brand, child: Icon(Icons.receipt_long)), title: Text('طلب #${order['orderNumber'] ?? '—'}', style: const TextStyle(fontWeight: FontWeight.w600)), subtitle: Text('${order['customerName'] ?? 'عميل'} · ${_statusLabel('${order['status'] ?? ''}')}'), trailing: Text('${_money(order['totalLyd']).toStringAsFixed(0)} د.ل', style: const TextStyle(fontWeight: FontWeight.bold))))),
      ],
      const SizedBox(height: 20),
    ]));
  }
}

class OrdersPage extends StatefulWidget {
  const OrdersPage({super.key, required this.api, required this.token, required this.onUnauthorized});
  final AdminApi api; final String token; final VoidCallback onUnauthorized;
  @override
  State<OrdersPage> createState() => _OrdersPageState();
}
class _OrdersPageState extends State<OrdersPage> {
  final _search = TextEditingController();
  List<dynamic> _orders = []; bool _loading = true; String? _error; String _status = '';
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final params = <String, String>{'page': '1', 'limit': '50'};
      if (_status.isNotEmpty) params['status'] = _status;
      if (_search.text.trim().isNotEmpty) params['q'] = _search.text.trim();
      final path = Uri(path: '/admin/orders', queryParameters: params).toString();
      final payload = await widget.api.get(path, widget.token), rows = payload['orders'];
      if (rows is! List) throw const AdminApiException('قائمة الطلبات غير صالحة.');
      if (mounted) setState(() => _orders = rows);
    } on AdminApiException catch (error) { if (error.statusCode == 401) widget.onUnauthorized(); if (mounted) setState(() => _error = error.message); }
    on TimeoutException { if (mounted) setState(() => _error = 'انتهت مهلة تحميل الطلبات.'); }
    catch (_) { if (mounted) setState(() => _error = 'تعذر تحميل الطلبات.'); }
    finally { if (mounted) setState(() => _loading = false); }
  }
  @override
  void dispose() { _search.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => Column(children: [
    Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 8), child: Column(children: [
      TextField(controller: _search, textInputAction: TextInputAction.search, onSubmitted: (_) => _load(), decoration: InputDecoration(hintText: 'ابحث برقم الطلب أو اسم العميل أو الهاتف', prefixIcon: const Icon(Icons.search), suffixIcon: IconButton(onPressed: () { _search.clear(); _load(); }, icon: const Icon(Icons.clear)), border: const OutlineInputBorder(), isDense: true)), const SizedBox(height: 10),
      DropdownButtonFormField<String>(value: _status, decoration: const InputDecoration(labelText: 'تصفية حسب الحالة', border: OutlineInputBorder(), isDense: true), items: const [DropdownMenuItem(value: '', child: Text('كل الحالات')), DropdownMenuItem(value: 'pending', child: Text('بانتظار التأكيد')), DropdownMenuItem(value: 'confirmed', child: Text('مؤكد')), DropdownMenuItem(value: 'preparing', child: Text('قيد التجهيز')), DropdownMenuItem(value: 'ready_for_delivery', child: Text('جاهز للتوصيل')), DropdownMenuItem(value: 'out_for_delivery', child: Text('خرج للتوصيل')), DropdownMenuItem(value: 'delivered', child: Text('تم التسليم')), DropdownMenuItem(value: 'cancelled', child: Text('ملغي')), DropdownMenuItem(value: 'failed_delivery', child: Text('تعذر التسليم'))], onChanged: (value) { setState(() => _status = value ?? ''); _load(); }),
    ])),
    Expanded(child: RefreshIndicator(onRefresh: _load, child: _loading && _orders.isEmpty ? const Center(child: CircularProgressIndicator()) : _error != null && _orders.isEmpty ? ListView(children: [const SizedBox(height: 70), LnmErrorState(message: _error!, onRetry: _load)]) : _orders.isEmpty ? ListView(children: const [SizedBox(height: 70), LnmEmptyState(message: 'لا توجد طلبات مطابقة.', icon: Icons.receipt_long_outlined)]) : ListView.builder(padding: const EdgeInsets.fromLTRB(12, 4, 12, 18), itemCount: _orders.length, itemBuilder: (context, index) {
      final order = _orders[index]; if (order is! Map) return const SizedBox.shrink();
      final rawTotal = order['totalLyd']; final total = rawTotal is num ? rawTotal.toDouble() : double.tryParse('$rawTotal') ?? 0;
      return Card(child: ListTile(onTap: () async { final id = order['id']; if (id is! String || id.isEmpty) return; await Navigator.of(context).push(MaterialPageRoute(builder: (_) => OrderDetailsPage(api: widget.api, token: widget.token, orderId: id, onUnauthorized: widget.onUnauthorized))); if (mounted) _load(); }, leading: const CircleAvatar(backgroundColor: Color(0xFFFCE7F0), foregroundColor: _brand, child: Icon(Icons.shopping_bag_outlined)), title: Text('طلب #${order['orderNumber'] ?? '—'}', style: const TextStyle(fontWeight: FontWeight.bold)), subtitle: Text('${order['customerName'] ?? 'عميل'}\n${_statusLabel('${order['status'] ?? ''}')} · ${order['phone'] ?? ''}'), isThreeLine: true, trailing: Row(mainAxisSize: MainAxisSize.min, children: [Text('${total.toStringAsFixed(2)} د.ل', style: const TextStyle(fontWeight: FontWeight.bold, color: _brand)), const SizedBox(width: 6), const Icon(Icons.chevron_left)])));
    }))),
  ]);
}




class StaffPage extends StatefulWidget {
  const StaffPage({super.key, required this.api, required this.token, required this.userType, required this.onUnauthorized});
  final AdminApi api; final String token; final String? userType; final VoidCallback onUnauthorized;
  @override
  State<StaffPage> createState() => _StaffPageState();
}

class _StaffPageState extends State<StaffPage> {
  List<dynamic> _staff = []; bool _loading = true, _creating = false; String? _error;
  bool get _isOwner => widget.userType == 'admin';
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final payload = await widget.api.get('/admin/staff', widget.token), rows = payload['staff'];
      if (rows is! List) throw const AdminApiException('قائمة الموظفين غير صالحة.');
      if (mounted) setState(() => _staff = rows);
    } on AdminApiException catch (e) { if (e.statusCode == 401) widget.onUnauthorized(); if (mounted) setState(() => _error = e.message); }
    on TimeoutException { if (mounted) setState(() => _error = 'انتهت مهلة تحميل الموظفين.'); }
    catch (_) { if (mounted) setState(() => _error = 'تعذر تحميل الموظفين.'); }
    finally { if (mounted) setState(() => _loading = false); }
  }
  Future<void> _create() async {
    final form = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => const _CreateStaffDialog());
    if (form == null || !mounted) return;
    setState(() => _creating = true);
    try {
      await widget.api.post('/admin/staff', widget.token, form);
      if (mounted) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم إنشاء حساب الموظف بنجاح.'))); await _load(); }
    } on AdminApiException catch (e) { if (e.statusCode == 401) widget.onUnauthorized(); if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message))); }
    on TimeoutException { if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('انتهت مهلة إنشاء الحساب.'))); }
    catch (_) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر إنشاء حساب الموظف.'))); }
    finally { if (mounted) setState(() => _creating = false); }
  }
  String _role(dynamic value) => {'admin':'مدير النظام','staff':'موظف إدارة','courier':'مندوب توصيل'}['$value'] ?? 'غير معروف';
  @override
  Widget build(BuildContext context) => Column(children: [
    Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 8), child: Row(children: [Expanded(child: Text('حسابات الإدارة والتوصيل (${_staff.length})', style: const TextStyle(fontWeight: FontWeight.w600))), if (_isOwner) FilledButton.icon(onPressed: _creating ? null : _create, icon: const Icon(Icons.person_add_alt_1), label: const Text('إضافة موظف'))])),
    if (!_isOwner) const Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 8), child: Align(alignment: Alignment.centerRight, child: Text('عرض الموظفين متاح، وإنشاء الحسابات لمالك النظام فقط.', style: TextStyle(fontSize: 12, color: Colors.black54)))),
    Expanded(child: RefreshIndicator(onRefresh: _load, child: _loading && _staff.isEmpty ? const Center(child: CircularProgressIndicator()) : _error != null && _staff.isEmpty ? ListView(children: [const SizedBox(height: 90), Center(child: Text(_error!)), Center(child: TextButton(onPressed: _load, child: const Text('إعادة المحاولة')))]) : _staff.isEmpty ? ListView(children: const [SizedBox(height: 90), Center(child: Text('لا توجد حسابات موظفين.'))]) : ListView.separated(padding: const EdgeInsets.fromLTRB(12, 4, 12, 18), itemCount: _staff.length, separatorBuilder: (_, __) => const SizedBox(height: 4), itemBuilder: (_, i) {
      final person = _staff[i]; if (person is! Map) return const SizedBox.shrink();
      final active = person['isActive'] == true;
      return Card(child: ListTile(leading: CircleAvatar(backgroundColor: const Color(0xFFFCE7F0), foregroundColor: _brand, child: Icon(person['userType'] == 'courier' ? Icons.delivery_dining : Icons.badge_outlined)), title: Text('${person['fullName'] ?? 'موظف'}', style: const TextStyle(fontWeight: FontWeight.w600)), subtitle: Text('${_role(person['userType'])} · ${person['phone'] ?? person['email'] ?? 'لا توجد بيانات اتصال'}\n${active ? 'الحساب نشط' : 'الحساب موقوف'}'), isThreeLine: true, trailing: Icon(active ? Icons.check_circle : Icons.pause_circle, color: active ? Colors.green : Colors.orange)));
    })))
  ]);
}

class _CreateStaffDialog extends StatefulWidget {
  const _CreateStaffDialog();
  @override
  State<_CreateStaffDialog> createState() => _CreateStaffDialogState();
}
class _CreateStaffDialogState extends State<_CreateStaffDialog> {
  final _key = GlobalKey<FormState>(); final _name = TextEditingController(), _phone = TextEditingController(), _email = TextEditingController(), _password = TextEditingController();
  String _role = 'staff'; bool _hide = true;
  @override
  void dispose() { _name.dispose(); _phone.dispose(); _email.dispose(); _password.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => Directionality(textDirection: TextDirection.rtl, child: AlertDialog(title: const Text('إنشاء حساب موظف'), content: SingleChildScrollView(child: Form(key: _key, child: Column(mainAxisSize: MainAxisSize.min, children: [
    TextFormField(controller: _name, decoration: const InputDecoration(labelText: 'الاسم الكامل'), validator: (v) => v == null || v.trim().length < 2 ? 'أدخل اسماً صحيحاً.' : null),
    TextFormField(controller: _phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'رقم الهاتف (اختياري)')),
    TextFormField(controller: _email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'البريد الإلكتروني (اختياري)'), validator: (v) => v != null && v.trim().isNotEmpty && !v.contains('@') ? 'البريد الإلكتروني غير صحيح.' : null),
    DropdownButtonFormField<String>(value: _role, decoration: const InputDecoration(labelText: 'الدور'), items: const [DropdownMenuItem(value: 'staff', child: Text('موظف إدارة')), DropdownMenuItem(value: 'courier', child: Text('مندوب توصيل'))], onChanged: (v) => setState(() => _role = v ?? 'staff')),
    TextFormField(controller: _password, obscureText: _hide, decoration: InputDecoration(labelText: 'كلمة المرور (10 أحرف على الأقل)', suffixIcon: IconButton(onPressed: () => setState(() => _hide = !_hide), icon: Icon(_hide ? Icons.visibility : Icons.visibility_off))), validator: (v) => v == null || v.length < 10 ? 'كلمة المرور يجب ألا تقل عن 10 أحرف.' : null),
    const SizedBox(height: 6), const Text('يجب إدخال رقم هاتف أو بريد إلكتروني واحد على الأقل.', style: TextStyle(fontSize: 11, color: Colors.black54)),
  ]))), actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')), FilledButton(onPressed: () { if (!_key.currentState!.validate()) return; if (_phone.text.trim().isEmpty && _email.text.trim().isEmpty) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('أدخل رقم الهاتف أو البريد الإلكتروني.'))); return; } Navigator.pop(context, {'fullName':_name.text.trim(),'phone':_phone.text.trim().isEmpty?null:_phone.text.trim(),'email':_email.text.trim().isEmpty?null:_email.text.trim(),'password':_password.text,'userType':_role}); }, child: const Text('إنشاء الحساب'))]));
}

class CustomersPage extends StatefulWidget {
  const CustomersPage({super.key, required this.api, required this.token, required this.onUnauthorized});
  final AdminApi api; final String token; final VoidCallback onUnauthorized;
  @override
  State<CustomersPage> createState() => _CustomersPageState();
}

class _CustomersPageState extends State<CustomersPage> {
  final _search = TextEditingController();
  List<dynamic> _customers = [];
  bool _loading = true;
  String? _error;
  int _page = 1, _total = 0;
  Timer? _debounce;

  @override
  void initState() { super.initState(); _load(); }
  @override
  void dispose() { _debounce?.cancel(); _search.dispose(); super.dispose(); }

  Future<void> _load({bool reset = false}) async {
    if (reset) _page = 1;
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final query = Uri(queryParameters: {'page': '$_page', 'limit': '25', if (_search.text.trim().isNotEmpty) 'q': _search.text.trim()}).query;
      final payload = await widget.api.get('/admin/customers?$query', widget.token);
      final rows = payload['customers']; final pagination = payload['pagination'];
      if (rows is! List) throw const AdminApiException('قائمة العملاء غير مكتملة.');
      if (mounted) setState(() { _customers = rows; _total = pagination is Map && pagination['total'] is num ? (pagination['total'] as num).toInt() : rows.length; });
    } on AdminApiException catch (e) { if (e.statusCode == 401) widget.onUnauthorized(); if (mounted) setState(() => _error = e.message); }
    on TimeoutException { if (mounted) setState(() => _error = 'انتهت مهلة تحميل العملاء.'); }
    catch (_) { if (mounted) setState(() => _error = 'تعذر تحميل قائمة العملاء.'); }
    finally { if (mounted) setState(() => _loading = false); }
  }

  Future<void> _openCustomer(Map customer) async {
    final id = customer['id']; if (id is! String || id.isEmpty) return;
    await showModalBottomSheet<void>(context: context, isScrollControlled: true, useSafeArea: true, builder: (sheetContext) => CustomerDetailsSheet(api: widget.api, token: widget.token, customerId: id, onUnauthorized: widget.onUnauthorized));
  }

  @override
  Widget build(BuildContext context) => Column(children: [
    Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 8), child: TextField(controller: _search, onChanged: (_) { _debounce?.cancel(); _debounce = Timer(const Duration(milliseconds: 350), () => _load(reset: true)); }, decoration: InputDecoration(hintText: 'ابحث بالاسم أو الهاتف أو البريد', prefixIcon: const Icon(Icons.search), suffixIcon: IconButton(onPressed: () { _search.clear(); _load(reset: true); }, icon: const Icon(Icons.close)), border: const OutlineInputBorder(), isDense: true))),
    Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4), child: Row(children: [Text('العملاء: $_total', style: const TextStyle(fontWeight: FontWeight.w600)), const Spacer(), IconButton(onPressed: _loading ? null : () => _load(), icon: const Icon(Icons.refresh))])),
    Expanded(child: _loading && _customers.isEmpty ? const Center(child: CircularProgressIndicator()) : _error != null && _customers.isEmpty ? _CustomerMessage(message: _error!, onRetry: () => _load()) : RefreshIndicator(onRefresh: () => _load(reset: true), child: _customers.isEmpty ? ListView(children: const [SizedBox(height: 90), Icon(Icons.people_outline, size: 48, color: Colors.black38), SizedBox(height: 12), Center(child: Text('لا يوجد عملاء مطابقون للبحث.'))]) : ListView.separated(padding: const EdgeInsets.fromLTRB(12, 4, 12, 16), itemCount: _customers.length + 1, separatorBuilder: (_, __) => const SizedBox(height: 4), itemBuilder: (context, index) {
      if (index == _customers.length) return Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [IconButton(onPressed: _page > 1 && !_loading ? () { _page--; _load(); } : null, icon: const Icon(Icons.chevron_right)), Text('صفحة $_page'), IconButton(onPressed: _customers.length == 25 && _page * 25 < _total && !_loading ? () { _page++; _load(); } : null, icon: const Icon(Icons.chevron_left))]));
      final c = _customers[index]; if (c is! Map) return const SizedBox.shrink();
      final active = c['isActive'] == true;
      return Card(child: ListTile(onTap: () => _openCustomer(c), leading: CircleAvatar(backgroundColor: const Color(0xFFFCE7F0), foregroundColor: _brand, child: Text('${(c['fullName'] ?? 'ع').toString().trim().isNotEmpty ? (c['fullName'] ?? 'ع').toString().trim()[0] : 'ع'}')), title: Text('${c['fullName'] ?? 'عميل'}', style: const TextStyle(fontWeight: FontWeight.w600)), subtitle: Text('${c['phone'] ?? c['email'] ?? 'لا توجد بيانات اتصال'}\n${c['orderCount'] ?? 0} طلب · ${(c['totalSpentLyd'] is num ? (c['totalSpentLyd'] as num).toStringAsFixed(2) : '0.00')} د.ل'), isThreeLine: true, trailing: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(active ? Icons.check_circle : Icons.pause_circle, color: active ? Colors.green : Colors.orange, size: 19), const Icon(Icons.chevron_left)])));
    })))
  ]);
}

class CustomerDetailsSheet extends StatefulWidget {
  const CustomerDetailsSheet({super.key, required this.api, required this.token, required this.customerId, required this.onUnauthorized});
  final AdminApi api; final String token; final String customerId; final VoidCallback onUnauthorized;
  @override
  State<CustomerDetailsSheet> createState() => _CustomerDetailsSheetState();
}

class _CustomerDetailsSheetState extends State<CustomerDetailsSheet> {
  Map<String, dynamic>? _customer; List<dynamic> _orders = []; bool _loading = true; String? _error;
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    try { final data = await widget.api.get('/admin/customers/${widget.customerId}', widget.token); final c = data['customer']; if (c is! Map<String,dynamic>) throw const AdminApiException('تفاصيل العميل غير مكتملة.'); if (mounted) setState(() { _customer = c; _orders = data['orders'] is List ? data['orders'] as List : []; }); }
    on AdminApiException catch (e) { if (e.statusCode == 401) widget.onUnauthorized(); if (mounted) setState(() => _error = e.message); }
    on TimeoutException { if (mounted) setState(() => _error = 'انتهت مهلة تحميل تفاصيل العميل.'); }
    catch (_) { if (mounted) setState(() => _error = 'تعذر تحميل تفاصيل العميل.'); }
    finally { if (mounted) setState(() => _loading = false); }
  }
  String _date(dynamic value) { final parsed = DateTime.tryParse('$value'); return parsed == null ? '—' : '${parsed.year}/${parsed.month.toString().padLeft(2,'0')}/${parsed.day.toString().padLeft(2,'0')}'; }
  String _status(dynamic value) => {'pending':'قيد الانتظار','confirmed':'تم التأكيد','preparing':'قيد التجهيز','ready_for_delivery':'جاهز للتوصيل','out_for_delivery':'في الطريق','delivered':'تم التسليم','cancelled':'ملغي','failed_delivery':'تعذر التسليم'}['$value'] ?? '$value';
  @override
  Widget build(BuildContext context) => Directionality(textDirection: TextDirection.rtl, child: SizedBox(height: MediaQuery.sizeOf(context).height * .86, child: _loading ? const Center(child: CircularProgressIndicator()) : _error != null ? _CustomerMessage(message: _error!, onRetry: () => _load()) : _customer == null ? const SizedBox.shrink() : ListView(padding: const EdgeInsets.all(18), children: [
    Center(child: Container(width: 42, height: 4, decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(4)))), const SizedBox(height: 18),
    Text('${_customer!['fullName'] ?? 'العميل'}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)), const SizedBox(height: 8),
    _detail(Icons.phone_outlined, '${_customer!['phone'] ?? 'لا يوجد رقم هاتف'}'), _detail(Icons.email_outlined, '${_customer!['email'] ?? 'لا يوجد بريد إلكتروني'}'), _detail(Icons.calendar_today_outlined, 'تاريخ التسجيل: ${_date(_customer!['createdAt'])}'),
    const SizedBox(height: 12), Wrap(spacing: 8, runSpacing: 8, children: [ _stat('كل الطلبات', '${_customer!['orderCount'] ?? 0}'), _stat('المسلّمة', '${_customer!['deliveredOrders'] ?? 0}'), _stat('إجمالي المشتريات', '${(_customer!['totalSpentLyd'] is num ? (_customer!['totalSpentLyd'] as num).toStringAsFixed(2) : '0.00')} د.ل') ]),
    const SizedBox(height: 20), const Text('آخر الطلبات', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)), const SizedBox(height: 8),
    if (_orders.isEmpty) const Text('لا توجد طلبات لهذا العميل.') else ..._orders.whereType<Map>().map((o) => Card(child: ListTile(leading: const Icon(Icons.receipt_long, color: _brand), title: Text('طلب #${o['orderNumber'] ?? '—'}'), subtitle: Text('${_status(o['status'])} · ${_date(o['createdAt'])}'), trailing: Text('${o['totalLyd'] ?? 0} د.ل', style: const TextStyle(fontWeight: FontWeight.bold))))),
  ])));
  Widget _detail(IconData icon, String value) => Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Row(children: [Icon(icon, size: 19, color: Colors.black54), const SizedBox(width: 10), Expanded(child: Text(value))]));
  Widget _stat(String label, String value) => Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: const Color(0xFFFCE7F0), borderRadius: BorderRadius.circular(12)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label, style: const TextStyle(fontSize: 11, color: Colors.black54)), const SizedBox(height: 4), Text(value, style: const TextStyle(fontWeight: FontWeight.bold))]));
}

class _CustomerMessage extends StatelessWidget {
  const _CustomerMessage({required this.message, required this.onRetry});
  final String message; final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.info_outline, size: 38, color: Colors.black45), const SizedBox(height: 10), Text(message, textAlign: TextAlign.center), const SizedBox(height: 12), OutlinedButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة'))])));
}

class InventoryPage extends StatefulWidget {
  const InventoryPage({super.key, required this.api, required this.token, required this.onUnauthorized});
  final AdminApi api; final String token; final VoidCallback onUnauthorized;
  @override
  State<InventoryPage> createState() => _InventoryPageState();
}
class _InventoryPageState extends State<InventoryPage> {
  final _search = TextEditingController();
  List<dynamic> _items = []; bool _loading = true, _lowOnly = false; String? _error;
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final payload = await widget.api.get('/admin/inventory', widget.token);
      final rows = payload['items'];
      if (rows is! List) throw const AdminApiException('قائمة المخزون غير صالحة.');
      if (mounted) setState(() => _items = rows);
    } on AdminApiException catch (e) { if (e.statusCode == 401) widget.onUnauthorized(); if (mounted) setState(() => _error = e.message); }
    on TimeoutException { if (mounted) setState(() => _error = 'انتهت مهلة تحميل المخزون.'); }
    catch (_) { if (mounted) setState(() => _error = 'تعذر تحميل بيانات المخزون.'); }
    finally { if (mounted) setState(() => _loading = false); }
  }
  int _stock(dynamic value) => value is num ? value.toInt() : int.tryParse('$value') ?? 0;
  List<Map<String, dynamic>> get _visible => _items.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).where((e) {
    final q = _search.text.trim().toLowerCase();
    final matches = q.isEmpty || ['productName', 'sku', 'color', 'size'].any((k) => '${e[k] ?? ''}'.toLowerCase().contains(q));
    return matches && (!_lowOnly || _stock(e['stock']) <= 5);
  }).toList();
  Future<void> _adjust(Map<String, dynamic> item) async {
    final quantity = TextEditingController(text: '${_stock(item['stock'])}');
    final reason = TextEditingController(); final formKey = GlobalKey<FormState>();
    final confirmed = await showDialog<bool>(context: context, builder: (dialogContext) => Directionality(textDirection: TextDirection.rtl, child: AlertDialog(
      title: const Text('تعديل كمية المخزون'),
      content: Form(key: formKey, child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('${item['productName'] ?? 'منتج'} · ${item['color'] ?? '—'} · ${item['size'] ?? '—'}'), const SizedBox(height: 14),
        TextFormField(controller: quantity, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'الكمية الجديدة', border: OutlineInputBorder()), validator: (v) { final n = double.tryParse(v ?? ''); return n == null || !n.isFinite || n < 0 || n > 1000000 ? 'أدخل كمية من 0 إلى 1,000,000.' : null; }),
        const SizedBox(height: 10), TextFormField(controller: reason, maxLength: 240, maxLines: 2, decoration: const InputDecoration(labelText: 'سبب التعديل', border: OutlineInputBorder()), validator: (v) => (v == null || v.trim().length < 3) ? 'اكتب سبباً لا يقل عن 3 أحرف.' : null),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')), FilledButton(onPressed: () { if (formKey.currentState!.validate()) Navigator.pop(dialogContext, true); }, child: const Text('حفظ التعديل'))],
    )));
    if (confirmed != true) { quantity.dispose(); reason.dispose(); return; }
    try {
      await widget.api.post('/admin/inventory/${item['variantId']}/adjust', widget.token, {'quantity': double.parse(quantity.text), 'reason': reason.text.trim()});
      if (mounted) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم تحديث المخزون وتسجيل الحركة.'))); await _load(); }
    } on AdminApiException catch (e) { if (e.statusCode == 401) widget.onUnauthorized(); if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message))); }
    on TimeoutException { if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('انتهت مهلة تعديل المخزون. تحقق من الكمية قبل إعادة المحاولة.'))); }
    catch (_) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر تعديل المخزون.'))); }
    quantity.dispose(); reason.dispose();
  }
  @override
  void dispose() { _search.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    final rows = _visible; final lowCount = _items.whereType<Map>().where((e) => _stock(e['stock']) <= 5).length;
    return Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(14, 14, 14, 8), child: Column(children: [
        Row(children: [Expanded(child: _summary('إجمالي المتغيرات', '${_items.length}', Icons.inventory_2_outlined, Colors.indigo)), const SizedBox(width: 8), Expanded(child: _summary('مخزون منخفض (≤ 5)', '$lowCount', Icons.warning_amber_rounded, Colors.deepOrange))]),
        const SizedBox(height: 12), TextField(controller: _search, onChanged: (_) => setState(() {}), decoration: InputDecoration(hintText: 'ابحث بالمنتج أو SKU أو اللون أو المقاس', prefixIcon: const Icon(Icons.search), suffixIcon: IconButton(onPressed: () { _search.clear(); setState(() {}); }, icon: const Icon(Icons.clear)), border: const OutlineInputBorder(), isDense: true)),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('عرض المخزون المنخفض فقط'), value: _lowOnly, onChanged: (v) => setState(() => _lowOnly = v)),
      ])),
      Expanded(child: RefreshIndicator(onRefresh: _load, child: _loading && _items.isEmpty ? const Center(child: CircularProgressIndicator()) : _error != null && _items.isEmpty ? ListView(children: [const SizedBox(height: 80), Center(child: Text(_error!)), Center(child: TextButton(onPressed: _load, child: const Text('إعادة المحاولة')))]) : rows.isEmpty ? ListView(children: [const SizedBox(height: 90), Center(child: Text(_error ?? 'لا توجد عناصر مطابقة.'))]) : ListView.builder(padding: const EdgeInsets.fromLTRB(12, 4, 12, 18), itemCount: rows.length, itemBuilder: (context, index) {
        final item = rows[index], stock = _stock(item['stock']); final low = stock <= 5;
        return Card(child: ListTile(isThreeLine: true, leading: CircleAvatar(backgroundColor: (low ? Colors.deepOrange : Colors.teal).withOpacity(.10), foregroundColor: low ? Colors.deepOrange : Colors.teal, child: Icon(low ? Icons.warning_amber : Icons.inventory_2_outlined)), title: Text('${item['productName'] ?? 'منتج'}', style: const TextStyle(fontWeight: FontWeight.bold)), subtitle: Text('SKU: ${item['sku'] ?? '—'}\n${item['color'] ?? '—'} · ${item['size'] ?? '—'}'), trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [Text('$stock قطعة', style: TextStyle(fontWeight: FontWeight.bold, color: low ? Colors.deepOrange : Colors.teal, fontSize: 16)), TextButton(onPressed: () => _adjust(item), child: const Text('تعديل'))])));
      }))),
    ]);
  }
  Widget _summary(String title, String value, IconData icon, Color color) => Card(child: Padding(padding: const EdgeInsets.all(12), child: Row(children: [Icon(icon, color: color), const SizedBox(width: 8), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)), Text(title, style: const TextStyle(fontSize: 11, color: Colors.black54))]))])));
}


class ProductsPage extends StatefulWidget {
  const ProductsPage({super.key, required this.api, required this.token, required this.onUnauthorized});
  final AdminApi api; final String token; final VoidCallback onUnauthorized;
  @override
  State<ProductsPage> createState() => _ProductsPageState();
}

class _ProductsPageState extends State<ProductsPage> {
  final _search = TextEditingController();
  List<Map<String, dynamic>> _products = [], _categories = [];
  bool _loading = true, _activeOnly = false; String? _categoryFilter, _error;
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final results = await Future.wait([
        widget.api.get('/products?includeInactive=true&limit=60', widget.token),
        widget.api.get('/categories', widget.token),
      ]);
      final rows = results[0]['products'], cats = results[1]['categories'];
      if (rows is! List || cats is! List) throw const AdminApiException('بيانات المنتجات أو التصنيفات غير صالحة.');
      if (mounted) setState(() {
        _products = rows.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _categories = cats.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      });
    } on AdminApiException catch (e) { if (e.statusCode == 401) widget.onUnauthorized(); if (mounted) setState(() => _error = e.message); }
    on TimeoutException { if (mounted) setState(() => _error = 'انتهت مهلة تحميل المنتجات.'); }
    catch (_) { if (mounted) setState(() => _error = 'تعذر تحميل المنتجات.'); }
    finally { if (mounted) setState(() => _loading = false); }
  }
  List<Map<String, dynamic>> get _visible {
    final q = _search.text.trim().toLowerCase();
    return _products.where((p) {
      final match = q.isEmpty || ['nameAr','nameEn','sku'].any((k) => '${p[k] ?? ''}'.toLowerCase().contains(q));
      return match && (!_activeOnly || p['isActive'] == true) && (_categoryFilter == null || p['categoryId'] == _categoryFilter);
    }).toList();
  }
  String _categoryName(dynamic id) {
    for (final c in _categories) { if (c['id'] == id) return '${c['nameAr'] ?? '—'}'; }
    return 'بدون تصنيف';
  }
  bool _matchesImageSignature(List<int> bytes, String contentType) {
    bool has(int offset, List<int> signature) => bytes.length >= offset + signature.length &&
        List.generate(signature.length, (i) => bytes[offset + i] == signature[i]).every((v) => v);
    switch (contentType) {
      case 'image/jpeg': return has(0, [0xFF, 0xD8, 0xFF]);
      case 'image/png': return has(0, [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
      case 'image/webp': return has(0, [0x52, 0x49, 0x46, 0x46]) && has(8, [0x57, 0x45, 0x42, 0x50]);
      case 'image/avif': return has(4, [0x66, 0x74, 0x79, 0x70]) && (has(8, [0x61, 0x76, 0x69, 0x66]) || has(8, [0x61, 0x76, 0x69, 0x73]));
      default: return false;
    }
  }
  Future<void> _editProduct([Map<String, dynamic>? product]) async {
    final sku = TextEditingController(text: '${product?['sku'] ?? ''}');
    final nameAr = TextEditingController(text: '${product?['nameAr'] ?? ''}');
    final nameEn = TextEditingController(text: '${product?['nameEn'] ?? ''}');
    final descAr = TextEditingController(text: '${product?['descriptionAr'] ?? ''}');
    final descEn = TextEditingController(text: '${product?['descriptionEn'] ?? ''}');
    final price = TextEditingController(text: '${product?['priceLyd'] ?? ''}');
    final compare = TextEditingController(text: '${product?['compareAtPriceLyd'] ?? ''}');
    final images = TextEditingController(text: ((product?['images'] as List?) ?? []).map((e) => e is Map ? '${e['url'] ?? ''}' : '').where((e) => e.isNotEmpty).join('\n'));
    String? categoryId = product?['categoryId'] as String?;
    bool active = product?['isActive'] != false;
    bool uploadingImage = false;
    final picker = ImagePicker();
    final key = GlobalKey<FormState>();
    final save = await showDialog<bool>(context: context, builder: (dialogContext) => StatefulBuilder(builder: (context, refresh) => Directionality(textDirection: TextDirection.rtl, child: AlertDialog(
      title: Text(product == null ? 'إضافة منتج' : 'تعديل المنتج'),
      content: SizedBox(width: 520, child: SingleChildScrollView(child: Form(key: key, child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextFormField(controller: nameAr, decoration: const InputDecoration(labelText: 'اسم المنتج بالعربية *'), validator: (v) => v == null || v.trim().length < 2 ? 'الاسم العربي مطلوب.' : null),
        TextFormField(controller: nameEn, decoration: const InputDecoration(labelText: 'الاسم بالإنجليزية')),
        TextFormField(controller: sku, decoration: const InputDecoration(labelText: 'SKU')),
        DropdownButtonFormField<String>(value: categoryId, decoration: const InputDecoration(labelText: 'التصنيف'), items: [const DropdownMenuItem(value: null, child: Text('بدون تصنيف')), ..._categories.map((c) => DropdownMenuItem<String>(value: c['id'] as String, child: Text('${c['nameAr']}')))], onChanged: (v) => refresh(() => categoryId = v)),
        TextFormField(controller: price, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'السعر بالدينار الليبي *'), validator: (v) { final n = double.tryParse(v ?? ''); return n == null || !n.isFinite || n < 0 ? 'أدخل سعراً صحيحاً.' : null; }),
        TextFormField(controller: compare, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'السعر قبل الخصم')),
        TextFormField(controller: descAr, maxLines: 3, decoration: const InputDecoration(labelText: 'الوصف بالعربية')),
        TextFormField(controller: descEn, maxLines: 3, decoration: const InputDecoration(labelText: 'الوصف بالإنجليزية')),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(onPressed: uploadingImage ? null : () async {
            final picked = await _chooseMedia(images.text.split('\n').where((e) => e.trim().isNotEmpty).toList());
            if (picked != null) refresh(() => images.text = picked.join('\n'));
          }, icon: const Icon(Icons.photo_library_outlined), label: const Text('مكتبة الوسائط')),
          OutlinedButton.icon(onPressed: uploadingImage ? null : () async {
            final existing = images.text.split('\n').where((e) => e.trim().isNotEmpty).length;
            if (existing >= 12) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('وصلت إلى الحد الأقصى وهو 12 صورة.'))); return; }
            try {
              final file = await picker.pickImage(source: ImageSource.gallery, imageQuality: 92);
              if (file == null) return;
              final extension = file.name.toLowerCase().split('.').last;
              const types = {'jpg':'image/jpeg','jpeg':'image/jpeg','png':'image/png','webp':'image/webp','avif':'image/avif'};
              final contentType = types[extension];
              if (contentType == null) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('الصيغ المدعومة: JPEG وPNG وWebP وAVIF.'))); return; }
              final bytes = await file.readAsBytes();
              if (bytes.isEmpty || bytes.length > 4 * 1024 * 1024) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('حجم الصورة يجب ألا يتجاوز 4 ميغابايت.'))); return; }
              if (!_matchesImageSignature(bytes, contentType)) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('محتوى الملف لا يطابق صيغة الصورة المحددة.'))); return; }
              refresh(() => uploadingImage = true);
              final uploaded = await widget.api.post('/admin/media/upload', widget.token, {'fileName': file.name, 'contentType': contentType, 'dataBase64': base64Encode(bytes)});
              final mediaId = uploaded['id'];
              if (mediaId == null) throw const AdminApiException('لم يستلم التطبيق رابط رفع صالحاً.');
              final publicUrl = '$apiBaseUrl/media/$mediaId';
              if (mounted) refresh(() { images.text = [...images.text.split('\n').where((e) => e.trim().isNotEmpty), publicUrl].join('\n'); uploadingImage = false; });
              if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم رفع الصورة وإضافتها للمنتج.')));
            } on AdminApiException catch (e) {
              if (e.statusCode == 401) widget.onUnauthorized();
              if (mounted) { refresh(() => uploadingImage = false); ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message))); }
            } on TimeoutException {
              if (mounted) { refresh(() => uploadingImage = false); ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('انتهت مهلة رفع الصورة. تحقق من المكتبة قبل إعادة المحاولة.'))); }
            } catch (_) {
              if (mounted) { refresh(() => uploadingImage = false); ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر اختيار الصورة أو رفعها.'))); }
            }
          }, icon: uploadingImage ? const SizedBox(width: 16,height: 16,child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.upload_file), label: Text(uploadingImage ? 'جارٍ الرفع...' : 'رفع من الجهاز')),
        ]),
        TextFormField(controller: images, minLines: 2, maxLines: 5, decoration: const InputDecoration(labelText: 'روابط الصور المختارة (حتى 12)')),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('المنتج ظاهر في المتجر'), value: active, onChanged: (v) => refresh(() => active = v)),
      ])))),
      actions: [TextButton(onPressed: uploadingImage ? null : () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')), FilledButton(onPressed: uploadingImage ? null : () { if (key.currentState!.validate()) Navigator.pop(dialogContext, true); }, child: const Text('حفظ'))],
    ))));
    if (save == true) {
      final p = double.parse(price.text), cp = compare.text.trim().isEmpty ? null : double.tryParse(compare.text.trim());
      final imageList = images.text.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
      final validImages = imageList.length <= 12 && imageList.every((u) { final uri = Uri.tryParse(u); return uri != null && (uri.scheme == 'https' || uri.scheme == 'http') && uri.host.isNotEmpty; });
      if (!validImages || (compare.text.trim().isNotEmpty && (cp == null || !cp.isFinite || cp < 0))) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تحقق من روابط الصور وسعر المقارنة.')));
      } else {
        final body = <String, dynamic>{'sku': sku.text.trim().isEmpty ? null : sku.text.trim(), 'nameAr': nameAr.text.trim(), 'nameEn': nameEn.text.trim().isEmpty ? null : nameEn.text.trim(), 'descriptionAr': descAr.text.trim().isEmpty ? null : descAr.text.trim(), 'descriptionEn': descEn.text.trim().isEmpty ? null : descEn.text.trim(), 'categoryId': categoryId, 'priceLyd': p, 'compareAtPriceLyd': cp, 'isActive': active, 'images': imageList};
        try {
          if (product == null) { await widget.api.post('/products', widget.token, body); }
          else { await widget.api.put('/products/${product['id']}', widget.token, body); }
          if (mounted) { ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(product == null ? 'تمت إضافة المنتج.' : 'تم تحديث المنتج.'))); await _load(); }
        } on AdminApiException catch (e) { if (e.statusCode == 401) widget.onUnauthorized(); if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message))); }
        on TimeoutException { if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('انتهت مهلة الحفظ. تحقق من المنتج قبل إعادة المحاولة.'))); }
        catch (_) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر حفظ المنتج.'))); }
      }
    }
    for (final c in [sku,nameAr,nameEn,descAr,descEn,price,compare,images]) { c.dispose(); }
  }
  Future<List<String>?> _chooseMedia(List<String> current) async {
    try {
      final firstPage = await widget.api.get('/admin/media?limit=30', widget.token);
      final firstItems = firstPage['items'];
      if (firstItems is! List) throw const AdminApiException('استجابة مكتبة الوسائط غير صالحة.');
      final available = firstItems.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).where((e) => e['publicUrl'] is String).toList();
      var nextCursor = firstPage['nextCursor'] is String ? firstPage['nextCursor'] as String : null;
      var loadingMore = false;
      String? pageError;
      if (!mounted) return null;
      final selected = current.toSet();
      return await showDialog<List<String>>(context: context, builder: (dialogContext) => StatefulBuilder(builder: (context, refresh) {
        Future<void> loadMore() async {
          if (loadingMore || nextCursor == null) return;
          refresh(() { loadingMore = true; pageError = null; });
          try {
            final query = Uri(queryParameters: {'limit': '30', 'cursor': nextCursor}).query;
            final page = await widget.api.get('/admin/media?$query', widget.token);
            final rows = page['items'];
            if (rows is! List) throw const AdminApiException('استجابة صفحة الوسائط غير صالحة.');
            final additions = rows.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).where((e) => e['publicUrl'] is String);
            refresh(() {
              final known = available.map((e) => e['key']).toSet();
              available.addAll(additions.where((e) => !known.contains(e['key'])));
              nextCursor = page['nextCursor'] is String ? page['nextCursor'] as String : null;
              loadingMore = false;
            });
          } on AdminApiException catch (e) {
            if (e.statusCode == 401) widget.onUnauthorized();
            refresh(() { loadingMore = false; pageError = e.message; });
          } on TimeoutException {
            refresh(() { loadingMore = false; pageError = 'انتهت مهلة تحميل الصفحة التالية.'; });
          } catch (_) {
            refresh(() { loadingMore = false; pageError = 'تعذر تحميل المزيد من الصور.'; });
          }
        }
        return Directionality(textDirection: TextDirection.rtl, child: AlertDialog(
          title: const Text('مكتبة الوسائط'),
          content: SizedBox(width: 620, height: 480, child: Column(children: [
            Expanded(child: available.isEmpty
              ? const Center(child: Text('لا توجد صور في المكتبة أو أن التخزين غير مهيأ.'))
              : GridView.builder(gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, crossAxisSpacing: 8, mainAxisSpacing: 8, childAspectRatio: .82), itemCount: available.length, itemBuilder: (_, i) {
                  final item = available[i], url = '${item['publicUrl']}', isSelected = selected.contains(url);
                  final bytes = (item['sizeBytes'] as num?)?.toInt() ?? 0;
                  final sizeLabel = bytes >= 1024 * 1024 ? '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB' : '${(bytes / 1024).toStringAsFixed(1)} KB';
                  final modified = DateTime.tryParse('${item['lastModified'] ?? ''}');
                  final dateLabel = modified == null ? 'التاريخ غير متاح' : '${modified.year}/${modified.month.toString().padLeft(2, '0')}/${modified.day.toString().padLeft(2, '0')}';
                  return InkWell(onTap: () => refresh(() { if (isSelected) { selected.remove(url); } else if (selected.length < 12) { selected.add(url); } }), child: Card(clipBehavior: Clip.antiAlias, child: Column(children: [
                    Expanded(child: Stack(fit: StackFit.expand, children: [Image.network(url, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Center(child: Icon(Icons.broken_image))), if (isSelected) const Align(alignment: Alignment.topLeft, child: Padding(padding: EdgeInsets.all(5), child: CircleAvatar(radius: 12, child: Icon(Icons.check, size: 16))))])),
                    Checkbox(value: isSelected, onChanged: (v) => refresh(() { if (v == true && selected.length < 12) selected.add(url); else selected.remove(url); })),
                    Padding(padding: const EdgeInsets.only(bottom: 5), child: Text('$sizeLabel · $dateLabel', style: const TextStyle(fontSize: 9), maxLines: 1, overflow: TextOverflow.ellipsis))
                  ])));
                })),
            if (pageError != null) Padding(padding: const EdgeInsets.only(top: 5), child: Text(pageError!, style: const TextStyle(color: Colors.red, fontSize: 12))),
            if (nextCursor != null) Padding(padding: const EdgeInsets.only(top: 8), child: SizedBox(width: double.infinity, child: OutlinedButton.icon(onPressed: loadingMore ? null : loadMore, icon: loadingMore ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.expand_more), label: Text(loadingMore ? 'جارٍ تحميل المزيد...' : 'تحميل المزيد من الصور (${available.length})')))),
          ])),
          actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')), FilledButton(onPressed: () => Navigator.pop(dialogContext, selected.toList()), child: Text('استخدام (${selected.length})'))],
        ));
      }));
    } on AdminApiException catch (e) { if (e.statusCode == 401) widget.onUnauthorized(); if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message))); }
    on TimeoutException { if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('انتهت مهلة تحميل مكتبة الوسائط.'))); }
    catch (_) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر تحميل مكتبة الوسائط. تحقق من إعداد التخزين.'))); }
    return null;
  }

  Future<void> _hide(Map<String, dynamic> product) async {
    final yes = await showDialog<bool>(context: context, builder: (c) => Directionality(textDirection: TextDirection.rtl, child: AlertDialog(title: const Text('إخفاء المنتج'), content: Text('سيتم إخفاء «${product['nameAr']}» من المتجر مع الاحتفاظ بسجله.'), actions: [TextButton(onPressed: () => Navigator.pop(c,false), child: const Text('إلغاء')), FilledButton(onPressed: () => Navigator.pop(c,true), child: const Text('إخفاء'))])));
    if (yes != true) return;
    try { await widget.api.delete('/products/${product['id']}', widget.token); if (mounted) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم إخفاء المنتج.'))); await _load(); } }
    on AdminApiException catch (e) { if (e.statusCode == 401) widget.onUnauthorized(); if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message))); }
    on TimeoutException { if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('انتهت مهلة إخفاء المنتج.'))); }
  }
  @override
  void dispose() { _search.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    final rows = _visible, active = _products.where((p) => p['isActive'] == true).length;
    return Column(children: [
      Padding(padding: const EdgeInsets.all(12), child: Column(children: [
        Row(children: [Expanded(child: _summary('إجمالي المنتجات', '${_products.length}', Icons.shopping_bag_outlined, Colors.indigo)), const SizedBox(width: 8), Expanded(child: _summary('منتجات نشطة', '$active', Icons.check_circle_outline, Colors.teal))]),
        const SizedBox(height: 10),
        TextField(controller: _search, onChanged: (_) => setState(() {}), decoration: InputDecoration(hintText: 'ابحث باسم المنتج أو SKU', prefixIcon: const Icon(Icons.search), suffixIcon: IconButton(onPressed: () { _search.clear(); setState(() {}); }, icon: const Icon(Icons.clear)), border: const OutlineInputBorder(), isDense: true)),
        DropdownButtonFormField<String>(value: _categoryFilter, decoration: const InputDecoration(labelText: 'تصفية حسب التصنيف', border: OutlineInputBorder(), isDense: true), items: [const DropdownMenuItem<String>(value: null, child: Text('كل التصنيفات')), ..._categories.map((c) => DropdownMenuItem<String>(value: c['id'] as String, child: Text('${c['nameAr']}')))], onChanged: (v) => setState(() => _categoryFilter = v)),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('عرض المنتجات النشطة فقط'), value: _activeOnly, onChanged: (v) => setState(() => _activeOnly = v)),
        SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: () => _editProduct(), icon: const Icon(Icons.add), label: const Text('إضافة منتج جديد'))),
      ])),
      Expanded(child: RefreshIndicator(onRefresh: _load, child: _loading && _products.isEmpty ? const Center(child: CircularProgressIndicator()) : _error != null && _products.isEmpty ? ListView(children: [const SizedBox(height: 70), LnmErrorState(message: _error!, onRetry: _load)]) : rows.isEmpty ? ListView(children: const [SizedBox(height: 70), LnmEmptyState(message: 'لا توجد منتجات مطابقة.', icon: Icons.shopping_bag_outlined)]) : ListView.builder(padding: const EdgeInsets.fromLTRB(12,0,12,18), itemCount: rows.length, itemBuilder: (context,index) {
        final p = rows[index], imgs = p['images'] is List ? p['images'] as List : const [];
        final imageUrl = imgs.isNotEmpty && imgs.first is Map ? '${imgs.first['url'] ?? ''}' : '';
        return Card(child: ListTile(isThreeLine: true, leading: ClipRRect(borderRadius: BorderRadius.circular(8), child: imageUrl.isEmpty ? const SizedBox(width:52,height:52,child: Icon(Icons.image_outlined)) : Image.network(imageUrl,width:52,height:52,fit:BoxFit.cover,errorBuilder: (_,__,___) => const SizedBox(width:52,height:52,child: Icon(Icons.broken_image_outlined)))), title: Text('${p['nameAr'] ?? 'منتج'}',style: const TextStyle(fontWeight:FontWeight.bold)), subtitle: Text('SKU: ${p['sku'] ?? '—'}\n${_categoryName(p['categoryId'])} · ${_money(p['priceLyd'])} د.ل'), trailing: PopupMenuButton<String>(onSelected: (v) { if (v == 'edit') _editProduct(p); if (v == 'variants') Navigator.push(context,MaterialPageRoute(builder: (_) => ProductVariantsPage(api:widget.api,token:widget.token,product:p,onUnauthorized:widget.onUnauthorized))); if (v == 'hide') _hide(p); }, itemBuilder: (_) => [const PopupMenuItem(value:'edit',child:Text('تعديل البيانات')),const PopupMenuItem(value:'variants',child:Text('الألوان والمقاسات والمخزون')),if (p['isActive'] == true) const PopupMenuItem(value:'hide',child:Text('إخفاء المنتج'))])));
      }))),
    ]);
  }
  Widget _summary(String title, String value, IconData icon, Color color) => Card(child: Padding(padding: const EdgeInsets.all(12), child: Row(children: [Icon(icon, color: color), const SizedBox(width: 8), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)), Text(title, style: const TextStyle(fontSize: 11, color: Colors.black54))]))])));
  String _money(dynamic value) { final n = value is num ? value : num.tryParse('$value') ?? 0; return n.toStringAsFixed(3); }
}

class CategoriesPage extends StatefulWidget {
  const CategoriesPage({super.key, required this.api, required this.token, required this.onUnauthorized});
  final AdminApi api; final String token; final VoidCallback onUnauthorized;
  @override State<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends State<CategoriesPage> {
  List<Map<String, dynamic>> _items = []; bool _loading = true; String? _error;
  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try { final data = await widget.api.get('/admin/categories', widget.token), rows = data['categories']; if (rows is! List) throw const AdminApiException('قائمة التصنيفات غير صالحة.'); if (mounted) setState(() => _items = rows.whereType<Map>().map((e) => Map<String,dynamic>.from(e)).toList()); }
    on AdminApiException catch (e) { if (e.statusCode == 401) widget.onUnauthorized(); if (mounted) setState(() => _error = e.message); }
    on TimeoutException { if (mounted) setState(() => _error = 'انتهت مهلة تحميل التصنيفات.'); }
    catch (_) { if (mounted) setState(() => _error = 'تعذر تحميل التصنيفات.'); }
    finally { if (mounted) setState(() => _loading = false); }
  }
  Future<void> _edit([Map<String,dynamic>? item]) async {
    final ar = TextEditingController(text: '${item?['nameAr'] ?? ''}'), en = TextEditingController(text: '${item?['nameEn'] ?? ''}'), slug = TextEditingController(text: '${item?['slug'] ?? ''}'), order = TextEditingController(text: '${item?['sortOrder'] ?? 0}');
    String? parent = item?['parentId'] as String?; bool active = item?['isActive'] != false; final key = GlobalKey<FormState>();
    final save = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, refresh) => Directionality(textDirection: TextDirection.rtl, child: AlertDialog(title: Text(item == null ? 'إضافة تصنيف' : 'تعديل التصنيف'), content: SizedBox(width: 480, child: SingleChildScrollView(child: Form(key: key, child: Column(mainAxisSize: MainAxisSize.min, children: [
      TextFormField(controller: ar, decoration: const InputDecoration(labelText: 'الاسم بالعربية *'), validator: (v) => v == null || v.trim().length < 2 ? 'أدخل اسماً صحيحاً.' : null),
      TextFormField(controller: en, decoration: const InputDecoration(labelText: 'الاسم بالإنجليزية')),
      TextFormField(controller: slug, decoration: const InputDecoration(labelText: 'الرابط المختصر (a-z, 0-9, -) *'), validator: (v) => v == null || !RegExp(r'^[a-z0-9]+(?:-[a-z0-9]+)*$').hasMatch(v.trim()) || v.trim().length < 2 ? 'استخدم أحرفاً إنجليزية صغيرة وأرقاماً وشرطة.' : null),
      DropdownButtonFormField<String>(value: parent, decoration: const InputDecoration(labelText: 'التصنيف الأب'), items: [const DropdownMenuItem<String>(value: null, child: Text('بدون تصنيف أب')), ..._items.where((c) => c['parentId'] == null && c['id'] != item?['id']).map((c) => DropdownMenuItem<String>(value: c['id'] as String, child: Text('${c['nameAr']}')))], onChanged: (v) => refresh(() => parent = v)),
      TextFormField(controller: order, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'ترتيب العرض'), validator: (v) => int.tryParse(v ?? '') == null || int.parse(v!) < 0 ? 'أدخل رقماً صحيحاً.' : null),
      SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('التصنيف نشط'), value: active, onChanged: (v) => refresh(() => active = v)),
    ])))), actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')), FilledButton(onPressed: () { if (key.currentState!.validate()) Navigator.pop(ctx, true); }, child: const Text('حفظ'))]))));
    if (save == true) {
      final body = {'nameAr': ar.text.trim(), 'nameEn': en.text.trim().isEmpty ? null : en.text.trim(), 'slug': slug.text.trim(), 'parentId': parent, 'sortOrder': int.parse(order.text), 'isActive': active};
      try { if (item == null) { await widget.api.post('/categories', widget.token, body); } else { await widget.api.put('/categories/${item['id']}', widget.token, body); } if (mounted) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم حفظ التصنيف.'))); await _load(); } }
      on AdminApiException catch (e) { if (e.statusCode == 401) widget.onUnauthorized(); if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message))); }
      on TimeoutException { if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('انتهت مهلة الحفظ.'))); }
    }
    for (final c in [ar,en,slug,order]) { c.dispose(); }
  }
  Future<void> _disable(Map<String,dynamic> item) async {
    final yes = await showDialog<bool>(context: context, builder: (ctx) => Directionality(textDirection: TextDirection.rtl, child: AlertDialog(title: const Text('إيقاف التصنيف'), content: Text('سيتم إيقاف «${item['nameAr']}» دون حذف المنتجات المرتبطة.'), actions: [TextButton(onPressed: () => Navigator.pop(ctx,false), child: const Text('إلغاء')), FilledButton(onPressed: () => Navigator.pop(ctx,true), child: const Text('إيقاف'))])));
    if (yes != true) return; try { await widget.api.delete('/categories/${item['id']}', widget.token); if (mounted) await _load(); } on AdminApiException catch (e) { if (e.statusCode == 401) widget.onUnauthorized(); if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message))); } on TimeoutException { if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('انتهت مهلة إيقاف التصنيف.'))); } catch (_) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر إيقاف التصنيف.'))); }
  }
  @override Widget build(BuildContext context) => Column(children: [Padding(padding: const EdgeInsets.all(12), child: Row(children: [Expanded(child: Text('${_items.length} تصنيف', style: const TextStyle(fontWeight: FontWeight.bold))), FilledButton.icon(onPressed: () => _edit(), icon: const Icon(Icons.add), label: const Text('إضافة تصنيف'))])), Expanded(child: RefreshIndicator(onRefresh: _load, child: _loading && _items.isEmpty ? const Center(child: CircularProgressIndicator()) : _error != null && _items.isEmpty ? ListView(children: [const SizedBox(height: 80), Center(child: Text(_error!)), TextButton(onPressed: _load, child: const Text('إعادة المحاولة'))]) : ListView.builder(itemCount: _items.length, itemBuilder: (_, i) { final c = _items[i]; return Card(child: ListTile(leading: CircleAvatar(child: const Icon(Icons.category_outlined)), title: Text('${c['nameAr']}', style: const TextStyle(fontWeight: FontWeight.bold)), subtitle: Text('${c['slug']} · ترتيب ${c['sortOrder']} · ${c['isActive'] == true ? 'نشط' : 'متوقف'}'), trailing: PopupMenuButton<String>(onSelected: (v) { if (v == 'edit') _edit(c); if (v == 'disable') _disable(c); }, itemBuilder: (_) => [const PopupMenuItem(value: 'edit', child: Text('تعديل')), if (c['isActive'] == true) const PopupMenuItem(value: 'disable', child: Text('إيقاف'))]))); }))) ]);
}

class ProductVariantsPage extends StatefulWidget {
  const ProductVariantsPage({super.key, required this.api, required this.token, required this.product, required this.onUnauthorized});
  final AdminApi api; final String token; final Map<String,dynamic> product; final VoidCallback onUnauthorized;
  @override
  State<ProductVariantsPage> createState() => _ProductVariantsPageState();
}
class _ProductVariantsPageState extends State<ProductVariantsPage> {
  List<Map<String,dynamic>> _variants=[]; bool _loading=true; String? _error;
  String get _base => '/products/${widget.product['id']}/variants';
  @override
  void initState(){super.initState();_load();}
  Future<void> _load() async {
    setState((){_loading=true;_error=null;});
    try { final data=await widget.api.get(_base,widget.token), rows=data['variants']; if(rows is! List) throw const AdminApiException('قائمة المتغيرات غير صالحة.'); if(mounted)setState(()=>_variants=rows.whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList()); }
    on AdminApiException catch(e){if(e.statusCode==401)widget.onUnauthorized();if(mounted)setState(()=>_error=e.message);}
    on TimeoutException{if(mounted)setState(()=>_error='انتهت مهلة تحميل الخيارات.');}
    catch(_){if(mounted)setState(()=>_error='تعذر تحميل خيارات المنتج.');}
    finally{if(mounted)setState(()=>_loading=false);}
  }
  Future<void> _edit([Map<String,dynamic>? v]) async {
    final sku=TextEditingController(text:'${v?['sku']??''}'), color=TextEditingController(text:'${v?['colorName']??''}'), size=TextEditingController(text:'${v?['sizeName']??''}'), price=TextEditingController(text:'${v?['priceLyd']??''}'), stock=TextEditingController(text:'${v?['stockQuantity']??0}'), image=TextEditingController(text:'${v?['imageUrl']??''}');
    bool active=v?['isActive']!=false;
    final key=GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, refresh) {
            return Directionality(
              textDirection: TextDirection.rtl,
              child: AlertDialog(
                title: Text(v == null ? 'إضافة خيار منتج' : 'تعديل خيار المنتج'),
                content: Form(
                  key: key,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextFormField(controller: sku, decoration: const InputDecoration(labelText: 'SKU')),
                        TextFormField(controller: color, decoration: const InputDecoration(labelText: 'اللون')),
                        TextFormField(controller: size, decoration: const InputDecoration(labelText: 'المقاس')),
                        TextFormField(controller: price, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'سعر خاص (اختياري)')),
                        if (v == null)
                          TextFormField(controller: stock, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'المخزون الافتتاحي'), validator: (s) { final n = double.tryParse(s ?? ''); return n == null || !n.isFinite || n < 0 || n > 100000000 ? 'أدخل كمية صحيحة.' : null; })
                        else
                          const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('لتعديل المخزون الحالي استخدم تبويب المخزون حتى تُسجل حركة التعديل.')),
                        TextFormField(controller: image, decoration: const InputDecoration(labelText: 'رابط صورة الخيار')),
                        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('الخيار نشط'), value: active, onChanged: (b) => refresh(() => active = b)),
                      ],
                    ),
                  ),
                ),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
                  FilledButton(onPressed: () { if (key.currentState!.validate()) Navigator.pop(dialogContext, true); }, child: const Text('حفظ')),
                ],
              ),
            );
          },
        );
      },
    );
    if(ok==true){
      final p=price.text.trim().isEmpty?null:double.tryParse(price.text.trim()), im=image.text.trim();
      final uri=im.isEmpty?null:Uri.tryParse(im);
      final validImage=im.isEmpty||(uri!=null&&(uri.scheme=='https'||uri.scheme=='http')&&uri.host.isNotEmpty);
      if((price.text.trim().isNotEmpty&&(p==null||!p.isFinite||p<0))||!validImage){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تحقق من السعر ورابط الصورة.')));}
      else{
        final attrs = v == null ? <String,dynamic>{} : (v['attributes'] is Map ? Map<String,dynamic>.from(v['attributes']) : <String,dynamic>{});
        final body=<String,dynamic>{'sku':sku.text.trim().isEmpty?null:sku.text.trim(),'colorName':color.text.trim().isEmpty?null:color.text.trim(),'sizeName':size.text.trim().isEmpty?null:size.text.trim(),'priceLyd':p,'attributes':attrs,'stockQuantity':v==null?double.parse(stock.text):v['stockQuantity'],'imageUrl':im.isEmpty?null:im,'isActive':active};
        try{if(v==null){await widget.api.post(_base,widget.token,body);}else{await widget.api.put('$_base/${v['id']}',widget.token,body);}if(mounted){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تم حفظ خيار المنتج.')));await _load();}}
        on AdminApiException catch(e){if(e.statusCode==401)widget.onUnauthorized();if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.message)));}
        on TimeoutException{if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('انتهت مهلة الحفظ.')));}
      }
    }
    for(final c in [sku,color,size,price,stock,image]){c.dispose();}
  }
  Future<void> _disable(Map<String,dynamic> v) async {
    final yes=await showDialog<bool>(context:context,builder:(d)=>Directionality(textDirection:TextDirection.rtl,child:AlertDialog(title:const Text('تعطيل الخيار'),content:const Text('سيتم إخفاء هذا اللون/المقاس مع الاحتفاظ بسجل المخزون.'),actions:[TextButton(onPressed:()=>Navigator.pop(d,false),child:const Text('إلغاء')),FilledButton(onPressed:()=>Navigator.pop(d,true),child:const Text('تعطيل'))])));
    if(yes!=true)return;
    try{await widget.api.delete('$_base/${v['id']}',widget.token);if(mounted)await _load();}
    on AdminApiException catch(e){if(e.statusCode==401)widget.onUnauthorized();if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.message)));}
  }
  @override
  Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text('خيارات ${widget.product['nameAr']??'المنتج'}')),body:Column(children:[
    Padding(padding:const EdgeInsets.all(12),child:Row(children:[Expanded(child:Text('${_variants.length} خيار',style:const TextStyle(fontWeight:FontWeight.bold))),FilledButton.icon(onPressed:()=>_edit(),icon:const Icon(Icons.add),label:const Text('إضافة لون/مقاس'))])),
    Expanded(child:RefreshIndicator(onRefresh:_load,child:_loading&&_variants.isEmpty?const Center(child:CircularProgressIndicator()):_error!=null&&_variants.isEmpty?ListView(children:[const SizedBox(height:80),Center(child:Text(_error!)),TextButton(onPressed:_load,child:const Text('إعادة المحاولة'))]):_variants.isEmpty?ListView(children:const [SizedBox(height:90),Center(child:Text('لا توجد خيارات لهذا المنتج.'))]):ListView.builder(itemCount:_variants.length,itemBuilder:(context,i){final v=_variants[i];return Card(child:ListTile(title:Text('${v['colorName']??'بدون لون'} · ${v['sizeName']??'بدون مقاس'}'),subtitle:Text('SKU: ${v['sku']??'—'} · المخزون: ${v['stockQuantity']??0}\nالسعر: ${v['priceLyd']??'سعر المنتج'} · ${v['isActive']==true?'نشط':'معطل'}'),trailing:PopupMenuButton<String>(onSelected:(a){if(a=='edit')_edit(v);if(a=='disable')_disable(v);},itemBuilder:(_)=>[const PopupMenuItem(value:'edit',child:Text('تعديل')),if(v['isActive']==true)const PopupMenuItem(value:'disable',child:Text('تعطيل'))])));}))),
  ]));
}

class OrderDetailsPage extends StatefulWidget {
  const OrderDetailsPage({super.key, required this.api, required this.token, required this.orderId, required this.onUnauthorized});
  final AdminApi api;
  final String token;
  final String orderId;
  final VoidCallback onUnauthorized;
  @override
  State<OrderDetailsPage> createState() => _OrderDetailsPageState();
}

class _OrderDetailsPageState extends State<OrderDetailsPage> {
  Map<String, dynamic>? _order;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  static const Map<String, List<String>> _transitions = {
    'pending': ['confirmed', 'cancelled'],
    'confirmed': ['preparing', 'cancelled'],
    'preparing': ['ready_for_delivery', 'cancelled'],
    'ready_for_delivery': ['out_for_delivery', 'cancelled'],
    'out_for_delivery': ['delivered', 'failed_delivery'],
    'failed_delivery': ['ready_for_delivery', 'cancelled'],
    'delivered': [],
    'cancelled': [],
  };

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final payload = await widget.api.get('/admin/orders/${widget.orderId}', widget.token);
      final order = payload['order'];
      if (order is! Map<String, dynamic>) throw const AdminApiException('بيانات تفاصيل الطلب غير مكتملة.');
      if (mounted) setState(() => _order = order);
    } on AdminApiException catch (error) {
      if (error.statusCode == 401) widget.onUnauthorized();
      if (mounted) setState(() => _error = error.message);
    } on TimeoutException {
      if (mounted) setState(() => _error = 'انتهت مهلة تحميل تفاصيل الطلب.');
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذر تحميل تفاصيل الطلب.');
    } finally { if (mounted) setState(() => _loading = false); }
  }

  Future<void> _changeStatus(String status) async {
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('تأكيد تغيير حالة الطلب'),
      content: Text('هل تريد تغيير حالة الطلب إلى «${_statusLabel(status)}»؟'),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('تأكيد'))],
    ));
    if (confirmed != true || !mounted) return;
    await _perform(() => widget.api.patch('/admin/orders/${widget.orderId}/status', widget.token, {'status': status}));
  }

  Future<void> _changePayment(String paymentStatus) async {
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('تأكيد تحديث الدفع'),
      content: Text('هل تريد تعيين حالة الدفع إلى «${_paymentLabel(paymentStatus)}»؟'),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('تأكيد'))],
    ));
    if (confirmed != true || !mounted) return;
    await _perform(() => widget.api.patch('/admin/orders/${widget.orderId}/payment', widget.token, {'paymentStatus': paymentStatus}));
  }

  Future<void> _perform(Future<Map<String, dynamic>> Function() action) async {
    setState(() { _saving = true; _error = null; });
    try {
      await action();
      await _load();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم تحديث الطلب بنجاح.')));
    } on AdminApiException catch (error) {
      if (error.statusCode == 401) widget.onUnauthorized();
      if (mounted) setState(() => _error = error.message);
    } on TimeoutException {
      if (mounted) setState(() => _error = 'انتهت مهلة تنفيذ العملية. حدّث البيانات للتأكد من النتيجة.');
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذر تنفيذ العملية.');
    } finally { if (mounted) setState(() => _saving = false); }
  }

  String _money(dynamic value) {
    final amount = value is num ? value.toDouble() : double.tryParse('$value') ?? 0;
    return '${amount.toStringAsFixed(2)} د.ل';
  }

  Widget _section(String title, List<Widget> children) => Card(
    child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      const SizedBox(height: 12),
      ...children,
    ])),
  );

  Widget _line(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(width: 112, child: Text(label, style: const TextStyle(color: Colors.black54))),
      Expanded(child: Text(value.isEmpty ? '—' : value, style: const TextStyle(fontWeight: FontWeight.w500))),
    ]),
  );

  @override
  Widget build(BuildContext context) {
    final order = _order;
    final customer = order?['customer'] is Map ? order!['customer'] as Map : <String, dynamic>{};
    final address = order?['address'];
    final addressText = address is String ? address : address is Map ? address.entries.map((e) => '${e.key}: ${e.value}').join('، ') : '';
    final items = order?['items'] is List ? order!['items'] as List : <dynamic>[];
    final status = '${order?['status'] ?? ''}';
    final transitions = _transitions[status] ?? const <String>[];
    return Directionality(textDirection: TextDirection.rtl, child: Scaffold(
      appBar: AppBar(title: Text('تفاصيل الطلب #${order?['orderNumber'] ?? ''}'), actions: [IconButton(onPressed: _load, tooltip: 'تحديث', icon: const Icon(Icons.refresh))]),
      body: _loading && order == null ? const Center(child: CircularProgressIndicator()) : ListView(padding: const EdgeInsets.all(14), children: [
        if (_error != null) Card(color: const Color(0xFFFFF0F0), child: Padding(padding: const EdgeInsets.all(12), child: Text(_error!, style: const TextStyle(color: Colors.red)))),
        if (order != null) ...[
          _section('ملخص الطلب', [
            _line('رقم الطلب', '#${order['orderNumber'] ?? ''}'),
            _line('تاريخ الإنشاء', '${order['createdAt'] ?? ''}'),
            _line('الحالة', _statusLabel(status)),
            _line('حالة الدفع', _paymentLabel('${order['paymentStatus'] ?? ''}')),
            _line('طريقة الدفع', '${order['paymentMethod'] ?? '—'}'),
          ]),
          _section('بيانات العميل', [
            _line('الاسم', '${customer['name'] ?? ''}'),
            _line('الهاتف', '${customer['phone'] ?? ''}'),
            _line('البريد', '${customer['email'] ?? ''}'),
            _line('العنوان', addressText),
          ]),
          _section('عناصر الطلب', [
            if (items.isEmpty) const Text('لا توجد عناصر مسجلة.'),
            ...items.whereType<Map>().map((item) => Padding(padding: const EdgeInsets.symmetric(vertical: 7), child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${item['name'] ?? 'منتج'}', style: const TextStyle(fontWeight: FontWeight.w600)), Text('الكمية: ${item['quantity'] ?? 0} × ${_money(item['unitPriceLyd'])}', style: const TextStyle(color: Colors.black54, fontSize: 12))])),
              Text(_money(item['lineTotalLyd']), style: const TextStyle(fontWeight: FontWeight.bold)),
            ]))),
            const Divider(),
            _line('المجموع الفرعي', _money(order['subtotalLyd'])),
            _line('التوصيل', _money(order['deliveryFeeLyd'])),
            _line('الخصم', _money(order['discountLyd'])),
            _line('الإجمالي', _money(order['totalLyd'])),
          ]),
          if ('${order['notes'] ?? ''}'.isNotEmpty || '${order['adminNotes'] ?? ''}'.isNotEmpty)
            _section('الملاحظات', [if ('${order['notes'] ?? ''}'.isNotEmpty) _line('ملاحظة العميل', '${order['notes']}'), if ('${order['adminNotes'] ?? ''}'.isNotEmpty) _line('ملاحظة الإدارة', '${order['adminNotes']}')]),
          _section('إجراءات الطلب', [
            if (transitions.isEmpty) const Text('لا توجد انتقالات حالة متاحة لهذا الطلب.'),
            if (transitions.isNotEmpty) Wrap(spacing: 8, runSpacing: 8, children: transitions.map((next) => OutlinedButton(onPressed: _saving ? null : () => _changeStatus(next), child: Text(_statusLabel(next)))).toList()),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: ValueKey('${order['paymentStatus']}'),
              value: const ['unpaid', 'paid', 'refunded', 'failed'].contains('${order['paymentStatus']}') ? '${order['paymentStatus']}' : null,
              decoration: const InputDecoration(labelText: 'تحديث حالة الدفع', border: OutlineInputBorder()),
              items: const [DropdownMenuItem(value: 'unpaid', child: Text('غير مدفوع')), DropdownMenuItem(value: 'paid', child: Text('مدفوع')), DropdownMenuItem(value: 'refunded', child: Text('مسترد')), DropdownMenuItem(value: 'failed', child: Text('فشل الدفع'))],
              onChanged: _saving ? null : (value) { if (value != null && value != order['paymentStatus']) _changePayment(value); },
            ),
            if (_saving) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
          ]),
        ],
      ]),
    ));
  }
}

String _paymentLabel(String status) => const {
  'unpaid': 'غير مدفوع', 'paid': 'مدفوع', 'refunded': 'مسترد', 'failed': 'فشل الدفع',
}[status] ?? (status.isEmpty ? 'غير محدد' : status);

String _statusLabel(String status) => const {
  'pending': 'بانتظار التأكيد', 'confirmed': 'مؤكد', 'preparing': 'قيد التجهيز', 'ready_for_delivery': 'جاهز للتوصيل', 'out_for_delivery': 'خرج للتوصيل', 'delivered': 'تم التسليم', 'cancelled': 'ملغي', 'failed_delivery': 'تعذر التسليم',
}[status] ?? (status.isEmpty ? 'غير محدد' : status);
