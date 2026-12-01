import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:lunzera_common/lunzera_design_theme.dart';
import 'earnings_page.dart';
import 'package:lunzera_common/lnm_ui.dart';
import 'package:lunzera_common/lnm_order_chat.dart';
import 'package:lunzera_common/lnm_features.dart';
import 'package:lunzera_common/lnm_push.dart';
import 'lnm_delivery_proof.dart';
import 'lnm_mfa.dart';
import 'lnm_v094_delivery.dart';
import 'package:lunzera_common/lnm_brand.dart';
import 'package:lunzera_common/lnm_launcher_icon.dart';

const apiBaseUrl = String.fromEnvironment('LUNZERA_API_URL', defaultValue: 'https://lunzera-api-v2.onrender.com/api');
const brand = Color(0xFFB56BFF);

/// يعالج النصوص العربية القديمة المخزّنة بترميز UTF-8 مقروءاً كـ Latin-1.
String fixArabicText(String value) {
  if (!value.contains('Ø') && !value.contains('Ù') && !value.contains('Ã')) {
    return value;
  }
  try {
    return utf8.decode(latin1.encode(value), allowMalformed: true);
  } catch (_) {
    return value;
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppThemePrefs.load();
  await AppBrand.load(apiBaseUrl, app: 'courier');
  await applyLauncherIcon(AppBrand.launcherIcon);
  await CourierSession.load();
  configurePush(apiBaseUrl: apiBaseUrl);
  await initFirebase();
  runApp(const LunzeraDeliveryApp());
}

class LunzeraDeliveryApp extends StatefulWidget {
  const LunzeraDeliveryApp({super.key});
  @override State<LunzeraDeliveryApp> createState() => _LunzeraDeliveryAppState();
}
class _LunzeraDeliveryAppState extends State<LunzeraDeliveryApp> with WidgetsBindingObserver {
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
      final loaded = await LunzeraDesignTheme.load(apiBaseUrl: apiBaseUrl, scope: 'courier');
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
      title: AppBrand.name + ' DELIVERY', debugShowCheckedModeBanner: false,
      theme: design.toThemeData(),
      darkTheme: AppThemePrefs.darkTheme(design.toThemeData(), primary: design.primary, secondary: design.secondary),
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      home: Directionality(textDirection: TextDirection.rtl, child: CourierSession.token != null ? CourierHome(token: CourierSession.token!, name: CourierSession.name ?? 'مندوب') : const LoginPage()),
    ),
  );
}

class Api {
  static Future<Map<String,dynamic>> request(String path,{String method='GET',String? token,Map<String,dynamic>? body}) async {
    final uri=Uri.parse('$apiBaseUrl$path');
    final headers=<String,String>{'Content-Type':'application/json'};
    if(token!=null) headers['Authorization']='Bearer $token';
    final response=await (method=='POST'
      ?http.post(uri,headers:headers,body:jsonEncode(body??{}))
      :method=='PATCH'
        ?http.patch(uri,headers:headers,body:jsonEncode(body??{}))
        :http.get(uri,headers:headers)).timeout(const Duration(seconds:15));
    final data=jsonDecode(utf8.decode(response.bodyBytes)) as Map<String,dynamic>;
    if(response.statusCode<200||response.statusCode>=300) throw Exception(data['message']??'حدث خطأ في الاتصال');
    return data;
  }
}

class CourierSession {
  static const _storage = FlutterSecureStorage();
  static const _tokenKey = 'lnm_courier_token';
  static const _nameKey = 'lnm_courier_name';
  static const _rememberKey = 'lnm_courier_remember';
  static String? token, name;
  static bool remember = true;

  static Future<void> load() async {
    try {
      remember = await _storage.read(key: _rememberKey) != 'false';
      token = await _storage.read(key: _tokenKey);
      name = await _storage.read(key: _nameKey);
      if (!remember || token == null || token!.isEmpty) {
        await clear();
      }
    } catch (_) { await clear(); }
  }

