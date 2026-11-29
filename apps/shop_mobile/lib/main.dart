import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:latlong2/latlong.dart';
import 'tracking_retry_policy.dart';
import 'tracking_api.dart';
import 'tracking_poll_controller.dart';
import 'tracking_response_classifier.dart';
import 'network_recovery_gate.dart';
import 'lunzera_design_theme.dart';
import 'lnm_features.dart';

const apiBaseUrl = String.fromEnvironment(
  'LUNZERA_API_URL',
  defaultValue: 'https://lunzera-api-v2.onrender.com/api',
);

// V0.30: checkout idempotency token (kept stable for retry while this checkout screen remains open).
String createCheckoutRequestKey() {
  final random = math.Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0,8)}-${hex.substring(8,12)}-${hex.substring(12,16)}-${hex.substring(16,20)}-${hex.substring(20)}';
}

void main() => runApp(const LunzeraShopApp());

class LunzeraShopApp extends StatefulWidget {
  const LunzeraShopApp({super.key});
  @override State<LunzeraShopApp> createState() => _LunzeraShopAppState();
}
class _LunzeraShopAppState extends State<LunzeraShopApp> with WidgetsBindingObserver {
  LunzeraDesignTheme design = LunzeraDesignTheme.gold;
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
      final loaded = await LunzeraDesignTheme.load(apiBaseUrl: apiBaseUrl, scope: 'customer');
      if (!mounted) return;
      if (loaded.template != design.template || loaded.primary != design.primary || loaded.secondary != design.secondary || loaded.background != design.background || loaded.text != design.text) {
        setState(() => design = loaded);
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
  @override Widget build(BuildContext context) => MaterialApp(
    title: 'LUNZERA SHOP', debugShowCheckedModeBanner: false,
    theme: design.toThemeData(), home: const ShopHomePage(),
  );
}

String formatLyd(double amount) => '${amount.toStringAsFixed(3)} ط¯.ظ„';

class LocalCart {
  static final Map<String, Map<String, dynamic>> items = {};
  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('lunzera_cart_items');
    if (raw == null) return;
    try {
      final decoded = jsonDecode(raw) as List;
      items.clear();
      for (final row in decoded) {
        final m = Map<String, dynamic>.from(row as Map);
        items[(m['cartKey'] ?? m['variantId'] ?? m['id']).toString()] = m;
      }
    } catch (_) { items.clear(); }
  }
  static Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('lunzera_cart_items', jsonEncode(items.values.toList()));
  }
  static Future<bool> add(Product p, {int quantity = 1, Map<String, dynamic>? variant}) async {
    final variantId = variant?['id']?.toString();
    final key = variantId ?? p.id;
    final current = items.containsKey(key) ? (items[key]!['quantity'] as int) : 0;
    if (current + quantity > 99) return false;
    final variantLabel = [variant?['colorName'], variant?['sizeName']].where((v) => v != null && v.toString().trim().isNotEmpty).join(' / ');
    final displayName = variantLabel.isEmpty ? p.name : '${p.name} â€” $variantLabel';
    final unitPrice = (variant?['priceLyd'] as num?)?.toDouble() ?? p.price;
    if (items.containsKey(key)) { items[key]!['quantity'] = current + quantity; }
    else items[key] = {'id':p.id,'cartKey':key,'variantId':variantId,'name':displayName,'price':unitPrice,'image':variant?['imageUrl'] ?? p.image,'quantity':quantity};
    await save();
    return true;
  }
  static Future<void> clear() async { items.clear(); await save(); }
  static Future<void> setQuantity(String id, int quantity) async {
    if (quantity <= 0) items.remove(id); else if (items.containsKey(id)) items[id]!['quantity'] = quantity.clamp(1, 99);
    await save();
  }
  static double get total => items.values.fold<double>(0, (sum, item) => sum + (item['price'] as num).toDouble() * (item['quantity'] as int));
  static int get count => items.values.fold<int>(0, (sum, item) => sum + (item['quantity'] as int));
}

class CustomerSession {
  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage();
  static const String _tokenKey = 'lunzera_auth_token';
  static const String _userKey = 'lunzera_auth_user';
  static String? token;
  static Map<String, dynamic>? user;
  static bool ready = false;

  // One-time migration: move legacy session values out of SharedPreferences.
  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final legacyToken = prefs.getString(_tokenKey);
      final legacyUser = prefs.getString(_userKey);
      final storedToken = await _secureStorage.read(key: _tokenKey);
      final storedUser = await _secureStorage.read(key: _userKey);
      if ((storedToken == null || storedToken.isEmpty) && legacyToken != null && legacyToken.isNotEmpty) {
        await _secureStorage.write(key: _tokenKey, value: legacyToken);
      }
      if (storedUser == null && legacyUser != null && legacyUser.isNotEmpty) {
        await _secureStorage.write(key: _userKey, value: legacyUser);
      }
      // Remove old plaintext copies after secure writes have succeeded.
      await prefs.remove(_tokenKey);
      await prefs.remove(_userKey);
      token = await _secureStorage.read(key: _tokenKey);
      final raw = await _secureStorage.read(key: _userKey);
      if (raw != null) {
        try { user = Map<String, dynamic>.from(jsonDecode(raw)); }
        catch (_) { user = null; await _secureStorage.delete(key: _userKey); }
      } else { user = null; }
      if (token == null || token!.isEmpty) user = null;
    } catch (_) {
      // Fail closed: do not use an unprotected token if secure storage is unavailable.
      token = null;
      user = null;
    } finally {
      ready = true;
    }
  }

  static Future<void> save(String newToken, Map<String, dynamic> newUser) async {
    // Persist securely before exposing the authenticated state to the UI.
    await _secureStorage.write(key: _tokenKey, value: newToken);
    await _secureStorage.write(key: _userKey, value: jsonEncode(newUser));
    token = newToken;
    user = newUser;
    ready = true;
  }

  static Future<void> logout() async {
    token = null;
    user = null;
    await _secureStorage.delete(key: _tokenKey);
    await _secureStorage.delete(key: _userKey);
    final prefs = await SharedPreferences.getInstance();
    // Also clear legacy keys left behind by older releases.
    await prefs.remove(_tokenKey);
    await prefs.remove(_userKey);
  }

  static bool get isLoggedIn => token != null && token!.isNotEmpty;
}


class Product {
  final String id, name, description;
  final String? categoryId;
  final double price;
  final List<String> images;
  final double? compareAtPrice;
  Product({required this.id, required this.name, required this.description,
    required this.price, this.categoryId, List<String>? images, this.compareAtPrice}) : images = images ?? [];
  String? get image => images.isNotEmpty ? images.first : null;
  factory Product.fromJson(Map<String, dynamic> json) {
    final images = (json['images'] as List? ?? []);
    return Product(
      id: json['id']?.toString() ?? '',
      name: (json['nameAr'] ?? json['nameEn'] ?? 'ظ…ظ†طھط¬').toString(),
      description: (json['descriptionAr'] ?? '').toString(),
      price: (json['priceLyd'] as num?)?.toDouble() ?? 0,
      categoryId: json['categoryId']?.toString(),
      images: images.map((e) => e is Map ? e['url']?.toString() ?? '' : '').where((e) => e.isNotEmpty).toList(),
      compareAtPrice: (json['compareAtPriceLyd'] as num?)?.toDouble(),
    );
  }
}

class ShopHomePage extends StatefulWidget {
  const ShopHomePage({super.key});
  @override
  State<ShopHomePage> createState() => _ShopHomePageState();
}

class _ShopHomePageState extends State<ShopHomePage> {
  final search = TextEditingController();
  List<Product> products = [];
  List<Map<String, dynamic>> categories = [];
  String? selectedCategory;
  bool loading = true;
  String? error;
  Set<String> favoriteIds = {};

  Future<void> loadFavorites() async { final prefs = await SharedPreferences.getInstance(); if (mounted) setState(() => favoriteIds = (prefs.getStringList('lunzera_favorites') ?? []).toSet()); }
  Future<void> toggleFavorite(String id) async { final prefs = await SharedPreferences.getInstance(); setState(() { if (!favoriteIds.add(id)) favoriteIds.remove(id); }); await prefs.setStringList('lunzera_favorites', favoriteIds.toList()); }

  @override
  void initState() { super.initState(); CustomerSession.load().then((_) { if (mounted) setState(() {}); }); loadFavorites(); LocalCart.load().then((_) { if (mounted) setState(() {}); }); loadCategories(); loadProducts(); }

  Future<void> loadCategories() async {
    try { final r = await http.get(Uri.parse('$apiBaseUrl/categories')).timeout(const Duration(seconds: 10));
      if (r.statusCode == 200 && mounted) { final d=jsonDecode(r.body) as Map<String,dynamic>; setState(() {categories=(d['categories'] as List? ?? []).cast<Map<String,dynamic>>();}); }
    } catch (_) { /* Categories are optional; product browsing remains available. */ }
  }

  Future<void> loadProducts([String query = '']) async {
    setState(() { loading = true; error = null; });
    try {
      final uri = Uri.parse('$apiBaseUrl/products').replace(
        queryParameters: {if(query.trim().isNotEmpty) 'q': query.trim(), if(selectedCategory!=null) 'categoryId': selectedCategory!},
      );
      final response = await http.get(uri).timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) throw Exception('طھط¹ط°ط± طھط­ظ…ظٹظ„ ط§ظ„ظ…ظ†طھط¬ط§طھ (${response.statusCode})');
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final items = (data['products'] as List? ?? [])
          .map((e) => Product.fromJson(e as Map<String, dynamic>)).toList();
      if (mounted) setState(() { products = items; loading = false; });
    } catch (_) {
      if (mounted) setState(() { loading = false; error = 'طھط¹ط°ط± ط§ظ„ط§طھطµط§ظ„ ط¨ط§ظ„ظ…طھط¬ط±. طھط­ظ‚ظ‚ ظ…ظ† طھط´ط؛ظٹظ„ ط§ظ„ط®ط§ط¯ظ….'; });
    }
  }

  @override
  void dispose() { search.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('LUNZERA', style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 1.2)),
        actions: [
          LnmNotificationsButton(apiBaseUrl: apiBaseUrl, tokenProvider: () => CustomerSession.token),
          IconButton(
            onPressed: () async {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => CustomerSession.isLoggedIn ? const AccountPage() : const AuthPage()));
              if (mounted) setState(() {});
            },
            icon: Icon(CustomerSession.isLoggedIn ? Icons.account_circle : Icons.person_outline),
          ),
          IconButton(
            onPressed: () async {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => const CartPage()));
              if (mounted) setState(() {});
            },
            icon: Stack(children: [
              const Icon(Icons.shopping_cart_outlined),
              if (LocalCart.count > 0)
                Positioned(
                  right: -4, top: -5,
                  child: CircleAvatar(
                    radius: 8, backgroundColor: Colors.white,
                    child: Text(LocalCart.count.toString(), style: const TextStyle(fontSize: 9, color: Color(0xFFC21868))),
                  ),
                ),
            ]),
          ),
          IconButton(onPressed: () => loadProducts(search.text), icon: const Icon(Icons.refresh)),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => loadProducts(search.text),
        child: CustomScrollView(slivers: [
          SliverToBoxAdapter(child: LnmBanner(apiBaseUrl: apiBaseUrl, placement: 'shop')),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('ط§ظƒطھط´ظپظٹ ط£ظ†ط§ظ‚طھظƒ ظ…ط¹ LUNZERA', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Color(0xFFC21868))),
              const SizedBox(height: 6),
              const Text('ط§ط®طھظٹط§ط±ط§طھ ظ…ظ…ظٹط²ط© ظˆطھط¬ط±ط¨ط© طھط³ظˆظ‚ ط³ظ‡ظ„ط©', style: TextStyle(color: Colors.black54)),
              const SizedBox(height: 16),
              TextField(
                controller: search,
                textInputAction: TextInputAction.search,
                onSubmitted: loadProducts,
                decoration: InputDecoration(
                  hintText: 'ط§ط¨ط­ط«ظٹ ط¹ظ† ظ…ظ†طھط¬...',
                  prefixIcon: const Icon(Icons.search),
                  filled: true, fillColor: Colors.white,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: const BorderSide(color: Color(0xFFF3C6DB))),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: const BorderSide(color: Color(0xFFF3C6DB))),
                ),
              ),
              if (categories.isNotEmpty) ...[
                const SizedBox(height: 12),
                SizedBox(
                  height: 42,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: ChoiceChip(
                          label: const Text('ط§ظ„ظƒظ„'),
                          selected: selectedCategory == null,
                          onSelected: (_) { setState(() => selectedCategory = null); loadProducts(search.text); },
                        ),
                      ),
                      ...categories.map((c) => Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: ChoiceChip(
                          label: Text((c['nameAr'] ?? 'ظ‚ط³ظ…').toString()),
                          selected: selectedCategory == c['id'],
                          onSelected: (_) { setState(() => selectedCategory = c['id']?.toString()); loadProducts(search.text); },
                        ),
                      )),
                    ],
                  ),
                ),
              ],
            ]),
          )),
          if (loading) const SliverFillRemaining(child: Center(child: CircularProgressIndicator(color: Color(0xFFC21868)))),
          if (!loading && error != null) SliverFillRemaining(child: Center(child: Padding(
            padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.cloud_off, size: 48, color: Colors.black38),
              const SizedBox(height: 12), Text(error!, textAlign: TextAlign.center),
              const SizedBox(height: 12), FilledButton(onPressed: () => loadProducts(search.text), child: const Text('ط¥ط¹ط§ط¯ط© ط§ظ„ظ…ط­ط§ظˆظ„ط©')),
            ]),
          ))),
          if (!loading && error == null && products.isEmpty) const SliverFillRemaining(child: Center(child: Text('ظ„ط§ طھظˆط¬ط¯ ظ…ظ†طھط¬ط§طھ ط­ط§ظ„ظٹط§ظ‹'))),
          if (!loading && error == null && products.isNotEmpty) SliverPadding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
            sliver: SliverGrid.builder(
              itemCount: products.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: .69,
              ),
              itemBuilder: (context, index) {
                final p = products[index];
                return InkWell(onTap: () async { await Navigator.push(context, MaterialPageRoute(builder: (_) => ProductDetailPage(product: p, isFavorite: favoriteIds.contains(p.id), onFavorite: () => toggleFavorite(p.id)))); if (mounted) setState(() {}); }, child: Container(
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: const Color(0xFFF4D5E3))),
                  clipBehavior: Clip.antiAlias,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Expanded(child: Stack(children: [
                      Positioned.fill(child: p.image == null
                        ? const ColoredBox(color: Color(0xFFFFF0F6), child: Icon(Icons.shopping_bag_outlined, size: 48, color: Color(0xFFC21868)) )
                        : Image.network(p.image!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const ColoredBox(color: Color(0xFFFFF0F6), child: Icon(Icons.image_not_supported)))),
                      Positioned(top: 6, right: 6, child: Material(color: Colors.white.withOpacity(.92), shape: const CircleBorder(), child: IconButton(iconSize: 19, visualDensity: VisualDensity.compact, onPressed: () => toggleFavorite(p.id), icon: Icon(favoriteIds.contains(p.id) ? Icons.favorite : Icons.favorite_border, color: const Color(0xFFC21868))))),
                    ])),
                    Padding(padding: const EdgeInsets.all(10), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 5),
                      Row(children: [Expanded(child: Text('${p.price.toStringAsFixed(3)} ط¯.ظ„', style: const TextStyle(color: Color(0xFFC21868), fontWeight: FontWeight.bold))), if (p.compareAtPrice != null && p.compareAtPrice! > p.price) Text('${p.compareAtPrice!.toStringAsFixed(3)}', style: const TextStyle(fontSize: 11, color: Colors.grey, decoration: TextDecoration.lineThrough))]),
                    ])),
                  ]),
                ));
              },
            ),
          ),
        ]),
      ),
    ),
  );
}


class AuthPage extends StatefulWidget {
  const AuthPage({super.key});
  @override State<AuthPage> createState() => _AuthPageState();
}
class _AuthPageState extends State<AuthPage> {
  final name = TextEditingController(); final identifier = TextEditingController(); final password = TextEditingController();
  bool registering = false, busy = false; String? error;
  @override void dispose() { name.dispose(); identifier.dispose(); password.dispose(); super.dispose(); }
  Future<void> submit() async {
    setState(() { busy = true; error = null; });
    try {
      final Map<String, dynamic> body;
      if (registering) {
        body = {'fullName': name.text.trim(), 'password': password.text};
        if (identifier.text.trim().contains('@')) { body['email'] = identifier.text.trim(); }
        else { body['phone'] = identifier.text.trim(); }
      } else {
        body = {'identifier': identifier.text.trim(), 'password': password.text};
      }
      final response = await http.post(Uri.parse('$apiBaseUrl/auth/${registering ? 'register' : 'login'}'), headers: {'Content-Type':'application/json'}, body: jsonEncode(body)).timeout(const Duration(seconds: 15));
      final data = jsonDecode(response.body) as Map<String,dynamic>;
      if (response.statusCode < 200 || response.statusCode >= 300 || data['token']==null || data['user']==null) throw Exception((data['message'] ?? 'طھط¹ط°ط± طھط³ط¬ظٹظ„ ط§ظ„ط¯ط®ظˆظ„').toString());
      await CustomerSession.save(data['token'].toString(), Map<String,dynamic>.from(data['user'] as Map));
      if (mounted) Navigator.pop(context);
    } catch (e) { if (mounted) setState(() => error = e.toString().replaceFirst('Exception: ','')); }
    if (mounted) setState(() { busy = false; });
  }
  @override Widget build(BuildContext context) => Directionality(textDirection: TextDirection.rtl, child: Scaffold(appBar: AppBar(title: Text(registering ? 'ط¥ظ†ط´ط§ط، ط­ط³ط§ط¨' : 'طھط³ط¬ظٹظ„ ط§ظ„ط¯ط®ظˆظ„')), body: ListView(padding: const EdgeInsets.all(22), children: [
    const Icon(Icons.person_outline, size: 70, color: Color(0xFFC21868)), const SizedBox(height: 8),
    Text(registering ? 'ط§ظ†ط¶ظ…ظٹ ط¥ظ„ظ‰ LUNZERA' : 'ظ…ط±ط­ط¨ط§ظ‹ ط¨ط¹ظˆط¯طھظƒ', textAlign: TextAlign.center, style: const TextStyle(fontSize: 22,fontWeight: FontWeight.bold)),
    const SizedBox(height: 22), if(registering) TextField(controller:name, decoration: const InputDecoration(labelText:'ط§ظ„ط§ط³ظ… ط§ظ„ظƒط§ظ…ظ„', border:OutlineInputBorder()), textInputAction:TextInputAction.next),
    if(registering) const SizedBox(height: 12), TextField(controller:identifier, keyboardType:TextInputType.emailAddress, decoration: const InputDecoration(labelText:'ط±ظ‚ظ… ط§ظ„ظ‡ط§طھظپ ط£ظˆ ط§ظ„ط¨ط±ظٹط¯ ط§ظ„ط¥ظ„ظƒطھط±ظˆظ†ظٹ', border:OutlineInputBorder()), textInputAction:TextInputAction.next),
    const SizedBox(height: 12), TextField(controller:password, obscureText:true, decoration: InputDecoration(labelText:'ظƒظ„ظ…ط© ط§ظ„ظ…ط±ظˆط±', helperText:registering ? '10 ط£ط­ط±ظپ ط¹ظ„ظ‰ ط§ظ„ط£ظ‚ظ„' : null, border:const OutlineInputBorder()), onSubmitted: (_) => submit()),
    if(error != null) Padding(padding:const EdgeInsets.only(top:14), child:Text(error!, style:const TextStyle(color:Colors.red))),
    const SizedBox(height: 20), FilledButton(onPressed:busy ? null : submit, child:Padding(padding:const EdgeInsets.all(12), child:Text(busy ? 'ط¬ط§ط±ظچ ط§ظ„طھظ†ظپظٹط°...' : registering ? 'ط¥ظ†ط´ط§ط، ط§ظ„ط­ط³ط§ط¨' : 'طھط³ط¬ظٹظ„ ط§ظ„ط¯ط®ظˆظ„'))),
    TextButton(onPressed:busy ? null : () => setState(() { registering=!registering; error=null; }), child:Text(registering ? 'ظ„ط¯ظٹظƒ ط­ط³ط§ط¨طں طھط³ط¬ظٹظ„ ط§ظ„ط¯ط®ظˆظ„' : 'ظ„ظٹط³ ظ„ط¯ظٹظƒ ط­ط³ط§ط¨طں ط£ظ†ط´ط¦ظٹ ط­ط³ط§ط¨ط§ظ‹ ط¬ط¯ظٹط¯ط§ظ‹')),
    const SizedBox(height:10), const Text('ظٹطھط·ظ„ط¨ ط§ظ„ط§طھطµط§ظ„ ط¨ط®ط§ط¯ظ… LUNZERA. ط¹ظ†ط¯ ط¥ظ†ط´ط§ط، ط­ط³ط§ط¨طŒ ظٹط¬ط¨ ط£ظ† طھظƒظˆظ† ظƒظ„ظ…ط© ط§ظ„ظ…ط±ظˆط± 10 ط£ط­ط±ظپ ط¹ظ„ظ‰ ط§ظ„ط£ظ‚ظ„.',textAlign:TextAlign.center,style:TextStyle(color:Colors.black54,fontSize:12))
  ])));
}


Map<String, String> customerHeaders() => {
  'Content-Type': 'application/json',
  if (CustomerSession.token != null) 'Authorization': 'Bearer ${CustomerSession.token}',
};

// Parse API responses defensively and clear the local session when the API rejects it.
Map<String, dynamic> apiResponseData(http.Response response) {
  try {
    final decoded = jsonDecode(response.body);
    if (decoded is Map<String, dynamic>) return decoded;
    return <String, dynamic>{};
  } catch (_) {
    return <String, dynamic>{};
  }
}

Future<void> handleExpiredSession(http.Response response) async {
  if (response.statusCode == 401 && CustomerSession.isLoggedIn) {
    await CustomerSession.logout();
  }
}
String apiErrorMessage(http.Response response, String fallback) {
  final data = apiResponseData(response);
  final message = data['message'];
  if (message is String && message.trim().isNotEmpty) return message;
  if (response.statusCode == 401) return 'ط§ظ†طھظ‡طھ ط¬ظ„ط³ط© ط§ظ„ط¯ط®ظˆظ„. ط³ط¬ظ‘ظ„ظٹ ط§ظ„ط¯ط®ظˆظ„ ظ…ظ† ط¬ط¯ظٹط¯.';
  if (response.statusCode >= 500) return 'ط­ط¯ط« ط®ط·ط£ ظپظٹ ط§ظ„ط®ط§ط¯ظ…. ط­ط§ظˆظ„ ظ…ط±ط© ط£ط®ط±ظ‰ ظ„ط§ط­ظ‚ط§ظ‹.';
  return fallback;
}

// V0.59: classify tracking failures so the customer sees a useful, non-generic hint.
String trackingFailureMessage(http.Response response) {
  switch (response.statusCode) {
    case 401:
      return 'ط§ظ†طھظ‡طھ ط¬ظ„ط³ط© ط§ظ„ط¯ط®ظˆظ„. ط³ط¬ظ‘ظ„ظٹ ط§ظ„ط¯ط®ظˆظ„ ظ…ظ† ط¬ط¯ظٹط¯ ظ„ظ…طھط§ط¨ط¹ط© ط§ظ„ط·ظ„ط¨.';
    case 403:
      return 'ظ„ظٹط³ ظ„ط¯ظٹظƒ طµظ„ط§ط­ظٹط© ط¹ط±ط¶ طھط­ط¯ظٹط«ط§طھ ظ‡ط°ط§ ط§ظ„ط·ظ„ط¨.';
    case 404:
      return 'ظ„ظ… ظٹطھظ… ط§ظ„ط¹ط«ظˆط± ط¹ظ„ظ‰ ط¨ظٹط§ظ†ط§طھ ظ…طھط§ط¨ط¹ط© ظ„ظ‡ط°ط§ ط§ظ„ط·ظ„ط¨.';
    case 408:
      return 'ط§ظ†طھظ‡طھ ظ…ظ‡ظ„ط© ط·ظ„ط¨ ط§ظ„طھطھط¨ط¹. ط³طھطھظ… ط§ظ„ظ…ط­ط§ظˆظ„ط© طھظ„ظ‚ط§ط¦ظٹط§ظ‹.';
    case 429:
      return 'ط·ظ„ط¨ط§طھ ط§ظ„طھطھط¨ط¹ ظƒط«ظٹط±ط© ظ…ط¤ظ‚طھط§ظ‹. ط³ظ†ظ†طھط¸ط± ظ‚ط¨ظ„ ط§ظ„ظ…ط­ط§ظˆظ„ط© ط§ظ„طھط§ظ„ظٹط©.';
    default:
      if (response.statusCode >= 500) return 'ط®ط¯ظ…ط© ط§ظ„طھطھط¨ط¹ طھظˆط§ط¬ظ‡ ظ…ط´ظƒظ„ط© ظ…ط¤ظ‚طھط©. ط³طھطھظ… ط§ظ„ظ…ط­ط§ظˆظ„ط© طھظ„ظ‚ط§ط¦ظٹط§ظ‹.';
      if (response.statusCode >= 400) return 'طھط¹ط°ط± ط·ظ„ط¨ طھط­ط¯ظٹط« ط§ظ„طھطھط¨ط¹ (${response.statusCode}).';
      return 'طھط¹ط°ط± ظ‚ط±ط§ط،ط© ط§ط³طھط¬ط§ط¨ط© ط§ظ„طھطھط¨ط¹. ط³طھطھظ… ط§ظ„ظ…ط­ط§ظˆظ„ط© طھظ„ظ‚ط§ط¦ظٹط§ظ‹.';
  }
}

String orderStatusArabic(String status) {
  const labels = {'pending':'ظ‚ظٹط¯ ط§ظ„ظ…ط±ط§ط¬ط¹ط©','confirmed':'طھظ… ط§ظ„طھط£ظƒظٹط¯','preparing':'ظ‚ظٹط¯ ط§ظ„طھط¬ظ‡ظٹط²','processing':'ظ‚ظٹط¯ ط§ظ„طھط¬ظ‡ظٹط²','ready_for_delivery':'ط¬ط§ظ‡ط² ظ„ظ„طھط³ظ„ظٹظ…','out_for_delivery':'ظپظٹ ط§ظ„ط·ط±ظٹظ‚ ط¥ظ„ظٹظƒ','shipped':'طھظ… ط§ظ„ط´ط­ظ†','delivered':'طھظ… ط§ظ„طھط³ظ„ظٹظ…','cancelled':'ظ…ظ„ط؛ظٹ','failed_delivery':'طھط¹ط°ط± ط§ظ„طھط³ظ„ظٹظ…'};
  return labels[status] ?? status;
}
String orderTimelineLabel(Map<String, dynamic> event) {
  final type=(event['type'] ?? '').toString();
  if(type=='assigned') return 'طھظ… طھط¹ظٹظٹظ† ظ…ظ†ط¯ظˆط¨';
  if(type=='accepted') return 'ط§ط³طھظ„ظ… ط§ظ„ظ…ظ†ط¯ظˆط¨ ط§ظ„ظ…ظ‡ظ…ط©';
  if(type=='status') return orderStatusArabic((event['toStatus'] ?? '').toString());
  const labels={'picked_up':'طھظ… ط§ط³طھظ„ط§ظ… ط§ظ„ط´ط­ظ†ط©','out_for_delivery':'ط§ظ„ط·ظ„ط¨ ظپظٹ ط§ظ„ط·ط±ظٹظ‚','delivered':'طھظ… ط§ظ„طھط³ظ„ظٹظ…','failed_delivery':'طھط¹ط°ط± ط§ظ„طھط³ظ„ظٹظ…'};
  return labels[type] ?? orderStatusArabic(type);
}
String timelineDateLabel(dynamic value) {
  final raw=(value ?? '').toString();
  final parsed=DateTime.tryParse(raw)?.toLocal();
  if(parsed==null) return raw;
  final mm=parsed.month.toString().padLeft(2,'0');
  final dd=parsed.day.toString().padLeft(2,'0');
  final hh=parsed.hour.toString().padLeft(2,'0');
  final min=parsed.minute.toString().padLeft(2,'0');
  return '$dd/$mm/${parsed.year} آ· $hh:$min';
}

class AccountPage extends StatelessWidget {
  const AccountPage({super.key});
  @override Widget build(BuildContext context) => Directionality(textDirection:TextDirection.rtl, child:Scaffold(appBar:AppBar(title:const Text('ط­ط³ط§ط¨ظٹ')), body:ListView(padding:const EdgeInsets.all(20),children:[
    const CircleAvatar(radius:42,backgroundColor:Color(0xFFFCE4EF),child:Icon(Icons.person,color:Color(0xFFC21868),size:42)),const SizedBox(height:16),
    Text((CustomerSession.user?['fullName'] ?? 'ط¹ظ…ظٹظ„ LUNZERA').toString(),textAlign:TextAlign.center,style:const TextStyle(fontSize:22,fontWeight:FontWeight.bold)),
    const SizedBox(height:8), if(CustomerSession.user?['phone']!=null) Text(CustomerSession.user!['phone'].toString(),textAlign:TextAlign.center), if(CustomerSession.user?['email']!=null) Text(CustomerSession.user!['email'].toString(),textAlign:TextAlign.center),
    const SizedBox(height:26),
    Card(child:ListTile(leading:const Icon(Icons.shopping_bag_outlined,color:Color(0xFFC21868)),title:const Text('ط·ظ„ط¨ط§طھظٹ'),subtitle:const Text('ظ…طھط§ط¨ط¹ط© ط§ظ„ط·ظ„ط¨ط§طھ ظˆط­ط§ظ„ط§طھظ‡ط§'),trailing:const Icon(Icons.chevron_left),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const MyOrdersPage())))),
    const _NotificationCenterEntry(),
    Card(child:ListTile(leading:const Icon(Icons.location_on_outlined,color:Color(0xFFC21868)),title:const Text('ط¹ظ†ط§ظˆظٹظ† ط§ظ„طھظˆطµظٹظ„'),subtitle:const Text('ط¥ط¶ط§ظپط© ظˆط­ط°ظپ ط§ظ„ط¹ظ†ط§ظˆظٹظ†'),trailing:const Icon(Icons.chevron_left),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const CustomerAddressesPage())))),
    const SizedBox(height:24), OutlinedButton.icon(onPressed:() async { await CustomerSession.logout(); if(context.mounted) Navigator.pop(context); }, icon:const Icon(Icons.logout), label:const Text('طھط³ط¬ظٹظ„ ط§ظ„ط®ط±ظˆط¬'))
  ])));
}


// V0.49: live unread counter on the account entry; refresh after returning from inbox.
class _NotificationCenterEntry extends StatefulWidget {
  const _NotificationCenterEntry();
  @override State<_NotificationCenterEntry> createState() => _NotificationCenterEntryState();
}
class _NotificationCenterEntryState extends State<_NotificationCenterEntry> {
  static const _prefix = 'lunzera_order_notices_';
  int _unread = 0;
  @override void initState() { super.initState(); _refresh(); }
  Future<void> _refresh() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      var count = 0;
      for (final key in prefs.getKeys().where((k) => k.startsWith(_prefix))) {
        final raw = prefs.getString(key);
        if (raw == null) continue;
        try {
          final decoded = jsonDecode(raw);
          if (decoded is List) count += decoded.whereType<Map>().where((n) => n['read'] != true).length;
        } catch (_) { /* Ignore malformed local notice data. */ }
      }
      if (mounted) setState(() => _unread = count);
    } catch (_) { if (mounted) setState(() => _unread = 0); }
  }
  Future<void> _open() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => const OrderNotificationsInboxPage()));
    await _refresh();
  }
  @override Widget build(BuildContext context) => Card(child: ListTile(
    leading: const Icon(Icons.notifications_active_outlined, color: Color(0xFFC21868)),
    title: const Text('ظ…ط±ظƒط² ط§ظ„ط¥ط´ط¹ط§ط±ط§طھ'),
    subtitle: Text(_unread == 0 ? 'ط¬ظ…ظٹط¹ طھظ†ط¨ظٹظ‡ط§طھ ط§ظ„ط·ظ„ط¨ط§طھ ظپظٹ ظ…ظƒط§ظ† ظˆط§ط­ط¯' : '$_unread ط¥ط´ط¹ط§ط± ط؛ظٹط± ظ…ظ‚ط±ظˆط،'),
    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
      if (_unread > 0) Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4), decoration: BoxDecoration(color: const Color(0xFFC21868), borderRadius: BorderRadius.circular(18)), child: Text(_unread > 99 ? '99+' : '$_unread', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
      const Icon(Icons.chevron_left),
    ]), onTap: _open,
  ));
}




class CustomerAddressesPage extends StatefulWidget {
  const CustomerAddressesPage({super.key});
  @override State<CustomerAddressesPage> createState()=>_CustomerAddressesPageState();
}
class _CustomerAddressesPageState extends State<CustomerAddressesPage> {
  List<Map<String,dynamic>> addresses=[]; bool busy=false; String? error;
  @override void initState(){super.initState();load();}
  Future<void> load() async {setState(() { busy=true; error=null; });try{final r=await http.get(Uri.parse('$apiBaseUrl/addresses'),headers:customerHeaders()).timeout(const Duration(seconds:12));final d=jsonDecode(r.body);if(r.statusCode!=200)throw Exception(d['message']??'طھط¹ط°ط± طھط­ظ…ظٹظ„ ط§ظ„ط¹ظ†ط§ظˆظٹظ†');if(mounted)setState(()=>addresses=(d['addresses'] as List? ?? []).map((x)=>Map<String,dynamic>.from(x)).toList());}catch(e){if(mounted)setState(()=>error=e.toString().replaceFirst('Exception: ',''));}if(mounted)setState(()=>busy=false);}
  Future<void> remove(Map<String,dynamic> a) async {try{final r=await http.delete(Uri.parse('$apiBaseUrl/addresses/${a['id']}'),headers:customerHeaders()).timeout(const Duration(seconds:12));if(r.statusCode<200||r.statusCode>=300)throw Exception((jsonDecode(r.body)['message']??'طھط¹ط°ط± ط­ط°ظپ ط§ظ„ط¹ظ†ظˆط§ظ†').toString());await load();}catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString().replaceFirst('Exception: ',''))));}}
  Future<void> addAddress() async {final saved=await Navigator.push<bool>(context,MaterialPageRoute(builder:(_)=>const AddressEditPage()));if(saved==true)load();}
  @override Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(title: const Text('ط¹ظ†ط§ظˆظٹظ† ط§ظ„طھظˆطµظٹظ„')),
      floatingActionButton: FloatingActionButton.extended(onPressed: addAddress, icon: const Icon(Icons.add), label: const Text('ط¥ط¶ط§ظپط© ط¹ظ†ظˆط§ظ†')),
      body: RefreshIndicator(
        onRefresh: load,
        child: busy && addresses.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (error != null) Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(error!, style: const TextStyle(color: Colors.red)), TextButton.icon(onPressed: load, icon: const Icon(Icons.refresh), label: const Text('ط¥ط¹ط§ط¯ط© ط§ظ„ظ…ط­ط§ظˆظ„ط©'))]),
                if (addresses.isEmpty && error == null)
                  const Padding(padding: EdgeInsets.all(24), child: Text('ظ„ط§ طھظˆط¬ط¯ ط¹ظ†ط§ظˆظٹظ† ظ…ط­ظپظˆط¸ط© ط¨ط¹ط¯.', textAlign: TextAlign.center)),
                ...addresses.map((a) => Card(
                  child: ListTile(
                    leading: Icon(a['isDefault'] == true ? Icons.home : Icons.location_on_outlined, color: const Color(0xFFC21868)),
                    title: Text((a['label'] ?? 'ط¹ظ†ظˆط§ظ† ط§ظ„طھظˆطµظٹظ„').toString()),
                    subtitle: Text('${a['addressText'] ?? ''}${(a['buildingDetails'] ?? '').toString().isEmpty ? '' : '\n${a['buildingDetails']}'}${a['isDefault'] == true ? '\nط§ظ„ط¹ظ†ظˆط§ظ† ط§ظ„ط§ظپطھط±ط§ط¶ظٹ' : ''}'),
                    trailing: IconButton(tooltip: 'ط­ط°ظپ', icon: const Icon(Icons.delete_outline, color: Colors.red), onPressed: () => remove(a)),
                  ),
                )),
              ],
            ),
      ),
    ),
  );
}

class AddressEditPage extends StatefulWidget {const AddressEditPage({super.key});@override State<AddressEditPage> createState()=>_AddressEditPageState();}
class _AddressEditPageState extends State<AddressEditPage>{final label=TextEditingController(text:'ط§ظ„ظ…ظ†ط²ظ„');final address=TextEditingController();final details=TextEditingController();bool isDefault=false,busy=false;String? error;@override void dispose(){label.dispose();address.dispose();details.dispose();super.dispose();}
Future<void> save()async{if(address.text.trim().length<5){setState(()=>error='ط§ظƒطھط¨ظٹ ط§ظ„ط¹ظ†ظˆط§ظ† ط¨ط§ظ„طھظپطµظٹظ„ (5 ط£ط­ط±ظپ ط¹ظ„ظ‰ ط§ظ„ط£ظ‚ظ„).');return;}setState(()=>busy=true);try{final r=await http.post(Uri.parse('$apiBaseUrl/addresses'),headers:customerHeaders(),body:jsonEncode({'label':label.text.trim(),'addressText':address.text.trim(),'buildingDetails':details.text.trim().isEmpty?null:details.text.trim(),'isDefault':isDefault})).timeout(const Duration(seconds:15));final d=jsonDecode(r.body);if(r.statusCode<200||r.statusCode>=300)throw Exception(d['message']??'طھط¹ط°ط± ط­ظپط¸ ط§ظ„ط¹ظ†ظˆط§ظ†');if(mounted)Navigator.pop(context,true);}catch(e){if(mounted)setState(()=>error=e.toString().replaceFirst('Exception: ',''));}if(mounted)setState(()=>busy=false);}
@override Widget build(BuildContext context)=>Directionality(textDirection:TextDirection.rtl,child:Scaffold(appBar:AppBar(title:const Text('ط¹ظ†ظˆط§ظ† ط¬ط¯ظٹط¯')),body:ListView(padding:const EdgeInsets.all(20),children:[TextField(controller:label,decoration:const InputDecoration(labelText:'ط§ط³ظ… ط§ظ„ط¹ظ†ظˆط§ظ† (ط§ظ„ظ…ظ†ط²ظ„ / ط§ظ„ط¹ظ…ظ„)',border:OutlineInputBorder())),const SizedBox(height:12),TextField(controller:address,minLines:2,maxLines:4,decoration:const InputDecoration(labelText:'ط§ظ„ط¹ظ†ظˆط§ظ† ط¨ط§ظ„طھظپطµظٹظ„',hintText:'ط§ظ„ظ…ط¯ظٹظ†ط©طŒ ط§ظ„ظ…ظ†ط·ظ‚ط©طŒ ط§ظ„ط´ط§ط±ط¹...',border:OutlineInputBorder())),const SizedBox(height:12),TextField(controller:details,decoration:const InputDecoration(labelText:'طھظپط§طµظٹظ„ ط¥ط¶ط§ظپظٹط© (ط±ظ‚ظ… ط§ظ„ظ…ط¨ظ†ظ‰طŒ ط§ظ„ط¯ظˆط±...)',border:OutlineInputBorder())),CheckboxListTile(value:isDefault,onChanged:(v)=>setState(()=>isDefault=v??false),title:const Text('ط§ط¬ط¹ظ„ ظ‡ط°ط§ ط¹ظ†ظˆط§ظ†ظٹ ط§ظ„ط§ظپطھط±ط§ط¶ظٹ'),contentPadding:EdgeInsets.zero),if(error!=null)Text(error!,style:const TextStyle(color:Colors.red)),const SizedBox(height:14),FilledButton(onPressed:busy?null:save,child:Text(busy?'ط¬ط§ط±ظچ ط§ظ„ط­ظپط¸...':'ط­ظپط¸ ط§ظ„ط¹ظ†ظˆط§ظ†'))])));
}
// V0.47: Local quiet-hours helper. Suppresses foreground snackbars during the configured interval.
class _NoticeQuietHours {
  static int _minuteOfDay(String value, int fallback) {
    final parts = value.split(':');
    if (parts.length != 2) return fallback;
    final h = int.tryParse(parts[0]); final m = int.tryParse(parts[1]);
    if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) return fallback;
    return h * 60 + m;
  }
  static bool active(SharedPreferences prefs, {DateTime? now}) {
    if (!(prefs.getBool('lunzera_quiet_hours_enabled') ?? false)) return false;
    final start = _minuteOfDay(prefs.getString('lunzera_quiet_hours_start') ?? '22:00', 22 * 60);
    final end = _minuteOfDay(prefs.getString('lunzera_quiet_hours_end') ?? '07:00', 7 * 60);
    final current = (now ?? DateTime.now()).hour * 60 + (now ?? DateTime.now()).minute;
    if (start == end) return true; // Equal endpoints mean all-day quiet mode.
    return start < end ? current >= start && current < end : current >= start || current < end;
  }
}