  static Future<void> save(String newToken, String newName, {required bool rememberLogin}) async {
    remember = rememberLogin;
    await _storage.write(key: _rememberKey, value: remember ? 'true' : 'false');
    await _storage.write(key: _tokenKey, value: newToken);
    await _storage.write(key: _nameKey, value: newName);
    token = newToken; name = newName;
  }

  static Future<void> clear() async {
    token = null; name = null;
    await _storage.delete(key: _tokenKey);
    await _storage.delete(key: _nameKey);
  }
}

class LoginPage extends StatefulWidget { const LoginPage({super.key}); @override State<LoginPage> createState()=>_LoginPageState(); }
class _LoginPageState extends State<LoginPage> {
  final identifier=TextEditingController(),password=TextEditingController(); bool busy=false,hide=true,remember=true; String? error;
  Future<void> login() async {
    setState(() { busy=true; error=null; });
    try{
      final data=await Api.request('/auth/login',method:'POST',body:{'identifier':identifier.text.trim(),'password':password.text});
      // Two-step verification: ask for the one-time code.
      if(data['mfaRequired']==true && data['challengeId']!=null){
        if(!mounted)return;
        await Navigator.of(context).push(MaterialPageRoute(builder:(_)=>MfaChallengePage(
          challengeId:data['challengeId'].toString(),
          verify:(id,code)=>Api.request('/auth/mfa/verify',method:'POST',body:{'challengeId':id,'code':code}),
          onAuthenticated:(auth) async {
            if(auth['user']?['userType']!='courier') throw Exception('هذا الحساب ليس حساب مندوب.');
            if(!mounted)return;
            registerPushToken(apiBaseUrl, auth['token'].toString(), null);
            await CourierSession.save(auth['token'].toString(), auth['user']?['fullName']?.toString()??'مندوب', rememberLogin: remember);
            Navigator.of(context).pushReplacement(MaterialPageRoute(builder:(_)=>CourierHome(token:auth['token'].toString(),name:auth['user']?['fullName']?.toString()??'مندوب')));
          },
        )));
        return;
      }
      if(data['user']?['userType']!='courier') throw Exception('هذا الحساب ليس حساب مندوب.');
      if(!mounted)return;
      registerPushToken(apiBaseUrl, data['token'].toString(), null);
      await CourierSession.save(data['token'].toString(), data['user']?['fullName']?.toString()??'مندوب', rememberLogin: remember);
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder:(_)=>CourierHome(token:data['token'].toString(),name:data['user']?['fullName']?.toString()??'مندوب')));
    }catch(e){if(mounted)setState(()=>error=e.toString().replaceFirst('Exception: ',''));}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override void dispose(){identifier.dispose();password.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>Scaffold(body:SafeArea(child:Center(child:SingleChildScrollView(padding:const EdgeInsets.all(24),child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:420),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    const Icon(Icons.local_shipping_rounded,color:brand,size:68),const SizedBox(height:12),const Text('LUNZERA',textAlign:TextAlign.center,style:TextStyle(color:brand,fontSize:30,fontWeight:FontWeight.w900,letterSpacing:2)),const Text('بوابة المندوبين',textAlign:TextAlign.center,style:TextStyle(fontSize:17)),const SizedBox(height:32),
    TextField(controller:identifier,decoration:const InputDecoration(labelText:'رقم الهاتف أو البريد الإلكتروني',prefixIcon:Icon(Icons.person_outline),border:OutlineInputBorder())),const SizedBox(height:14),
    TextField(controller:password,obscureText:hide,onSubmitted:(_)=>login(),decoration:InputDecoration(labelText:'كلمة المرور',prefixIcon:const Icon(Icons.lock_outline),suffixIcon:IconButton(onPressed:()=>setState(()=>hide=!hide),icon:Icon(hide?Icons.visibility:Icons.visibility_off)),border:const OutlineInputBorder())),
    if(error!=null) Padding(padding:const EdgeInsets.only(top:12),child:Text(error!,style:const TextStyle(color:Colors.red))),CheckboxListTile(value:remember,onChanged:busy?null:(v)=>setState(()=>remember=v??true),title:const Text('تذكر تسجيل الدخول'),controlAffinity:ListTileControlAffinity.leading,contentPadding:EdgeInsets.zero),const SizedBox(height:12),FilledButton(onPressed:busy?null:login,style:FilledButton.styleFrom(padding:const EdgeInsets.all(15)),child:busy?SizedBox(height:20,width:20,child:CircularProgressIndicator(strokeWidth:2,color:Theme.of(context).colorScheme.onPrimary)):const Text('تسجيل الدخول')),
    const SizedBox(height:16),Text('يجب أن يكون الحساب مضافاً من لوحة الإدارة بنوع مندوب.',textAlign:TextAlign.center,style:TextStyle(color:Theme.of(context).colorScheme.onSurface.withOpacity(.6),fontSize:12))
  ]))))));
}