// V0.46/V0.47: Local category preferences and quiet-hours controls (in-app only).
class NotificationPreferencesPage extends StatefulWidget {
  const NotificationPreferencesPage({super.key});
  @override State<NotificationPreferencesPage> createState() => _NotificationPreferencesPageState();
}

class _NotificationPreferencesPageState extends State<NotificationPreferencesPage> {
  static const _keys = {'order': 'lunzera_notify_order', 'delivery': 'lunzera_notify_delivery', 'payment': 'lunzera_notify_payment'};
  static const _statusLabels = {'pending': 'ظ‚ظٹط¯ ط§ظ„ظ…ط±ط§ط¬ط¹ط©', 'confirmed': 'طھظ… ط§ظ„طھط£ظƒظٹط¯', 'preparing': 'ظ‚ظٹط¯ ط§ظ„طھط¬ظ‡ظٹط²', 'processing': 'ظ‚ظٹط¯ ط§ظ„طھط¬ظ‡ظٹط² (ط¨ط¯ظٹظ„)', 'ready_for_delivery': 'ط¬ط§ظ‡ط² ظ„ظ„طھط³ظ„ظٹظ…', 'out_for_delivery': 'ظپظٹ ط§ظ„ط·ط±ظٹظ‚ ط¥ظ„ظٹظƒ', 'shipped': 'طھظ… ط§ظ„ط´ط­ظ†', 'delivered': 'طھظ… ط§ظ„طھط³ظ„ظٹظ…', 'cancelled': 'ظ…ظ„ط؛ظٹ', 'failed_delivery': 'طھط¹ط°ط± ط§ظ„طھط³ظ„ظٹظ…'};
  final Map<String, bool> _statusEnabled = {for (final status in ['pending','confirmed','preparing','processing','ready_for_delivery','out_for_delivery','shipped','delivered','cancelled','failed_delivery']) status: true};
  static const _quietEnabledKey = 'lunzera_quiet_hours_enabled';
  static const _quietStartKey = 'lunzera_quiet_hours_start';
  static const _quietEndKey = 'lunzera_quiet_hours_end';
  Map<String, bool> _enabled = {'order': true, 'delivery': true, 'payment': true};
  bool _quietEnabled = false;
  TimeOfDay _quietStart = const TimeOfDay(hour: 22, minute: 0);
  TimeOfDay _quietEnd = const TimeOfDay(hour: 7, minute: 0);
  bool _loaded = false;
  @override void initState() { super.initState(); _load(); }
  String _timeString(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  TimeOfDay _parseTime(String? raw, TimeOfDay fallback) {
    if (raw == null) return fallback;
    final parts = raw.split(':');
    if (parts.length != 2) return fallback;
    final h = int.tryParse(parts[0]); final m = int.tryParse(parts[1]);
    if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) return fallback;
    return TimeOfDay(hour: h, minute: m);
  }
  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      for (final entry in _keys.entries) { _enabled[entry.key] = prefs.getBool(entry.value) ?? true; }
      for (final status in _statusLabels.keys) { _statusEnabled[status] = prefs.getBool('lunzera_notify_status_$status') ?? true; }
      _quietEnabled = prefs.getBool(_quietEnabledKey) ?? false;
      _quietStart = _parseTime(prefs.getString(_quietStartKey), const TimeOfDay(hour: 22, minute: 0));
      _quietEnd = _parseTime(prefs.getString(_quietEndKey), const TimeOfDay(hour: 7, minute: 0));
      _loaded = true;
    });
  }
  Future<void> _set(String category, bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keys[category]!, value);
    if (mounted) setState(() => _enabled[category] = value);
  }
  Future<void> _setStatus(String status, bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('lunzera_notify_status_$status', value);
    if (mounted) setState(() => _statusEnabled[status] = value);
  }
  Future<void> _setQuietEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_quietEnabledKey, value);
    if (mounted) setState(() => _quietEnabled = value);
  }
  Future<void> _chooseTime(bool start) async {
    final chosen = await showTimePicker(context: context, initialTime: start ? _quietStart : _quietEnd, helpText: start ? 'ط¨ط¯ط§ظٹط© ظˆظ‚طھ ط§ظ„ظ‡ط¯ظˆط،' : 'ظ†ظ‡ط§ظٹط© ظˆظ‚طھ ط§ظ„ظ‡ط¯ظˆط،');
    if (chosen == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(start ? _quietStartKey : _quietEndKey, _timeString(chosen));
    if (mounted) setState(() { if (start) { _quietStart = chosen; } else { _quietEnd = chosen; } });
  }
  @override Widget build(BuildContext context) => Directionality(textDirection: TextDirection.rtl, child: Scaffold(
    appBar: AppBar(title: const Text('ط¥ط¹ط¯ط§ط¯ط§طھ ط§ظ„ط¥ط´ط¹ط§ط±ط§طھ')),
    body: !_loaded ? const Center(child: CircularProgressIndicator()) : ListView(padding: const EdgeInsets.all(16), children: [
      const Card(child: Padding(padding: EdgeInsets.all(14), child: Text('طھط­ظƒظ… ظپظٹ ط§ظ„طھظ†ط¨ظٹظ‡ط§طھ ط§ظ„طھظٹ طھط¸ظ‡ط± ط¯ط§ط®ظ„ ط§ظ„طھط·ط¨ظٹظ‚ ط¹ظ†ط¯ ظ…طھط§ط¨ط¹ط© ط§ظ„ط·ظ„ط¨. ظ‡ط°ظ‡ ط§ظ„ط¥ط¹ط¯ط§ط¯ط§طھ ظ…ط­ظ„ظٹط© ط¹ظ„ظ‰ ظ‡ط°ط§ ط§ظ„ط¬ظ‡ط§ط² ظˆظ„ط§ طھطھط­ظƒظ… ط¨ط¥ط´ط¹ط§ط±ط§طھ ط§ظ„ظ†ط¸ط§ظ… ط£ظˆ Push.'))),
      const SizedBox(height: 8),
      SwitchListTile(value: _enabled['order'] ?? true, onChanged: (v) => _set('order', v), secondary: const Icon(Icons.shopping_bag_outlined), title: const Text('طھظ†ط¨ظٹظ‡ط§طھ ط§ظ„ط·ظ„ط¨ط§طھ'), subtitle: const Text('طھط؛ظٹظٹط±ط§طھ ط­ط§ظ„ط© ط§ظ„ط·ظ„ط¨ ظˆطھط¬ظ‡ظٹط² ط§ظ„ط·ظ„ط¨')),
      SwitchListTile(value: _enabled['delivery'] ?? true, onChanged: (v) => _set('delivery', v), secondary: const Icon(Icons.local_shipping_outlined), title: const Text('طھظ†ط¨ظٹظ‡ط§طھ ط§ظ„طھظˆطµظٹظ„'), subtitle: const Text('ط®ط±ظˆط¬ ط§ظ„ظ…ظ†ط¯ظˆط¨ ظˆط­ط§ظ„ط§طھ ط§ظ„طھظˆطµظٹظ„ ظˆط§ظ„طھط³ظ„ظٹظ…')),
      const Padding(padding: EdgeInsets.only(top: 12, bottom: 4), child: Text('طھظپطµظٹظ„ ط§ظ„طھظ†ط¨ظٹظ‡ط§طھ ط­ط³ط¨ ط­ط§ظ„ط© ط§ظ„ط·ظ„ط¨', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
      ..._statusLabels.entries.map((entry) { final isDelivery = {'ready_for_delivery','out_for_delivery','shipped','delivered','failed_delivery'}.contains(entry.key); return SwitchListTile(dense: true, value: _statusEnabled[entry.key] ?? true, onChanged: (_enabled[isDelivery ? 'delivery' : 'order'] ?? true) ? (v) => _setStatus(entry.key, v) : null, secondary: Icon(isDelivery ? Icons.local_shipping_outlined : Icons.shopping_bag_outlined), title: Text(entry.value), subtitle: Text(isDelivery ? 'طھظ†ط¨ظٹظ‡ طھظˆطµظٹظ„' : 'طھظ†ط¨ظٹظ‡ ط·ظ„ط¨')); }),
      SwitchListTile(value: _enabled['payment'] ?? true, onChanged: (v) => _set('payment', v), secondary: const Icon(Icons.payments_outlined), title: const Text('طھظ†ط¨ظٹظ‡ط§طھ ط§ظ„ط¯ظپط¹'), subtitle: const Text('ط¥ط´ط¹ط§ط±ط§طھ ط§ظ„ط¯ظپط¹ (ط¹ظ†ط¯ طھظˆظپط± ط£ط­ط¯ط§ط« ظ…ط±طھط¨ط·ط©)')),
      const SizedBox(height: 10),
      const Text('ط£ظˆظ‚ط§طھ ط§ظ„ظ‡ط¯ظˆط،', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      SwitchListTile(value: _quietEnabled, onChanged: _setQuietEnabled, secondary: const Icon(Icons.nightlight_round), title: const Text('ظƒطھظ… ط§ظ„طھظ†ط¨ظٹظ‡ط§طھ ط®ظ„ط§ظ„ ظپطھط±ط© ظ…ط­ط¯ط¯ط©'), subtitle: const Text('ظٹظˆظ‚ظپ ط§ظ„طھظ†ط¨ظٹظ‡ ط§ظ„ط¸ط§ظ‡ط± ظپظ‚ط·طŒ ظ…ط¹ ط§ط³طھظ…ط±ط§ط± ط­ظپط¸ ط³ط¬ظ„ ط§ظ„ط¥ط´ط¹ط§ط±')),
      Card(child: Column(children: [
        ListTile(leading: const Icon(Icons.bedtime_outlined), title: const Text('ظٹط¨ط¯ط£ ط§ظ„ظ‡ط¯ظˆط،'), trailing: Text(_quietStart.format(context)), onTap: _quietEnabled ? () => _chooseTime(true) : null),
        const Divider(height: 1),
        ListTile(leading: const Icon(Icons.wb_sunny_outlined), title: const Text('ظٹظ†طھظ‡ظٹ ط§ظ„ظ‡ط¯ظˆط،'), trailing: Text(_quietEnd.format(context)), onTap: _quietEnabled ? () => _chooseTime(false) : null),
        const Padding(padding: EdgeInsets.all(12), child: Text('طھط¯ط¹ظ… ط§ظ„ظپطھط±ط© ط¹ط¨ظˆط± ظ…ظ†طھطµظپ ط§ظ„ظ„ظٹظ„طŒ ظ…ط«ظ„ 22:00 ط¥ظ„ظ‰ 07:00. ط¥ط°ط§ طھط³ط§ظˆظ‰ ظˆظ‚طھ ط§ظ„ط¨ط¯ط§ظٹط© ظˆط§ظ„ظ†ظ‡ط§ظٹط© ظپط³ظٹظڈط¹طھط¨ط± ط§ظ„ظ‡ط¯ظˆط، ط·ظˆط§ظ„ ط§ظ„ظٹظˆظ….', style: TextStyle(color: Colors.black54))),
      ])),
      const Divider(),
      const ListTile(leading: Icon(Icons.info_outline), title: Text('ظ…ظ„ط§ط­ط¸ط©'), subtitle: Text('ط¥ظٹظ‚ط§ظپ ط§ظ„طھظ†ط¨ظٹظ‡ ط£ظˆ طھظپط¹ظٹظ„ ط§ظ„ظ‡ط¯ظˆط، ظ„ط§ ظٹط­ط°ظپ ط³ط¬ظ„ ط§ظ„ط¥ط´ط¹ط§ط±ط§طھ ط§ظ„ط³ط§ط¨ظ‚. ظ„ط§ طھظˆط¬ط¯ Push notifications ط¶ظ…ظ† ظ‡ط°ط§ ط§ظ„ط¥طµط¯ط§ط±.')),
    ]),
  ));
}

// V0.44: Cross-order notification inbox based on the existing local notice storage.
class OrderNotificationsInboxPage extends StatefulWidget {
  const OrderNotificationsInboxPage({super.key});
  @override State<OrderNotificationsInboxPage> createState() => _OrderNotificationsInboxPageState();
}

class _OrderNotificationsInboxPageState extends State<OrderNotificationsInboxPage> {
  static const _storagePrefix = 'lunzera_order_notices_';
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  bool _unreadOnly = false;
  String _categoryFilter = 'all';
  final Set<String> _openingNoticeKeys = <String>{}; // V0.50 tap guard

  static const _categoryLabels = {'all': 'ط§ظ„ظƒظ„', 'order': 'ط§ظ„ط·ظ„ط¨ط§طھ', 'delivery': 'ط§ظ„طھظˆطµظٹظ„', 'payment': 'ط§ظ„ط¯ظپط¹'};
  static const _deliveryStatuses = {'out_for_delivery', 'shipped', 'ready_for_delivery', 'delivered', 'failed_delivery'};
  String _categoryOf(Map<String, dynamic> notice) {
    final explicit = (notice['category'] ?? '').toString();
    if (_categoryLabels.containsKey(explicit) && explicit != 'all') return explicit;
    final status = (notice['status'] ?? '').toString();
    if (_deliveryStatuses.contains(status)) return 'delivery';
    return 'order';
  }
  IconData _categoryIcon(Map<String, dynamic> notice) {
    switch (_categoryOf(notice)) {
      case 'delivery': return Icons.local_shipping_outlined;
      case 'payment': return Icons.payments_outlined;
      default: return Icons.shopping_bag_outlined;
    }
  }

  @override void initState() { super.initState(); loadInbox(); }

  Future<void> loadInbox() async {
    setState(() => _loading = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final rows = <Map<String, dynamic>>[];
      for (final key in prefs.getKeys().where((k) => k.startsWith(_storagePrefix))) {
        final orderId = key.substring(_storagePrefix.length);
        final raw = prefs.getString(key);
        if (raw == null) continue;
        try {
          final decoded = jsonDecode(raw);
          if (decoded is List) {
            for (final entry in decoded.whereType<Map>()) {
              rows.add({...Map<String, dynamic>.from(entry), 'orderId': orderId, '_storageKey': key});
            }
          }
        } catch (_) { /* Skip malformed order history without failing the inbox. */ }
      }
      rows.sort((a,b) {
        final ad = DateTime.tryParse((a['createdAt'] ?? '').toString()) ?? DateTime.fromMillisecondsSinceEpoch(0);
        final bd = DateTime.tryParse((b['createdAt'] ?? '').toString()) ?? DateTime.fromMillisecondsSinceEpoch(0);
        return bd.compareTo(ad);
      });
      if (mounted) setState(() { _items = rows; _loading = false; });
    } catch (_) { if (mounted) setState(() => _loading = false); }
  }

  List<Map<String, dynamic>> get visibleItems => _items.where((n) => (!_unreadOnly || n['read'] != true) && (_categoryFilter == 'all' || _categoryOf(n) == _categoryFilter)).toList();
  int get unreadCount => _items.where((n) => n['read'] != true).length;

  Future<void> markAllRead() async {
    final prefs = await SharedPreferences.getInstance();
    final grouped = <String, List<Map<String, dynamic>>>{};
    for (final n in _items) {
      final key = (n['_storageKey'] ?? '').toString();
      if (key.isEmpty) continue;
      grouped.putIfAbsent(key, () => []).add(n);
    }
    for (final entry in grouped.entries) {
      final list = entry.value.map((n) { final copy = Map<String,dynamic>.from(n)..['read'] = true; copy.remove('orderId'); copy.remove('_storageKey'); return copy; }).toList();
      await prefs.setString(entry.key, jsonEncode(list));
    }
    await loadInbox();
  }

  Future<void> clearInbox() async {
    final confirm = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('ظ…ط³ط­ ط³ط¬ظ„ ط§ظ„ط¥ط´ط¹ط§ط±ط§طھطں'), content: const Text('ط³ظٹطھظ… ط­ط°ظپ ط§ظ„طھظ†ط¨ظٹظ‡ط§طھ ط§ظ„ظ…ط­ظ„ظٹط© ظ…ظ† ط¬ظ…ظٹط¹ ط§ظ„ط·ظ„ط¨ط§طھ ط¹ظ„ظ‰ ظ‡ط°ط§ ط§ظ„ط¬ظ‡ط§ط².'),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('ط¥ظ„ط؛ط§ط،')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('ظ…ط³ط­'))],
    ));
    if (confirm != true) return;
    final prefs = await SharedPreferences.getInstance();
    for (final key in prefs.getKeys().where((k) => k.startsWith(_storagePrefix)).toList()) { await prefs.remove(key); }
    await loadInbox();
  }

  // V0.50: mark the selected notice read and navigate to its linked order.
  // Guard rapid repeated taps; use noticeId when available and legacy matching otherwise.
  String _noticeTapKey(Map<String, dynamic> notice) =>
      '${notice['_storageKey']}|${notice['noticeId'] ?? notice['createdAt']}|${notice['status']}';

  Future<void> openNotice(Map<String, dynamic> notice) async {
    final storageKey = (notice['_storageKey'] ?? '').toString();
    final storedOrderId = storageKey.startsWith(_storagePrefix)
        ? storageKey.substring(_storagePrefix.length)
        : '';
    final orderId = (notice['orderId'] ?? storedOrderId).toString().trim();
    if (storageKey.isEmpty || orderId.isEmpty) return;
    final tapKey = _noticeTapKey(notice);
    if (!_openingNoticeKeys.add(tapKey)) return;
    try {
      // Updating read state is best-effort; it must not block opening the order.
      try {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString(storageKey);
        if (raw != null) {
          final decoded = jsonDecode(raw);
          if (decoded is List) {
            final updated = decoded.map((entry) {
              if (entry is Map) {
                final item = Map<String, dynamic>.from(entry);
                final exactId = (notice['noticeId'] ?? '').toString();
                final matches = exactId.isNotEmpty
                    ? (item['noticeId'] ?? '').toString() == exactId
                    : (item['createdAt'] ?? '') == (notice['createdAt'] ?? '') &&
                        (item['status'] ?? '') == (notice['status'] ?? '');
                if (matches) return {...item, 'read': true};
              }
              return entry;
            }).toList();
            await prefs.setString(storageKey, jsonEncode(updated));
          }
        }
      } catch (_) { /* Keep navigation working if local read-state update fails. */ }
      if (!mounted) return;
      await Navigator.push(context, MaterialPageRoute(builder: (_) => OrderDetailsPage(orderId: orderId)));
      await loadInbox();
    } finally {
      _openingNoticeKeys.remove(tapKey);
    }
  }


  @override Widget build(BuildContext context) => Directionality(textDirection: TextDirection.rtl, child: Scaffold(
    appBar: AppBar(title: const Text('ظ…ط±ظƒط² ط§ظ„ط¥ط´ط¹ط§ط±ط§طھ'), actions: [
      IconButton(tooltip: 'ط¥ط¹ط¯ط§ط¯ط§طھ ط§ظ„ط¥ط´ط¹ط§ط±ط§طھ', onPressed: () async { await Navigator.push(context, MaterialPageRoute(builder: (_) => const NotificationPreferencesPage())); await loadInbox(); }, icon: const Icon(Icons.settings_outlined)),
      IconButton(tooltip: 'طھط¹ظ„ظٹظ… ط§ظ„ظƒظ„ ظƒظ…ظ‚ط±ظˆط،', onPressed: unreadCount == 0 ? null : markAllRead, icon: const Icon(Icons.done_all)),
      IconButton(tooltip: 'ظ…ط³ط­ ط§ظ„ط³ط¬ظ„', onPressed: _items.isEmpty ? null : clearInbox, icon: const Icon(Icons.delete_outline)),
    ]),
    body: _loading ? const Center(child: CircularProgressIndicator()) : Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(16,12,16,4), child: Row(children: [
        Expanded(child: Text('${_items.length} طھظ†ط¨ظٹظ‡ ظپظٹ ط§ظ„ط³ط¬ظ„', style: const TextStyle(fontWeight: FontWeight.w600))),
        if (unreadCount > 0) Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5), decoration: BoxDecoration(color: const Color(0xFFC21868), borderRadius: BorderRadius.circular(20)), child: Text('$unreadCount ط؛ظٹط± ظ…ظ‚ط±ظˆط،', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
        FilterChip(label: const Text('ط؛ظٹط± ظ…ظ‚ط±ظˆط، ظپظ‚ط·'), selected: _unreadOnly, onSelected: (v) => setState(() => _unreadOnly = v)),
      ])),
      SizedBox(height: 44, child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: _categoryLabels.entries.map((entry) => Padding(padding: const EdgeInsets.symmetric(horizontal: 3), child: ChoiceChip(label: Text(entry.value), selected: _categoryFilter == entry.key, onSelected: (_) => setState(() => _categoryFilter = entry.key)))).toList())),
      Expanded(child: visibleItems.isEmpty ? Center(child: Text(_unreadOnly ? 'ظ„ط§ طھظˆط¬ط¯ طھظ†ط¨ظٹظ‡ط§طھ ط؛ظٹط± ظ…ظ‚ط±ظˆط،ط©.' : 'ظ„ط§ طھظˆط¬ط¯ ط¥ط´ط¹ط§ط±ط§طھ ط¨ط¹ط¯.')) : RefreshIndicator(onRefresh: loadInbox, child: ListView.builder(
        padding: const EdgeInsets.all(12), itemCount: visibleItems.length,
        itemBuilder: (context, index) {
          final n = visibleItems[index]; final isRead = n['read'] == true;
          return Card(color: isRead ? null : const Color(0xFFFFF3F8), child: ListTile(
            leading: Icon(_categoryIcon(n), color: isRead ? Colors.black38 : const Color(0xFFC21868)),
            title: Text((n['message'] ?? 'طھط­ط¯ظٹط« ط­ط§ظ„ط© ط§ظ„ط·ظ„ط¨').toString(), style: TextStyle(fontWeight: isRead ? FontWeight.normal : FontWeight.bold)),
            subtitle: Text('${_categoryLabels[_categoryOf(n)] ?? 'ط§ظ„ط·ظ„ط¨ط§طھ'} آ· ط·ظ„ط¨ ${n['orderId']} آ· ${timelineDateLabel((n['createdAt'] ?? '').toString())}'),
            trailing: const Icon(Icons.chevron_left), onTap: () => openNotice(n),
          ));
        },
      ))),
    ]),
  ));
}


class MyOrdersPage extends StatefulWidget {
  const MyOrdersPage({super.key});
  @override State<MyOrdersPage> createState() => _MyOrdersPageState();
}
class _MyOrdersPageState extends State<MyOrdersPage> {
  List<Map<String,dynamic>> orders = [];
  bool busy = true;
  String? error;
  @override void initState() { super.initState(); load(); }
  Future<void> load() async {
    setState(() { busy = true; error = null; });
    try {
      final r = await http.get(Uri.parse('$apiBaseUrl/orders/my'), headers: customerHeaders()).timeout(const Duration(seconds: 12));
      final d = jsonDecode(r.body);
      if (r.statusCode != 200) throw Exception(d['message'] ?? 'طھط¹ط°ط± طھط­ظ…ظٹظ„ ط§ظ„ط·ظ„ط¨ط§طھ');
      if (mounted) setState(() => orders = (d['orders'] as List? ?? []).map((x) => Map<String,dynamic>.from(x)).toList());
    } catch(e) { if (mounted) setState(() => error = e.toString().replaceFirst('Exception: ','')); }
    if (mounted) setState(() => busy = false);
  }
  @override Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(title: const Text('ط·ظ„ط¨ط§طھظٹ')),
      body: RefreshIndicator(
        onRefresh: load,
        child: busy ? const Center(child: CircularProgressIndicator()) : ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (error != null) Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(error!, style: const TextStyle(color: Colors.red)), TextButton.icon(onPressed: load, icon: const Icon(Icons.refresh), label: const Text('ط¥ط¹ط§ط¯ط© ط§ظ„ظ…ط­ط§ظˆظ„ط©'))]),
            if (orders.isEmpty && error == null) const Padding(padding: EdgeInsets.all(30), child: Text('ظ„ط§ طھظˆط¬ط¯ ط·ظ„ط¨ط§طھ ط­طھظ‰ ط§ظ„ط¢ظ†.', textAlign: TextAlign.center)),
            ...orders.map((o) => Card(
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => OrderDetailsPage(orderId: o['id'].toString()))),
                child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      Text('ط·ظ„ط¨ ${o['orderNumber'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.bold)),
                      Chip(label: Text(orderStatusArabic((o['status'] ?? '').toString()))),
                    ]),
                    const SizedBox(height: 8),
                    Text('ط§ظ„ط¥ط¬ظ…ط§ظ„ظٹ: ${formatLyd((o['totalLyd'] as num? ?? 0).toDouble())}', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFC21868))),
                    Text('ط§ظ„ط¯ظپط¹: ${(o['paymentStatus'] == 'paid') ? 'ظ…ط¯ظپظˆط¹' : 'ط؛ظٹط± ظ…ط¯ظپظˆط¹'}'),
                    Text('ط§ظ„طھط§ط±ظٹط®: ${o['createdAt'] ?? ''}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
                  ],
                ),
                ),
              ),
            )),
          ],
        ),
      ),
    ),
  );
}


class OrderDetailsPage extends StatefulWidget {
  final String orderId;
  const OrderDetailsPage({super.key, required this.orderId});
  @override State<OrderDetailsPage> createState() => _OrderDetailsPageState();
}

class _OrderDetailsPageState extends State<OrderDetailsPage> {
  static const _deliveryStatuses = {'out_for_delivery', 'shipped', 'ready_for_delivery', 'delivered', 'failed_delivery'};
  Map<String, dynamic>? order;
  List<Map<String,dynamic>> timeline = [];
  String? timelineError;
  bool busy = true;
  String? error;
  late final TrackingPollController _trackingPollController;
  final TrackingApi _trackingApi = TrackingApi();
  final Connectivity _connectivity = Connectivity();
  final NetworkRecoveryGate _networkRecoveryGate = NetworkRecoveryGate();
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  bool _trackingRequestInFlight = false;
  String? trackingStatus;
  // V0.43: persisted, per-order notification history with read state.
  final Set<String> _statusNoticesShown = <String>{};
  List<Map<String, dynamic>> orderNotices = [];
  bool noticesExpanded = false;
  String get _noticeStorageKey => 'lunzera_order_notices_${widget.orderId}';
  Map<String, dynamic>? courierLocation;
  Map<String, dynamic>? orderDestination;
  DateTime? trackingUpdatedAt;
  // V0.57: track API reachability separately from courier GPS freshness.
  bool? trackingConnectionAvailable;
  DateTime? trackingLastSuccessAt;
  bool trackingLoading = false;
  // V0.61: pause tracking after auth rejection until the customer signs in again.
  bool _trackingSessionExpired = false;
  // V0.69: access denial is distinct from an expired session; never poll it automatically.
  bool _trackingAccessDenied = false;
  // Queue one immediate refresh if connectivity recovers during an active request.
  bool _trackingRefreshOnRecovery = false;
  // V0.60: short, in-memory diagnostic history for troubleshooting tracking.
  final List<Map<String, String>> _trackingDiagnostics = [];
  bool _trackingDiagnosticsExpanded = false;
  void _recordTrackingDiagnostic(String code, String message) {
    _trackingDiagnostics.insert(0, {
      'time': DateTime.now().toIso8601String(),
      'code': code,
      'message': message,
    });
    if (_trackingDiagnostics.length > 8) _trackingDiagnostics.removeLast();
  }
  static const _terminalOrderStatuses = {'delivered', 'cancelled', 'failed_delivery'};
  // V0.58: adaptive polling; retries slow down during outages to avoid network hammering.
  static const _trackingRetryPolicy = TrackingRetryPolicy();
  static const _trackingResponseClassifier = TrackingResponseClassifier();
  void _scheduleTrackingPoll({bool retry = false, Duration? delayOverride}) {
    if (!mounted || _trackingSessionExpired || _trackingAccessDenied ||
        _terminalOrderStatuses.contains((trackingStatus ?? order?['status'] ?? '').toString())) return;
    _trackingPollController.schedule(retry: retry, delayOverride: delayOverride);
  }
  @override void initState() {
    super.initState();
    _trackingPollController = TrackingPollController(
      onPoll: () => refreshTracking(silent: true),
      isActive: () => mounted && !_trackingSessionExpired && !_trackingAccessDenied &&
          !_terminalOrderStatuses.contains((trackingStatus ?? order?['status'] ?? '').toString()),
      delayForAttempt: _trackingRetryPolicy.delayForAttempt,
      nextAttempt: _trackingRetryPolicy.nextAttempt,
    );
    _listenForConnectivityRecovery();
    loadOrderNotices();
    // refreshTracking owns its next timer, including Retry-After/backoff;
    // do not add a second default timer after the initial load.
    load();
  }
  @override void dispose() {
    _connectivitySubscription?.cancel();
    _trackingPollController.dispose();
    _trackingApi.close();
    super.dispose();
  }
  Future<void> _listenForConnectivityRecovery() async {
    _connectivitySubscription = _connectivity.onConnectivityChanged.listen(
      _handleConnectivityChange,
      onError: (_) {
        _networkRecoveryGate.markUnavailable();
        _recordTrackingDiagnostic('CONNECTIVITY', 'طھط¹ط°ط± ظ‚ط±ط§ط،ط© ط­ط§ظ„ط© ط§طھطµط§ظ„ ط§ظ„ط´ط¨ظƒط©');
      },
    );
    try {
      final current = await _connectivity.checkConnectivity();
      if (!mounted) return;
      final online = current.any((result) => result != ConnectivityResult.none);
      if (!online) {
        _networkRecoveryGate.markUnavailable();
      } else if (_networkRecoveryGate.isUnavailable) {
        // The initial connectivity check may finish after a request already failed.
        _handleConnectivityChange(current);
      }
    } catch (_) {
      _networkRecoveryGate.markUnavailable();
    }
  }

  void _handleConnectivityChange(List<ConnectivityResult> results) {
    if (!mounted) return;
    final online = results.any((result) => result != ConnectivityResult.none);
    final recovered = _networkRecoveryGate.update(hasNetwork: online);
    if (!online) {
      _recordTrackingDiagnostic('OFFLINE', 'ط§ظ†ظ‚ط·ط¹ ط§طھطµط§ظ„ ط§ظ„ط´ط¨ظƒط©ط› ط§ظ†طھط¸ط§ط± ط¹ظˆط¯طھظ‡');
      return;
    }
    if (recovered) {
      _recordTrackingDiagnostic('ONLINE', 'ط¹ط§ط¯ ط§طھطµط§ظ„ ط§ظ„ط´ط¨ظƒط©ط› ط·ظ„ط¨ طھط­ط¯ظٹط« ظپظˆط±ظٹ');
      if (!_trackingSessionExpired && !_trackingAccessDenied &&
          !_terminalOrderStatuses.contains((trackingStatus ?? order?['status'] ?? '').toString())) {
        _trackingPollController.cancel();
        if (_trackingRequestInFlight) {
          _trackingRefreshOnRecovery = true;
        } else {
          refreshTracking(silent: true);
        }
      }
    }
  }