class CourierHome extends StatefulWidget { final String token,name; const CourierHome({super.key,required this.token,required this.name}); @override State<CourierHome> createState()=>_CourierHomeState(); }
class _CourierHomeState extends State<CourierHome> {
  List<Map<String,dynamic>> jobs=[],activeJobs=[],completedJobs=[]; bool loading=true; String? error; Timer? locationTimer; Timer? jobsTimer; String _scope='active';
  @override void initState(){super.initState();loadJobs();jobsTimer=Timer.periodic(const Duration(seconds:25),(_)=>loadJobs());}
  @override void dispose(){locationTimer?.cancel();jobsTimer?.cancel();super.dispose();}
  Future<void> loadJobs() async {setState(() { loading=true; error=null; });try{final r=await Future.wait([Api.request('/courier/jobs?scope=active',token:widget.token),Api.request('/courier/jobs?scope=completed',token:widget.token)]);if(mounted)setState((){activeJobs=List<Map<String,dynamic>>.from(r[0]['jobs']??[]);completedJobs=List<Map<String,dynamic>>.from(r[1]['jobs']??[]);jobs=_scope=='active'?activeJobs:completedJobs;});}catch(e){if(mounted)setState(()=>error=e.toString().replaceFirst('Exception: ',''));}finally{if(mounted)setState(()=>loading=false);}}
  void _openMap(){final j=activeJobs.isNotEmpty?activeJobs.first:null;if(j==null){_message('لا توجد مهمة نشطة الآن.');return;}Navigator.of(context).push(MaterialPageRoute(builder:(_)=>DeliveryMapPage(job:j,token:widget.token)));}
  void _accountSheet(BuildContext context){showModalBottomSheet(context:context,builder:(ctx)=>SafeArea(child:ListView(shrinkWrap:true,padding:const EdgeInsets.fromLTRB(16,8,16,20),children:[
    const Padding(padding:EdgeInsets.symmetric(vertical:10),child:Text('حسابي',style:TextStyle(fontSize:16,fontWeight:FontWeight.bold))),
    ListTile(leading:const Icon(Icons.lock_outline),title:const Text('تغيير كلمة المرور'),onTap:(){Navigator.pop(ctx);changePasswordDialog(context,widget.token);}),
    ListTile(leading:const Icon(Icons.brightness_4),title:const Text('الوضع الليلي'),onTap:(){Navigator.pop(ctx);AppThemePrefs.toggle();}),
    ListTile(leading:Icon(Icons.logout,color:Theme.of(context).colorScheme.error),title:Text('تسجيل الخروج',style:TextStyle(color:Theme.of(context).colorScheme.error)),onTap:(){Navigator.pop(ctx);logout();}),
  ])));}
  Widget _statCard(BuildContext context,String label,int value,Color color)=>Expanded(child:Container(margin:const EdgeInsets.symmetric(horizontal:4),padding:const EdgeInsets.symmetric(vertical:10,horizontal:6),decoration:BoxDecoration(color:color.withOpacity(.10),border:Border.all(color:color.withOpacity(.32)),borderRadius:BorderRadius.circular(14)),child:Column(children:[Text('$value',style:TextStyle(fontSize:17,fontWeight:FontWeight.w900,color:color)),const SizedBox(height:2),Text(label,style:TextStyle(fontSize:9.5,color:Theme.of(context).colorScheme.onSurface.withOpacity(.65)))])));
  Widget _bottomNav(BuildContext context,ColorScheme pc){
    Widget item(IconData icon,String label,VoidCallback tap)=>Expanded(child:InkWell(onTap:tap,child:Padding(padding:const EdgeInsets.symmetric(vertical:10),child:Column(mainAxisSize:MainAxisSize.min,children:[Icon(icon,size:21,color:pc.onSurface.withOpacity(.6)),Text(label,style:TextStyle(fontSize:9,color:pc.onSurface.withOpacity(.6),fontWeight:FontWeight.w600))]))));
    return SafeArea(top:false,minimum:const EdgeInsets.only(bottom:8),child:Container(margin:const EdgeInsets.fromLTRB(12,0,12,0),height:60,decoration:BoxDecoration(color:pc.surface,borderRadius:BorderRadius.circular(20),border:Border.all(color:pc.primary.withOpacity(.18)),boxShadow:[BoxShadow(color:Colors.black.withOpacity(.14),blurRadius:20,offset:const Offset(0,10))]),child:Row(mainAxisAlignment:MainAxisAlignment.spaceAround,children:[
      item(Icons.local_shipping_outlined,'المهام',(){}),
      item(Icons.map_outlined,'الخريطة',_openMap),
      InkWell(onTap:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>EarningsPage(token:widget.token,apiBaseUrl:apiBaseUrl))),child:Transform.translate(offset:const Offset(0,-14),child:Container(width:46,height:46,decoration:BoxDecoration(shape:BoxShape.circle,gradient:LunzeraTokens.of(context).gradient,boxShadow:[BoxShadow(color:pc.primary.withOpacity(.4),blurRadius:14,offset:const Offset(0,6))]),child:const Icon(Icons.account_balance_wallet_rounded,color:Colors.white,size:22)))),
      item(Icons.account_balance_wallet_outlined,'الأرباح',()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>EarningsPage(token:widget.token,apiBaseUrl:apiBaseUrl)))),
      item(Icons.person_outline,'حسابي',()=>_accountSheet(context)),
    ])));
  }
  Future<void> accept(String orderId) async {try{await Api.request('/courier/jobs/$orderId/accept',method:'PATCH',token:widget.token);await loadJobs();}catch(e){_message(e.toString());}}
  void _message(String m){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(m.replaceFirst('Exception: ',''))));}
  Future<void> logout() async {locationTimer?.cancel();await CourierSession.clear();Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder:(_)=>const LoginPage()),(_)=>false);}
  @override Widget build(BuildContext context)=>Scaffold(extendBody:true,appBar:AppBar(title:const Text('المهام'),backgroundColor:Theme.of(context).scaffoldBackgroundColor,surfaceTintColor:Colors.transparent,foregroundColor:Theme.of(context).colorScheme.onSurface,actions:[IconButton(tooltip:'V0.94',onPressed:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>V094DeliveryHub(token:widget.token,apiBaseUrl:apiBaseUrl))),icon:const Icon(Icons.auto_awesome)),LnmNotificationsButton(apiBaseUrl:apiBaseUrl,token:widget.token,color:Theme.of(context).colorScheme.onSurface),IconButton(tooltip:'تحديث',onPressed:loadJobs,icon:const Icon(Icons.refresh)),IconButton(tooltip:'تسجيل الخروج',onPressed:logout,icon:const Icon(Icons.logout))]),bottomNavigationBar:_bottomNav(context,Theme.of(context).colorScheme),body:RefreshIndicator(onRefresh:loadJobs,child:ListView(padding:const EdgeInsets.fromLTRB(16,8,16,110),children:[
    Text('مرحباً ${widget.name}',style:const TextStyle(fontSize:22,fontWeight:FontWeight.bold)),const SizedBox(height:4),Text('مهام التوصيل الخاصة بك',style:TextStyle(color:Theme.of(context).colorScheme.onSurface.withOpacity(.6))),const SizedBox(height:12),
    Card(child:ListTile(leading:CircleAvatar(backgroundColor:Theme.of(context).colorScheme.primary.withOpacity(.16),child:Icon(Icons.account_balance_wallet_outlined,color:Theme.of(context).colorScheme.primary)),title:const Text('سجل التحصيل والأرباح'),subtitle:const Text('ملخص مهامك المكتملة وقيمة الطلبات'),trailing:const Icon(Icons.chevron_left),onTap:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>EarningsPage(token:widget.token,apiBaseUrl:apiBaseUrl))) )),
    const SizedBox(height:12),
    Row(children:[
      for(final s in ['active','completed']) Expanded(child:Padding(padding:const EdgeInsets.symmetric(horizontal:4),child:ChoiceChip(label:Text(s=='active'?'المهام النشطة':'المكتملة'),selected:_scope==s,onSelected:(_){setState(()=>_scope=s);loadJobs();}))),
    ]),
    const SizedBox(height:12),
    if(loading)const Center(child:Padding(padding:EdgeInsets.all(40),child:CircularProgressIndicator())),
    if(error!=null)LnmErrorState(message:error!,onRetry:loadJobs),
    if(!loading&&error==null&&jobs.isEmpty)LnmEmptyState(message:_scope=='active'?'لا توجد مهام توصيل نشطة حالياً':'لا توجد مهام مكتملة بعد',icon:Icons.local_shipping_outlined,actionLabel:'تحديث',onAction:loadJobs),
    ...jobs.map((j)=>JobCard(job:j,token:widget.token,onChanged:loadJobs,onMessage:_message)),
  ])));
}