  Future<void> loadOrderNotices() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_noticeStorageKey);
      if (raw == null) return;
      final decoded = jsonDecode(raw);
      if (decoded is List && mounted) {
        final items = decoded.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
        setState(() {
          orderNotices = items;
          _statusNoticesShown.addAll(items.map((e) => (e['status'] ?? '').toString()).where((s) => s.isNotEmpty));
        });
      }
    } catch (_) { /* Corrupt local history should not block tracking. */ }
  }


  Future<void> saveOrderNotices() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_noticeStorageKey, jsonEncode(orderNotices));
    } catch (_) { /* Best-effort persistence. */ }
  }


  Future<void> markOrderNoticesRead() async {
    if (!orderNotices.any((notice) => notice['read'] != true)) return;
    setState(() {
      orderNotices = orderNotices.map((notice) => {...notice, 'read': true}).toList();
    });
    await saveOrderNotices();
  }


  void recordOrderNotice(String status) {
    if (status.isEmpty || !_statusNoticesShown.add(status)) return;
    final category = _deliveryStatuses.contains(status) ? 'delivery' : 'order';
    final notice = <String, dynamic>{
      'noticeId': '${DateTime.now().microsecondsSinceEpoch}_$status',
      'status': status,
      'category': category,
      'message': 'طھط­ط¯ظٹط« ط§ظ„ط·ظ„ط¨: ${orderStatusArabic(status)}',
      'createdAt': DateTime.now().toIso8601String(),
      'read': false,
    };
    setState(() { orderNotices = [notice, ...orderNotices].take(30).toList(); });
    saveOrderNotices();
    SharedPreferences.getInstance().then((prefs) {
      final preferenceKey = category == 'delivery' ? 'lunzera_notify_delivery' : 'lunzera_notify_order';
      final categoryEnabled = prefs.getBool(preferenceKey) ?? true;
      final statusEnabled = prefs.getBool('lunzera_notify_status_$status') ?? true;
      final isQuiet = _NoticeQuietHours.active(prefs);
      if (categoryEnabled && statusEnabled && !isQuiet) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(notice['message'] as String), duration: const Duration(seconds: 4)));
      }
    });
  }


  Future<void> refreshTracking({bool silent = false}) async {
    if (_trackingRequestInFlight || !mounted) return;
    final currentStatus = (trackingStatus ?? order?['status'] ?? '').toString();
    if (_terminalOrderStatuses.contains(currentStatus)) {
      _trackingPollController.cancel();
      return;
    }
    _trackingRequestInFlight = true;
    var requestSucceeded = false;
    var retryTracking = true;
    Duration? serverRetryAfter;
    if (!silent && mounted) setState(() => trackingLoading = true);
    try {
      final response = await _trackingApi.fetch(Uri.parse('$apiBaseUrl/orders/${widget.orderId}/tracking'), headers: customerHeaders());
      final data = apiResponseData(response);
      if (response.statusCode == 200 && data['tracking'] is Map) {
        final t = Map<String, dynamic>.from(data['tracking'] as Map);
        final newTimeline = (t['timeline'] as List? ?? []).map((e) => Map<String,dynamic>.from(e as Map)).toList();
        final newStatus = (t['status'] ?? '').toString();
        final previousStatus = (trackingStatus ?? order?['status'] ?? '').toString();
        if (mounted) setState(() {
          timeline = newTimeline;
          trackingStatus = newStatus.isEmpty ? trackingStatus : newStatus;
          courierLocation = t['courierLocation'] is Map ? Map<String,dynamic>.from(t['courierLocation'] as Map) : null;
          orderDestination = t['destination'] is Map ? Map<String,dynamic>.from(t['destination'] as Map) : null;
          trackingUpdatedAt = DateTime.now();
          trackingConnectionAvailable = true;
          trackingLastSuccessAt = DateTime.now();
          timelineError = null;
        });
        _trackingAccessDenied = false;
        requestSucceeded = true;
        _recordTrackingDiagnostic('200', 'ظ†ط¬ط­ طھط­ط¯ظٹط« ط¨ظٹط§ظ†ط§طھ ط§ظ„طھطھط¨ط¹');
        // Initial load is silent; persist notices only after a genuine status transition.
        if (mounted && newStatus.isNotEmpty && previousStatus.isNotEmpty && newStatus != previousStatus) {
          recordOrderNotice(newStatus);
        }
        if (_terminalOrderStatuses.contains(newStatus)) _trackingPollController.cancel();
      } else {
        // Retry only failures that may recover without changing user input/session.
        final responseKind = _trackingResponseClassifier.classify(response.statusCode);
        if (responseKind == TrackingResponseKind.authenticationRequired) {
          await handleExpiredSession(response);
          retryTracking = false;
          _trackingPollController.cancel();
          _trackingSessionExpired = true;
          _recordTrackingDiagnostic('AUTH', 'ط§ظ†طھظ‡طھ ط¬ظ„ط³ط© ط§ظ„ط¹ظ…ظٹظ„ط› ط£ظڈظˆظ‚ظپطھ ط§ظ„ظ…ط­ط§ظˆظ„ط§طھ ط§ظ„طھظ„ظ‚ط§ط¦ظٹط©');
        } else if (responseKind == TrackingResponseKind.accessDenied) {
          retryTracking = false;
          _trackingAccessDenied = true;
          _trackingPollController.cancel();
          _recordTrackingDiagnostic('403', 'ط±ظپط¶ ط§ظ„ط®ط§ط¯ظ… طµظ„ط§ط­ظٹط© ط§ظ„ظˆطµظˆظ„ ط¥ظ„ظ‰ ط¨ظٹط§ظ†ط§طھ ط§ظ„طھطھط¨ط¹');
        } else {
          retryTracking = responseKind == TrackingResponseKind.retryableFailure;
          if (retryTracking && response.statusCode == 429) {
            serverRetryAfter = _trackingRetryPolicy.retryAfterDelay(response.headers);
            if (serverRetryAfter != null) {
              _recordTrackingDiagnostic('RETRY_AFTER', 'طھظ… ط§ط­طھط±ط§ظ… ظ…ظ‡ظ„ط© ط§ظ„ط®ط§ط¯ظ…: ${serverRetryAfter!.inSeconds} ط«ط§ظ†ظٹط©');
            }
          }
        }
        _recordTrackingDiagnostic(response.statusCode.toString(), trackingFailureMessage(response));
        if (mounted) setState(() {
          trackingConnectionAvailable = false;
          if (!silent || response.statusCode == 401 || response.statusCode == 403) {
            timelineError = response.statusCode == 401
                ? 'ط§ظ†طھظ‡طھ ط¬ظ„ط³ط© ط§ظ„ط¯ط®ظˆظ„. ط³ط¬ظ‘ظ„ظٹ ط§ظ„ط¯ط®ظˆظ„ ظ…ط¬ط¯ط¯ط§ظ‹ ظ„ط§ط³طھط¦ظ†ط§ظپ ظ…طھط§ط¨ط¹ط© ط§ظ„ط·ظ„ط¨.'
                : response.statusCode == 403
                    ? 'ظ„ط§ طھظ…ظ„ظƒظٹظ† طµظ„ط§ط­ظٹط© ط§ظ„ظˆطµظˆظ„ ط¥ظ„ظ‰ ط¨ظٹط§ظ†ط§طھ طھطھط¨ط¹ ظ‡ط°ط§ ط§ظ„ط·ظ„ط¨.'
                    : trackingFailureMessage(response);
          }
        });
      }
    } on TimeoutException {
      _networkRecoveryGate.markUnavailable();
      _recordTrackingDiagnostic('TIMEOUT', 'ط§ظ†طھظ‡طھ ظ…ظ‡ظ„ط© ط§ظ„ط§طھطµط§ظ„ (12 ط«ط§ظ†ظٹط©)');
      if (mounted) setState(() {
        trackingConnectionAvailable = false;
        if (!silent) timelineError = 'ط§ظ†طھظ‡طھ ظ…ظ‡ظ„ط© ط§ظ„ط§طھطµط§ظ„ ط¨ط®ط¯ظ…ط© ط§ظ„طھطھط¨ط¹. ط³طھطھظ… ط§ظ„ظ…ط­ط§ظˆظ„ط© طھظ„ظ‚ط§ط¦ظٹط§ظ‹.';
      });
    } catch (error) {
      // Only transport failures prove device connectivity is unavailable.
      final isTransportFailure = error is http.ClientException;
      if (isTransportFailure) _networkRecoveryGate.markUnavailable();
      _recordTrackingDiagnostic(isTransportFailure ? 'NETWORK' : 'TRACKING_ERROR', 'طھط¹ط°ط± ط¥ظƒظ…ط§ظ„ ط·ظ„ط¨ ط§ظ„طھطھط¨ط¹ (${error.runtimeType})');
      if (mounted) setState(() {
        trackingConnectionAvailable = false;
        if (!silent) timelineError = 'طھط¹ط°ط± طھط­ط¯ظٹط« ط¨ظٹط§ظ†ط§طھ ط§ظ„طھطھط¨ط¹. ط³طھطھظ… ط§ظ„ظ…ط­ط§ظˆظ„ط© ظˆظپظ‚ ط³ظٹط§ط³ط© ط¥ط¹ط§ط¯ط© ط§ظ„ظ…ط­ط§ظˆظ„ط©.';
      });
    } finally {
      _trackingRequestInFlight = false;
      if (mounted && !silent) setState(() => trackingLoading = false);
      if (mounted && !_terminalOrderStatuses.contains((trackingStatus ?? order?['status'] ?? '').toString())) {
        if (_trackingRefreshOnRecovery && !requestSucceeded && !_trackingSessionExpired && !_trackingAccessDenied) {
          _trackingRefreshOnRecovery = false;
          _trackingPollController.cancel();
          Future<void>.microtask(() => refreshTracking(silent: true));
        } else if (!_trackingSessionExpired && !_trackingAccessDenied && (requestSucceeded || retryTracking)) {
          _trackingRefreshOnRecovery = false;
          _scheduleTrackingPoll(retry: !requestSucceeded, delayOverride: serverRetryAfter);
        } else {
          _trackingRefreshOnRecovery = false;
          _trackingPollController.cancel();
        }
      }
    }
  }
  Future<void> load() async {
    if (!mounted) return;
    setState(() { busy = true; error = null; });
    try {
      final r = await http.get(Uri.parse('$apiBaseUrl/orders/my/${widget.orderId}'), headers: customerHeaders()).timeout(const Duration(seconds: 15));
      if (r.statusCode == 401) {
        await handleExpiredSession(r);
        _trackingSessionExpired = true;
        throw Exception('ط§ظ†طھظ‡طھ ط¬ظ„ط³ط© ط§ظ„ط¯ط®ظˆظ„. ط³ط¬ظ‘ظ„ظٹ ط§ظ„ط¯ط®ظˆظ„ ظ…ط¬ط¯ط¯ط§ظ‹ ظ„ط¹ط±ط¶ طھظپط§طµظٹظ„ ط§ظ„ط·ظ„ط¨.');
      }
      if (r.statusCode == 403) throw Exception('ظ„ط§ طھظ…ظ„ظƒظٹظ† طµظ„ط§ط­ظٹط© ط§ظ„ظˆطµظˆظ„ ط¥ظ„ظ‰ ظ‡ط°ط§ ط§ظ„ط·ظ„ط¨.');
      final d = apiResponseData(r);
      if (r.statusCode != 200 || d['order'] == null) throw Exception(d['message'] ?? 'طھط¹ط°ط± طھط­ظ…ظٹظ„ طھظپط§طµظٹظ„ ط§ظ„ط·ظ„ط¨');
      if (mounted) setState(() => order = Map<String, dynamic>.from(d['order'] as Map));
      // Reuse the guarded refresh pipeline for initial and periodic tracking.
      await refreshTracking(silent: true);
    } catch (e) { if (mounted) setState(() => error = e.toString().replaceFirst('Exception: ', '')); }
    if (mounted) setState(() => busy = false);
  }
  Future<void> _resumeSessionAndReload() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => const AuthPage()));
    if (!mounted || !CustomerSession.isLoggedIn) return;
    setState(() { _trackingSessionExpired = false; _trackingAccessDenied = false; timelineError = null; error = null; });
    await load();
  }

  // V0.52: Visual order progress with terminal-state handling and event timestamps.
  Widget _buildOrderProgress() {
    final current = (trackingStatus ?? order?['status'] ?? '').toString();
    const steps = <Map<String, String>>[
      {'status': 'pending', 'label': 'ظ‚ظٹط¯ ط§ظ„ظ…ط±ط§ط¬ط¹ط©'},
      {'status': 'confirmed', 'label': 'طھظ… ط§ظ„طھط£ظƒظٹط¯'},
      {'status': 'preparing', 'label': 'ظ‚ظٹط¯ ط§ظ„طھط¬ظ‡ظٹط²'},
      {'status': 'ready_for_delivery', 'label': 'ط¬ط§ظ‡ط² ظ„ظ„طھط³ظ„ظٹظ…'},
      {'status': 'out_for_delivery', 'label': 'ظپظٹ ط§ظ„ط·ط±ظٹظ‚'},
      {'status': 'delivered', 'label': 'طھظ… ط§ظ„طھط³ظ„ظٹظ…'},
    ];
    final normalized = current == 'processing' ? 'preparing' : current == 'shipped' ? 'out_for_delivery' : current;
    final terminal = normalized == 'cancelled' || normalized == 'failed_delivery';
    final currentIndex = steps.indexWhere((step) => step['status'] == normalized);
    DateTime? latestTimelineAt;
    for (final event in timeline) {
      final parsed = DateTime.tryParse((event['createdAt'] ?? '').toString());
      if (parsed != null && (latestTimelineAt == null || parsed.isAfter(latestTimelineAt))) {
        latestTimelineAt = parsed;
      }
    }
    final elapsedSinceEvent = latestTimelineAt == null ? null : DateTime.now().difference(latestTimelineAt).isNegative ? Duration.zero : DateTime.now().difference(latestTimelineAt);
    String elapsedLabel(Duration elapsed) {
      if (elapsed.inMinutes < 1) return 'ظ…ظ†ط° ط£ظ‚ظ„ ظ…ظ† ط¯ظ‚ظٹظ‚ط©';
      if (elapsed.inMinutes < 60) return 'ظ…ظ†ط° ${elapsed.inMinutes} ط¯ظ‚ظٹظ‚ط©';
      final hours = elapsed.inHours;
      final minutes = elapsed.inMinutes.remainder(60);
      return minutes == 0 ? 'ظ…ظ†ط° $hours ط³ط§ط¹ط©' : 'ظ…ظ†ط° $hours ط³ط§ط¹ط© ظˆ$minutes ط¯ظ‚ظٹظ‚ط©';
    }
    final trackingIsStale = !terminal && elapsedSinceEvent != null && elapsedSinceEvent.inMinutes >= 45;
    String? eventDate(String status) {
      for (final event in timeline) {
        final eventStatus = (event['toStatus'] ?? event['status'] ?? event['type'] ?? '').toString();
        final normalizedEvent = eventStatus == 'processing' ? 'preparing' : eventStatus == 'shipped' ? 'out_for_delivery' : eventStatus;
        if (normalizedEvent == status && event['createdAt'] != null) return timelineDateLabel(event['createdAt']);
      }
      return null;
    }
    return Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('ظ…ظ„ط®طµ طھظ‚ط¯ظ… ط§ظ„ط·ظ„ط¨', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      if (terminal) Container(width: double.infinity, padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: normalized == 'cancelled' ? const Color(0xFFFFF1F1) : const Color(0xFFFFF8E8), borderRadius: BorderRadius.circular(10)), child: Row(children: [Icon(normalized == 'cancelled' ? Icons.cancel_outlined : Icons.warning_amber_rounded, color: normalized == 'cancelled' ? Colors.redAccent : Colors.orange), const SizedBox(width: 8), Expanded(child: Text(normalized == 'cancelled' ? 'طھظ… ط¥ظ„ط؛ط§ط، ط§ظ„ط·ظ„ط¨ â€” طھظˆظ‚ظپطھ ظ…ط±ط§ط­ظ„ ط§ظ„طھظ†ظپظٹط°.' : 'طھط¹ط°ط± ط§ظ„طھط³ظ„ظٹظ… â€” ظٹط­طھط§ط¬ ط§ظ„ط·ظ„ط¨ ط¥ظ„ظ‰ ظ…طھط§ط¨ط¹ط©.', style: const TextStyle(fontWeight: FontWeight.w600)))])),
      if (!terminal && currentIndex < 0) Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text('ط­ط§ظ„ط© ط§ظ„ط·ظ„ط¨ ط§ظ„ط­ط§ظ„ظٹط©: ${orderStatusArabic(current)}')),
      if (!terminal && elapsedSinceEvent != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Row(children: [Icon(trackingIsStale ? Icons.hourglass_bottom_rounded : Icons.schedule, size: 15, color: trackingIsStale ? Colors.orange.shade800 : Colors.black45), const SizedBox(width: 5), Expanded(child: Text('ظ…ظ†ط° ط¢ط®ط± ط­ط±ظƒط©: ${elapsedLabel(elapsedSinceEvent)}', style: TextStyle(fontSize: 12, color: trackingIsStale ? Colors.orange.shade900 : Colors.black54)))])),
      if (trackingIsStale) Container(width: double.infinity, margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: const Color(0xFFFFF8E8), borderRadius: BorderRadius.circular(9)), child: const Row(children: [Icon(Icons.info_outline, color: Colors.orange, size: 18), SizedBox(width: 7), Expanded(child: Text('ظ„ظ… ظٹطµظ„ طھط­ط¯ظٹط« ط¬ط¯ظٹط¯ ظ…ظ†ط° ظپطھط±ط©. ظ‚ط¯ طھظƒظˆظ† ط¨ظٹط§ظ†ط§طھ ط§ظ„طھطھط¨ط¹ ظ…طھط£ط®ط±ط©.', style: TextStyle(fontSize: 12, color: Colors.black87)))])),
      ...steps.asMap().entries.map((entry) {
        final i = entry.key;
        final step = entry.value;
        final completed = !terminal && currentIndex >= 0 && i < currentIndex;
        final active = !terminal && i == currentIndex;
        final upcoming = terminal || currentIndex < 0 || i > currentIndex;
        final date = eventDate(step['status']!);
        final color = completed || active ? const Color(0xFFC21868) : Colors.black26;
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 26, child: Column(children: [
            Icon(completed ? Icons.check_circle : active ? Icons.radio_button_checked : Icons.circle_outlined, color: color, size: 20),
            if (i < steps.length - 1) Container(width: 2, height: 28, margin: const EdgeInsets.only(top: 3), color: completed ? const Color(0x66C21868) : Colors.black12),
          ])),
          const SizedBox(width: 8),
          Expanded(child: Padding(padding: const EdgeInsets.only(bottom: 9, top: 1), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(step['label']!, style: TextStyle(fontWeight: active ? FontWeight.bold : FontWeight.normal, color: upcoming ? Colors.black54 : Colors.black87)),
            if (date != null) Text(date, style: const TextStyle(fontSize: 11, color: Colors.black45)),
            if (active) const Text('ط§ظ„ظ…ط±ط­ظ„ط© ط§ظ„ط­ط§ظ„ظٹط©', style: TextStyle(fontSize: 11, color: Color(0xFFC21868))),
          ]))),
        ]);
      }),
    ])));
  }

  String paymentLabel(String? p) => p == 'cash_on_delivery' ? 'ط§ظ„ط¯ظپط¹ ط¹ظ†ط¯ ط§ظ„ط§ط³طھظ„ط§ظ…' : p == 'card_on_delivery' ? 'ط¨ط·ط§ظ‚ط© ط¹ظ†ط¯ ط§ظ„ط§ط³طھظ„ط§ظ…' : (p ?? 'ط؛ظٹط± ظ…ط­ط¯ط¯');
  Widget summaryRow(String label, dynamic value, {bool strong = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
      Text(label, style: strong ? const TextStyle(fontWeight: FontWeight.bold) : null),
      Text(formatLyd((value as num? ?? 0).toDouble()), style: strong ? const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFC21868)) : null),
    ]),
  );
  @override Widget build(BuildContext context) => Directionality(textDirection: TextDirection.rtl, child: Scaffold(
    appBar: AppBar(title: const Text('طھظپط§طµظٹظ„ ط§ظ„ط·ظ„ط¨')),
    body: busy ? const Center(child: CircularProgressIndicator()) : error != null
      ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.red)),
          const SizedBox(height: 12),
          if (_trackingSessionExpired) FilledButton.icon(onPressed: _resumeSessionAndReload, icon: const Icon(Icons.login), label: const Text('طھط³ط¬ظٹظ„ ط§ظ„ط¯ط®ظˆظ„ ظ…ط¬ط¯ط¯ط§ظ‹'))
          else OutlinedButton.icon(onPressed: load, icon: const Icon(Icons.refresh), label: const Text('ط¥ط¹ط§ط¯ط© ط§ظ„ظ…ط­ط§ظˆظ„ط©')),
        ])))
      : RefreshIndicator(onRefresh: load, child: ListView(padding: const EdgeInsets.all(16), children: [
          Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('ط·ظ„ط¨ ${order?['orderNumber'] ?? ''}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8), Chip(label: Text(orderStatusArabic((trackingStatus ?? order?['status'] ?? '').toString()))),
            Text('طھط§ط±ظٹط® ط§ظ„ط·ظ„ط¨: ${order?['createdAt'] ?? ''}'),
            Text('ط­ط§ظ„ط© ط§ظ„ط¯ظپط¹: ${order?['paymentStatus'] == 'paid' ? 'ظ…ط¯ظپظˆط¹' : 'ط؛ظٹط± ظ…ط¯ظپظˆط¹'}'),
            Text('ط·ط±ظٹظ‚ط© ط§ظ„ط¯ظپط¹: ${paymentLabel(order?['paymentMethod']?.toString())}'),
          ]))),
          _buildOrderProgress(),
          Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _CourierTrackingMap(location: courierLocation, destination: orderDestination),
            const Text('ظ…ط±ط§ط­ظ„ ط§ظ„ط·ظ„ط¨', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)), const SizedBox(height: 10),
            if(timelineError!=null) Row(children:[Expanded(child:Text(timelineError!,style:const TextStyle(color:Colors.black54))),if(!_trackingSessionExpired)TextButton(onPressed:()=>refreshTracking(),child:const Text('ط¥ط¹ط§ط¯ط©'))]),
            if(_trackingSessionExpired) Padding(padding: const EdgeInsets.only(bottom: 10), child: SizedBox(width: double.infinity, child: FilledButton.icon(
              onPressed: _resumeSessionAndReload,
              icon: const Icon(Icons.login),
              label: const Text('طھط³ط¬ظٹظ„ ط§ظ„ط¯ط®ظˆظ„ ظ„ط§ط³طھط¦ظ†ط§ظپ ط§ظ„طھطھط¨ط¹'),
            ))),
            if(trackingUpdatedAt!=null) Padding(padding:const EdgeInsets.only(bottom:8),child:Row(children:[const Icon(Icons.sync,size:14,color:Colors.black45),const SizedBox(width:5),Expanded(child:Text('ط¢ط®ط± طھط­ط¯ظٹط«: ${timelineDateLabel(trackingUpdatedAt!.toIso8601String())}',style:const TextStyle(fontSize:12,color:Colors.black45))),if(trackingLoading)const SizedBox(width:14,height:14,child:CircularProgressIndicator(strokeWidth:2))])),
            if(trackingConnectionAvailable != null) Container(margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9), decoration: BoxDecoration(color: trackingConnectionAvailable == true ? const Color(0xFFEAF7EF) : const Color(0xFFFFF2E5), borderRadius: BorderRadius.circular(9)), child: Row(children: [Icon(trackingConnectionAvailable == true ? Icons.cloud_done_outlined : Icons.cloud_off_outlined, size: 18, color: trackingConnectionAvailable == true ? Colors.green.shade700 : Colors.orange.shade800), const SizedBox(width: 7), Expanded(child: Text(trackingConnectionAvailable == true ? 'ط§طھطµط§ظ„ ظ…طھط§ط¨ط¹ط© ط§ظ„ط·ظ„ط¨ ظٹط¹ظ…ظ„ â€” GPS ظ„ظ‡ ط­ط§ظ„ط© ظ…ط³طھظ‚ظ„ط©' : 'طھط¹ط°ط± ط§ظ„ط§طھطµط§ظ„ ط¨ط®ط¯ظ…ط© ط§ظ„طھطھط¨ط¹ â€” ط¢ط®ط± ظ…ظˆظ‚ط¹ GPS ظ‚ط¯ ظ„ط§ ظٹط¹ظƒط³ ط§ظ„ظˆط¶ط¹ ط§ظ„ط­ط§ظ„ظٹ', style: const TextStyle(fontSize: 12))), if(trackingLastSuccessAt != null) Text('ط¢ط®ط± ظ†ط¬ط§ط­: ${timelineDateLabel(trackingLastSuccessAt!.toIso8601String())}', style: const TextStyle(fontSize: 10, color: Colors.black54))])) ,
            if(_trackingDiagnostics.isNotEmpty)
              Align(alignment: Alignment.centerRight, child: TextButton.icon(
                onPressed: () => setState(() => _trackingDiagnosticsExpanded = !_trackingDiagnosticsExpanded),
                icon: Icon(_trackingDiagnosticsExpanded ? Icons.expand_less : Icons.expand_more, size: 18),
                label: Text(_trackingDiagnosticsExpanded ? 'ط¥ط®ظپط§ط، ط³ط¬ظ„ ط§ظ„طھط´ط®ظٹطµ' : 'ط³ط¬ظ„ طھط´ط®ظٹطµ ظ…ط­ظ„ظٹ (${_trackingDiagnostics.length})'),
              )),
            if(_trackingDiagnosticsExpanded)
              Container(margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: const Color(0xFFF6F6F6), borderRadius: BorderRadius.circular(8)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: _trackingDiagnostics.map((entry) => Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('${timelineDateLabel(entry['time'] ?? '')} آ· ${entry['code']} â€” ${entry['message']}', style: const TextStyle(fontSize: 11, color: Colors.black54)))).toList())),
            if(timeline.isEmpty && timelineError==null) const Text('ظ„ط§ طھظˆط¬ط¯ طھط­ط¯ظٹط«ط§طھ ط¥ط¶ط§ظپظٹط© ط­طھظ‰ ط§ظ„ط¢ظ†.'),
            ...timeline.asMap().entries.map((entry) {
              final index = entry.key;
              final event = entry.value;
              final date = timelineDateLabel(event['createdAt']);
              final note = (event['note'] ?? '').toString();
              final isLatest = index == timeline.length - 1;
              final eventType = (event['type'] ?? '').toString();
              final eventIcon = eventType == 'assigned' ? Icons.assignment_ind_outlined
                  : eventType == 'accepted' ? Icons.person_outline
                  : (event['toStatus'] ?? eventType).toString() == 'delivered' ? Icons.check_circle
                  : (event['toStatus'] ?? eventType).toString() == 'out_for_delivery' ? Icons.local_shipping_outlined
                  : (event['toStatus'] ?? eventType).toString() == 'failed_delivery' ? Icons.warning_amber_rounded
                  : Icons.radio_button_checked;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 28, child: Column(children: [
                    Icon(eventIcon, color: isLatest ? const Color(0xFFC21868) : Colors.black38, size: 21),
                    if (index < timeline.length - 1) Container(width: 2, height: 38, margin: const EdgeInsets.only(top: 3), color: Colors.black12),
                  ])),
                  const SizedBox(width: 8),
                  Expanded(child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                    decoration: BoxDecoration(
                      color: isLatest ? const Color(0xFFFFF1F7) : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                      border: isLatest ? Border.all(color: const Color(0x33C21868)) : null,
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(child: Text(orderTimelineLabel(event), style: TextStyle(fontWeight: isLatest ? FontWeight.bold : FontWeight.w600))),
                        if (isLatest) const Text('ط¢ط®ط± طھط­ط¯ظٹط«', style: TextStyle(fontSize: 11, color: Color(0xFFC21868), fontWeight: FontWeight.w600)),
                      ]),
                      if (note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(note, style: const TextStyle(color: Colors.black54))),
                      if (date.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(date, style: const TextStyle(fontSize: 12, color: Colors.black45))),
                    ]),
                  )),
                ]),
              );
            }),
          ]))),
          if (orderNotices.isNotEmpty) Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [const Icon(Icons.notifications_active_outlined, color: Color(0xFFC21868)), const SizedBox(width: 8), const Expanded(child: Text('طھظ†ط¨ظٹظ‡ط§طھ ط§ظ„ط·ظ„ط¨', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold))), Text('${orderNotices.where((n) => n['read'] != true).length} ط؛ظٹط± ظ…ظ‚ط±ظˆط،', style: const TextStyle(fontSize: 12, color: Colors.black54))]),
            const SizedBox(height: 8),
            TextButton.icon(onPressed: () { final expand = !noticesExpanded; setState(() => noticesExpanded = expand); if (expand) markOrderNoticesRead(); }, icon: Icon(noticesExpanded ? Icons.expand_less : Icons.expand_more), label: Text(noticesExpanded ? 'ط¥ط®ظپط§ط، ط§ظ„طھظ†ط¨ظٹظ‡ط§طھ' : 'ط¹ط±ط¶ ط§ظ„طھظ†ط¨ظٹظ‡ط§طھ')),
            if (noticesExpanded) ...orderNotices.map((notice) => Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(notice['read'] == true ? Icons.notifications_none : Icons.notifications, size: 18, color: notice['read'] == true ? Colors.black38 : const Color(0xFFC21868)), const SizedBox(width: 8),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text((notice['message'] ?? 'طھط­ط¯ظٹط« ط­ط§ظ„ط© ط§ظ„ط·ظ„ط¨').toString(), style: TextStyle(fontWeight: notice['read'] == true ? FontWeight.normal : FontWeight.w600)), Text(timelineDateLabel((notice['createdAt'] ?? '').toString()), style: const TextStyle(fontSize: 12, color: Colors.black45))])),
            ]))),
          ]))),
          Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('ط§ظ„ظ…ظ†طھط¬ط§طھ', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)), const SizedBox(height: 10),
            ...((order?['items'] as List? ?? []).map((raw) {
              final item = Map<String, dynamic>.from(raw as Map);
              return Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Row(children: [
                Expanded(child: Text('${item['productName']} أ— ${item['quantity']}')),
                Text(formatLyd((item['lineTotalLyd'] as num? ?? 0).toDouble())),
              ]));
            })),
          ]))),
          Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(children: [
            summaryRow('ط§ظ„ظ…ط¬ظ…ظˆط¹ ط§ظ„ظپط±ط¹ظٹ', order?['subtotalLyd']), summaryRow('ط±ط³ظˆظ… ط§ظ„طھظˆطµظٹظ„', order?['deliveryFeeLyd']),
            summaryRow('ط§ظ„ط®طµظ…', order?['discountLyd']), const Divider(), summaryRow('ط§ظ„ط¥ط¬ظ…ط§ظ„ظٹ', order?['totalLyd'], strong: true),
          ]))),
          if (order?['addressSnapshot'] != null) Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('ط¹ظ†ظˆط§ظ† ط§ظ„طھظˆطµظٹظ„', style: TextStyle(fontWeight: FontWeight.bold)), const SizedBox(height: 8),
            Text('${(order!['addressSnapshot'] as Map)['label'] ?? 'ط¹ظ†ظˆط§ظ† ط§ظ„طھظˆطµظٹظ„'}'),
            Text('${(order!['addressSnapshot'] as Map)['addressText'] ?? ''}'),
            if (((order!['addressSnapshot'] as Map)['buildingDetails'] ?? '').toString().isNotEmpty) Text((order!['addressSnapshot'] as Map)['buildingDetails'].toString()),
          ]))),
          if ((order?['couponCode'] ?? '').toString().isNotEmpty) ListTile(title: const Text('ظƒظˆط¯ ط§ظ„ط®طµظ…'), subtitle: Text(order!['couponCode'].toString())),
          if ((order?['notes'] ?? '').toString().isNotEmpty) ListTile(title: const Text('ظ…ظ„ط§ط­ط¸ط§طھ ط§ظ„ط¹ظ…ظٹظ„'), subtitle: Text(order!['notes'].toString())),
        ]))),
  );
}


class ProductDetailPage extends StatefulWidget {
  final Product product; final bool isFavorite; final VoidCallback onFavorite;
  const ProductDetailPage({super.key, required this.product, required this.isFavorite, required this.onFavorite});
  @override State<ProductDetailPage> createState() => _ProductDetailPageState();
}
class _ProductDetailPageState extends State<ProductDetailPage> {
  late bool favorite;
  int selectedQuantity = 1;
  List<Map<String, dynamic>> variants = [];
  Map<String, dynamic>? selectedVariant;
  bool variantsLoading = false;
  String? variantsError;
  @override void initState() { super.initState(); favorite = widget.isFavorite; loadVariants(); }
  Future<void> loadVariants() async {
    setState(() { variantsLoading = true; variantsError = null; });
    try {
      final response = await http.get(Uri.parse('$apiBaseUrl/products/${widget.product.id}/available-variants')).timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) throw Exception('HTTP ${response.statusCode}');
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final loaded = (data['variants'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      if (mounted) setState(() { variants = loaded; selectedVariant = loaded.isNotEmpty ? loaded.first : null; variantsLoading = false; });
    } catch (_) { if (mounted) setState(() { variantsLoading = false; variantsError = 'طھط¹ط°ط± طھط­ظ…ظٹظ„ ط®ظٹط§ط±ط§طھ ط§ظ„ظ…ظ†طھط¬.'; }); }
  }
  List<String> get variantColors => variants.map((v)=>(v['colorName']??'').toString().trim()).where((v)=>v.isNotEmpty).toSet().toList();
  List<Map<String,dynamic>> get currentColorVariants => selectedVariant == null || (selectedVariant!['colorName']??'').toString().isEmpty ? variants : variants.where((v)=>v['colorName']==selectedVariant!['colorName']).toList();
  List<String> get variantSizes => currentColorVariants.map((v)=>(v['sizeName']??'').toString().trim()).where((v)=>v.isNotEmpty).toSet().toList();
  int get variantStock => (selectedVariant?['stockQuantity'] as num?)?.toInt() ?? 0;
  double get displayedPrice => (selectedVariant?['priceLyd'] as num?)?.toDouble() ?? widget.product.price;
  void selectColor(String color) { final matches=variants.where((v)=>v['colorName']==color).toList(); if(matches.isNotEmpty) setState(()=>selectedVariant=matches.first); }
  void selectSize(String size) { final matches=currentColorVariants.where((v)=>v['sizeName']==size).toList(); if(matches.isNotEmpty) setState(()=>selectedVariant=matches.first); }
  @override Widget build(BuildContext context) => Directionality(textDirection: TextDirection.rtl, child: Scaffold(
    appBar: AppBar(title: const Text('طھظپط§طµظٹظ„ ط§ظ„ظ…ظ†طھط¬'), actions: [IconButton(onPressed: () { widget.onFavorite(); setState(() => favorite = !favorite); }, icon: Icon(favorite ? Icons.favorite : Icons.favorite_border))]),
    body: ListView(padding: const EdgeInsets.only(bottom: 28), children: [
      SizedBox(height: 390, child: widget.product.images.isEmpty ? const ColoredBox(color: Color(0xFFFFF0F6), child: Icon(Icons.shopping_bag_outlined, size: 100, color: Color(0xFFC21868))) : PageView.builder(itemCount: widget.product.images.length, itemBuilder: (_, i) => Image.network(widget.product.images[i], fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Center(child: Icon(Icons.broken_image, size: 60))))),
      Padding(padding: const EdgeInsets.all(20), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(widget.product.name, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)), const SizedBox(height: 10),
        Row(children: [Text(formatLyd(displayedPrice), style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold, color: Color(0xFFC21868))), const SizedBox(width: 12), if(widget.product.compareAtPrice != null && widget.product.compareAtPrice! > displayedPrice) Text('${widget.product.compareAtPrice!.toStringAsFixed(3)} ط¯.ظ„', style: const TextStyle(color: Colors.grey, decoration: TextDecoration.lineThrough))]),
        if (variantsLoading) const Padding(padding: EdgeInsets.symmetric(vertical: 10), child: LinearProgressIndicator()),
        if (variantsError != null) Row(children: [Expanded(child: Text(variantsError!, style: const TextStyle(color: Colors.red))), TextButton(onPressed: loadVariants, child: const Text('ط¥ط¹ط§ط¯ط© ط§ظ„ظ…ط­ط§ظˆظ„ط©'))]),
        if (variantColors.isNotEmpty) ...[
          const SizedBox(height: 18), const Text('ط§ظ„ظ„ظˆظ†', style: TextStyle(fontWeight: FontWeight.bold)), const SizedBox(height: 8),
          Wrap(spacing: 8, children: variantColors.map((c) => ChoiceChip(label: Text(c), selected: selectedVariant?['colorName']==c, onSelected: (_) => selectColor(c))).toList()),
        ],
        if (variantSizes.isNotEmpty) ...[
          const SizedBox(height: 14), const Text('ط§ظ„ظ…ظ‚ط§ط³', style: TextStyle(fontWeight: FontWeight.bold)), const SizedBox(height: 8),
          Wrap(spacing: 8, children: variantSizes.map((sz) { final v=currentColorVariants.firstWhere((v)=>v['sizeName']==sz); final available=((v['stockQuantity'] as num?)?.toInt() ?? 0)>0; return ChoiceChip(label: Text(sz), selected: selectedVariant?['sizeName']==sz, onSelected: available ? (_) => selectSize(sz) : null); }).toList()),
        ],
        if (selectedVariant != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(variantStock>0 ? 'ط§ظ„ظ…ط®ط²ظˆظ† ط§ظ„ظ…طھط§ط­: $variantStock' : 'ظ†ظپط¯ ظ…ط®ط²ظˆظ† ظ‡ط°ط§ ط§ظ„ط®ظٹط§ط±', style: TextStyle(color: variantStock>0 ? Colors.green : Colors.red, fontWeight: FontWeight.w600))),
        const SizedBox(height: 20), const Text('طھظپط§طµظٹظ„ ط§ظ„ظ…ظ†طھط¬', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)), const SizedBox(height: 8), Text(widget.product.description.isEmpty ? 'ظ„ط§ طھظˆط¬ط¯ طھظپط§طµظٹظ„ ط¥ط¶ط§ظپظٹط© ظ„ظ‡ط°ط§ ط§ظ„ظ…ظ†طھط¬.' : widget.product.description, style: const TextStyle(height: 1.7)),
        const SizedBox(height: 22), Row(children: [const Text('ط§ظ„ظƒظ…ظٹط©', style: TextStyle(fontWeight: FontWeight.w600)), const SizedBox(width: 12), IconButton(onPressed: selectedQuantity > 1 ? () => setState(() => selectedQuantity--) : null, icon: const Icon(Icons.remove_circle_outline)), Text('$selectedQuantity', style: const TextStyle(fontWeight: FontWeight.bold)), IconButton(onPressed: selectedQuantity < 99 && (selectedVariant == null || selectedQuantity < variantStock) ? () => setState(() => selectedQuantity++) : null, icon: const Icon(Icons.add_circle_outline))]),
        const SizedBox(height: 12), SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: variantsLoading || variantsError != null || (variants.isNotEmpty && (selectedVariant == null || variantStock < selectedQuantity)) ? null : () async { final added = await LocalCart.add(widget.product, quantity: selectedQuantity, variant: selectedVariant); if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(added ? 'طھظ…طھ ط¥ط¶ط§ظپط© $selectedQuantity ط¥ظ„ظ‰ ط§ظ„ط³ظ„ط©' : 'ط§ظ„ط­ط¯ ط§ظ„ط£ظ‚طµظ‰ 99 ظ‚ط·ط¹ط© ظ„ظƒظ„ ط®ظٹط§ط± ظپظٹ ط§ظ„ط³ظ„ط©'))); }, icon: const Icon(Icons.shopping_cart_outlined), label: const Text('ط£ط¶ظٹظپظٹ ط¥ظ„ظ‰ ط§ظ„ط³ظ„ط©'))),
      ]))
    ])
  ));
}



class CheckoutPage extends StatefulWidget {
  const CheckoutPage({super.key});
  @override
  State<CheckoutPage> createState() => _CheckoutPageState();
}

class _CheckoutPageState extends State<CheckoutPage> {
  List<Map<String, dynamic>> addresses = [];
  String? addressId;
  final coupon = TextEditingController();
  final notes = TextEditingController();
  bool busy = true, submitting = false;
  String? error;
  final checkoutRequestKey = createCheckoutRequestKey();

  @override
  void initState() { super.initState(); loadAddresses(); }
  @override
  void dispose() { coupon.dispose(); notes.dispose(); super.dispose(); }

  Future<void> loadAddresses() async {
    setState(() { busy = true; error = null; });
    try {
      final response = await http.get(Uri.parse('$apiBaseUrl/addresses'), headers: customerHeaders()).timeout(const Duration(seconds: 15));
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode != 200) throw Exception((data['message'] ?? 'طھط¹ط°ط± طھط­ظ…ظٹظ„ ط¹ظ†ط§ظˆظٹظ† ط§ظ„طھظˆطµظٹظ„').toString());
      final loaded = (data['addresses'] as List? ?? []).map((x) => Map<String, dynamic>.from(x)).toList();
      if (mounted) setState(() { addresses = loaded; addressId ??= loaded.isNotEmpty ? loaded.first['id'].toString() : null; });
    } catch (e) {
      if (mounted) setState(() => error = e.toString().replaceFirst('Exception: ', ''));
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> addAddress() async {
    final saved = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const AddressEditPage()));
    if (saved == true) await loadAddresses();
  }

  Future<bool> reviewServerCart() async {
    final reviewPayload = {
      'items': LocalCart.items.values.map((item) => {
        'productId': item['id'].toString(),
        'variantId': item['variantId'],
        'quantity': item['quantity'],
        'expectedUnitPriceLyd': (item['price'] as num).toDouble(),
      }).toList(),
    };
    final reviewResponse = await http.post(
      Uri.parse('$apiBaseUrl/cart/validate'), headers: customerHeaders(), body: jsonEncode(reviewPayload),
    ).timeout(const Duration(seconds: 20));
    await handleExpiredSession(reviewResponse);
    final reviewData = apiResponseData(reviewResponse);
    if (reviewResponse.statusCode < 200 || reviewResponse.statusCode >= 300 || reviewData['review'] == null) {
      throw Exception(apiErrorMessage(reviewResponse, 'طھط¹ط°ط± ظ…ط±ط§ط¬ط¹ط© ط£ط³ط¹ط§ط± ط§ظ„ط³ظ„ط© ظˆط§ظ„ظ…ط®ط²ظˆظ†'));
    }
    final review = Map<String, dynamic>.from(reviewData['review'] as Map);
    final lines = (review['items'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final unavailable = lines.where((e) => e['available'] != true || e['stockConflict'] == true).toList();
    if (unavailable.isNotEmpty || review['canCheckout'] != true) {
      final details = unavailable.map((e) {
        final name = e['productName'] ?? 'ظ…ظ†طھط¬';
        final stock = e['stockQuantity'];
        return '$name${stock is num ? ' â€” ط§ظ„ظ…طھظˆظپط±: $stock' : ' â€” ط؛ظٹط± ظ…طھط§ط­'}';
      }).join('\n');
      if (!mounted) return false;
      await showDialog<void>(context: context, builder: (ctx) => AlertDialog(
        title: const Text('طھط­ط¯ظٹط« ط§ظ„ط³ظ„ط© ظ…ط·ظ„ظˆط¨'),
        content: Text('ظ„ط§ ظٹظ…ظƒظ† ط¥طھظ…ط§ظ… ط§ظ„ط·ظ„ط¨ ظ‚ط¨ظ„ ظ…ط¹ط§ظ„ط¬ط© ط§ظ„ط¹ظ†ط§طµط± ط§ظ„طھط§ظ„ظٹط©:\n$details'),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('ط­ط³ظ†ط§ظ‹'))],
      ));
      return false;
    }
    final changes = lines.where((e) => e['priceChanged'] == true).toList();
    if (changes.isEmpty) return true;
    final details = changes.map((e) => "${e['productName'] ?? 'ظ…ظ†طھط¬'}: ${formatLyd((e['expectedUnitPriceLyd'] as num).toDouble())} â†گ ${formatLyd((e['currentUnitPriceLyd'] as num).toDouble())}").join("\n");
    if (!mounted) return false;
    return await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('طھط؛ظٹط±طھ ط£ط³ط¹ط§ط± ط¨ط¹ط¶ ط§ظ„ظ…ظ†طھط¬ط§طھ'),
      content: Text('طھظ… طھط­ط¯ظٹط« ط§ظ„ط£ط³ط¹ط§ط± ظ…ظ† ط§ظ„ط³ظٹط±ظپط±. ط±ط§ط¬ط¹ظٹ ط§ظ„طھط؛ظٹظٹط±ط§طھ ظ‚ط¨ظ„ طھط£ظƒظٹط¯ ط§ظ„ط·ظ„ط¨:\n$details'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('ط¥ظ„ط؛ط§ط،')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('ظ…ظˆط§ظپظ‚ط© ظˆظ…طھط§ط¨ط¹ط©')),
      ],
    )) ?? false;
  }


  Future<void> submitOrder() async {
    if (addressId == null) { setState(() => error = 'ط£ط¶ظٹظپظٹ ط£ظˆ ط§ط®طھط§ط±ظٹ ط¹ظ†ظˆط§ظ† ط§ظ„طھظˆطµظٹظ„ ط£ظˆظ„ط§ظ‹.'); return; }
    if (LocalCart.items.isEmpty) { setState(() => error = 'ط§ظ„ط³ظ„ط© ظپط§ط±ط؛ط©.'); return; }
    setState(() { submitting = true; error = null; });
    try {
      // Replace the remote cart with the phone's cart to avoid stale/duplicate items.
      final resetResponse = await http.delete(
        Uri.parse('$apiBaseUrl/cart'), headers: customerHeaders(),
      ).timeout(const Duration(seconds: 15));
      await handleExpiredSession(resetResponse);
      if (resetResponse.statusCode < 200 || resetResponse.statusCode >= 300) {
        throw Exception(apiErrorMessage(resetResponse, 'طھط¹ط°ط± طھط¬ظ‡ظٹط² ط³ظ„ط© ط§ظ„ط³ظٹط±ظپط± ظ„ط¥طھظ…ط§ظ… ط§ظ„ط·ظ„ط¨'));
      }
      // Sync only the current local cart, then create the order.
      for (final item in LocalCart.items.values) {
        final syncPayload = {'productId': item['id'].toString(), 'variantId': item['variantId'], 'quantity': item['quantity']};
        final syncResponse = await http.post(
          Uri.parse('$apiBaseUrl/cart/items'), headers: customerHeaders(), body: jsonEncode(syncPayload),
        ).timeout(const Duration(seconds: 20));
        await handleExpiredSession(syncResponse);
        if (syncResponse.statusCode < 200 || syncResponse.statusCode >= 300) {
          throw Exception(apiErrorMessage(syncResponse, 'طھط¹ط°ط± ظ…ط²ط§ظ…ظ†ط© ط§ظ„ط³ظ„ط©'));
        }
      }
      // Server-side review blocks stale prices and inventory conflicts before checkout.
      final reviewed = await reviewServerCart();
      if (!reviewed) {
        if (mounted) setState(() => submitting = false);
        return;
      }
      final checkoutPayload = {
        'addressId': addressId,
        'paymentMethod': 'cash_on_delivery',
        'notes': notes.text.trim().isEmpty ? null : notes.text.trim(),
        'couponCode': coupon.text.trim().isEmpty ? null : coupon.text.trim(),
        'idempotencyKey': checkoutRequestKey,
      };
      final response = await http.post(
        Uri.parse('$apiBaseUrl/orders/checkout'), headers: customerHeaders(), body: jsonEncode(checkoutPayload),
      ).timeout(const Duration(seconds: 30));
      await handleExpiredSession(response);
      final data = apiResponseData(response);
      if (response.statusCode < 200 || response.statusCode >= 300 || data['order'] == null) {
        throw Exception(apiErrorMessage(response, 'طھط¹ط°ط± ط¥طھظ…ط§ظ… ط§ظ„ط·ظ„ط¨'));
      }
      final order = Map<String, dynamic>.from(data['order'] as Map);
      await LocalCart.clear();
      if (mounted) Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => OrderSuccessPage(order: order)));
    } catch (e) {
      if (mounted) setState(() => error = e.toString().replaceFirst('Exception: ', ''));
    }
    if (mounted) setState(() => submitting = false);
  }


  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(title: const Text('ط¥طھظ…ط§ظ… ط§ظ„ط·ظ„ط¨')),
      body: busy ? const Center(child: CircularProgressIndicator()) : ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('ط¹ظ†ظˆط§ظ† ط§ظ„طھظˆطµظٹظ„', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              if (addresses.isEmpty)
                const Text('ظ„ط§ طھظˆط¬ط¯ ط¹ظ†ط§ظˆظٹظ† ظ…ط­ظپظˆط¸ط©. ط£ط¶ظٹظپظٹ ط¹ظ†ظˆط§ظ†ط§ظ‹ ظ„ظ„ظ…طھط§ط¨ط¹ط©.')
              else
                DropdownButtonFormField<String>(
                  value: addressId,
                  isExpanded: true,
                  decoration: const InputDecoration(border: OutlineInputBorder(), labelText: 'ط§ط®طھظٹط§ط± ط¹ظ†ظˆط§ظ†'),
                  items: addresses.map((a) => DropdownMenuItem<String>(
                    value: a['id'].toString(),
                    child: Text('${a['label'] ?? 'ط¹ظ†ظˆط§ظ†'} â€” ${a['addressText'] ?? ''}', overflow: TextOverflow.ellipsis),
                  )).toList(),
                  onChanged: (v) => setState(() => addressId = v),
                ),
              const SizedBox(height: 10),
              OutlinedButton.icon(onPressed: addAddress, icon: const Icon(Icons.add_location_alt_outlined), label: const Text('ط¥ط¶ط§ظپط© ط¹ظ†ظˆط§ظ† ط¬ط¯ظٹط¯')),
            ],
          ))),
          Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('ط·ط±ظٹظ‚ط© ط§ظ„ط¯ظپط¹', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              const ListTile(contentPadding: EdgeInsets.zero, leading: Icon(Icons.payments_outlined, color: Color(0xFFC21868)), title: Text('ط§ظ„ط¯ظپط¹ ط¹ظ†ط¯ ط§ظ„ط§ط³طھظ„ط§ظ…'), subtitle: Text('ط­ط§ظ„ظٹط§ظ‹ ظ…طھط§ط­ ظƒط®ظٹط§ط± ط§ظ„ط¯ظپط¹ ط§ظ„ظˆط­ظٹط¯ ظپظٹ ط§ظ„طھط·ط¨ظٹظ‚')),
              const Divider(),
              TextField(controller: coupon, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'ظƒظˆط¯ ط§ظ„ط®طµظ… (ط§ط®طھظٹط§ط±ظٹ)', border: OutlineInputBorder())),
              const SizedBox(height: 12),
              TextField(controller: notes, maxLines: 3, decoration: const InputDecoration(labelText: 'ظ…ظ„ط§ط­ط¸ط§طھ ط§ظ„ط·ظ„ط¨ (ط§ط®طھظٹط§ط±ظٹ)', border: OutlineInputBorder())),
            ],
          ))),
          Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(
            children: [
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('ط¹ط¯ط¯ ط§ظ„ظ‚ط·ط¹'), Text(LocalCart.count.toString())]),
              const Divider(),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('ط§ظ„ظ…ط¬ظ…ظˆط¹ ط§ظ„ظپط±ط¹ظٹ'), Text(formatLyd(LocalCart.total))]),
              const SizedBox(height: 8),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('ط§ظ„ط¥ط¬ظ…ط§ظ„ظٹ ط§ظ„طھظ‚ط¯ظٹط±ظٹ', style: TextStyle(fontWeight: FontWeight.bold)), Text(formatLyd(LocalCart.total), style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFC21868)))]),
            ],
          ))),
          const Padding(padding: EdgeInsets.only(top: 4), child: Text('ط±ط³ظˆظ… ط§ظ„طھظˆطµظٹظ„ ظˆط§ظ„ط®طµظ… ط§ظ„ظ†ظ‡ط§ط¦ظٹ ظٹط­ط³ط¨ظ‡ظ…ط§ ط§ظ„ط³ظٹط±ظپط± ط¹ظ†ط¯ ط¥ط±ط³ط§ظ„ ط§ظ„ط·ظ„ط¨.', style: TextStyle(fontSize: 12, color: Colors.black54))),
          if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: const TextStyle(color: Colors.red))),
          const SizedBox(height: 16),
          FilledButton.icon(onPressed: submitting ? null : submitOrder, icon: const Icon(Icons.check_circle_outline), label: Padding(padding: const EdgeInsets.all(12), child: Text(submitting ? 'ط¬ط§ط±ظچ ط¥ط±ط³ط§ظ„ ط§ظ„ط·ظ„ط¨...' : 'طھط£ظƒظٹط¯ ط§ظ„ط·ظ„ط¨'))),
        ],
      ),
    ),
  );
}