Future<void> changePasswordDialog(BuildContext context, String token) async {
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
        if(cur.text.isNotEmpty) await Api.request('/auth/change-password',method:'POST',token:token,body:{'currentPassword':cur.text,'newPassword':nw.text});
        else await Api.request('/auth/set-password',method:'POST',token:token,body:{'newPassword':nw.text});
        if(context.mounted) Navigator.pop(ctx);
        if(context.mounted) Navigator.of(context).pushReplacement(MaterialPageRoute(builder:(_)=>const LoginPage()));
      }catch(e){setS(()=>err=e.toString().replaceFirst('Exception: ',''));}
    },child:const Text('حفظ'))],
  ))));
}

Future<bool> _confirm(BuildContext context, String title, String message) async {
  final r = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
    title: Text(title), content: Text(message),
    actions: [
      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
      FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تأكيد')),
    ],
  ));
  return r ?? false;
}

class JobCard extends StatelessWidget {
  final Map<String,dynamic> job; final String token; final VoidCallback onChanged; final void Function(String) onMessage;
  const JobCard({super.key,required this.job,required this.token,required this.onChanged,required this.onMessage});
  @override Widget build(BuildContext context){
    final address=Map<String,dynamic>.from(job['address']??{});final customer=Map<String,dynamic>.from(job['customer']??{});final status=job['assignmentStatus']?.toString()??'assigned';
    return Card(margin:const EdgeInsets.only(bottom:14),elevation:1,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(18)),child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[Text('طلب #${job['orderNumber']}',style:const TextStyle(fontWeight:FontWeight.bold,fontSize:17)),Chip(label:Text(statusLabel(status)),backgroundColor:Theme.of(context).colorScheme.primary.withOpacity(.16))]),
      Text('العميل: ${customer['name']??'—'}'),if(customer['phone']!=null)Text('الهاتف: ${customer['phone']}'),const SizedBox(height:8),Text('العنوان: ${fixArabicText((address['addressText']??'لم يتم تحديد العنوان').toString())}'),Text('الإجمالي: ${(job['totalLyd'] as num? ?? 0).toStringAsFixed(3)} د.ل',style:TextStyle(color:Theme.of(context).colorScheme.primary,fontWeight:FontWeight.bold)),const SizedBox(height:12),
      if(status=='assigned')FilledButton(onPressed:()async{if(!await _confirm(context,'قبول المهمة','هل تريد قبول مهمة التوصيل رقم ${job['orderNumber']}؟'))return;try{await Api.request('/courier/jobs/${job['orderId']}/accept',method:'PATCH',token:token);onChanged();}catch(e){onMessage(e.toString());}},child:const Text('قبول مهمة التوصيل')),
      if(status=='delivered'||status=='failed_delivery')Row(children:[Icon(status=='delivered'?Icons.check_circle_outline:Icons.cancel_outlined,color:status=='delivered'?Colors.green:Colors.red,size:18),const SizedBox(width:6),Text(status=='delivered'?'تم التسليم ✓':'فشل التسليم',style:const TextStyle(fontWeight:FontWeight.bold))]),
      if(!['assigned','delivered','failed_delivery'].contains(status))Wrap(spacing:8,runSpacing:8,children:[IconButton(tooltip:'محادثة العميل',icon:const Icon(Icons.chat_bubble_outline),onPressed:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>LnmOrderChatPage(apiBaseUrl:apiBaseUrl,token:token,orderId:job['orderId'].toString())))),OutlinedButton.icon(onPressed:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>DeliveryMapPage(job:job,token:token))),icon:const Icon(Icons.map_outlined),label: const Text('الخريطة والاتجاهات')),if(status=='out_for_delivery'||status=='arrived')SizedBox(width:260,child:CompleteDeliveryButton(apiBaseUrl:apiBaseUrl,job:job,token:token,onChanged:onChanged,onMessage:onMessage)) else FilledButton(onPressed:()async{final next=status=='accepted'?'picked_up':status=='picked_up'?'out_for_delivery':'arrived';final label=status=='accepted'?'استلام الطلب من المتجر':status=='picked_up'?'بدء التوصيل':'وصلت لموقع العميل';if(!await _confirm(context,'تأكيد الإجراء',label+' — مؤكد؟'))return;try{await Api.request('/courier/jobs/${job['orderId']}/status',method:'PATCH',token:token,body:{'status':next});onChanged();}catch(e){onMessage(e.toString());}},child:Text(status=='accepted'?'استلام الطلب من المتجر':status=='picked_up'?'بدء التوصيل':'وصلت لموقع العميل'))])
    ])));
  }
}
String statusLabel(String s)=>switch(s){'assigned'=>'بانتظار قبولك','accepted'=>'تم قبول المهمة','picked_up'=>'تم استلام الطلب','out_for_delivery'=>'في الطريق','arrived'=>'وصل لموقع العميل','delivered'=>'تم التسليم',_=>s};