class OrderSuccessPage extends StatelessWidget {
  final Map<String, dynamic> order;
  const OrderSuccessPage({super.key, required this.order});
  @override
  Widget build(BuildContext context) {
    final orderNumber = (order['orderNumber'] ?? order['id'] ?? '-').toString();
    final orderId = order['id']?.toString();
    final total = formatLyd((order['totalLyd'] as num? ?? 0).toDouble());
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('طھظ… ط§ظ„ط·ظ„ط¨')),
        body: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const Icon(Icons.check_circle, size: 88, color: Color(0xFFC21868)),
            const SizedBox(height: 12),
            const Text('طھظ… ط¥ط±ط³ط§ظ„ ط·ظ„ط¨ظƒ ط¨ظ†ط¬ط§ط­', textAlign: TextAlign.center, style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold)),
            const SizedBox(height: 18),
            Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(children: [
              const Text('ط±ظ‚ظ… ط§ظ„ط·ظ„ط¨', style: TextStyle(color: Colors.black54)),
              const SizedBox(height: 6),
              SelectableText(orderNumber, textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              TextButton.icon(onPressed: () async {
                await Clipboard.setData(ClipboardData(text: orderNumber));
                if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('طھظ… ظ†ط³ط® ط±ظ‚ظ… ط§ظ„ط·ظ„ط¨')));
              }, icon: const Icon(Icons.copy), label: const Text('ظ†ط³ط® ط±ظ‚ظ… ط§ظ„ط·ظ„ط¨')),
            ]))),
            Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(children: [
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('ط§ظ„ط¥ط¬ظ…ط§ظ„ظٹ', style: TextStyle(fontWeight: FontWeight.bold)), Text(total, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Color(0xFFC21868)))]),
              const SizedBox(height: 8),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('ط­ط§ظ„ط© ط§ظ„ط·ظ„ط¨'), Text(orderStatusArabic((order['status'] ?? 'pending').toString()))]),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('ط­ط§ظ„ط© ط§ظ„ط¯ظپط¹'), Text((order['paymentStatus'] == 'paid') ? 'ظ…ط¯ظپظˆط¹' : 'ط؛ظٹط± ظ…ط¯ظپظˆط¹ â€” ط§ظ„ط¯ظپط¹ ط¹ظ†ط¯ ط§ظ„ط§ط³طھظ„ط§ظ…')]),
            ]))),
            const SizedBox(height: 12),
            if (orderId != null) SizedBox(width: double.infinity, child: FilledButton.icon(
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => OrderDetailsPage(orderId: orderId))),
              icon: const Icon(Icons.receipt_long_outlined), label: const Text('ط¹ط±ط¶ طھظپط§طµظٹظ„ ط§ظ„ط·ظ„ط¨'),
            )),
            SizedBox(width: double.infinity, child: OutlinedButton.icon(
              onPressed: () => Navigator.popUntil(context, (route) => route.isFirst),
              icon: const Icon(Icons.storefront_outlined), label: const Text('ط§ظ„ط¹ظˆط¯ط© ط¥ظ„ظ‰ ط§ظ„ظ…طھط¬ط±'),
            )),
          ],
        ),
      ),
    );
  }
}


class CartPage extends StatefulWidget {
  const CartPage({super.key});
  @override
  State<CartPage> createState() => _CartPageState();
}
class _CartPageState extends State<CartPage> {
  Future<void> update(String id, int quantity) async {
    await LocalCart.setQuantity(id, quantity);
    if (mounted) setState(() {});
  }

  Future<void> proceedToCheckout() async {
    if (LocalCart.items.isEmpty) return;
    final approved = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('ظ…ط±ط§ط¬ط¹ط© ط§ظ„ط³ظ„ط©'),
      content: Text('ط¹ط¯ط¯ ط§ظ„ظ‚ط·ط¹: ${LocalCart.count}\nط§ظ„ظ…ط¬ظ…ظˆط¹ ط§ظ„ط­ط§ظ„ظٹ: ${formatLyd(LocalCart.total)}\nط±ط³ظˆظ… ط§ظ„طھظˆطµظٹظ„ ظˆط§ظ„ط®طµظˆظ…ط§طھ طھظڈط­ط³ط¨ ط¹ظ†ط¯ ط¥طھظ…ط§ظ… ط§ظ„ط·ظ„ط¨.'),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('ظ…طھط§ط¨ط¹ط© ط§ظ„طھط³ظˆظ‚')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('ظ…طھط§ط¨ط¹ط© ظ„ط¥طھظ…ط§ظ… ط§ظ„ط·ظ„ط¨'))],
    ));
    if (approved != true || !mounted) return;
    if (!CustomerSession.isLoggedIn) {
      await Navigator.push(context, MaterialPageRoute(builder: (_) => const AuthPage()));
    }
    if (CustomerSession.isLoggedIn && mounted) {
      await Navigator.push(context, MaterialPageRoute(builder: (_) => const CheckoutPage()));
      if (mounted) setState(() {});
    }
  }


  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('ط³ظ„ط© ط§ظ„طھط³ظˆظ‚'),
        actions: [
          if (LocalCart.items.isNotEmpty)
            IconButton(tooltip: 'ط¥ظپط±ط§ط؛ ط§ظ„ط³ظ„ط©', onPressed: () async {
              final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
                title: const Text('ط¥ظپط±ط§ط؛ ط§ظ„ط³ظ„ط©طں'),
                content: const Text('ط³ظٹطھظ… ط­ط°ظپ ط¬ظ…ظٹط¹ ط§ظ„ظ…ظ†طھط¬ط§طھ ظ…ظ† ط³ظ„طھظƒ ط§ظ„ط­ط§ظ„ظٹط©.'),
                actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('ط¥ظ„ط؛ط§ط،')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('ط¥ظپط±ط§ط؛'))],
              ));
              if (confirmed == true) { await LocalCart.clear(); if (mounted) setState(() {}); }
            }, icon: const Icon(Icons.delete_sweep_outlined)),
        ],
      ),
      body: LocalCart.items.isEmpty
        ? const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.shopping_cart_outlined, size: 64, color: Color(0xFFC21868)), SizedBox(height: 12), Text('ط³ظ„طھظƒ ظپط§ط±ط؛ط© ط­ط§ظ„ظٹط§ظ‹')]))
        : ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ...LocalCart.items.values.map((item) {
              final id = (item['cartKey'] ?? item['variantId'] ?? item['id']).toString();
              final quantity = item['quantity'] as int;
              final price = (item['price'] as num).toDouble();
              return Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      if (item['image'] != null)
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.network(item['image'], width: 76, height: 76, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox(width: 76, height: 76, child: Icon(Icons.image_not_supported))),
                        )
                      else
                        const SizedBox(width: 76, height: 76, child: Icon(Icons.shopping_bag_outlined)),
                      const SizedBox(width: 12),
                      Expanded(child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(item['name'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
                          const SizedBox(height: 6),
                          Text('ط³ط¹ط± ط§ظ„ظ‚ط·ط¹ط©: ${formatLyd(price)}'),
                          Text('ط§ظ„ط¥ط¬ظ…ط§ظ„ظٹ: ${formatLyd(price * quantity)}', style: const TextStyle(color: Color(0xFFC21868), fontWeight: FontWeight.w600)),
                          Row(children: [
                            IconButton(tooltip: 'طھظ‚ظ„ظٹظ„ ط§ظ„ظƒظ…ظٹط©', onPressed: quantity <= 1 ? null : () => update(id, quantity - 1), icon: const Icon(Icons.remove_circle_outline)),
                            Text('$quantity', style: const TextStyle(fontWeight: FontWeight.bold)),
                            IconButton(tooltip: 'ط²ظٹط§ط¯ط© ط§ظ„ظƒظ…ظٹط©', onPressed: quantity >= 99 ? null : () => update(id, quantity + 1), icon: const Icon(Icons.add_circle_outline)),
                            IconButton(tooltip: 'ط­ط°ظپ ط§ظ„ظ…ظ†طھط¬', onPressed: () => update(id, 0), icon: const Icon(Icons.delete_outline, color: Colors.red)),
                          ]),
                        ],
                      )),
                    ],
                  ),
                ),
              );
            }),
            const SizedBox(height: 8),
            Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(children: [
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('ط¹ط¯ط¯ ط§ظ„ظ‚ط·ط¹'), Text(LocalCart.count.toString())]),
              const SizedBox(height: 10),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('ط§ظ„ط¥ط¬ظ…ط§ظ„ظٹ', style: TextStyle(fontWeight: FontWeight.bold)), Text(formatLyd(LocalCart.total), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Color(0xFFC21868)))]),
            ]))),
            const SizedBox(height: 16),
            FilledButton.icon(onPressed: proceedToCheckout, icon: const Icon(Icons.shopping_bag_outlined), label: const Text('ط¥طھظ…ط§ظ… ط§ظ„ط·ظ„ط¨')),
          ],
        ),
    ),
  );
}


// V0.35: smooth courier marker interpolation, plus optional heading/speed details.
class _CourierTrackingMap extends StatefulWidget {
  const _CourierTrackingMap({required this.location, required this.destination});
  final Map<String, dynamic>? location;
  final Map<String, dynamic>? destination;
  @override
  State<_CourierTrackingMap> createState() => _CourierTrackingMapState();
}


class _CourierTrackingMapState extends State<_CourierTrackingMap> with SingleTickerProviderStateMixin {
  late final AnimationController _markerController;
  late final Timer _etaStatusTimer;
  LatLng? _fromPoint;
  LatLng? _toPoint;
  LatLng? _displayPoint;
  final MapController _mapController = MapController();
  final List<LatLng> _breadcrumb = [];
  bool _followCourier = true;
  bool _mapReady = false;
  String _trailNotice = 'ط®ط· ط£ط«ط± ط§ظ„ظ…ظˆظ‚ط¹';
  String _gpsUpdateStatus = 'ط¨ط§ظ†طھط¸ط§ط± طھط­ط¯ظٹط« GPS';
  int _duplicateFixCount = 0;
  bool _gpsWasUnusable = false;
  DateTime _lastMovementAt = DateTime.now();
  LatLng? _lastMotionPoint;
  int? _smoothedEtaMinutes;
  static const double _trackingZoom = 15.5;
  static const double _maxAcceptedAccuracyMeters = 100;
  static const double _maxTrailJumpMeters = 2000;

  LatLng? _validPoint(Map<String, dynamic>? loc) {
    final lat = loc?['latitude'];
    final lng = loc?['longitude'];
    if (lat is! num || lng is! num || lat < -90 || lat > 90 || lng < -180 || lng > 180) return null;
    return LatLng(lat.toDouble(), lng.toDouble());
  }
  double _initialZoomForDistance(double km) => km < 1 ? 14.0 : km < 5 ? 12.5 : km < 15 ? 11.0 : 9.5;

  LatLng _midpoint(LatLng a, LatLng b) => LatLng((a.latitude + b.latitude) / 2, (a.longitude + b.longitude) / 2);

  @override
  void initState() {
    super.initState();
    _toPoint = _validPoint(widget.location);
    _fromPoint = _toPoint;
    _displayPoint = _toPoint;
    _lastMotionPoint = _toPoint;
    _lastMovementAt = DateTime.now();
    final initialFresh = widget.location?['isFresh'] == true;
    final initialAccuracy = widget.location?['accuracyM'];
    final initialAccuracyPoor = initialAccuracy is num && initialAccuracy > _maxAcceptedAccuracyMeters;
    if (_toPoint != null && initialFresh && !initialAccuracyPoor) _breadcrumb.add(_toPoint!);
    if (!initialFresh) _trailNotice = 'ط§ظ„ظ…ظˆظ‚ط¹ ظ‚ط¯ظٹظ… â€” ط®ط· ط§ظ„ط£ط«ط± ظ…ط®ظپظٹ';
    if (initialAccuracyPoor) _trailNotice = 'طھظ… ط¥ط®ظپط§ط، ط®ط· ط§ظ„ط£ط«ط± ط¨ط³ط¨ط¨ ط¶ط¹ظپ ط¯ظ‚ط© GPS';
    _gpsWasUnusable = !initialFresh || initialAccuracyPoor;
    _gpsUpdateStatus = initialAccuracyPoor ? 'ط¯ظ‚ط© GPS ط¶ط¹ظٹظپط© â€” ظ†ظ†طھط¸ط± طھط­ط¯ظٹط«ظ‹ط§ ط£ظپط¶ظ„' : (!initialFresh ? 'ط§ظ„ظ…ظˆظ‚ط¹ ظ‚ط¯ظٹظ… â€” ظ†ظ†طھط¸ط± طھط­ط¯ظٹط«ظ‹ط§ ط­ط¯ظٹط«ظ‹ط§' : 'طھط­ط¯ظٹط« GPS ظ…ظ‚ط¨ظˆظ„');
    _markerController = AnimationController(vsync: this, duration: const Duration(milliseconds: 850));
    // V0.55: refresh ETA stop-state presentation even between GPS updates.
    _etaStatusTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() {});
    });
    _markerController.addListener(() {
      if (_fromPoint == null || _toPoint == null) return;
      final t = Curves.easeInOut.transform(_markerController.value);
      final animatedPoint = LatLng(
        _fromPoint!.latitude + (_toPoint!.latitude - _fromPoint!.latitude) * t,
        _fromPoint!.longitude + (_toPoint!.longitude - _fromPoint!.longitude) * t,
      );
      setState(() => _displayPoint = animatedPoint);
      if (_followCourier && _mapReady) _mapController.move(animatedPoint, _trackingZoom);
    });
  }


  @override
  void didUpdateWidget(covariant _CourierTrackingMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    final incoming = _validPoint(widget.location);
    if (incoming == null) {
      _breadcrumb.clear();
      _trailNotice = 'ظ„ط§ طھظˆط¬ط¯ ط¥ط­ط¯ط§ط«ظٹط§طھ طµط§ظ„ط­ط©';
      _gpsUpdateStatus = 'ط§ظ„ط¥ط­ط¯ط§ط«ظٹط§طھ ط؛ظٹط± ظ…طھط§ط­ط© â€” ظ†ظ†طھط¸ط± ط§ط³طھط¹ط§ط¯ط© GPS';
      _gpsWasUnusable = true;
      _duplicateFixCount = 0;
      _smoothedEtaMinutes = null;
      return;
    }
    final fresh = widget.location?['isFresh'] == true;
    final accuracy = widget.location?['accuracyM'];
    final accuracyPoor = accuracy is num && accuracy > _maxAcceptedAccuracyMeters;
    if (!fresh || accuracyPoor) {
      // Avoid treating stale or low-quality GPS fixes as reliable motion evidence.
      _breadcrumb.clear();
      _trailNotice = accuracyPoor ? 'طھظ… ط¥ط®ظپط§ط، ط®ط· ط§ظ„ط£ط«ط± ط¨ط³ط¨ط¨ ط¶ط¹ظپ ط¯ظ‚ط© GPS' : 'ط§ظ„ظ…ظˆظ‚ط¹ ظ‚ط¯ظٹظ… â€” ط®ط· ط§ظ„ط£ط«ط± ظ…ط®ظپظٹ';
      _gpsUpdateStatus = accuracyPoor ? 'طھط­ط¯ظٹط« ظ…ط±ظپظˆط¶ ط¨ط³ط¨ط¨ ط¯ظ‚ط© GPS ط¶ط¹ظٹظپط©' : 'ط§ظ„طھط­ط¯ظٹط« ظ‚ط¯ظٹظ… â€” ظ†ظ†طھط¸ط± ظ…ظˆظ‚ط¹ظ‹ط§ ط­ط¯ظٹط«ظ‹ط§';
      _gpsWasUnusable = true;
      _duplicateFixCount = 0;
      _smoothedEtaMinutes = null;
      return;
    }
    // V0.56: distinguish repeated fixes from accepted movement and show recovery after unusable data.
    final wasUnusable = _gpsWasUnusable;
    if (wasUnusable) {
      _gpsUpdateStatus = 'طھظ… ط§ط³طھط¹ط§ط¯ط© طھط­ط¯ظٹط« GPS ط­ط¯ظٹط« ظˆظ…ظ‚ط¨ظˆظ„';
      _gpsWasUnusable = false;
    }
    final distanceFromPreviousFix = _toPoint == null ? null : Distance().as(LengthUnit.Meter, _toPoint!, incoming);
    if (distanceFromPreviousFix != null && distanceFromPreviousFix <= 5) {
      _duplicateFixCount++;
      if (_duplicateFixCount >= 3) _gpsUpdateStatus = 'ظˆطµظ„طھ ط¹ط¯ط© طھط­ط¯ظٹط«ط§طھ GPS ظ…طھظ‚ط§ط±ط¨ط© â€” ظ„ظ… ظ†ط¹طھط¨ط±ظ‡ط§ ط­ط±ظƒط©';
    } else if (distanceFromPreviousFix != null && distanceFromPreviousFix > 5) {
      _duplicateFixCount = 0;
      if (wasUnusable) _gpsUpdateStatus = 'طھظ… ط§ط³طھط¹ط§ط¯ط© طھط­ط¯ظٹط« GPS ط­ط¯ظٹط« ظˆظ…ظ‚ط¨ظˆظ„';
    }
    // V0.40: detect movement only from accepted, fresh GPS fixes.
    final previousMotionPoint = _lastMotionPoint;
    if (previousMotionPoint != null) {
      final movedMeters = Distance().as(LengthUnit.Meter, previousMotionPoint, incoming);
      // Keep the anchor at the last significant movement so small GPS jitter accumulates.
      if (movedMeters >= 25) {
        _lastMovementAt = DateTime.now();
        _lastMotionPoint = incoming;
        _duplicateFixCount = 0;
        _gpsUpdateStatus = wasUnusable ? 'طھظ… ط§ط³طھط¹ط§ط¯ط© ط§ظ„ط­ط±ظƒط© ط¨ط¹ط¯ ط§ظ†ظ‚ط·ط§ط¹ ط§ظ„طھط­ط¯ظٹط«' : 'طھظ… ط±طµط¯ ط­ط±ظƒط© ط¬ط¯ظٹط¯ط©';
        _gpsWasUnusable = false;
      }
    } else {
      _lastMovementAt = DateTime.now();
      _lastMotionPoint = incoming;
      _duplicateFixCount = 0;
      _gpsUpdateStatus = wasUnusable ? 'طھظ… ط§ط³طھط¹ط§ط¯ط© طھط­ط¯ظٹط« GPS' : 'طھط­ط¯ظٹط« GPS ظ…ظ‚ط¨ظˆظ„';
      _gpsWasUnusable = false;
    }
    final destination = _validPoint(widget.destination);
    if (destination != null) {
      final directKm = Distance().as(LengthUnit.Kilometer, incoming, destination);
      final speedValue = widget.location?['speedMps'];
      final speedKmh = speedValue is num && speedValue >= 0.8 && speedValue <= 16.7 ? speedValue * 3.6 : 18.0;
      final rawEta = ((directKm * 1.25 / speedKmh) * 60).ceil().clamp(1, 240).toInt();
      _smoothedEtaMinutes = _smoothedEtaMinutes == null ? rawEta : ((_smoothedEtaMinutes! * 0.65) + (rawEta * 0.35)).round().clamp(1, 240).toInt();
    } else {
      _smoothedEtaMinutes = null;
    }
    if (incoming == _toPoint) return;
    _fromPoint = _displayPoint ?? _toPoint ?? incoming;
    _toPoint = incoming;
    final jumpMeters = _breadcrumb.isEmpty ? 0 : Distance().as(LengthUnit.Meter, _breadcrumb.last, incoming);
    if (jumpMeters > _maxTrailJumpMeters) {
      // Break the trail on implausible jumps instead of drawing a misleading long segment.
      _breadcrumb
        ..clear()
        ..add(incoming);
      _trailNotice = 'طھظ… ط¨ط¯ط، ط®ط· ط£ط«ط± ط¬ط¯ظٹط¯ ط¨ط¹ط¯ ظ‚ظپط²ط© GPS';
    } else {
      if (_breadcrumb.isEmpty || jumpMeters >= 12) {
        _breadcrumb.add(incoming);
        if (_breadcrumb.length > 120) _breadcrumb.removeAt(0);
      }
      _trailNotice = 'ط®ط· ط£ط«ط± ط§ظ„ظ…ظˆط§ظ‚ط¹ ط§ظ„ظ…ط³طھظ„ظ…ط©';
    }
    if (_followCourier && _mapReady) _mapController.move(incoming, _trackingZoom);
    _markerController.forward(from: 0);
  }

  @override
  void dispose() {
    _etaStatusTimer.cancel();
    _markerController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final point = _validPoint(widget.location);
    final markerPoint = _displayPoint ?? point;
    final fresh = widget.location?['isFresh'] == true;
    final age = widget.location?['ageSeconds'];
    final speed = widget.location?['speedMps'];
    final heading = widget.location?['heading'];
    final headingValid = heading is num && heading >= 0 && heading <= 360;
    final destinationPoint = _validPoint(widget.destination);
    final directDistanceKm = point != null && destinationPoint != null ? Distance().as(LengthUnit.Kilometer, point, destinationPoint) : null;
    // V0.55: suppress ETA for long stops and show a bounded range.
    // V0.54: suppress ETA when GPS accuracy is known to be poor; distinguish
    // GPS-speed estimates from the fallback-speed estimate in the UI.
    const etaRouteFactor = 1.25;
    const etaFallbackSpeedKmh = 18.0;
    final etaSpeedFromGps = speed is num && speed >= 0.8 && speed <= 16.7;
    final etaSpeedKmh = etaSpeedFromGps ? speed * 3.6 : etaFallbackSpeedKmh;
    final accuracyKnownPoor = widget.location?['accuracyM'] is num && (widget.location!['accuracyM'] as num) > _maxAcceptedAccuracyMeters;
    final stoppedLong = fresh && DateTime.now().difference(_lastMovementAt).inSeconds >= 90;
    final etaEligible = fresh && !accuracyKnownPoor && directDistanceKm != null && !stoppedLong;
    final rawEtaMinutes = etaEligible
        ? ((directDistanceKm * etaRouteFactor / etaSpeedKmh) * 60).ceil().clamp(1, 240)
        : null;
    // V0.55: display a bounded range around the smoothed estimate; widen when fallback speed is used.
    final etaMinutes = rawEtaMinutes == null ? null : (_smoothedEtaMinutes ?? rawEtaMinutes);
    final etaSpreadPercent = etaSpeedFromGps ? 0.25 : 0.35;
    final etaLowMinutes = etaMinutes == null ? null : math.max(1, (etaMinutes * (1 - etaSpreadPercent)).floor()).toInt();
    final etaHighMinutes = etaMinutes == null ? null : math.min(240, (etaMinutes * (1 + etaSpreadPercent)).ceil()).toInt();
    String etaDuration(int minutes) => minutes < 60 ? '$minutes ط¯ظ‚ظٹظ‚ط©' : '${minutes ~/ 60} ط³ط§ط¹ط© ظˆ${minutes % 60} ط¯ظ‚ظٹظ‚ط©';
    final etaLabel = etaMinutes == null ? null : etaDuration(etaMinutes);
    final etaConfidenceLabel = etaMinutes == null ? null : (etaSpeedFromGps && widget.location?['accuracyM'] is num ? 'ظ…طھظˆط³ط· â€” ط³ط±ط¹ط© GPS ظˆط¯ظ‚ط© ط§ظ„ظ…ظˆظ‚ط¹ ظ…طھظˆظپط±طھط§ظ†' : 'ظ…ظ†ط®ظپط¶ â€” ظٹط¹طھظ…ط¯ ط¹ظ„ظ‰ ط³ط±ط¹ط© ط§ظپطھط±ط§ط¶ظٹط© ط£ظˆ ط¯ظ‚ط© GPS ط؛ظٹط± ظ…ظƒطھظ…ظ„ط©');
    final motionState = !fresh ? 'ط؛ظٹط± ظ…ط¹ط±ظˆظپ ط¨ط³ط¨ط¨ ظ‚ط¯ظ… ط§ظ„ظ…ظˆظ‚ط¹'
        : (stoppedLong ? 'ظ…طھظˆظ‚ظپ ظ…ظ†ط° 90 ط«ط§ظ†ظٹط© طھظ‚ط±ظٹط¨ط§ظ‹' : 'ظٹطھط­ط±ظƒ ط£ظˆ ظ„ظ… ظٹط«ط¨طھ طھظˆظ‚ظپظ‡');
    final destinationText = (widget.destination?['addressText'] ?? '').toString().trim();
    return Card(clipBehavior: Clip.antiAlias, child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('ظ…ظˆظ‚ط¹ ط§ظ„ظ…ظ†ط¯ظˆط¨ ط¹ظ„ظ‰ ط§ظ„ط®ط±ظٹط·ط©', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
      const SizedBox(height: 8),
      if (point != null || destinationPoint != null) SizedBox(height: 230, child: Stack(children: [
        FlutterMap(
        mapController: _mapController,
        options: MapOptions(initialCenter: point != null && destinationPoint != null ? _midpoint(point, destinationPoint) : (point ?? destinationPoint!), initialZoom: point != null && destinationPoint != null ? _initialZoomForDistance(Distance().as(LengthUnit.Kilometer, point, destinationPoint)) : _trackingZoom, onMapReady: () { _mapReady = true; if (_followCourier && markerPoint != null && destinationPoint == null) _mapController.move(markerPoint, _trackingZoom); }),
        children: [
          TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'com.lunzera.shop'),
          if (point != null && destinationPoint != null) PolylineLayer(polylines: [Polyline(points: [point, destinationPoint], strokeWidth: 2.5, color: Colors.blueGrey.withValues(alpha: .65))]),
          if (fresh && (widget.location?['accuracyM'] is! num || (widget.location!['accuracyM'] as num) <= _maxAcceptedAccuracyMeters) && _breadcrumb.length > 1) PolylineLayer(polylines: [Polyline(points: List<LatLng>.from(_breadcrumb), strokeWidth: 4, color: const Color(0xFFC21868))]),
          MarkerLayer(markers: [
            if (markerPoint != null) Marker(point: markerPoint, width: 54, height: 54, child: Transform.rotate(angle: headingValid ? (heading as num).toDouble() * math.pi / 180 : 0, child: Icon(Icons.navigation, size: 42, color: fresh ? const Color(0xFFC21868) : Colors.orange))),
            if (destinationPoint != null) Marker(point: destinationPoint, width: 64, height: 60, child: const Column(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.location_pin, size: 42, color: Colors.blue), Text('ط§ظ„ط¹ظ…ظٹظ„', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, backgroundColor: Colors.white))])),
          ]),
          RichAttributionWidget(attributions: [TextSourceAttribution('آ© OpenStreetMap contributors', onTap: () {})]),
        ],
      ),
      Positioned(top: 8, right: 8, child: Material(elevation: 3, borderRadius: BorderRadius.circular(8), color: Colors.white, child: IconButton(tooltip: _followCourier ? 'ط¥ظٹظ‚ط§ظپ ظ…طھط§ط¨ط¹ط© ط§ظ„ظ…ظ†ط¯ظˆط¨' : 'ظ…طھط§ط¨ط¹ط© ط§ظ„ظ…ظ†ط¯ظˆط¨', icon: Icon(_followCourier ? Icons.gps_fixed : Icons.gps_not_fixed, color: _followCourier ? const Color(0xFFC21868) : Colors.black54), onPressed: markerPoint == null ? null : () { setState(() { _followCourier = !_followCourier; if (_followCourier && _mapReady) _mapController.move(markerPoint, _trackingZoom); }); }))),
      ])) else Container(height: 150, width: double.infinity, alignment: Alignment.center, decoration: BoxDecoration(color: Colors.black.withValues(alpha: .04), borderRadius: BorderRadius.circular(10)), child: const Column(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.location_searching_outlined, size: 36, color: Colors.grey), SizedBox(height: 8), Text('ظ„ط§ طھظˆط¬ط¯ ط¥ط­ط¯ط§ط«ظٹط§طھ طµط§ظ„ط­ط© ظ„ط¹ط±ط¶ظ‡ط§ ط§ظ„ط¢ظ†', textAlign: TextAlign.center)])),
      const SizedBox(height: 10),
      Row(children: [Icon(point == null ? Icons.location_off : (fresh ? Icons.location_on : Icons.location_on_outlined), color: point == null ? Colors.grey : (fresh ? const Color(0xFFC21868) : Colors.orange)), const SizedBox(width: 6), Expanded(child: Text(point == null ? 'ط§ظ„ظ…ظˆظ‚ط¹ ط؛ظٹط± ظ…طھط§ط­' : (fresh ? 'ط§ظ„ظ…ظˆظ‚ط¹ ط­ط¯ظٹط«' : 'ط§ظ„ظ…ظˆظ‚ط¹ ظ‚ط¯ظٹظ… â€” ظ„ط§ طھط¹طھظ…ط¯ ط¹ظ„ظٹظ‡ ظƒظ…ط³ط§ط± ظ…ط¨ط§ط´ط±'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)))]),
      if (point != null) Text('ط­ط§ظ„ط© طھط­ط¯ظٹط« GPS: $_gpsUpdateStatus', style: TextStyle(fontSize: 12, color: _duplicateFixCount >= 3 || _gpsWasUnusable ? Colors.orange.shade800 : Colors.black54)),
      if (_duplicateFixCount >= 3 && point != null) const Text('ط§ظ„ط¥ط­ط¯ط§ط«ظٹط§طھ ظ…طھظ‚ط§ط±ط¨ط© ظپظٹ ط¹ط¯ط© طھط­ط¯ظٹط«ط§طھ ظ…طھطھط§ظ„ظٹط©ط› ظ„ط§ ظ†ط¹ط¯ظ‘ظ‡ط§ ط­ط±ظƒط© ظ…ط¤ظƒط¯ط©.', style: TextStyle(fontSize: 11, color: Colors.orange)),
      if (age is num && point != null) Text('ط¢ط®ط± ط¥ط±ط³ط§ظ„ ظ„ظ„ظ…ظˆظ‚ط¹ ظ…ظ†ط° ${age.toInt()} ط«ط§ظ†ظٹط©', style: const TextStyle(fontSize: 12, color: Colors.black54)),
      if (speed is num && speed >= 0 && point != null) Text('ط§ظ„ط³ط±ط¹ط© ط§ظ„طھظ‚ط±ظٹط¨ظٹط©: ${(speed * 3.6).toStringAsFixed(1)} ظƒظ…/ط³', style: const TextStyle(fontSize: 12, color: Colors.black54)),
      if (point != null) Text('ط­ط§ظ„ط© ط§ظ„ط­ط±ظƒط©: $motionState', style: const TextStyle(fontSize: 12, color: Colors.black54)),
      if (headingValid && point != null) Text('ط§طھط¬ط§ظ‡ ط§ظ„ط­ط±ظƒط©: ${(heading as num).round()}آ°', style: const TextStyle(fontSize: 12, color: Colors.black54)),
      if (widget.location?['accuracyM'] is num) Text('ط¯ظ‚ط© GPS ط§ظ„طھظ‚ط±ظٹط¨ظٹط©: ${widget.location!['accuracyM']} ظ…', style: const TextStyle(fontSize: 12, color: Colors.black45)),
      if (destinationPoint != null) Text(directDistanceKm == null ? 'ظ…ظˆظ‚ط¹ ط§ظ„ط¹ظ…ظٹظ„ ظ…طھظˆظپط±' : 'ط§ظ„ظ…ط³ط§ظپط© ط§ظ„ظ…ط¨ط§ط´ط±ط© ظ„ظ„ط¹ظ…ظٹظ„: ${directDistanceKm < 1 ? (directDistanceKm * 1000).toStringAsFixed(0) + ' ظ…' : directDistanceKm.toStringAsFixed(2) + ' ظƒظ…'}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.blueGrey)),
      if (etaLabel != null && destinationPoint != null) Text('ظˆظ‚طھ ظˆطµظˆظ„ طھظ‚ط±ظٹط¨ظٹ: $etaLabel', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFFC21868))),
      if (etaLowMinutes != null && etaHighMinutes != null && destinationPoint != null && etaLowMinutes != etaHighMinutes) Text('ظ†ط·ط§ظ‚ ظˆطµظˆظ„ ظ…ط­طھظ…ظ„: ${etaDuration(etaLowMinutes)} â€“ ${etaDuration(etaHighMinutes)}', style: const TextStyle(fontSize: 12, color: Colors.blueGrey)),
      if (etaConfidenceLabel != null && destinationPoint != null) Text('ظ…ظˆط«ظˆظ‚ظٹط© ط§ظ„طھظ‚ط¯ظٹط±: $etaConfidenceLabel', style: const TextStyle(fontSize: 11, color: Colors.black45)),
      if (destinationPoint != null && stoppedLong) const Text('ط§ظ„ظ…ظ†ط¯ظˆط¨ ظ…طھظˆظ‚ظپ ظ…ظ†ط° 90 ط«ط§ظ†ظٹط© طھظ‚ط±ظٹط¨ط§ظ‹ط› ط£ظˆظ‚ظپظ†ط§ ETA ظ…ط¤ظ‚طھط§ظ‹ ط­طھظ‰ ظٹطھط­ط±ظƒ ط£ظˆ ظٹطµظ„ طھط­ط¯ظٹط« ط¬ط¯ظٹط¯.', style: TextStyle(fontSize: 12, color: Colors.orange)),
      if (destinationPoint != null && !fresh) const Text('طھط¹ط°ط± طھظ‚ط¯ظٹط± ظˆظ‚طھ ط§ظ„ظˆطµظˆظ„ ظ„ط£ظ† ظ…ظˆظ‚ط¹ ط§ظ„ظ…ظ†ط¯ظˆط¨ ظ‚ط¯ظٹظ…', style: TextStyle(fontSize: 12, color: Colors.orange)),
      if (destinationPoint != null && fresh && accuracyKnownPoor) const Text('طھظ… ط¥ط®ظپط§ط، طھظ‚ط¯ظٹط± ط§ظ„ظˆطµظˆظ„ ظ„ط£ظ† ط¯ظ‚ط© GPS ط§ظ„ط­ط§ظ„ظٹط© ط¶ط¹ظٹظپط©', style: TextStyle(fontSize: 12, color: Colors.orange)),
      if (etaLabel != null && destinationPoint != null) Text(etaSpeedFromGps ? 'ط§ظ„طھظ‚ط¯ظٹط± ظٹط³طھط®ط¯ظ… ط³ط±ط¹ط© GPS ط§ظ„ط­ط§ظ„ظٹط©' : 'ط§ظ„طھظ‚ط¯ظٹط± ظٹط³طھط®ط¯ظ… ط³ط±ط¹ط© ط§ظپطھط±ط§ط¶ظٹط© 18 ظƒظ…/ط³ ظ„ط¹ط¯ظ… طھظˆظپط± ط³ط±ط¹ط© GPS ظ…ظ†ط§ط³ط¨ط©', style: const TextStyle(fontSize: 11, color: Colors.black45)),
      if (destinationPoint != null && etaEligible) const Text('ETA طھظ‚ط±ظٹط¨ظٹ ظ…ظ† ط§ظ„ظ…ط³ط§ظپط© ط§ظ„ظ…ط¨ط§ط´ط±ط© أ— 1.25ط› ظ„ط§ ظٹط­ط³ط¨ ط§ط²ط¯ط­ط§ظ… ط§ظ„ظ…ط±ظˆط± ط£ظˆ ظ…ط³ط§ط±ط§طھ ط§ظ„ط·ط±ظ‚ ط§ظ„ظپط¹ظ„ظٹط©.', style: TextStyle(fontSize: 11, color: Colors.black45)),
      if (destinationText.isNotEmpty) Text('ظˆط¬ظ‡ط© ط§ظ„ط·ظ„ط¨: $destinationText', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Colors.black54)),
      if (destinationPoint == null) const Text('ظ„ظ… ظٹطھظ… ط­ظپط¸ ط¥ط­ط¯ط§ط«ظٹط§طھ ط§ظ„ظˆط¬ظ‡ط© ظ„ظ‡ط°ط§ ط§ظ„ط·ظ„ط¨', style: TextStyle(fontSize: 12, color: Colors.black45)),
      const SizedBox(height: 4), Text(_trailNotice, style: const TextStyle(fontSize: 11, color: Colors.black54)),
      const Text('ط®ط· ط§ظ„ط£ط«ط± ظٹط³طھط¨ط¹ط¯ ط§ظ„ظ…ظˆط§ظ‚ط¹ ط§ظ„ظ‚ط¯ظٹظ…ط© ظˆط¯ظ‚ط© GPS ط§ظ„ط£ط¶ط¹ظپ ظ…ظ† 100ظ…طŒ ظˆظٹظ‚ط·ط¹ ط§ظ„ظ‚ظپط²ط§طھ ط؛ظٹط± ط§ظ„ظ…ط¹ظ‚ظˆظ„ط© ظپظˆظ‚ 2 ظƒظ…. ظ„ط§ ظٹظ…ط«ظ„ ظ…ط³ط§ط± ظ‚ظٹط§ط¯ط©.', style: TextStyle(fontSize: 11, color: Colors.black45)),
      const Text('ظٹطھط­ط±ظƒ ط§ظ„ظ…ط¤ط´ط± ط¨ط³ظ„ط§ط³ط© ظ…ط¹ ط§ظ„طھط­ط¯ظٹط«ط§طھ ط§ظ„ط¬ط¯ظٹط¯ط©. ط¨ظٹط§ظ†ط§طھ ط§ظ„ط®ط±ط§ط¦ط· ظ…ظ† OpenStreetMap.', style: TextStyle(fontSize: 11, color: Colors.black45)),
    ])));
  }
}