class DeliveryMapPage extends StatefulWidget {final Map<String,dynamic> job;final String token;const DeliveryMapPage({super.key,required this.job,required this.token});@override State<DeliveryMapPage> createState()=>_DeliveryMapPageState();}
class _DeliveryMapPageState extends State<DeliveryMapPage>{LatLng? current;Timer? timer;bool sharing=false;String? error;
  Map<String,dynamic> get address=>Map<String,dynamic>.from(widget.job['address']??{});
  LatLng? get destination {final lat=address['latitude'],lng=address['longitude'];if(lat is num&&lng is num)return LatLng(lat.toDouble(),lng.toDouble());return null;}
  @override void initState(){super.initState();_updateLocation();timer=Timer.periodic(const Duration(seconds:20),(_)=>_updateLocation());}
  @override void dispose(){timer?.cancel();super.dispose();}
  Future<void> _updateLocation() async {try{if(!await Geolocator.isLocationServiceEnabled())throw Exception('فعّل خدمة الموقع على الهاتف.');var permission=await Geolocator.checkPermission();if(permission==LocationPermission.denied)permission=await Geolocator.requestPermission();if(permission==LocationPermission.denied||permission==LocationPermission.deniedForever)throw Exception('يلزم السماح للتطبيق باستخدام الموقع أثناء المهمة.');final p=await Geolocator.getCurrentPosition(locationSettings:const LocationSettings(accuracy:LocationAccuracy.high));final pos=LatLng(p.latitude,p.longitude);if(mounted)setState(()=>current=pos);await Api.request('/courier/location',method:'POST',token:widget.token,body:{'latitude':p.latitude,'longitude':p.longitude,'heading':p.heading>=0?p.heading:null,'speedMps':p.speed,'accuracyM':p.accuracy});if(mounted)setState(()=>sharing=true);}catch(e){if(mounted)setState(()=>error=e.toString().replaceFirst('Exception: ',''));}}
  Future<void> _arrived() async {
   try{
     await Api.request('/courier/jobs/${widget.job['orderId']}/status',method:'PATCH',token:widget.token,body:{'status':'arrived'});
     if(mounted){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تم إعلام العميل بوصولك.')));Navigator.pop(context);}
   }catch(e){if(mounted)setState(()=>error=e.toString().replaceFirst('Exception: ',''));}
 }
  Future<void> _directions() async {final d=destination;if(d==null){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('لا توجد إحداثيات للعنوان.')));return;}final origin=current;final uri=Uri.parse('https://www.google.com/maps/dir/?api=1&destination=${d.latitude},${d.longitude}${origin==null?'':'&origin=${origin.latitude},${origin.longitude}'}&travelmode=driving');if(!await launchUrl(uri,mode:LaunchMode.externalApplication)&&mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تعذر فتح تطبيق الخرائط.')));}
  Future<void> _changePassword() => changePasswordDialog(context, widget.token);
  @override Widget build(BuildContext context){final d=destination;final center=current??d??const LatLng(32.8872,13.1913);return Scaffold(appBar:AppBar(title:Text('طلب #${widget.job['orderNumber']}'),backgroundColor:Theme.of(context).colorScheme.primary,foregroundColor:Theme.of(context).colorScheme.onPrimary,actions:[IconButton(onPressed:_updateLocation,icon:const Icon(Icons.my_location)),IconButton(tooltip:'كلمة المرور',onPressed:_changePassword,icon:const Icon(Icons.lock_outline))]),body:Column(children:[Expanded(child:d==null?Center(child:Padding(padding:const EdgeInsets.all(24),child:Text('عنوان العميل محفوظ كنص فقط ولا يحتوي على إحداثيات خريطة.\n${fixArabicText((address['addressText']??'').toString())}',textAlign:TextAlign.center))):FlutterMap(options:MapOptions(initialCenter:center,initialZoom:14),children:[TileLayer(urlTemplate:'https://tile.openstreetmap.org/{z}/{x}/{y}.png',userAgentPackageName:'com.lunzera.delivery'),RichAttributionWidget(attributions:[TextSourceAttribution('© OpenStreetMap contributors',onTap:()=>launchUrl(Uri.parse('https://www.openstreetmap.org/copyright')))]),MarkerLayer(markers:[Marker(point:d,width:48,height:48,child:const Icon(Icons.location_pin,color:Colors.red,size:44)),if(current!=null)Marker(point:current!,width:48,height:48,child:Icon(Icons.delivery_dining,color:Theme.of(context).colorScheme.primary,size:42))])])),if(widget.job['assignmentStatus']=='out_for_delivery')Container(width:double.infinity,padding:const EdgeInsets.symmetric(horizontal:16,vertical:10),color:Theme.of(context).colorScheme.primary.withOpacity(.18),child:Row(children:[const Icon(Icons.place,color:Colors.orange),const SizedBox(width:8),const Expanded(child:Text('وصلت لموقع العميل؟ أبلغه فوراً',style:TextStyle(fontWeight:FontWeight.bold))),FilledButton(onPressed:()async{if(!await _confirm(context,'الوصول إلى العميل','هل وصلت فعلاً إلى موقع العميل؟'))return;await _arrived();},child:const Text('وصلت ✓'))])),Container(width:double.infinity,padding:const EdgeInsets.all(16),decoration:BoxDecoration(color:Theme.of(context).colorScheme.surface,boxShadow:const [BoxShadow(color:Color(0x11000000),blurRadius:8)]),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[Text('مشاركة الموقع: ${sharing?'نشطة أثناء المهمة':'بانتظار تحديد الموقع'}'),if(error!=null)Text(error!,style:const TextStyle(color:Colors.red,fontSize:12)),const SizedBox(height:10),FilledButton.icon(onPressed:_directions,style:FilledButton.styleFrom(backgroundColor:brand),icon:const Icon(Icons.navigation),label:const Text('فتح الاتجاهات في خرائط Google'))]))]));}
}
