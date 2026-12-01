import 'package:lunzera_common/lnm_brand.dart';
import 'package:lunzera_common/lnm_launcher_icon.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:local_auth/local_auth.dart';
import 'package:http/http.dart' as http;
import 'lnm_mfa.dart';
import 'lnm_offline.dart';
import 'lnm_google_social.dart';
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
import 'package:lunzera_common/lunzera_design_theme.dart';
import 'package:lunzera_common/lnm_features.dart';
import 'package:lunzera_common/lnm_ui.dart';
import 'package:lunzera_common/lnm_social_fab.dart';
import 'package:lunzera_common/lnm_animations.dart';
import 'package:lunzera_common/lnm_offers.dart';
import 'package:lunzera_common/lnm_toast.dart';
import 'package:lunzera_common/lnm_order_chat.dart';
import 'package:lunzera_common/lnm_category_carousel.dart';
import 'package:lunzera_common/lnm_push.dart';
import 'lnm_reviews.dart';
import 'lnm_delivery_otp.dart';
import 'lnm_support.dart';
import 'lnm_reset_password.dart';
import 'lnm_loyalty.dart';
import 'lnm_returns.dart';
import 'lnm_tracking.dart';
import 'lnm_analytics.dart';
import 'lnm_payments.dart';
import 'lnm_notify_prefs.dart';
import 'lnm_alerts.dart';
import 'lnm_compare.dart';
import 'lnm_app_lock.dart';
import 'lnm_search.dart';
import 'lnm_otp_login.dart';
import 'lnm_onboarding.dart';
import 'lnm_invoice.dart';
import 'package:geolocator/geolocator.dart';

const apiBaseUrl = String.fromEnvironment(
  'LUNZERA_API_URL',
  defaultValue: 'https://lunzera-api-v2.onrender.com/api',
);
String mediaUrlOf(String u) => u.startsWith('http')
    ? u
    : 'https://lunzera-api-v2.onrender.com' +
        (u.startsWith('/api') ? u : '/api' + u);

// V0.30: checkout idempotency token (kept stable for retry while this checkout screen remains open).
String createCheckoutRequestKey() {
  final random = math.Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppThemePrefs.load();
  await AppBrand.load(apiBaseUrl, app: 'shop');
  await applyLauncherIcon(AppBrand.launcherIcon);
  configurePush(apiBaseUrl: apiBaseUrl);
  LnmAnalytics.configure(apiBaseUrl);
  await initFirebase();
  runApp(const LunzeraShopApp());
}

class LunzeraShopApp extends StatefulWidget {
  const LunzeraShopApp({super.key});
  @override
  State<LunzeraShopApp> createState() => _LunzeraShopAppState();
}

class _LunzeraShopAppState extends State<LunzeraShopApp>
    with WidgetsBindingObserver {
  LunzeraDesignTheme design = LunzeraDesignTheme.pulse;
  Timer? _designRefreshTimer;
  bool _designRequestInFlight = false;
  // S6: قفل التطبيق عند الفتح وعند العودة إلى المقدمة.
  bool _lockEnabled = false;
  bool _locked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadDesign();
    _initAppLock();
    // Pick up an administrator's published changes while the app is open.
    _designRefreshTimer =
        Timer.periodic(const Duration(minutes: 1), (_) => _loadDesign());
  }

  Future<void> _initAppLock() async {
    final enabled = await AppLock.isEnabled();
    if (mounted) {
      setState(() {
        _lockEnabled = enabled;
        _locked = enabled;
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadDesign();
      // S6: إعادة القفل عند العودة إلى التطبيق.
      if (_lockEnabled && mounted) setState(() => _locked = true);
    }
  }

  Future<void> _loadDesign() async {
    if (_designRequestInFlight) return;
    _designRequestInFlight = true;
    try {
      final loaded = await LunzeraDesignTheme.load(
          apiBaseUrl: apiBaseUrl, scope: 'customer');
      // الاتجاه المعتمد «نبض» داكن؛ لا نستبدله إلا إذا نُشر dark_modern صراحة.
      final resolved =
          loaded.template == 'dark_modern' ? loaded : LunzeraDesignTheme.pulse;
      if (!mounted) return;
      if (resolved.template != design.template ||
          resolved.primary != design.primary ||
          resolved.secondary != design.secondary ||
          resolved.background != design.background ||
          resolved.text != design.text) {
        setState(() => design = resolved);
      }
    } finally {
      _designRequestInFlight = false;
    }
  }

  @override
  void dispose() {
    _designRefreshTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: AppThemePrefs.notifier,
        builder: (_, dark, __) => MaterialApp(
          title: 'LUNZERA SHOP',
          debugShowCheckedModeBanner: false,
          theme: design.toThemeData(),
          darkTheme: AppThemePrefs.darkTheme(design.toThemeData(),
              primary: design.primary, secondary: design.secondary),
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
          home: Stack(
            children: [
              const ShopHomePage(),
              if (_locked)
                Positioned.fill(
                  child: AppLockScreen(
                    onUnlocked: () => setState(() => _locked = false),
                  ),
                ),
            ],
          ),
        ),
      );
}

String formatLyd(double amount) => '${amount.toStringAsFixed(3)} د.ل';

Color _hexColor(String hex) {
  final v = hex.replaceFirst('#', '');
  if (v.length != 6) return Colors.grey;
  return Color(int.parse('FF$v', radix: 16));
}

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
    } catch (_) {
      items.clear();
    }
  }

  static Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        'lunzera_cart_items', jsonEncode(items.values.toList()));
  }

  static Future<bool> add(Product p,
      {int quantity = 1,
      Map<String, dynamic>? variant,
      double? priceOverride}) async {
    final variantId = variant?['id']?.toString();
    final key = variantId ?? p.id;
    final current =
        items.containsKey(key) ? (items[key]!['quantity'] as int) : 0;
    if (current + quantity > 99) return false;
    final variantLabel = [variant?['colorName'], variant?['sizeName']]
        .where((v) => v != null && v.toString().trim().isNotEmpty)
        .join(' / ');
    final displayName =
        variantLabel.isEmpty ? p.name : '${p.name} — $variantLabel';
    final unitPrice =
        priceOverride ?? (variant?['priceLyd'] as num?)?.toDouble() ?? p.price;
    if (items.containsKey(key)) {
      items[key]!['quantity'] = current + quantity;
    } else
      items[key] = {
        'id': p.id,
        'cartKey': key,
        'variantId': variantId,
        'name': displayName,
        'price': unitPrice,
        'image': variant?['imageUrl'] ?? p.image,
        'quantity': quantity
      };
    await save();
    return true;
  }

  static Future<void> clear() async {
    items.clear();
    await save();
  }

  static Future<void> setQuantity(String id, int quantity) async {
    if (quantity <= 0)
      items.remove(id);
    else if (items.containsKey(id))
      items[id]!['quantity'] = quantity.clamp(1, 99);
    await save();
  }

  static double get total => items.values.fold<double>(
      0,
      (sum, item) =>
          sum + (item['price'] as num).toDouble() * (item['quantity'] as int));
  static int get count =>
      items.values.fold<int>(0, (sum, item) => sum + (item['quantity'] as int));
}

class CustomerSession {
  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage();
  static const String _tokenKey = 'lunzera_auth_token';
  static const String _userKey = 'lunzera_auth_user';
  static const String _rememberKey = 'lunzera_remember';
  static bool remember = true;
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
      if ((storedToken == null || storedToken.isEmpty) &&
          legacyToken != null &&
          legacyToken.isNotEmpty) {
        await _secureStorage.write(key: _tokenKey, value: legacyToken);
      }
      if (storedUser == null && legacyUser != null && legacyUser.isNotEmpty) {
        await _secureStorage.write(key: _userKey, value: legacyUser);
      }
      // Remove old plaintext copies after secure writes have succeeded.
      await prefs.remove(_tokenKey);
      await prefs.remove(_userKey);
      remember = await _secureStorage.read(key: _rememberKey) != 'false';
      token = await _secureStorage.read(key: _tokenKey);
      if (!remember) {
        await _secureStorage.delete(key: _tokenKey);
        await _secureStorage.delete(key: _userKey);
        token = null;
      }
      final raw = await _secureStorage.read(key: _userKey);
      if (raw != null) {
        try {
          user = Map<String, dynamic>.from(jsonDecode(raw));
        } catch (_) {
          user = null;
          await _secureStorage.delete(key: _userKey);
        }
      } else {
        user = null;
      }
      if (token == null || token!.isEmpty) user = null;
    } catch (_) {
      // Fail closed: do not use an unprotected token if secure storage is unavailable.
      token = null;
      user = null;
    } finally {
      ready = true;
    }
  }

  static Future<void> save(String newToken, Map<String, dynamic> newUser,
      {bool? keepSignedIn}) async {
    remember = keepSignedIn ?? remember;
    await _secureStorage.write(
        key: _rememberKey, value: remember ? 'true' : 'false');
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
  final List<Map<String, dynamic>> colors;
  final double? compareAtPrice;
  Product(
      {required this.id,
      required this.name,
      required this.description,
      required this.price,
      this.categoryId,
      List<String>? images,
      this.compareAtPrice,
      List<Map<String, dynamic>>? colors})
      : images = images ?? [],
        colors = colors ?? [];
  String? get image => images.isNotEmpty ? images.first : null;
  factory Product.fromJson(Map<String, dynamic> json) {
    final images = (json['images'] as List? ?? []);
    return Product(
      id: json['id']?.toString() ?? '',
      name: (json['nameAr'] ?? json['nameEn'] ?? 'منتج').toString(),
      description: (json['descriptionAr'] ?? '').toString(),
      price: (json['priceLyd'] as num?)?.toDouble() ?? 0,
      categoryId: json['categoryId']?.toString(),
      images: images
          .map((e) => e is Map ? e['url']?.toString() ?? '' : '')
          .where((e) => e.isNotEmpty)
          .toList(),
      compareAtPrice: (json['compareAtPriceLyd'] as num?)?.toDouble(),
      colors: (json['colors'] as List? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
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
  bool loading = false;
  bool offline = false;
  String? error;
  Set<String> favoriteIds = {};
  final GlobalKey _productsKey = GlobalKey();
  int _navIndex = 0;
  String _sort = 'default';
  List<Product> _bestsellers = [];
  List<Product> _catalog = [];
  // S8: مراقبة الاتصال لإعادة المحاولة تلقائياً عند العودة إلى الإنترنت.
  final Connectivity _connectivity = Connectivity();
  final NetworkRecoveryGate _networkRecoveryGate = NetworkRecoveryGate();
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  bool _onboardingChecked = false;

  Future<void> _initConnectivityRecovery() async {
    _connectivitySubscription = _connectivity.onConnectivityChanged.listen(
      (results) {
        final online =
            results.any((result) => result != ConnectivityResult.none);
        final recovered =
            _networkRecoveryGate.update(hasNetwork: online);
        if (recovered) {
          // إعادة المحاولة تلقائياً فور عودة الاتصال.
          loadProducts(search.text, false);
          loadCategories();
          _loadBestsellers();
        }
      },
      onError: (_) => _networkRecoveryGate.markUnavailable(),
    );
    try {
      final current = await _connectivity.checkConnectivity();
      if (!current.any((result) => result != ConnectivityResult.none)) {
        _networkRecoveryGate.markUnavailable();
      }
    } catch (_) {}
  }

  // S15/U7: شاشات التعريف تُعرض مرة واحدة فقط عند أول تشغيل.
  Future<void> _maybeShowOnboarding() async {
    if (_onboardingChecked) return;
    _onboardingChecked = true;
    final show = await OnboardingPage.shouldShow();
    if (!show || !mounted) return;
    await Navigator.of(context).push(PageRouteBuilder(
      opaque: false,
      pageBuilder: (_, __, ___) => const OnboardingPage(),
      transitionsBuilder: (_, animation, __, child) =>
          FadeTransition(opacity: animation, child: child),
    ));
  }
  Future<void> _loadBestsellers() async {
    try {
      final r = await http
          .get(Uri.parse('$apiBaseUrl/products/bestsellers?limit=10'))
          .timeout(const Duration(seconds: 45));
      final d = jsonDecode(r.body) as Map<String, dynamic>;
      if (r.statusCode == 200 && mounted) {
        // S8: حفظ قائمة الأكثر مبيعاً للعرض دون إنترنت.
        await OfflineStore.save('bestsellers', r.body);
        setState(() => _bestsellers = (d['products'] as List? ?? [])
            .whereType<Map>()
            .map((m) => Product.fromJson(Map<String, dynamic>.from(m)))
            .toList());
      }
    } catch (_) {
      final cached = await OfflineStore.load('bestsellers');
      if (cached != null && mounted) {
        try {
          final d = jsonDecode(cached) as Map<String, dynamic>;
          setState(() => _bestsellers = (d['products'] as List? ?? [])
              .whereType<Map>()
              .map((m) => Product.fromJson(Map<String, dynamic>.from(m)))
              .toList());
        } catch (_) {}
      }
    }
  }

  List<Product> _productsFor(String? categoryId) => _catalog
      .where((p) => categoryId == null || p.categoryId == categoryId)
      .take(6)
      .toList();
  List<Product> get _visibleProducts {
    final list = List<Product>.from(products);
    switch (_sort) {
      case 'price_asc':
        list.sort((a, b) => a.price.compareTo(b.price));
        break;
      case 'price_desc':
        list.sort((a, b) => b.price.compareTo(a.price));
        break;
      case 'name':
        list.sort((a, b) => a.name.compareTo(b.name));
        break;
      case 'discount':
        list.sort((a, b) => ((b.compareAtPrice ?? b.price) - b.price)
            .compareTo(((a.compareAtPrice ?? a.price) - a.price)));
        break;
    }
    return list;
  }

  void _openFilters() {
    const options = [
      ['default', 'الترتيب الافتراضي'],
      ['price_asc', 'السعر: الأقل أولاً'],
      ['price_desc', 'السعر: الأعلى أولاً'],
      ['discount', 'الأعلى خصماً'],
      ['name', 'الاسم أبجدياً'],
    ];
    showModalBottomSheet(
        context: context,
        builder: (_) => Directionality(
            textDirection: TextDirection.rtl,
            child: SafeArea(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('ترتيب المنتجات',
                      style: TextStyle(
                          fontSize: 18, fontWeight: FontWeight.bold))),
              ...options.map((o) => RadioListTile<String>(
                    title: Text(o[1]),
                    value: o[0],
                    groupValue: _sort,
                    onChanged: (v) {
                      if (v != null) setState(() => _sort = v);
                      Navigator.pop(context);
                    },
                  )),
            ]))));
  }

  Future<void> loadFavorites() async {
    final prefs = await SharedPreferences.getInstance();
    final local = (prefs.getStringList('lunzera_favorites') ?? []).toSet();
    if (CustomerSession.isLoggedIn) {
      try {
        final r = await http
            .get(Uri.parse('$apiBaseUrl/favorites'), headers: customerHeaders())
            .timeout(const Duration(seconds: 45));
        if (r.statusCode == 200) {
          final d = jsonDecode(r.body) as Map<String, dynamic>;
          for (final f in (d['favorites'] as List? ?? [])) {
            final id = f is Map ? f['productId']?.toString() : null;
            if (id != null) local.add(id);
          }
          await prefs.setStringList('lunzera_favorites', local.toList());
        }
      } catch (_) {}
    }
    if (mounted) setState(() => favoriteIds = local);
  }

  Future<void> toggleFavorite(String id) async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      if (!favoriteIds.add(id)) favoriteIds.remove(id);
    });
    await prefs.setStringList('lunzera_favorites', favoriteIds.toList());
    if (CustomerSession.isLoggedIn) {
      final adding = favoriteIds.contains(id);
      try {
        final uri = Uri.parse('$apiBaseUrl/favorites/$id');
        final r = adding
            ? await http
                .post(uri, headers: customerHeaders())
                .timeout(const Duration(seconds: 45))
            : await http
                .delete(uri, headers: customerHeaders())
                .timeout(const Duration(seconds: 45));
        if (r.statusCode >= 400) throw Exception('فشل مزامنة المفضلة');
      } catch (_) {}
    }
  }

  Future<void> _openFavorites() async {
    final ids = favoriteIds.toList();
    final known = <String, Product>{
      for (final p in [...products, ..._catalog, ..._bestsellers]) p.id: p,
    };
    final loaded = <Product>[
      for (final id in ids)
        if (known[id] != null) known[id]!,
    ];
    for (final id in ids.where((id) => !known.containsKey(id))) {
      try {
        final r = await http
            .get(Uri.parse('$apiBaseUrl/products/$id'))
            .timeout(const Duration(seconds: 45));
        if (r.statusCode == 200) {
          final d = jsonDecode(r.body) as Map<String, dynamic>;
          final p = d['product'];
          if (p is Map)
            loaded.add(Product.fromJson(Map<String, dynamic>.from(p)));
        }
      } catch (_) {}
    }
    if (!mounted) return;
    showModalBottomSheet(
        context: context,
        builder: (_) => Directionality(
            textDirection: TextDirection.rtl,
            child: SafeArea(
                child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(children: [
                      Row(children: [
                        const Icon(Icons.favorite, color: Color(0xFFC21868)),
                        SizedBox(width: 8),
                        Text('منتجاتك المفضلة (${loaded.length})',
                            style: const TextStyle(
                                fontSize: 18, fontWeight: FontWeight.bold))
                      ]),
                      const SizedBox(height: 10),
                      Expanded(
                          child: loaded.isEmpty
                              ? const Center(
                                  child:
                                      Text('لم يتم العثور على منتجات محفوظة.'))
                              : ListView.separated(
                                  itemCount: loaded.length,
                                  separatorBuilder: (_, __) => const Divider(),
                                  itemBuilder: (context, i) {
                                    final p = loaded[i];
                                    return ListTile(
                                      leading: p.image == null
                                          ? const Icon(
                                              Icons.shopping_bag_outlined)
                                          : Image.network(mediaUrlOf(p.image!),
                                              width: 48,
                                              height: 48,
                                              fit: BoxFit.cover,
                                              errorBuilder: (_, __, ___) =>
                                                  const Icon(Icons
                                                      .image_not_supported)),
                                      title: Text(p.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis),
                                      subtitle: _priceLabel(p, bold: false),
                                      trailing: const Icon(Icons.chevron_left),
                                      onTap: () {
                                        Navigator.pop(context);
                                        Navigator.push(
                                            context,
                                            MaterialPageRoute(
                                                builder: (_) =>
                                                    ProductDetailPage(
                                                        product: p,
                                                        isFavorite: true,
                                                        onFavorite: () =>
                                                            toggleFavorite(
                                                                p.id))));
                                      },
                                    );
                                  })),
                    ])))));
  }

  Widget _quickAdd(Product p) => Positioned(
        bottom: 6,
        left: 6,
        child: Material(
          color: Theme.of(context).colorScheme.primary,
          shape: const CircleBorder(),
          elevation: 3,
          child: IconButton(
            iconSize: 18,
            visualDensity: VisualDensity.compact,
            onPressed: () async {
              final ok = await LocalCart.add(p,
                  priceOverride: AppBrand.offerPrice(p.id, p.price));
              if (mounted)
                LnmTopToast.show(context,
                    ok ? 'تمت إضافة المنتج إلى السلة ✓' : 'تعذرت الإضافة');
            },
            icon: const Icon(Icons.add),
            color: Colors.white,
          ),
        ),
      );

  Widget _priceLabel(Product p, {bool bold = true}) {
    final discounted = AppBrand.offerPrice(p.id, p.price);
    final hasOffer = discounted < p.price;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${discounted.toStringAsFixed(3)} د.ل',
          style: TextStyle(
              color: const Color(0xFFC21868),
              fontWeight: bold ? FontWeight.bold : FontWeight.w600,
              fontSize: bold ? null : 11)),
      if (hasOffer)
        Text('${p.price.toStringAsFixed(3)} د.ل',
            style: const TextStyle(
                fontSize: 10,
                color: Colors.grey,
                decoration: TextDecoration.lineThrough)),
    ]);
  }

  @override
  void initState() {
    super.initState();
    CustomerSession.load().then((_) {
      if (mounted) setState(() {});
      registerPushToken();
      loadFavorites();
    });
    LocalCart.load().then((_) {
      if (mounted) setState(() {});
    });
    loadCategories();
    loadProducts();
    _loadBestsellers();
    _initConnectivityRecovery();
    _maybeShowOnboarding();
    // M1: حدث تحليلات فتح الصفحة الرئيسية (إهمال الأخطاء).
    LnmAnalytics.track('view', path: '/home');
  }

  @override
  void dispose() {
    _connectivitySubscription?.cancel();
    search.dispose();
    super.dispose();
  }

  Future<void> loadCategories() async {
    try {
      final r = await http
          .get(Uri.parse('$apiBaseUrl/categories'))
          .timeout(const Duration(seconds: 45));
      if (r.statusCode == 200 && mounted) {
        final d = jsonDecode(r.body) as Map<String, dynamic>;
        // S8: حفظ آخر الأقسام لعرضها بدون إنترنت.
        await OfflineStore.save('categories', r.body);
        setState(() {
          categories =
              (d['categories'] as List? ?? []).cast<Map<String, dynamic>>();
        });
      }
    } catch (_) {
      // Offline: نعرض آخر أقسام محفوظة إن وُجدت.
      final cached = await OfflineStore.load('categories');
      if (cached != null && mounted) {
        try {
          final d = jsonDecode(cached) as Map<String, dynamic>;
          setState(() {
            categories =
                (d['categories'] as List? ?? []).cast<Map<String, dynamic>>();
          });
        } catch (_) {/* تجاهل كاش تالف */}
      }
    }
  }

  Future<void> loadProducts([String query = '', bool retry = true]) async {
    setState(() {
      loading = true;
      error = null;
    });
    final cacheKey = 'prod|' + query.trim() + '|' + (selectedCategory ?? '');
    try {
      final uri = Uri.parse('$apiBaseUrl/products').replace(
        queryParameters: {
          if (query.trim().isNotEmpty) 'q': query.trim(),
          if (selectedCategory != null) 'categoryId': selectedCategory!
        },
      );
      final response = await http.get(uri).timeout(const Duration(seconds: 45));
      if (response.statusCode != 200) throw Exception('offline');
      // S8: حفظ آخر 20 منتجاً فقط لتفادي كبر الكاش.
      try {
        final decoded = jsonDecode(response.body) as Map<String, dynamic>;
        final items = (decoded['products'] as List? ?? []);
        if (items.length > 20) {
          decoded['products'] = items.sublist(0, 20);
          await OfflineStore.save(cacheKey, jsonEncode(decoded));
        } else {
          await OfflineStore.save(cacheKey, response.body);
        }
      } catch (_) {
        await OfflineStore.save(cacheKey, response.body);
      }
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final items = (data['products'] as List? ?? [])
          .map((e) => Product.fromJson(e as Map<String, dynamic>))
          .toList();
      if (mounted)
        setState(() {
          products = items;
          if (selectedCategory == null && query.trim().isEmpty)
            _catalog = items;
          loading = false;
          offline = false;
        });
    } catch (_) {
      // Offline mode: fall back to last cached products.
      final cached = await OfflineStore.load(cacheKey);
      if (cached != null && mounted) {
        try {
          final data = jsonDecode(cached) as Map<String, dynamic>;
          final items = (data['products'] as List? ?? [])
              .map((e) => Product.fromJson(e as Map<String, dynamic>))
              .toList();
          setState(() {
            products = items;
            loading = false;
            offline = true;
            error = null;
          });
          return;
        } catch (_) {}
      }
      if (retry && mounted) {
        Future.delayed(const Duration(seconds: 3), () {
          if (mounted) loadProducts(query, false);
        });
        return;
      }
      if (mounted)
        setState(() {
          loading = false;
          error = 'تعذر الاتصال بالمتجر. تحقق من تشغيل الخادم.';
        });
    }
  }

  Future<void> _openCategories() async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) {
        final scheme = Theme.of(context).colorScheme;
        final tokens = LunzeraTokens.of(context);
        return Directionality(
          textDirection: TextDirection.rtl,
          child: Container(
            height: MediaQuery.of(context).size.height * .72,
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: BorderRadius.vertical(
                  top: Radius.circular(tokens.radius + 10)),
              border: Border(
                  top: BorderSide(
                      color: scheme.primary.withValues(alpha: .22))),
            ),
            child: Column(children: [
              const SizedBox(height: 10),
              Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                      color: scheme.outline.withValues(alpha: .45),
                      borderRadius: BorderRadius.circular(99))),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                child: Row(children: [
                  Icon(Icons.grid_view_rounded, color: scheme.primary),
                  const SizedBox(width: 8),
                  const Expanded(
                      child: Text('كل الأقسام',
                          style: TextStyle(
                              fontSize: 19, fontWeight: FontWeight.w900))),
                  IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded)),
                ]),
              ),
              Expanded(
                child: categories.isEmpty
                    ? const Center(child: Text('لا توجد أقسام متاحة حالياً.'))
                    : GridView.builder(
                        padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 3,
                                crossAxisSpacing: 10,
                                mainAxisSpacing: 10,
                                childAspectRatio: 1.25),
                        itemCount: categories.length,
                        itemBuilder: (context, index) {
                          final c = categories[index];
                          final raw = (c['imageUrl'] ?? '').toString();
                          return InkWell(
                            borderRadius:
                                BorderRadius.circular(tokens.radius),
                            onTap: () {
                              setState(() => selectedCategory =
                                  c['id']?.toString());
                              loadProducts(search.text);
                              Navigator.pop(context);
                            },
                            child: Container(
                              clipBehavior: Clip.antiAlias,
                              decoration: BoxDecoration(
                                  color: scheme.surface,
                                  borderRadius:
                                      BorderRadius.circular(tokens.radius),
                                  border: Border.all(
                                      color: scheme.primary
                                          .withValues(alpha: .16))),
                              child: Column(children: [
                                Expanded(
                                    child: raw.isEmpty
                                        ? Icon(Icons.category_rounded,
                                            color: scheme.primary, size: 34)
                                        : Image.network(mediaUrlOf(raw),
                                            width: double.infinity,
                                            fit: BoxFit.cover,
                                            errorBuilder: (_, __, ___) => Icon(
                                                Icons.category_rounded,
                                                color: scheme.primary,
                                                size: 34))),
                                Padding(
                                    padding: const EdgeInsets.all(6),
                                    child: Text(
                                        (c['nameAr'] ?? 'قسم').toString(),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700))),
                              ]),
                            ),
                          );
                        }),
              ),
            ]),
          ),
        );
      },
    );
  }

  Widget _buildQuickDock() {
    final scheme = Theme.of(context).colorScheme;
    final tokens = LunzeraTokens.of(context);
    final items = <Map<String, dynamic>>[
      {'label': 'المفضلة', 'icon': Icons.favorite_rounded, 'onTap': _openFavorites},
      {'label': 'الأقسام', 'icon': Icons.grid_view_rounded, 'onTap': _openCategories},
      {
        'label': 'السلة',
        'icon': Icons.shopping_bag_rounded,
        'onTap': () => Navigator.push(context,
            MaterialPageRoute(builder: (_) => const CartPage()))
      },
      {
        'label': 'حسابي',
        'icon': Icons.person_rounded,
        'onTap': () => Navigator.push(
            context,
            MaterialPageRoute(
                builder: (_) => CustomerSession.isLoggedIn
                    ? const AccountPage()
                    : const AuthPage()))
      },
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
      child: Row(children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(tokens.radius),
                onTap: items[i]['onTap'] as VoidCallback,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
                  decoration: BoxDecoration(
                    gradient: i == 0
                        ? LinearGradient(colors: [
                            tokens.primary.withValues(alpha: .18),
                            tokens.secondary.withValues(alpha: .08),
                          ])
                        : null,
                    color: i == 0 ? null : scheme.surface,
                    borderRadius: BorderRadius.circular(tokens.radius),
                    border: Border.all(
                        color: scheme.primary
                            .withValues(alpha: i == 0 ? .34 : .14)),
                    boxShadow: [
                      BoxShadow(
                          color: scheme.primary.withValues(alpha: .08),
                          blurRadius: 18,
                          offset: const Offset(0, 8),
                          spreadRadius: -10),
                    ],
                  ),
                  child: Column(children: [
                    Icon(items[i]['icon'] as IconData,
                        size: 22, color: scheme.primary),
                    const SizedBox(height: 6),
                    Text(items[i]['label'] as String,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 10.5, fontWeight: FontWeight.w800)),
                    if (i == 0)
                      Text('${favoriteIds.length}',
                          style: TextStyle(
                              fontSize: 9,
                              color:
                                  scheme.onSurface.withValues(alpha: .6))),
                  ]),
                ),
              ),
            ),
          ),
        ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = LunzeraTokens.of(context);
    final feed = products.take(4).toList();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        extendBody: true,
        body: SafeArea(
          bottom: false,
          child: RefreshIndicator(
            onRefresh: () async {
              await loadProducts('');
              await _loadBestsellers();
              await loadFavorites();
            },
            color: scheme.primary,
            backgroundColor: scheme.surface,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics()),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 118),
                  sliver: SliverList(
                    delegate: SliverChildListDelegate([
                      _pulseHeader(tokens, scheme),
                      const SizedBox(height: 16),
                      _pulseHero(tokens, scheme),
                      const SizedBox(height: 16),
                      _pulseCategoryRail(tokens, scheme),
                      const SizedBox(height: 18),
                      _pulseSection(tokens, scheme),
                      const SizedBox(height: 10),
                      KeyedSubtree(
                        key: _productsKey,
                        child: _pulseFeed(tokens, scheme, feed),
                      ),
                      ..._pulseCategorySections(tokens, scheme),
                      const SizedBox(height: 14),
                      _pulseLoyalty(tokens, scheme),
                      if (offline) _offlineBanner(tokens, scheme),
                    ]),
                  ),
                ),
              ],
            ),
          ),
        ),
        bottomNavigationBar: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // S5: شريط المقارنة يظهر عند اختيار منتجين فأكثر.
            CompareBar(onOpen: () => openProductCompare(context,
                apiBaseUrl: apiBaseUrl)),
            SafeArea(
              top: false,
              minimum: const EdgeInsets.only(bottom: 8),
              child: PulseBottomNav(
                currentIndex: 0,
                onHome: () {},
                onCategories: _openCategories,
                onCart: _openCart,
                onWishlist: _openPulseWishlist,
                onAccount: _openAccount,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // S8: شريط «غير متصل» مع بيانات محفوظة وزر إعادة المحاولة.
  Widget _offlineBanner(LunzeraTokens tokens, ColorScheme scheme) {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: tokens.warning.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.warning.withValues(alpha: .55)),
      ),
      child: Row(children: [
        Icon(Icons.cloud_off_outlined, size: 20, color: tokens.warning),
        const SizedBox(width: 10),
        const Expanded(
          child: Text('غير متصل — عرض بيانات محفوظة',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
        ),
        TextButton(
          onPressed: () {
            loadProducts(search.text, false);
            loadCategories();
            _loadBestsellers();
          },
          child: const Text('إعادة المحاولة', style: TextStyle(fontSize: 12)),
        ),
      ]),
    );
  }

  void _openCart() {
    Navigator.push(context, MaterialPageRoute(builder: (_) => const CartPage()))
        .then((_) {
      if (mounted) setState(() {});
    });
  }

  void _openAccount() {
    Navigator.push(
      context,
      MaterialPageRoute(
          builder: (_) =>
              CustomerSession.isLoggedIn ? const AccountPage() : const AuthPage()),
    ).then((_) {
      if (mounted) setState(() {});
    });
  }

  void _scrollToProducts() {
    final ctx = _productsKey.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(ctx,
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutCubic,
          alignment: .08);
    }
  }

  Future<void> _pickCategory(String? id, String label) async {
    setState(() => selectedCategory = id);
    await loadProducts(id == null ? label : '');
    _scrollToProducts();
  }

  void _openProduct(Product p) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ProductDetailPage(
          product: p,
          isFavorite: favoriteIds.contains(p.id),
          onFavorite: () => toggleFavorite(p.id),
        ),
      ),
    ).then((_) {
      if (mounted) setState(() {});
    });
  }

  Widget _pulseHeader(LunzeraTokens tokens, ColorScheme scheme) {
    final name = (CustomerSession.user?['fullName'] ?? '').toString().trim();
    final first = name.isEmpty ? '' : name.split(RegExp(r'\\s+')).first;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(first.isEmpty ? 'مساء الخير' : 'مساء الخير، $first',
                  style: TextStyle(
                      color: tokens.muted,
                      fontSize: 11,
                      fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              InkWell(
                onTap: _openAccount,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.place_rounded, size: 14, color: scheme.primary),
                    const SizedBox(width: 4),
                    Text('ليبيا · توصيل سريع',
                        style: TextStyle(
                            color: scheme.onSurface,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800)),
                    Icon(Icons.keyboard_arrow_down_rounded,
                        size: 16, color: tokens.muted),
                  ]),
                ),
              ),
            ],
          ),
        ),
        _pulseIconButton(
          icon: Icons.search_rounded,
          color: scheme.onSurface,
          onTap: _openSearchProducts,
        ),
        const SizedBox(width: 6),
        _pulseIconButton(
          icon: favoriteIds.isEmpty
              ? Icons.favorite_border_rounded
              : Icons.favorite_rounded,
          badge: favoriteIds.length,
          color: favoriteIds.isEmpty ? scheme.onSurface : scheme.primary,
          onTap: _openPulseWishlist,
        ),
        const SizedBox(width: 6),
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: .05),
            shape: BoxShape.circle,
            border: Border.all(color: Theme.of(context).colorScheme.outline),
          ),
          child: LnmNotificationsButton(
            apiBaseUrl: apiBaseUrl,
            tokenProvider: () => CustomerSession.token,
            color: scheme.onSurface,
          ),
        ),
      ],
    );
  }

  Widget _pulseIconButton({
    required IconData icon,
    required VoidCallback onTap,
    required Color color,
    int badge = 0,
  }) {
    final tokens = LunzeraTokens.of(context);
    return Material(
      color: Colors.white.withValues(alpha: .05),
      shape: CircleBorder(side: BorderSide(color: Theme.of(context).colorScheme.outline)),
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: SizedBox(
          width: 42,
          height: 42,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Icon(icon, size: 20, color: color),
              if (badge > 0)
                Positioned(
                  top: 6,
                  right: 5,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                    decoration: BoxDecoration(
                        color: tokens.primary,
                        borderRadius: BorderRadius.circular(8)),
                    child: Text('$badge',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 8,
                            fontWeight: FontWeight.w900)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _pulseHero(LunzeraTokens tokens, ColorScheme scheme) {
    return Container(
      clipBehavior: Clip.antiAlias,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(
          colors: [Color(0xFF4A2B77), Color(0xFF2A1B40)],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
        border: Border.all(color: tokens.primary.withValues(alpha: .30)),
        boxShadow: [
          BoxShadow(
              color: tokens.primary.withValues(alpha: .20),
              blurRadius: 28,
              offset: const Offset(0, 14),
              spreadRadius: -14),
        ],
      ),
      child: Stack(
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: .12),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                            color: Colors.white.withValues(alpha: .14)),
                      ),
                      child: const Text('عروض الأسبوع',
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800)),
                    ),
                    const SizedBox(height: 7),
                    const Text('إطلالة واحدة تكفي\nلتكوني حديث المساء',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            height: 1.3,
                            fontWeight: FontWeight.w900)),
                    const SizedBox(height: 9),
                    FilledButton(
                      onPressed: _scrollToProducts,
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: const Color(0xFF2A1B40),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 7),
                        minimumSize: const Size(0, 32),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20)),
                        textStyle: const TextStyle(
                            fontSize: 10.5, fontWeight: FontWeight.w900),
                      ),
                      child: const Text('تسوّقي الآن'),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                width: 72,
                height: 88,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  gradient: tokens.gradient,
                  boxShadow: [
                    BoxShadow(
                        color: Colors.black.withValues(alpha: .28),
                        blurRadius: 18,
                        offset: const Offset(0, 10)),
                  ],
                ),
                child: const Icon(Icons.shopping_bag_rounded,
                    size: 36, color: Colors.white),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _pulseCategoryRow(LunzeraTokens tokens, ColorScheme scheme) {
    final cats = categories.take(4).toList();
    const fallback = [
      ['فساتين', Icons.checkroom_rounded],
      ['حقائب', Icons.shopping_bag_outlined],
      ['عطور', Icons.spa_outlined],
      ['عروض', Icons.local_offer_outlined],
    ];
    final icons = [
      Icons.checkroom_rounded,
      Icons.shopping_bag_outlined,
      Icons.spa_outlined,
      Icons.local_offer_outlined,
    ];
    final count = cats.isEmpty ? 4 : cats.length;
    return Row(
      children: List.generate(count, (i) {
        final label = cats.isEmpty
            ? fallback[i][0] as String
            : (cats[i]['nameAr'] ?? cats[i]['name'] ?? 'قسم').toString();
        return Expanded(
          child: Padding(
            padding: EdgeInsets.only(left: i == count - 1 ? 0 : 8),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () {
                if (cats.isEmpty) {
                  _pickCategory(null, label);
                } else {
                  _pickCategory(cats[i]['id']?.toString(), label);
                }
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Column(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: .05),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Theme.of(context).colorScheme.outline),
                      ),
                      child: Icon(icons[i % icons.length],
                          size: 20,
                          color: i == 0 ? scheme.primary : scheme.onSurface),
                    ),
                    const SizedBox(height: 4),
                    Text(label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: scheme.onSurface,
                            fontSize: 10,
                            fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
            ),
          ),
        );
      }),
    );
  }

  Widget _pulseCategoryRail(LunzeraTokens tokens, ColorScheme scheme) {
    final cats = categories.take(6).toList();
    const fallback = ['فساتين', 'حقائب', 'عطور', 'عروض'];
    final count = (cats.isEmpty ? fallback.length : cats.length) + 1;
    final icons = [
      Icons.checkroom_rounded,
      Icons.shopping_bag_outlined,
      Icons.spa_outlined,
      Icons.local_offer_outlined,
      Icons.watch_outlined,
      Icons.diamond_outlined,
    ];
    return SizedBox(
      height: 78,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        itemCount: count,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final isAll = i == 0;
          final label = isAll
              ? 'الكل'
              : cats.isEmpty
                  ? fallback[i - 1]
                  : (cats[i - 1]['nameAr'] ?? cats[i - 1]['name'] ?? 'قسم')
                      .toString();
          return SizedBox(
            width: 64,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () {
                if (isAll) {
                  _openAllProducts();
                } else if (cats.isEmpty) {
                  _pickCategory(null, label);
                } else {
                  _pickCategory(cats[i - 1]['id']?.toString(), label);
                }
              },
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: isAll
                          ? scheme.primary.withValues(alpha: .16)
                          : Colors.white.withValues(alpha: .05),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                          color: isAll
                              ? scheme.primary.withValues(alpha: .35)
                              : scheme.outline),
                    ),
                    child: Icon(
                        isAll
                            ? Icons.apps_rounded
                            : icons[(i - 1) % icons.length],
                        size: 20,
                        color: isAll ? scheme.primary : scheme.onSurface),
                  ),
                  const SizedBox(height: 5),
                  Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: isAll ? scheme.primary : scheme.onSurface,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  List<Widget> _pulseCategorySections(
      LunzeraTokens tokens, ColorScheme scheme) {
    if (_catalog.isEmpty || categories.isEmpty) return const [];
    final widgets = <Widget>[];
    for (final c in categories.take(3)) {
      final id = c['id']?.toString();
      if (id == null) continue;
      final items = _catalog
          .where((p) => p.categoryId == id)
          .take(8)
          .toList();
      if (items.isEmpty) continue;
      final label =
          (c['nameAr'] ?? c['name'] ?? 'قسم').toString();
      widgets.add(const SizedBox(height: 20));
      widgets.add(Row(children: [
        Expanded(
            child: Text(label,
                style: TextStyle(
                    color: scheme.onSurface,
                    fontSize: 15,
                    fontWeight: FontWeight.w900))),
        TextButton(
            onPressed: () => _openCategoryProducts(label, id),
            style: TextButton.styleFrom(
                foregroundColor: tokens.muted,
                visualDensity: VisualDensity.compact),
            child: const Text('عرض المزيد ←',
                style: TextStyle(fontSize: 10.5))),
      ]));
      widgets.add(const SizedBox(height: 6));
      widgets.add(SizedBox(
        height: 188,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          itemCount: items.take(4).length,
          separatorBuilder: (_, __) => const SizedBox(width: 9),
          itemBuilder: (_, i) {
            final p = items[i];
            return SizedBox(
              width: 146,
              child: PulseProductCard(
                product: p,
                favorite: favoriteIds.contains(p.id),
                onFavorite: () => toggleFavorite(p.id),
                onAdd: () => _quickAddPulse(p),
                onOpen: () => _openProduct(p),
              ),
            );
          },
        ),
      ));
    }
    return widgets;
  }

  Future<void> _openProductsPage({
    required String title,
    String? categoryId,
    bool searchable = false,
  }) async {
    final initial = categoryId == null
        ? _catalog
        : _catalog.where((p) => p.categoryId == categoryId).toList();
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PulseProductsPage(
          title: title,
          categoryId: categoryId,
          searchable: searchable,
          initial: initial,
          isFavorite: (id) => favoriteIds.contains(id),
          onToggle: (id) => toggleFavorite(id),
          onAdd: _quickAddPulse,
          onOpen: _openProduct,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  void _openAllProducts() =>
      _openProductsPage(title: 'كل المنتجات');

  void _openCategoryProducts(String label, String id) =>
      _openProductsPage(title: label, categoryId: id);

  // S10: شاشة بحث مخصصة باقتراحات وفلاتر (تحل محل البحث داخل صفحة المنتجات).
  void _openSearchProducts() {
    lnmPush(
      context,
      SearchProductsPage(
        apiBaseUrl: apiBaseUrl,
        isFavorite: (id) => favoriteIds.contains(id),
        onToggle: toggleFavorite,
        onAdd: _quickAddPulse,
        onOpen: _openProduct,
      ),
    );
  }

  Widget _pulseSection(LunzeraTokens tokens, ColorScheme scheme) {
    return Row(
      children: [
        Expanded(
          child: Text('اختياراتك',
              style: TextStyle(
                  color: scheme.onSurface,
                  fontSize: 16,
                  fontWeight: FontWeight.w900)),
        ),
        TextButton(
          onPressed: _openCategories,
          style: TextButton.styleFrom(
              foregroundColor: tokens.muted, visualDensity: VisualDensity.compact),
          child: const Text('الكل ←', style: TextStyle(fontSize: 11)),
        ),
      ],
    );
  }

  Widget _pulseFeed(
      LunzeraTokens tokens, ColorScheme scheme, List<Product> list) {
    if (loading && list.isEmpty) {
      return const SizedBox(
        height: 200,
        child: Center(child: CircularProgressIndicator(strokeWidth: 2.4)),
      );
    }
    if (list.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .04),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Theme.of(context).colorScheme.outline),
        ),
        child: Column(
          children: [
            Icon(Icons.shopping_bag_outlined, color: tokens.muted, size: 30),
            const SizedBox(height: 8),
            Text(error ?? 'لا توجد منتجات متاحة الآن.',
                textAlign: TextAlign.center,
                style: TextStyle(color: tokens.muted, fontSize: 12)),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => loadProducts(''),
              child: const Text('إعادة المحاولة'),
            ),
          ],
        ),
      );
    }
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: list.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 1.25,
      ),
      itemBuilder: (_, i) {
        final p = list[i];
        return PulseProductCard(
          product: p,
          favorite: favoriteIds.contains(p.id),
          onFavorite: () => toggleFavorite(p.id),
          onAdd: () => _quickAddPulse(p),
          onOpen: () => _openProduct(p),
          compareSelected: ProductCompareSelection.contains(p.id),
          onCompareToggle: () => _toggleCompare(p),
        );
      },
    );
  }

  // S5: إضافة/إزالة منتج من المقارنة (حتى 4) مع تنبيه عند الامتلاء.
  void _toggleCompare(Product p) {
    final ok = ProductCompareSelection.toggle(p);
    if (!ok) {
      LnmTopToast.show(context, 'يمكن مقارنة 4 منتجات كحد أقصى',
          icon: Icons.compare_arrows);
    }
    setState(() {});
  }

  Future<void> _quickAddPulse(Product p) async {
    final ok = await LocalCart.add(p,
        priceOverride: AppBrand.offerPrice(p.id, p.price));
    if (mounted) {
      LnmTopToast.show(context,
          ok ? 'تمت إضافة المنتج إلى السلة ✓' : 'تعذرت الإضافة');
      setState(() {});
    }
  }

  Widget _pulseLoyalty(LunzeraTokens tokens, ColorScheme scheme) {
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () async {
        if (!CustomerSession.isLoggedIn) {
          await Navigator.push(context,
              MaterialPageRoute(builder: (_) => const AuthPage()));
          if (!mounted) return;
        }
        if (CustomerSession.isLoggedIn && mounted) {
          Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => LoyaltyPage(
                      apiBaseUrl: apiBaseUrl,
                      token: CustomerSession.token ?? '')));
        }
      },
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .04),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Theme.of(context).colorScheme.outline),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                    color: tokens.primary.withValues(alpha: .55), width: 2),
                color: tokens.primary.withValues(alpha: .12),
              ),
              child: Icon(Icons.workspace_premium_rounded,
                  size: 22, color: tokens.primary),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('نقاط الولاء',
                      style: TextStyle(
                          color: scheme.onSurface,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w900)),
                  const SizedBox(height: 2),
                  Text('اكسبي نقاطاً مع كل طلب واستبدليها بقسائم',
                      style: TextStyle(color: tokens.muted, fontSize: 10)),
                ],
              ),
            ),
            Icon(Icons.chevron_left_rounded, color: tokens.muted, size: 20),
          ],
        ),
      ),
    );
  }

  Future<void> _openPulseWishlist() async {
    final known = <String, Product>{
      for (final p in [...products, ..._catalog, ..._bestsellers]) p.id: p,
    };
    final loaded = <Product>[
      for (final id in favoriteIds)
        if (known[id] != null) known[id]!,
    ];
    for (final id in favoriteIds.where((id) => !known.containsKey(id))) {
      try {
        final r = await http
            .get(Uri.parse('$apiBaseUrl/products/$id'))
            .timeout(const Duration(seconds: 20));
        if (r.statusCode == 200) {
          final d = jsonDecode(r.body) as Map<String, dynamic>;
          final p = d['product'];
          if (p is Map)
            loaded.add(Product.fromJson(Map<String, dynamic>.from(p)));
        }
      } catch (_) {}
    }
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PulseWishlistPage(
          products: loaded,
          onToggle: (id) async {
            await toggleFavorite(id);
          },
          onAddAll: (items) async {
            for (final p in items) {
              await LocalCart.add(p,
                  priceOverride: AppBrand.offerPrice(p.id, p.price));
            }
            if (mounted) setState(() {});
          },
          onOpen: _openProduct,
          onHome: () => Navigator.pop(context),
          onCategories: () {
            Navigator.pop(context);
            _openCategories();
          },
          onCart: _openCart,
          onAccount: _openAccount,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  // ignore: unused_element
  Widget _legacyBuild(BuildContext context) {
    final screenW = MediaQuery.of(context).size.width;
    final cardW = (screenW / 3).clamp(96.0, 132.0);
    final gridColumns = screenW >= 720 ? 3 : 2;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const BrandTitle(apiBaseUrl: apiBaseUrl),
          actions: [
            IconButton(
              tooltip: 'المفضلة',
              onPressed: _openFavorites,
              icon: Badge(
                isLabelVisible: favoriteIds.isNotEmpty,
                label: Text('${favoriteIds.length}'),
                child: Icon(favoriteIds.isEmpty
                    ? Icons.favorite_border
                    : Icons.favorite_rounded),
              ),
            ),
            LnmNotificationsButton(
                apiBaseUrl: apiBaseUrl,
                tokenProvider: () => CustomerSession.token),
          ],
        ),
        body: RefreshIndicator(
          onRefresh: () => loadProducts(search.text),
          child: CustomScrollView(slivers: [
            if (offline)
              SliverToBoxAdapter(
                child: const Padding(
                  padding: EdgeInsets.all(10),
                  child: Card(
                    color: Color(0xFFFFF4E0),
                    child: Padding(
                      padding: EdgeInsets.all(12),
                      child: Row(children: [
                        Icon(Icons.cloud_off, color: Colors.orange),
                        SizedBox(width: 8),
                        Expanded(
                            child: Text(
                                'وضع عدم الاتصال: يتم عرض آخر منتجات محفوظة.',
                                style: TextStyle(color: Colors.black87))),
                      ]),
                    ),
                  ),
                ),
              ),
            SliverToBoxAdapter(
              child: LnmFadeIn(
                child: LnmShopHero(
                  title: 'اكتشفي أناقتك\nمع LUNZERA',
                  subtitle: 'اختيارات مميزة وتجربة تسوّق أسهل وأكثر متعة',
                  onAction: () {
                    setState(() => selectedCategory = null);
                    loadProducts('');
                  },
                ),
              ),
            ),
            SliverToBoxAdapter(child: _buildQuickDock()),
            if (AppBrand.offersPlacement == 'after_banner')
              SliverToBoxAdapter(
                  child: LnmOffersSection(apiBaseUrl: apiBaseUrl)),
            if (AppBrand.offersPlacement == 'before_categories')
              SliverToBoxAdapter(
                  child: LnmOffersSection(apiBaseUrl: apiBaseUrl)),
SliverToBoxAdapter(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  LnmSectionHeader(
                    title: 'الأكثر مبيعاً',
                    onSeeAll: () {
                      setState(() => selectedCategory = null);
                      loadProducts('');
                    },
                  ),
                  SizedBox(
                      height: 118,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        itemCount: _bestsellers.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 10),
                        itemBuilder: (context, index) {
                          final p = _bestsellers[index];
                          return GestureDetector(
                            onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                    builder: (_) => ProductDetailPage(
                                        product: p,
                                        isFavorite: favoriteIds.contains(p.id),
                                        onFavorite: () =>
                                            toggleFavorite(p.id)))),
                            child: Container(
                              width: cardW,
                              decoration: BoxDecoration(
                                color: Theme.of(context).colorScheme.surface,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .primary
                                        .withValues(alpha: .16)),
                                boxShadow: [
                                  BoxShadow(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .primary
                                          .withValues(alpha: .08),
                                      blurRadius: 20,
                                      offset: const Offset(0, 10),
                                      spreadRadius: -12),
                                ],
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                        child: p.image == null
                                            ? const ColoredBox(
                                                color: Color(0xFFFFF0F6),
                                                child: Center(
                                                    child: Icon(
                                                        Icons
                                                            .shopping_bag_outlined,
                                                        size: 30,
                                                        color:
                                                            Color(0xFFC21868))))
                                            : Image.network(
                                                mediaUrlOf(p.image!),
                                                fit: BoxFit.cover,
                                                width: double.infinity,
                                                errorBuilder: (_, __, ___) =>
                                                    const ColoredBox(
                                                        color: Color(
                                                            0xFFFFF0F6)))),
                                    Padding(
                                        padding: const EdgeInsets.all(8),
                                        child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(p.name,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.bold)),
                                              Text(
                                                  '${p.price.toStringAsFixed(0)} د.ل',
                                                  style: const TextStyle(
                                                      fontSize: 11,
                                                      color: Color(0xFFC21868),
                                                      fontWeight:
                                                          FontWeight.bold)),
                                            ])),
                                  ]),
                            ),
                          );
                        },
                      )),
                ])),
            SliverToBoxAdapter(
              child: LnmSectionHeader(
                title: 'تسوّقي حسب القسم',
                onSeeAll: () {
                  setState(() => selectedCategory = null);
                  loadProducts(search.text);
                },
              ),
            ),
            SliverToBoxAdapter(
                child: LnmCategoryCarousel(
              categories: categories,
              imageUrl: mediaUrlOf,
              onOpen: (id) {
                setState(() => selectedCategory = id);
                loadProducts(search.text);
              },
              viewportFraction: screenW >= 720 ? 0.28 : 0.42,
            )),
            if (AppBrand.offersPlacement == 'after_categories')
              SliverToBoxAdapter(
                  child: LnmOffersSection(apiBaseUrl: apiBaseUrl)),
                        if (selectedCategory == null && search.text.trim().isEmpty)
              if (AppBrand.offersPlacement == 'after_bestsellers')
                SliverToBoxAdapter(
                    child: LnmOffersSection(apiBaseUrl: apiBaseUrl)),
            for (final cat in categories)
              SliverToBoxAdapter(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 2),
                        child: Row(children: [
                          if ((cat['imageUrl'] ?? '').toString().isNotEmpty)
                            ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: Image.network(
                                    mediaUrlOf(cat['imageUrl'].toString()),
                                    width: 24,
                                    height: 24,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) =>
                                        const Icon(Icons.category, size: 20))),
                          const SizedBox(width: 8),
                          Expanded(
                              child: Text((cat['nameAr'] ?? 'قسم').toString(),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15),
                                  overflow: TextOverflow.ellipsis)),
                          TextButton(
                            onPressed: () {
                              setState(() =>
                                  selectedCategory = cat['id']?.toString());
                              loadProducts(search.text);
                            },
                            child: const Text('عرض المزيد'),
                          ),
                        ]),
                      ),
                      Builder(builder: (context) {
                        final items = _productsFor(cat['id']?.toString());
                        if (items.isEmpty)
                          return const Padding(
                              padding: EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 8),
                              child: Text('لا توجد منتجات في هذا القسم حالياً.',
                                  style: TextStyle(
                                      fontSize: 12, color: Colors.black54)));
                        return SizedBox(
                          height: 132,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            itemCount: items.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(width: 10),
                            itemBuilder: (context, i) {
                              final p = items[i];
                              return GestureDetector(
                                onTap: () async {
                                  await Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                          builder: (_) => ProductDetailPage(
                                              product: p,
                                              isFavorite:
                                                  favoriteIds.contains(p.id),
                                              onFavorite: () =>
                                                  toggleFavorite(p.id))));
                                  if (mounted) setState(() {});
                                },
                                child: Container(
                                  width: cardW,
                                  decoration: BoxDecoration(
                                    color:
                                        Theme.of(context).colorScheme.surface,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary
                                            .withValues(alpha: .16)),
                                    boxShadow: [
                                      BoxShadow(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .primary
                                              .withValues(alpha: .08),
                                          blurRadius: 20,
                                          offset: const Offset(0, 10),
                                          spreadRadius: -12),
                                    ],
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Expanded(
                                            child: Stack(children: [
                                          Positioned.fill(
                                              child: p.image == null
                                                  ? const ColoredBox(
                                                      color: Color(0xFFFFF0F6),
                                                      child: Center(
                                                          child: Icon(
                                                              Icons
                                                                  .shopping_bag_outlined,
                                                              size: 28,
                                                              color: Color(
                                                                  0xFFC21868))))
                                                  : Image.network(
                                                      mediaUrlOf(p.image!),
                                                      width: double.infinity,
                                                      fit: BoxFit.cover,
                                                      errorBuilder: (_, __,
                                                              ___) =>
                                                          const ColoredBox(
                                                              color: Color(
                                                                  0xFFFFF0F6)))),
                                          _quickAdd(p),
                                        ])),
                                        Padding(
                                            padding: const EdgeInsets.all(7),
                                            child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(p.name,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: const TextStyle(
                                                          fontSize: 11,
                                                          fontWeight:
                                                              FontWeight.bold)),
                                                  _priceLabel(p, bold: false),
                                                ])),
                                      ]),
                                ),
                              );
                            },
                          ),
                        );
                      }),
                    ]),
              ),
            if (selectedCategory != null)
              SliverToBoxAdapter(
                  child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                child: Row(children: [
                  IconButton(
                      onPressed: () {
                        setState(() => selectedCategory = null);
                        loadProducts(search.text);
                      },
                      icon: const Icon(Icons.arrow_forward),
                      color: const Color(0xFFC21868)),
                  Expanded(
                      child: Text(
                          categories
                                  .where((c) =>
                                      c['id']?.toString() == selectedCategory)
                                  .map((c) => (c['nameAr'] ?? 'قسم').toString())
                                  .toList()
                                  .isEmpty
                              ? 'منتجات القسم'
                              : categories
                                  .where((c) =>
                                      c['id']?.toString() == selectedCategory)
                                  .first['nameAr']
                                  .toString(),
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 17))),
                ]),
              )),
            if (AppBrand.offersPlacement == 'bottom')
              SliverToBoxAdapter(
                  child: LnmOffersSection(apiBaseUrl: apiBaseUrl)),
            if (selectedCategory != null || search.text.trim().isNotEmpty)
              SliverToBoxAdapter(
                  child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 2),
                      child: Row(children: [
                        const Icon(Icons.tune,
                            size: 16, color: Color(0xFFC21868)),
                        const SizedBox(width: 6),
                        Text(
                            _sort == 'default'
                                ? 'كل المنتجات'
                                : {
                                      'price_asc': 'الأقل سعراً',
                                      'price_desc': 'الأعلى سعراً',
                                      'discount': 'الأعلى خصماً',
                                      'name': 'حسب الاسم'
                                    }[_sort] ??
                                    'كل المنتجات',
                            style: const TextStyle(
                                fontSize: 12, color: Colors.black54)),
                        const Spacer(),
                        TextButton.icon(
                            onPressed: _openFilters,
                            icon: const Icon(Icons.filter_list, size: 16),
                            label: const Text('ترتيب/تصفية')),
                      ]))),
            if (loading)
              const SliverFillRemaining(
                  child: Center(
                      child:
                          CircularProgressIndicator(color: Color(0xFFC21868)))),
            if (!loading && error != null)
              SliverFillRemaining(
                  child: Center(
                      child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.cloud_off, size: 48, color: Colors.black38),
                  const SizedBox(height: 12),
                  Text(error!, textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  FilledButton(
                      onPressed: () => loadProducts(search.text),
                      child: const Text('إعادة المحاولة')),
                ]),
              ))),
            if (!loading && error == null && products.isEmpty)
              SliverFillRemaining(
                  child: LnmEmptyState(
                      message: 'لا توجد منتجات حالياً',
                      icon: Icons.shopping_bag_outlined,
                      actionLabel: 'تحديث',
                      onAction: () => loadProducts(search.text))),
            if (!loading &&
                error == null &&
                products.isNotEmpty &&
                (selectedCategory != null || search.text.trim().isNotEmpty))
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
                sliver: SliverGrid.builder(
                  itemCount: _visibleProducts.length,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: gridColumns,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: .69,
                  ),
                  itemBuilder: (context, index) {
                    final p = _visibleProducts[index];
                    return LnmStaggerFadeIn(
                        index: index,
                        child: InkWell(
                            onTap: () async {
                              await Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                      builder: (_) => ProductDetailPage(
                                          product: p,
                                          isFavorite:
                                              favoriteIds.contains(p.id),
                                          onFavorite: () =>
                                              toggleFavorite(p.id))));
                              if (mounted) setState(() {});
                            },
                            child: Container(
                              decoration: BoxDecoration(
                                color: Theme.of(context).colorScheme.surface,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .primary
                                        .withValues(alpha: .18)),
                                boxShadow: [
                                  BoxShadow(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .primary
                                          .withValues(alpha: .10),
                                      blurRadius: 24,
                                      offset: const Offset(0, 12),
                                      spreadRadius: -14),
                                ],
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Expanded(
                                        child: Stack(children: [
                                      Positioned.fill(
                                          child: p.image == null
                                              ? const ColoredBox(
                                                  color: Color(0xFFFFF0F6),
                                                  child: Icon(
                                                      Icons
                                                          .shopping_bag_outlined,
                                                      size: 48,
                                                      color: Color(0xFFC21868)))
                                              : Image.network(p.image!,
                                                  fit: BoxFit.cover,
                                                  errorBuilder: (_, __, ___) =>
                                                      const ColoredBox(
                                                          color:
                                                              Color(0xFFFFF0F6),
                                                          child: Icon(Icons
                                                              .image_not_supported)))),
                                      Positioned(
                                          top: 6,
                                          right: 6,
                                          child: Material(
                                              color:
                                                  Colors.white.withOpacity(.92),
                                              shape: const CircleBorder(),
                                              child: IconButton(
                                                  iconSize: 19,
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  onPressed: () =>
                                                      toggleFavorite(p.id),
                                                  icon: Icon(
                                                      favoriteIds.contains(p.id)
                                                          ? Icons.favorite
                                                          : Icons
                                                              .favorite_border,
                                                      color: const Color(
                                                          0xFFC21868))))),
                                      _quickAdd(p),
                                    ])),
                                    Padding(
                                        padding: const EdgeInsets.all(10),
                                        child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(p.name,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                      fontWeight:
                                                          FontWeight.w600)),
                                              const SizedBox(height: 5),
                                              Row(children: [
                                                Expanded(child: _priceLabel(p))
                                              ]),
                                              if (p.colors.isNotEmpty)
                                                Padding(
                                                    padding:
                                                        const EdgeInsets.only(
                                                            top: 6),
                                                    child: Row(
                                                        children: p.colors
                                                            .take(6)
                                                            .map((c) {
                                                      final img =
                                                          (c['imageUrl'] ?? '')
                                                              .toString();
                                                      return Container(
                                                          margin: const EdgeInsets.only(
                                                              left: 4),
                                                          width: 16,
                                                          height: 16,
                                                          decoration: BoxDecoration(
                                                              shape: BoxShape
                                                                  .circle,
                                                              color: _hexColor(
                                                                  c['hex']?.toString() ??
                                                                      '#CCCCCC'),
                                                              image: img.isNotEmpty
                                                                  ? DecorationImage(
                                                                      image: NetworkImage(
                                                                          mediaUrlOf(
                                                                              img)),
                                                                      fit: BoxFit
                                                                          .cover)
                                                                  : null,
                                                              border: Border.all(
                                                                  color: Colors
                                                                      .black26)));
                                                    }).toList())),
                                              const SizedBox(height: 6),
                                              SizedBox(
                                                  width: double.infinity,
                                                  child: OutlinedButton.icon(
                                                      onPressed: () async {
                                                        final ok =
                                                            await LocalCart.add(
                                                                p);
                                                        if (mounted)
                                                          LnmTopToast.show(
                                                              context,
                                                              ok
                                                                  ? 'تمت إضافة المنتج إلى السلة ✓'
                                                                  : 'تعذرت الإضافة');
                                                      },
                                                      icon: const Icon(
                                                          Icons
                                                              .add_shopping_cart,
                                                          size: 16),
                                                      label: const Text(
                                                          'أضف للسلة'))),
                                            ])),
                                  ]),
                            )));
                  },
                ),
              ),
          ]),
        ),
        floatingActionButton: const LnmSocialFab(),
        bottomNavigationBar: SafeArea(
          top: false,
          child: Container(
            margin: const EdgeInsets.fromLTRB(10, 0, 10, 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(26),
              border: Border.all(
                  color: Theme.of(context)
                      .colorScheme
                      .primary
                      .withValues(alpha: .18)),
              boxShadow: [
                BoxShadow(
                    color: Theme.of(context)
                        .colorScheme
                        .primary
                        .withValues(alpha: .10),
                    blurRadius: 24,
                    offset: const Offset(0, 10),
                    spreadRadius: -16),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: NavigationBar(
              selectedIndex: _navIndex,
          onDestinationSelected: (i) async {
            setState(() => _navIndex = i);
            if (i == 1) {
              await _openCategories();
            } else if (i == 2) {
              await Navigator.push(
                  context, MaterialPageRoute(builder: (_) => const CartPage()));
            } else if (i == 3) {
              await Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => CustomerSession.isLoggedIn
                          ? const AccountPage()
                          : const AuthPage()));
              if (mounted) setState(() {});
            }
            // The root screen is always home, so highlight it again after returning.
            if (mounted) setState(() => _navIndex = 0);
          },
          destinations: const [
            NavigationDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home_rounded),
                label: 'الرئيسية'),
            NavigationDestination(
                icon: Icon(Icons.grid_view_outlined),
                selectedIcon: Icon(Icons.grid_view_rounded),
                label: 'التصنيفات'),
            NavigationDestination(
                icon: Icon(Icons.shopping_bag_outlined),
                selectedIcon: Icon(Icons.shopping_bag),
                label: 'السلة'),
            NavigationDestination(
                icon: Icon(Icons.person_outline),
                selectedIcon: Icon(Icons.person),
                label: 'حسابي'),
          ],
            ),
          ),
        ),
      ),
    );
  }
}

class AuthPage extends StatefulWidget {
  const AuthPage({super.key});
  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final name = TextEditingController();
  final identifier = TextEditingController();
  final password = TextEditingController();
  final referral = TextEditingController();
  bool registering = false, busy = false, remember = true;
  String? error;
  final LocalAuthentication _bio = LocalAuthentication();
  bool _bioReady = false;
  @override
  void initState() {
    super.initState();
    FlutterSecureStorage().read(key: 'lunzera_bio_enabled').then((v) {
      if (mounted) setState(() => _bioReady = v == 'true');
    });
  }

  Future<void> _setupBiometric() async {
    if (identifier.text.trim().isEmpty || password.text.isEmpty) {
      setState(
          () => error = 'أدخل البريد/الهاتف وكلمة المرور أولاً لتفعيل البصمة.');
      return;
    }
    try {
      final ok = await _bio.authenticate(
          localizedReason: 'تأكيد تفعيل الدخول بالبصمة', biometricOnly: true);
      if (!ok) {
        setState(() => error = 'لم يتم التعرف على البصمة.');
        return;
      }
      final s = FlutterSecureStorage();
      await s.write(key: 'lunzera_bio_id', value: identifier.text.trim());
      await s.write(key: 'lunzera_bio_pw', value: password.text);
      await s.write(key: 'lunzera_bio_enabled', value: 'true');
      setState(() {
        _bioReady = true;
        error = null;
      });
    } catch (e) {
      setState(() => error = 'البصمة غير متاحة على هذا الجهاز.');
    }
  }

  Future<void> _biometricLogin() async {
    try {
      final s = FlutterSecureStorage();
      final id = await s.read(key: 'lunzera_bio_id');
      final pw = await s.read(key: 'lunzera_bio_pw');
      if (id == null || pw == null) {
        setState(() => error = 'بيانات البصمة غير مكتملة.');
        return;
      }
      final ok = await _bio.authenticate(
          localizedReason: 'المصادقة للدخول إلى متجر LUNZERA',
          biometricOnly: true);
      if (!ok) return;
      identifier.text = id;
      password.text = pw;
      await submit();
    } catch (e) {
      setState(() => error = 'تعذر تسجيل الدخول بالبصمة.');
    }
  }

  @override
  void dispose() {
    name.dispose();
    identifier.dispose();
    password.dispose();
    referral.dispose();
    super.dispose();
  }

  Future<void> _googleLogin() async {
    final data = await googleSocialLogin(apiBaseUrl);
    if (data == null || data['token'] == null || data['user'] == null) {
      if (mounted) setState(() => error = 'تعذر تسجيل الدخول بـ Google.');
      return;
    }
    await CustomerSession.save(data['token'].toString(),
        Map<String, dynamic>.from(data['user'] as Map),
        keepSignedIn: remember);
    registerPushToken(apiBaseUrl, data['token'].toString(), null);
    if (mounted) Navigator.pop(context);
  }

  Future<void> submit() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final Map<String, dynamic> body;
      if (registering) {
        body = {'fullName': name.text.trim(), 'password': password.text};
        if (identifier.text.trim().contains('@')) {
          body['email'] = identifier.text.trim();
        } else {
          body['phone'] = identifier.text.trim();
        }
        if (referral.text.trim().isNotEmpty)
          body['referralCode'] = referral.text.trim();
      } else {
        body = {
          'identifier': identifier.text.trim(),
          'password': password.text
        };
      }
      final response = await http
          .post(
              Uri.parse(
                  '$apiBaseUrl/auth/${registering ? 'register' : 'login'}'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode(body))
          .timeout(const Duration(seconds: 45));
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode < 200 || response.statusCode >= 300)
        throw Exception((data['message'] ?? 'تعذر تسجيل الدخول').toString());
      // Two-step verification: ask for the one-time code.
      if (data['mfaRequired'] == true && data['challengeId'] != null) {
        if (mounted) {
          await Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => MfaChallengePage(
                        apiBaseUrl: apiBaseUrl,
                        challengeId: data['challengeId'].toString(),
                        onAuthenticated: (auth) async {
                          await CustomerSession.save(auth['token'].toString(),
                              Map<String, dynamic>.from(auth['user'] as Map),
                              keepSignedIn: remember);
                          registerPushToken(
                              apiBaseUrl, auth['token'].toString(), null);
                          if (mounted) Navigator.pop(context);
                        },
                      )));
        }
        if (mounted)
          setState(() {
            busy = false;
          });
        return;
      }
      if (data['token'] == null || data['user'] == null)
        throw Exception('تعذر تسجيل الدخول');
      await CustomerSession.save(data['token'].toString(),
          Map<String, dynamic>.from(data['user'] as Map),
          keepSignedIn: remember);
      registerPushToken(apiBaseUrl, data['token'].toString(), null);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted)
        setState(() => error = e.toString().replaceFirst('Exception: ', ''));
    }
    if (mounted)
      setState(() {
        busy = false;
      });
  }

  @override
  Widget build(BuildContext context) => Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
          appBar:
              AppBar(title: Text(registering ? 'إنشاء حساب' : 'تسجيل الدخول')),
          body: ListView(padding: const EdgeInsets.all(22), children: [
            const Icon(Icons.person_outline,
                size: 70, color: Color(0xFFC21868)),
            const SizedBox(height: 8),
            Text(registering ? 'انضمي إلى LUNZERA' : 'مرحباً بعودتك',
                textAlign: TextAlign.center,
                style:
                    const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
            const SizedBox(height: 22),
            if (registering)
              TextField(
                  controller: name,
                  decoration: const InputDecoration(
                      labelText: 'الاسم الكامل', border: OutlineInputBorder()),
                  textInputAction: TextInputAction.next),
            if (registering) const SizedBox(height: 12),
            if (registering)
              TextField(
                  controller: referral,
                  decoration: const InputDecoration(
                      labelText: 'كود الدعوة (اختياري)',
                      border: OutlineInputBorder()),
                  textInputAction: TextInputAction.next),
            if (registering) const SizedBox(height: 12),
            TextField(
                controller: identifier,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                    labelText: 'رقم الهاتف أو البريد الإلكتروني',
                    border: OutlineInputBorder()),
                textInputAction: TextInputAction.next),
            const SizedBox(height: 12),
            TextField(
                controller: password,
                obscureText: true,
                decoration: InputDecoration(
                    labelText: 'كلمة المرور',
                    helperText: registering ? '10 أحرف على الأقل' : null,
                    border: const OutlineInputBorder()),
                onSubmitted: (_) => submit()),
            if (error != null)
              Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child:
                      Text(error!, style: const TextStyle(color: Colors.red))),
            const SizedBox(height: 20),
            FilledButton(
                onPressed: busy ? null : submit,
                child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(busy
                        ? 'جارٍ التنفيذ...'
                        : registering
                            ? 'إنشاء الحساب'
                            : 'تسجيل الدخول'))),
            TextButton(
                onPressed: busy
                    ? null
                    : () => setState(() {
                          registering = !registering;
                          error = null;
                        }),
                child: Text(registering
                    ? 'لديك حساب؟ تسجيل الدخول'
                    : 'ليس لديك حساب؟ أنشئي حساباً جديداً')),
            const SizedBox(height: 8),
            CheckboxListTile(
                value: remember,
                onChanged:
                    busy ? null : (v) => setState(() => remember = v ?? true),
                title: const Text('حفظ تسجيل الدخول'),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero),
            if (!registering)
              Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: OutlinedButton.icon(
                      onPressed: busy
                          ? null
                          : (_bioReady ? _biometricLogin : _setupBiometric),
                      icon: const Icon(Icons.fingerprint),
                      label: Text(_bioReady
                          ? 'تسجيل الدخول بالبصمة'
                          : 'تفعيل الدخول بالبصمة'))),
            const SizedBox(height: 8),
            OutlinedButton.icon(
                onPressed: busy ? null : _googleLogin,
                icon: const Icon(Icons.g_mobiledata),
                label: const Text('المتابعة بـ Google / Continue with Google')),
            if (!registering)
              TextButton(
                  onPressed: busy
                      ? null
                      : () => showForgotPasswordDialog(context, apiBaseUrl),
                  child: const Text('نسيتِ كلمة المرور؟')),
            const SizedBox(height: 10),
            const Text(
                'يتطلب الاتصال بخادم LUNZERA. عند إنشاء حساب، يجب أن تكون كلمة المرور 10 أحرف على الأقل.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.black54, fontSize: 12))
          ])));
}

Map<String, String> customerHeaders() => {
      'Content-Type': 'application/json',
      if (CustomerSession.token != null)
        'Authorization': 'Bearer ${CustomerSession.token}',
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
  if (response.statusCode == 401)
    return 'انتهت جلسة الدخول. سجّلي الدخول من جديد.';
  if (response.statusCode >= 500)
    return 'حدث خطأ في الخادم. حاول مرة أخرى لاحقاً.';
  return fallback;
}

// V0.59: classify tracking failures so the customer sees a useful, non-generic hint.
String trackingFailureMessage(http.Response response) {
  switch (response.statusCode) {
    case 401:
      return 'انتهت جلسة الدخول. سجّلي الدخول من جديد لمتابعة الطلب.';
    case 403:
      return 'ليس لديك صلاحية عرض تحديثات هذا الطلب.';
    case 404:
      return 'لم يتم العثور على بيانات متابعة لهذا الطلب.';
    case 408:
      return 'انتهت مهلة طلب التتبع. ستتم المحاولة تلقائياً.';
    case 429:
      return 'طلبات التتبع كثيرة مؤقتاً. سننتظر قبل المحاولة التالية.';
    default:
      if (response.statusCode >= 500)
        return 'خدمة التتبع تواجه مشكلة مؤقتة. ستتم المحاولة تلقائياً.';
      if (response.statusCode >= 400)
        return 'تعذر طلب تحديث التتبع (${response.statusCode}).';
      return 'تعذر قراءة استجابة التتبع. ستتم المحاولة تلقائياً.';
  }
}

String orderStatusArabic(String status) {
  const labels = {
    'pending': 'قيد المراجعة',
    'confirmed': 'تم التأكيد',
    'preparing': 'قيد التجهيز',
    'processing': 'قيد التجهيز',
    'ready_for_delivery': 'جاهز للتسليم',
    'out_for_delivery': 'في الطريق إليك',
    'shipped': 'تم الشحن',
    'delivered': 'تم التسليم',
    'cancelled': 'ملغي',
    'failed_delivery': 'تعذر التسليم'
  };
  return labels[status] ?? status;
}

String orderTimelineLabel(Map<String, dynamic> event) {
  final type = (event['type'] ?? '').toString();
  if (type == 'assigned') return 'تم تعيين مندوب';
  if (type == 'accepted') return 'استلم المندوب المهمة';
  if (type == 'status')
    return orderStatusArabic((event['toStatus'] ?? '').toString());
  const labels = {
    'picked_up': 'تم استلام الشحنة',
    'out_for_delivery': 'الطلب في الطريق',
    'delivered': 'تم التسليم',
    'failed_delivery': 'تعذر التسليم'
  };
  return labels[type] ?? orderStatusArabic(type);
}

String timelineDateLabel(dynamic value) {
  final raw = (value ?? '').toString();
  final parsed = DateTime.tryParse(raw)?.toLocal();
  if (parsed == null) return raw;
  final mm = parsed.month.toString().padLeft(2, '0');
  final dd = parsed.day.toString().padLeft(2, '0');
  final hh = parsed.hour.toString().padLeft(2, '0');
  final min = parsed.minute.toString().padLeft(2, '0');
  return '$dd/$mm/${parsed.year} · $hh:$min';
}

class RateAppCard extends StatefulWidget {
  const RateAppCard({super.key});
  @override
  State<RateAppCard> createState() => _RateAppCardState();
}

class _RateAppCardState extends State<RateAppCard> {
  int _rating = 0;
  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted)
        setState(() => _rating = p.getInt('lunzera_app_rating') ?? 0);
    });
  }

  Future<void> _rate(int value) async {
    setState(() => _rating = value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('lunzera_app_rating', value);
    if (mounted)
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('شكراً لتقييمك تجربتك معنا!')));
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('قيّم تجربتك مع LUNZERA',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
          const SizedBox(height: 4),
          Text(
              _rating == 0
                  ? 'رأيك يساعدنا على تحسين التطبيق.'
                  : 'شكراً لك! تقييمك: $_rating من 5',
              style: const TextStyle(fontSize: 12, color: Colors.black54)),
          const SizedBox(height: 10),
          Row(
              children: List.generate(
                  5,
                  (i) => IconButton(
                        padding: EdgeInsets.zero,
                        constraints:
                            const BoxConstraints(minWidth: 36, minHeight: 36),
                        onPressed: () => _rate(i + 1),
                        icon: Icon(i < _rating ? Icons.star : Icons.star_border,
                            color: const Color(0xFFD4AF37), size: 28),
                      ))),
        ]),
      ),
    );
  }
}

class AccountPage extends StatelessWidget {
  const AccountPage({super.key});
  @override
  Widget build(BuildContext context) => Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
          appBar: AppBar(title: const Text('حسابي')),
          body: ListView(padding: const EdgeInsets.all(18), children: [
            if (CustomerSession.token != null && CustomerSession.token!.isNotEmpty)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.notifications_active_outlined),
                  title: const Text('تنبيهاتي (S4)'),
                  subtitle: const Text('تنبيهات السعر وعودة المخزون'),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => Navigator.push(context, MaterialPageRoute(
                      builder: (_) => MyAlertsPage(apiBaseUrl: apiBaseUrl, token: CustomerSession.token ?? ''))),
                ),
              ),
            Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [
                      Theme.of(context).colorScheme.primary,
                      Theme.of(context).colorScheme.secondary,
                    ]),
                    borderRadius: BorderRadius.circular(24)),
                child: Row(children: [
                  CircleAvatar(
                      radius: 34,
                      backgroundColor: Colors.white.withValues(alpha: .2),
                      child: const Icon(Icons.person_rounded,
                          color: Colors.white, size: 34)),
                  const SizedBox(width: 14),
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text(
                            (CustomerSession.user?['fullName'] ??
                                    'عميل LUNZERA')
                                .toString(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 19,
                                fontWeight: FontWeight.w900)),
                        if (CustomerSession.user?['phone'] != null) ...[
                          const SizedBox(height: 5),
                          Text(CustomerSession.user!['phone'].toString(),
                              style: TextStyle(
                                  color: Colors.white.withValues(alpha: .85),
                                  fontSize: 13)),
                        ],
                        if (CustomerSession.user?['email'] != null)
                          Text(CustomerSession.user!['email'].toString(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  color: Colors.white.withValues(alpha: .78),
                                  fontSize: 12)),
                      ])),
                  const Icon(Icons.chevron_left_rounded, color: Colors.white70),
                ])),
            const SizedBox(height: 22),
            Padding(
                padding: const EdgeInsetsDirectional.only(start: 4, bottom: 8),
                child: Text('طلباتي ومزاياي',
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w900))),
            Card(
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                    leading: Icon(Icons.shopping_bag_outlined,
                        color: Theme.of(context).colorScheme.primary),
                    title: const Text('طلباتي'),
                    subtitle: const Text('متابعة الطلبات وحالاتها'),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const MyOrdersPage())))),
            const _NotificationCenterEntry(),
            Card(
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                    leading: Icon(Icons.card_giftcard,
                        color: Theme.of(context).colorScheme.primary),
                    title: const Text('نقاط الولاء'),
                    subtitle: const Text('رصيدك واستبدال النقاط بقسائم'),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => LoyaltyPage(
                                apiBaseUrl: apiBaseUrl,
                                token: CustomerSession.token ?? ''))))),
            Padding(
                padding: const EdgeInsetsDirectional.only(
                    start: 4, top: 12, bottom: 8),
                child: Text('مساعدتك',
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w900))),
            Card(
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                    leading: Icon(Icons.keyboard_return,
                        color: Theme.of(context).colorScheme.primary),
                    title: const Text('طلبات الإرجاع'),
                    subtitle: const Text('حالة طلبات الإرجاع والاستبدال'),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => ReturnsPage(
                                apiBaseUrl: apiBaseUrl,
                                token: CustomerSession.token ?? ''))))),
            Card(
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                    leading: Icon(Icons.support_agent,
                        color: Theme.of(context).colorScheme.primary),
                    title: const Text('الدعم والمساعدة'),
                    subtitle: const Text('تواصل معنا مباشرة'),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => SupportChatPage(
                                apiBaseUrl: apiBaseUrl,
                                token: CustomerSession.token ?? ''))))),
            Card(
                child: ListTile(
                    leading: const Icon(Icons.location_on_outlined,
                        color: Color(0xFFC21868)),
                    title: const Text('عناوين التوصيل'),
                    subtitle: const Text('إضافة وحذف العناوين'),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const CustomerAddressesPage())))),
            Card(
                child: ListTile(
                    leading:
                        const Icon(Icons.my_location, color: Color(0xFFC21868)),
                    title: const Text('تحديد موقعي تلقائياً'),
                    subtitle:
                        const Text('يملأ العنوان والإحداثيات من موقعك الحالي'),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const AddressEditPage())))),
            Card(
                child: ValueListenableBuilder<bool>(
                    valueListenable: AppThemePrefs.notifier,
                    builder: (_, dark, __) => SwitchListTile(
                        secondary:
                            Icon(dark ? Icons.dark_mode : Icons.light_mode),
                        title: const Text('الوضع الليلي'),
                        subtitle: const Text('تبديل مظهر التطبيق'),
                        value: dark,
                        onChanged: (v) => AppThemePrefs.set(v)))),
            const RateAppCard(),
            const SizedBox(height: 24),
            OutlinedButton.icon(
                onPressed: () async {
                  await CustomerSession.logout();
                  if (context.mounted) Navigator.pop(context);
                },
                icon: const Icon(Icons.logout),
                label: const Text('تسجيل الخروج'))
          ])));
}

// V0.49: live unread counter on the account entry; refresh after returning from inbox.
class _NotificationCenterEntry extends StatefulWidget {
  const _NotificationCenterEntry();
  @override
  State<_NotificationCenterEntry> createState() =>
      _NotificationCenterEntryState();
}

class _NotificationCenterEntryState extends State<_NotificationCenterEntry> {
  static const _prefix = 'lunzera_order_notices_';
  int _unread = 0;
  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      var count = 0;
      for (final key in prefs.getKeys().where((k) => k.startsWith(_prefix))) {
        final raw = prefs.getString(key);
        if (raw == null) continue;
        try {
          final decoded = jsonDecode(raw);
          if (decoded is List)
            count +=
                decoded.whereType<Map>().where((n) => n['read'] != true).length;
        } catch (_) {/* Ignore malformed local notice data. */}
      }
      if (mounted) setState(() => _unread = count);
    } catch (_) {
      if (mounted) setState(() => _unread = 0);
    }
  }

  Future<void> _open() async {
    await Navigator.push(context,
        MaterialPageRoute(builder: (_) => const OrderNotificationsInboxPage()));
    await _refresh();
  }

  @override
  Widget build(BuildContext context) => Card(
          child: ListTile(
        leading: const Icon(Icons.notifications_active_outlined,
            color: Color(0xFFC21868)),
        title: const Text('مركز الإشعارات'),
        subtitle: Text(_unread == 0
            ? 'جميع تنبيهات الطلبات في مكان واحد'
            : '$_unread إشعار غير مقروء'),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (_unread > 0)
            Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                    color: const Color(0xFFC21868),
                    borderRadius: BorderRadius.circular(18)),
                child: Text(_unread > 99 ? '99+' : '$_unread',
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.bold))),
          const Icon(Icons.chevron_left),
        ]),
        onTap: _open,
      ));
}

class CustomerAddressesPage extends StatefulWidget {
  const CustomerAddressesPage({super.key});
  @override
  State<CustomerAddressesPage> createState() => _CustomerAddressesPageState();
}

class _CustomerAddressesPageState extends State<CustomerAddressesPage> {
  List<Map<String, dynamic>> addresses = [];
  bool busy = false;
  String? error;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final r = await http
          .get(Uri.parse('$apiBaseUrl/addresses'), headers: customerHeaders())
          .timeout(const Duration(seconds: 12));
      final d = jsonDecode(r.body);
      if (r.statusCode != 200)
        throw Exception(d['message'] ?? 'تعذر تحميل العناوين');
      if (mounted)
        setState(() => addresses = (d['addresses'] as List? ?? [])
            .map((x) => Map<String, dynamic>.from(x))
            .toList());
    } catch (e) {
      if (mounted)
        setState(() => error = e.toString().replaceFirst('Exception: ', ''));
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> remove(Map<String, dynamic> a) async {
    try {
      final r = await http
          .delete(Uri.parse('$apiBaseUrl/addresses/${a['id']}'),
              headers: customerHeaders())
          .timeout(const Duration(seconds: 12));
      if (r.statusCode < 200 || r.statusCode >= 300)
        throw Exception(
            (jsonDecode(r.body)['message'] ?? 'تعذر حذف العنوان').toString());
      await load();
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(e.toString().replaceFirst('Exception: ', ''))));
    }
  }

  Future<void> addAddress() async {
    final saved = await Navigator.push<bool>(
        context, MaterialPageRoute(builder: (_) => const AddressEditPage()));
    if (saved == true) load();
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: const Text('عناوين التوصيل')),
          floatingActionButton: FloatingActionButton.extended(
              onPressed: addAddress,
              icon: const Icon(Icons.add),
              label: const Text('إضافة عنوان')),
          body: RefreshIndicator(
            onRefresh: load,
            child: busy && addresses.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (error != null)
                        Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(error!,
                                  style: const TextStyle(color: Colors.red)),
                              TextButton.icon(
                                  onPressed: load,
                                  icon: const Icon(Icons.refresh),
                                  label: const Text('إعادة المحاولة'))
                            ]),
                      if (addresses.isEmpty && error == null)
                        const Padding(
                            padding: EdgeInsets.all(24),
                            child: Text('لا توجد عناوين محفوظة بعد.',
                                textAlign: TextAlign.center)),
                      ...addresses.map((a) => Card(
                            child: ListTile(
                              leading: Icon(
                                  a['isDefault'] == true
                                      ? Icons.home
                                      : Icons.location_on_outlined,
                                  color: const Color(0xFFC21868)),
                              title: Text(
                                  (a['label'] ?? 'عنوان التوصيل').toString()),
                              subtitle: Text(
                                  '${a['addressText'] ?? ''}${(a['buildingDetails'] ?? '').toString().isEmpty ? '' : '\n${a['buildingDetails']}'}${a['isDefault'] == true ? '\nالعنوان الافتراضي' : ''}'),
                              trailing: IconButton(
                                  tooltip: 'حذف',
                                  icon: const Icon(Icons.delete_outline,
                                      color: Colors.red),
                                  onPressed: () => remove(a)),
                            ),
                          )),
                    ],
                  ),
          ),
        ),
      );
}

class AddressEditPage extends StatefulWidget {
  const AddressEditPage({super.key});
  @override
  State<AddressEditPage> createState() => _AddressEditPageState();
}

class _AddressEditPageState extends State<AddressEditPage> {
  final label = TextEditingController(text: 'المنزل');
  final city = TextEditingController();
  final area = TextEditingController();
  final address = TextEditingController();
  final details = TextEditingController();
  final MapController _mapController = MapController();
  bool isDefault = false, busy = false, locating = false;
  Timer? _geoTimer;
  double? lat, lng;
  String? error;

  @override
  void dispose() {
    _geoTimer?.cancel();
    label.dispose();
    city.dispose();
    area.dispose();
    address.dispose();
    details.dispose();
    super.dispose();
  }

  Future<void> _detectLocation() async {
    setState(() => locating = true);
    try {
      if (!await Geolocator.isLocationServiceEnabled())
        throw Exception('فعّل خدمة الموقع على الهاتف.');
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied)
        perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        throw Exception('يلزم السماح بالوصول إلى الموقع من إعدادات التطبيق.');
      }
      final pos = await Geolocator.getCurrentPosition();
      lat = pos.latitude;
      lng = pos.longitude;
      final uri = Uri.parse(
          'https://nominatim.openstreetmap.org/reverse?format=jsonv2&lat=$lat&lon=$lng&accept-language=ar');
      final resp = await http.get(uri, headers: const {
        'User-Agent': 'LUNZERA/1.0'
      }).timeout(const Duration(seconds: 10));
      if (resp.statusCode == 200) {
        final d = jsonDecode(resp.body) as Map<String, dynamic>;
        final name = (d['display_name'] ?? '').toString();
        if (name.isNotEmpty) address.text = name;
      }
      if (mounted) setState(() => locating = false);
    } catch (e) {
      if (mounted)
        setState(() {
          locating = false;
          error = e.toString().replaceFirst('Exception: ', '');
        });
    }
  }

  void _scheduleReverseGeocode() {
    _geoTimer?.cancel();
    _geoTimer = Timer(const Duration(milliseconds: 700), () async {
      if (lat == null || lng == null || !mounted) return;
      try {
        final uri = Uri.parse(
            'https://nominatim.openstreetmap.org/reverse?format=jsonv2&lat=$lat&lon=$lng&accept-language=ar&addressdetails=1');
        final resp = await http.get(uri, headers: const {
          'User-Agent': 'LUNZERA/1.0'
        }).timeout(const Duration(seconds: 8));
        if (resp.statusCode != 200 || !mounted) return;
        final d = jsonDecode(resp.body) as Map<String, dynamic>;
        final a = (d['address'] as Map?) ?? {};
        final cityName =
            a['city'] ?? a['town'] ?? a['village'] ?? a['county'] ?? '';
        final areaName = a['suburb'] ??
            a['neighbourhood'] ??
            a['state_district'] ??
            a['state'] ??
            '';
        if (cityName.toString().isNotEmpty) city.text = cityName.toString();
        if (areaName.toString().isNotEmpty) area.text = areaName.toString();
        final display = (d['display_name'] ?? '').toString();
        if (display.isNotEmpty) address.text = display;
      } catch (_) {}
    });
  }

  Widget _map({required double height, required bool expanded}) {
    final center = lat != null && lng != null
        ? LatLng(lat!, lng!)
        : const LatLng(32.8872, 13.1913);
    return SizedBox(
      height: height,
      child: Stack(children: [
        FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            initialCenter: center,
            initialZoom: expanded ? 17 : 15,
            onTap: expanded
                ? null
                : (_, point) {
                    setState(() {
                      lat = point.latitude;
                      lng = point.longitude;
                    });
                    _scheduleReverseGeocode();
                  },
          ),
          children: [
            TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.lunzera.shop'),
            if (!expanded)
              MarkerLayer(markers: [
                Marker(
                    point: center,
                    width: 48,
                    height: 48,
                    child: const Icon(Icons.location_pin,
                        color: Color(0xFFC21868), size: 44)),
              ]),
          ],
        ),
        if (expanded)
          const Positioned.fill(
            child: IgnorePointer(
              child: Center(
                child: Icon(Icons.location_pin,
                    color: Color(0xFFC21868), size: 48),
              ),
            ),
          ),
        Positioned(
          bottom: 10,
          left: 10,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
                color: Colors.white.withOpacity(.92),
                borderRadius: BorderRadius.circular(10)),
            child: Text(
                lat == null
                    ? 'انقري على الخريطة لتحديد موقعك'
                    : [
                        city.text.trim().isEmpty ? 'ليبيا' : city.text.trim(),
                        if (area.text.trim().isNotEmpty) area.text.trim(),
                      ].join(' · '),
                style: const TextStyle(fontSize: 11)),
          ),
        ),
        if (!expanded)
          Positioned(
            bottom: 10,
            right: 10,
            child: FloatingActionButton.small(
              heroTag: 'mapExpand',
              tooltip: 'تكبير الخريطة',
              onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => Scaffold(
                            appBar:
                                AppBar(title: const Text('حدّد موقعك بدقة')),
                            body: Column(children: [
                              Expanded(
                                  child: _map(
                                      height: double.infinity, expanded: true)),
                              Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: SizedBox(
                                      width: double.infinity,
                                      child: FilledButton.icon(
                                        onPressed: () {
                                          final center =
                                              _mapController.camera.center;
                                          setState(() {
                                            lat = center.latitude;
                                            lng = center.longitude;
                                          });
                                          _scheduleReverseGeocode();
                                          Navigator.pop(context);
                                        },
                                        icon: const Icon(Icons.check),
                                        label: const Text('إضافة هذا الموقع'),
                                      ))),
                            ]),
                          ))),
              child: const Icon(Icons.fullscreen),
            ),
          ),
      ]),
    );
  }

  Future<void> save() async {
    final fullAddress = address.text.trim().isEmpty
        ? [city.text.trim(), area.text.trim()]
            .where((s) => s.isNotEmpty)
            .join('، ')
        : address.text.trim();
    if (fullAddress.length < 5) {
      setState(() => error =
          'اكتبي المدينة والمنطقة أو العنوان بالتفصيل (5 أحرف على الأقل).');
      return;
    }
    setState(() => busy = true);
    try {
      final r = await http
          .post(
            Uri.parse('$apiBaseUrl/addresses'),
            headers: customerHeaders(),
            body: jsonEncode({
              'label': label.text.trim(),
              'addressText': fullAddress,
              'buildingDetails':
                  details.text.trim().isEmpty ? null : details.text.trim(),
              'isDefault': isDefault,
              if (lat != null && lng != null) 'latitude': lat,
              'longitude': lng,
            }),
          )
          .timeout(const Duration(seconds: 15));
      final d = jsonDecode(r.body);
      if (r.statusCode < 200 || r.statusCode >= 300)
        throw Exception(d['message'] ?? 'تعذر حفظ العنوان');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted)
        setState(() => error = e.toString().replaceFirst('Exception: ', ''));
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: const Text('عنوان جديد')),
          body: ListView(padding: const EdgeInsets.all(20), children: [
            TextField(
                controller: label,
                decoration: const InputDecoration(
                    labelText: 'اسم العنوان (المنزل / العمل)',
                    border: OutlineInputBorder())),
            const SizedBox(height: 12),
            Wrap(
                spacing: 6,
                runSpacing: 2,
                children: [
                  for (final name in const [
                    'طرابلس',
                    'بنغازي',
                    'مصراتة',
                    'الزاوية',
                    'سبها',
                    'البيضاء',
                    'طبرق',
                    'درنة'
                  ])
                    ActionChip(
                      label: Text(name,
                          style: const TextStyle(fontSize: 10.5)),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => setState(() {
                        city.text = name;
                        area.clear();
                      }),
                    ),
                ]),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                  child: TextField(
                      controller: city,
                      decoration: const InputDecoration(
                          labelText: 'المدينة (اختياري)',
                          border: OutlineInputBorder()))),
              const SizedBox(width: 10),
              Expanded(
                  child: TextField(
                      controller: area,
                      decoration: const InputDecoration(
                          labelText: 'المنطقة (اختياري)',
                          border: OutlineInputBorder()))),
            ]),
            const SizedBox(height: 12),
            TextField(
                controller: address,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(
                    labelText: 'العنوان بالتفصيل',
                    hintText: 'المدينة، المنطقة، الشارع...',
                    border: OutlineInputBorder())),
            const SizedBox(height: 12),
            TextField(
                controller: details,
                decoration: const InputDecoration(
                    labelText: 'تفاصيل إضافية (رقم المبنى، الدور...)',
                    border: OutlineInputBorder())),
            const SizedBox(height: 14),
            const Text(
                'انقري على الموقع لتثبيت العلامة — التكبير والتصغير لا يغيّران اختيارك',
                style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: _map(height: 210, expanded: false)),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: locating ? null : _detectLocation,
              icon: Icon(locating ? Icons.hourglass_top : Icons.my_location,
                  size: 18),
              label: Text(
                  locating ? 'جارٍ تحديد الموقع...' : 'حدّد موقعي تلقائياً'),
            ),
            const SizedBox(height: 10),
            CheckboxListTile(
                value: isDefault,
                onChanged: (v) => setState(() => isDefault = v ?? false),
                title: const Text('اجعل هذا عنواني الافتراضي'),
                contentPadding: EdgeInsets.zero),
            if (error != null)
              Text(error!, style: const TextStyle(color: Colors.red)),
            const SizedBox(height: 14),
            FilledButton.icon(
                onPressed: busy ? null : save,
                icon: const Icon(Icons.add_location_alt),
                label:
                    Text(busy ? 'جارٍ الحفظ...' : 'إضافة الموقع وحفظ العنوان')),
          ]),
        ),
      );
}

// V0.47: Local quiet-hours helper. Suppresses foreground snackbars during the configured interval.
class _NoticeQuietHours {
  static int _minuteOfDay(String value, int fallback) {
    final parts = value.split(':');
    if (parts.length != 2) return fallback;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59)
      return fallback;
    return h * 60 + m;
  }

  static bool active(SharedPreferences prefs, {DateTime? now}) {
    if (!(prefs.getBool('lunzera_quiet_hours_enabled') ?? false)) return false;
    final start = _minuteOfDay(
        prefs.getString('lunzera_quiet_hours_start') ?? '22:00', 22 * 60);
    final end = _minuteOfDay(
        prefs.getString('lunzera_quiet_hours_end') ?? '07:00', 7 * 60);
    final current =
        (now ?? DateTime.now()).hour * 60 + (now ?? DateTime.now()).minute;
    if (start == end) return true; // Equal endpoints mean all-day quiet mode.
    return start < end
        ? current >= start && current < end
        : current >= start || current < end;
  }
}

// V0.46/V0.47: Local category preferences and quiet-hours controls (in-app only).
class NotificationPreferencesPage extends StatefulWidget {
  const NotificationPreferencesPage({super.key});
  @override
  State<NotificationPreferencesPage> createState() =>
      _NotificationPreferencesPageState();
}

class _NotificationPreferencesPageState
    extends State<NotificationPreferencesPage> {
  static const _keys = {
    'order': 'lunzera_notify_order',
    'delivery': 'lunzera_notify_delivery',
    'payment': 'lunzera_notify_payment'
  };
  static const _statusLabels = {
    'pending': 'قيد المراجعة',
    'confirmed': 'تم التأكيد',
    'preparing': 'قيد التجهيز',
    'processing': 'قيد التجهيز (بديل)',
    'ready_for_delivery': 'جاهز للتسليم',
    'out_for_delivery': 'في الطريق إليك',
    'shipped': 'تم الشحن',
    'delivered': 'تم التسليم',
    'cancelled': 'ملغي',
    'failed_delivery': 'تعذر التسليم'
  };
  final Map<String, bool> _statusEnabled = {
    for (final status in [
      'pending',
      'confirmed',
      'preparing',
      'processing',
      'ready_for_delivery',
      'out_for_delivery',
      'shipped',
      'delivered',
      'cancelled',
      'failed_delivery'
    ])
      status: true
  };
  static const _quietEnabledKey = 'lunzera_quiet_hours_enabled';
  static const _quietStartKey = 'lunzera_quiet_hours_start';
  static const _quietEndKey = 'lunzera_quiet_hours_end';
  Map<String, bool> _enabled = {
    'order': true,
    'delivery': true,
    'payment': true
  };
  bool _quietEnabled = false;
  TimeOfDay _quietStart = const TimeOfDay(hour: 22, minute: 0);
  TimeOfDay _quietEnd = const TimeOfDay(hour: 7, minute: 0);
  bool _loaded = false;
  @override
  void initState() {
    super.initState();
    _load();
  }

  String _timeString(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  TimeOfDay _parseTime(String? raw, TimeOfDay fallback) {
    if (raw == null) return fallback;
    final parts = raw.split(':');
    if (parts.length != 2) return fallback;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59)
      return fallback;
    return TimeOfDay(hour: h, minute: m);
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      for (final entry in _keys.entries) {
        _enabled[entry.key] = prefs.getBool(entry.value) ?? true;
      }
      for (final status in _statusLabels.keys) {
        _statusEnabled[status] =
            prefs.getBool('lunzera_notify_status_$status') ?? true;
      }
      _quietEnabled = prefs.getBool(_quietEnabledKey) ?? false;
      _quietStart = _parseTime(prefs.getString(_quietStartKey),
          const TimeOfDay(hour: 22, minute: 0));
      _quietEnd = _parseTime(
          prefs.getString(_quietEndKey), const TimeOfDay(hour: 7, minute: 0));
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
    final chosen = await showTimePicker(
        context: context,
        initialTime: start ? _quietStart : _quietEnd,
        helpText: start ? 'بداية وقت الهدوء' : 'نهاية وقت الهدوء');
    if (chosen == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        start ? _quietStartKey : _quietEndKey, _timeString(chosen));
    if (mounted)
      setState(() {
        if (start) {
          _quietStart = chosen;
        } else {
          _quietEnd = chosen;
        }
      });
  }

  @override
  Widget build(BuildContext context) => Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('إعدادات الإشعارات')),
        body: !_loaded
            ? const Center(child: CircularProgressIndicator())
            : ListView(padding: const EdgeInsets.all(16), children: [
                const Card(
                    child: Padding(
                        padding: EdgeInsets.all(14),
                        child: Text(
                            'تحكم في التنبيهات التي تظهر داخل التطبيق عند متابعة الطلب. هذه الإعدادات محلية على هذا الجهاز ولا تتحكم بإشعارات النظام أو Push.'))),
                const SizedBox(height: 8),
                SwitchListTile(
                    value: _enabled['order'] ?? true,
                    onChanged: (v) => _set('order', v),
                    secondary: const Icon(Icons.shopping_bag_outlined),
                    title: const Text('تنبيهات الطلبات'),
                    subtitle: const Text('تغييرات حالة الطلب وتجهيز الطلب')),
                SwitchListTile(
                    value: _enabled['delivery'] ?? true,
                    onChanged: (v) => _set('delivery', v),
                    secondary: const Icon(Icons.local_shipping_outlined),
                    title: const Text('تنبيهات التوصيل'),
                    subtitle:
                        const Text('خروج المندوب وحالات التوصيل والتسليم')),
                const Padding(
                    padding: EdgeInsets.only(top: 12, bottom: 4),
                    child: Text('تفصيل التنبيهات حسب حالة الطلب',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 16))),
                ..._statusLabels.entries.map((entry) {
                  final isDelivery = {
                    'ready_for_delivery',
                    'out_for_delivery',
                    'shipped',
                    'delivered',
                    'failed_delivery'
                  }.contains(entry.key);
                  return SwitchListTile(
                      dense: true,
                      value: _statusEnabled[entry.key] ?? true,
                      onChanged:
                          (_enabled[isDelivery ? 'delivery' : 'order'] ?? true)
                              ? (v) => _setStatus(entry.key, v)
                              : null,
                      secondary: Icon(isDelivery
                          ? Icons.local_shipping_outlined
                          : Icons.shopping_bag_outlined),
                      title: Text(entry.value),
                      subtitle: Text(isDelivery ? 'تنبيه توصيل' : 'تنبيه طلب'));
                }),
                SwitchListTile(
                    value: _enabled['payment'] ?? true,
                    onChanged: (v) => _set('payment', v),
                    secondary: const Icon(Icons.payments_outlined),
                    title: const Text('تنبيهات الدفع'),
                    subtitle:
                        const Text('إشعارات الدفع (عند توفر أحداث مرتبطة)')),
                const SizedBox(height: 10),
                const Text('أوقات الهدوء',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                SwitchListTile(
                    value: _quietEnabled,
                    onChanged: _setQuietEnabled,
                    secondary: const Icon(Icons.nightlight_round),
                    title: const Text('كتم التنبيهات خلال فترة محددة'),
                    subtitle: const Text(
                        'يوقف التنبيه الظاهر فقط، مع استمرار حفظ سجل الإشعار')),
                Card(
                    child: Column(children: [
                  ListTile(
                      leading: const Icon(Icons.bedtime_outlined),
                      title: const Text('يبدأ الهدوء'),
                      trailing: Text(_quietStart.format(context)),
                      onTap: _quietEnabled ? () => _chooseTime(true) : null),
                  const Divider(height: 1),
                  ListTile(
                      leading: const Icon(Icons.wb_sunny_outlined),
                      title: const Text('ينتهي الهدوء'),
                      trailing: Text(_quietEnd.format(context)),
                      onTap: _quietEnabled ? () => _chooseTime(false) : null),
                  const Padding(
                      padding: EdgeInsets.all(12),
                      child: Text(
                          'تدعم الفترة عبور منتصف الليل، مثل 22:00 إلى 07:00. إذا تساوى وقت البداية والنهاية فسيُعتبر الهدوء طوال اليوم.',
                          style: TextStyle(color: Colors.black54))),
                ])),
                const Divider(),
                const ListTile(
                    leading: Icon(Icons.info_outline),
                    title: Text('ملاحظة'),
                    subtitle: Text(
                        'إيقاف التنبيه أو تفعيل الهدوء لا يحذف سجل الإشعارات السابق. لا توجد Push notifications ضمن هذا الإصدار.')),
              ]),
      ));
}

// V0.44: Cross-order notification inbox based on the existing local notice storage.
class OrderNotificationsInboxPage extends StatefulWidget {
  const OrderNotificationsInboxPage({super.key});
  @override
  State<OrderNotificationsInboxPage> createState() =>
      _OrderNotificationsInboxPageState();
}

class _OrderNotificationsInboxPageState
    extends State<OrderNotificationsInboxPage> {
  static const _storagePrefix = 'lunzera_order_notices_';
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  bool _unreadOnly = false;
  String _categoryFilter = 'all';
  final Set<String> _openingNoticeKeys = <String>{}; // V0.50 tap guard

  static const _categoryLabels = {
    'all': 'الكل',
    'order': 'الطلبات',
    'delivery': 'التوصيل',
    'payment': 'الدفع'
  };
  static const _deliveryStatuses = {
    'out_for_delivery',
    'shipped',
    'ready_for_delivery',
    'delivered',
    'failed_delivery'
  };
  String _categoryOf(Map<String, dynamic> notice) {
    final explicit = (notice['category'] ?? '').toString();
    if (_categoryLabels.containsKey(explicit) && explicit != 'all')
      return explicit;
    final status = (notice['status'] ?? '').toString();
    if (_deliveryStatuses.contains(status)) return 'delivery';
    return 'order';
  }

  IconData _categoryIcon(Map<String, dynamic> notice) {
    switch (_categoryOf(notice)) {
      case 'delivery':
        return Icons.local_shipping_outlined;
      case 'payment':
        return Icons.payments_outlined;
      default:
        return Icons.shopping_bag_outlined;
    }
  }

  @override
  void initState() {
    super.initState();
    loadInbox();
  }

  Future<void> loadInbox() async {
    setState(() => _loading = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final rows = <Map<String, dynamic>>[];
      for (final key
          in prefs.getKeys().where((k) => k.startsWith(_storagePrefix))) {
        final orderId = key.substring(_storagePrefix.length);
        final raw = prefs.getString(key);
        if (raw == null) continue;
        try {
          final decoded = jsonDecode(raw);
          if (decoded is List) {
            for (final entry in decoded.whereType<Map>()) {
              rows.add({
                ...Map<String, dynamic>.from(entry),
                'orderId': orderId,
                '_storageKey': key
              });
            }
          }
        } catch (_) {
          /* Skip malformed order history without failing the inbox. */
        }
      }
      rows.sort((a, b) {
        final ad = DateTime.tryParse((a['createdAt'] ?? '').toString()) ??
            DateTime.fromMillisecondsSinceEpoch(0);
        final bd = DateTime.tryParse((b['createdAt'] ?? '').toString()) ??
            DateTime.fromMillisecondsSinceEpoch(0);
        return bd.compareTo(ad);
      });
      if (mounted)
        setState(() {
          _items = rows;
          _loading = false;
        });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<Map<String, dynamic>> get visibleItems => _items
      .where((n) =>
          (!_unreadOnly || n['read'] != true) &&
          (_categoryFilter == 'all' || _categoryOf(n) == _categoryFilter))
      .toList();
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
      final list = entry.value.map((n) {
        final copy = Map<String, dynamic>.from(n)..['read'] = true;
        copy.remove('orderId');
        copy.remove('_storageKey');
        return copy;
      }).toList();
      await prefs.setString(entry.key, jsonEncode(list));
    }
    await loadInbox();
  }

  Future<void> clearInbox() async {
    final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: const Text('مسح سجل الإشعارات؟'),
              content: const Text(
                  'سيتم حذف التنبيهات المحلية من جميع الطلبات على هذا الجهاز.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('إلغاء')),
                FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('مسح'))
              ],
            ));
    if (confirm != true) return;
    final prefs = await SharedPreferences.getInstance();
    for (final key in prefs
        .getKeys()
        .where((k) => k.startsWith(_storagePrefix))
        .toList()) {
      await prefs.remove(key);
    }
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
                    : (item['createdAt'] ?? '') ==
                            (notice['createdAt'] ?? '') &&
                        (item['status'] ?? '') == (notice['status'] ?? '');
                if (matches) return {...item, 'read': true};
              }
              return entry;
            }).toList();
            await prefs.setString(storageKey, jsonEncode(updated));
          }
        }
      } catch (_) {
        /* Keep navigation working if local read-state update fails. */
      }
      if (!mounted) return;
      await Navigator.push(
          context,
          MaterialPageRoute(
              builder: (_) => OrderDetailsPage(orderId: orderId)));
      await loadInbox();
    } finally {
      _openingNoticeKeys.remove(tapKey);
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('مركز الإشعارات'), actions: [
          IconButton(
              tooltip: 'إعدادات الإشعارات',
              onPressed: () async {
                await Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => const NotificationPreferencesPage()));
                await loadInbox();
              },
              icon: const Icon(Icons.settings_outlined)),
          IconButton(
              tooltip: 'تعليم الكل كمقروء',
              onPressed: unreadCount == 0 ? null : markAllRead,
              icon: const Icon(Icons.done_all)),
          IconButton(
              tooltip: 'مسح السجل',
              onPressed: _items.isEmpty ? null : clearInbox,
              icon: const Icon(Icons.delete_outline)),
        ]),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(children: [
                Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: Row(children: [
                      Expanded(
                          child: Text('${_items.length} تنبيه في السجل',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w600))),
                      if (unreadCount > 0)
                        Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                                color: const Color(0xFFC21868),
                                borderRadius: BorderRadius.circular(20)),
                            child: Text('$unreadCount غير مقروء',
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold))),
                      FilterChip(
                          label: const Text('غير مقروء فقط'),
                          selected: _unreadOnly,
                          onSelected: (v) => setState(() => _unreadOnly = v)),
                    ])),
                SizedBox(
                    height: 44,
                    child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        children: _categoryLabels.entries
                            .map((entry) => Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 3),
                                child: ChoiceChip(
                                    label: Text(entry.value),
                                    selected: _categoryFilter == entry.key,
                                    onSelected: (_) => setState(
                                        () => _categoryFilter = entry.key))))
                            .toList())),
                Expanded(
                    child: visibleItems.isEmpty
                        ? Center(
                            child: Text(_unreadOnly
                                ? 'لا توجد تنبيهات غير مقروءة.'
                                : 'لا توجد إشعارات بعد.'))
                        : RefreshIndicator(
                            onRefresh: loadInbox,
                            child: ListView.builder(
                              padding: const EdgeInsets.all(12),
                              itemCount: visibleItems.length,
                              itemBuilder: (context, index) {
                                final n = visibleItems[index];
                                final isRead = n['read'] == true;
                                return Card(
                                    color:
                                        isRead ? null : const Color(0xFFFFF3F8),
                                    child: ListTile(
                                      leading: Icon(_categoryIcon(n),
                                          color: isRead
                                              ? Colors.black38
                                              : const Color(0xFFC21868)),
                                      title: Text(
                                          (n['message'] ?? 'تحديث حالة الطلب')
                                              .toString(),
                                          style: TextStyle(
                                              fontWeight: isRead
                                                  ? FontWeight.normal
                                                  : FontWeight.bold)),
                                      subtitle: Text(
                                          '${_categoryLabels[_categoryOf(n)] ?? 'الطلبات'} · طلب ${n['orderId']} · ${timelineDateLabel((n['createdAt'] ?? '').toString())}'),
                                      trailing: const Icon(Icons.chevron_left),
                                      onTap: () => openNotice(n),
                                    ));
                              },
                            ))),
              ]),
      ));
}

class MyOrdersPage extends StatefulWidget {
  const MyOrdersPage({super.key});
  @override
  State<MyOrdersPage> createState() => _MyOrdersPageState();
}

class _MyOrdersPageState extends State<MyOrdersPage> {
  List<Map<String, dynamic>> orders = [];
  bool busy = true;
  String? error;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final r = await http
          .get(Uri.parse('$apiBaseUrl/orders/my'), headers: customerHeaders())
          .timeout(const Duration(seconds: 45));
      final d = jsonDecode(r.body);
      if (r.statusCode != 200)
        throw Exception(d['message'] ?? 'تعذر تحميل الطلبات');
      if (mounted)
        setState(() => orders = (d['orders'] as List? ?? [])
            .map((x) => Map<String, dynamic>.from(x))
            .toList());
    } catch (e) {
      if (mounted)
        setState(() => error = e.toString().replaceFirst('Exception: ', ''));
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: const Text('طلباتي')),
          body: RefreshIndicator(
            onRefresh: load,
            child: busy
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (error != null)
                        Card(
                            child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Icon(Icons.cloud_off_outlined,
                                          color: Colors.red),
                                      const SizedBox(height: 8),
                                      Text(error!,
                                          style: const TextStyle(
                                              color: Colors.red)),
                                      TextButton.icon(
                                          onPressed: load,
                                          icon: const Icon(Icons.refresh),
                                          label: const Text('إعادة المحاولة'))
                                    ]))),
                      if (orders.isEmpty && error == null)
                        Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 24, vertical: 56),
                            child: Column(children: [
                              Icon(Icons.receipt_long_outlined,
                                  size: 56,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .primary
                                      .withValues(alpha: .7)),
                              const SizedBox(height: 14),
                              const Text('لا توجد طلبات حتى الآن',
                                  style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w900)),
                              const SizedBox(height: 6),
                              Text('ستظهر مشترياتك هنا لتتابعي حالتها بسهولة.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurface
                                          .withValues(alpha: .62))),
                            ])),
                      ...orders.map((o) => Card(
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                      builder: (_) => OrderDetailsPage(
                                          orderId: o['id'].toString()))),
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Expanded(
                                              child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                Text(
                                                    'طلب ${o['orderNumber'] ?? ''}',
                                                    style: const TextStyle(
                                                        fontWeight:
                                                            FontWeight.w900,
                                                        fontSize: 16)),
                                                const SizedBox(height: 4),
                                                Text(
                                                    'التاريخ: ${o['createdAt'] ?? ''}',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                        fontSize: 11,
                                                        color: Theme.of(context)
                                                            .colorScheme
                                                            .onSurface
                                                            .withValues(
                                                                alpha: .58))),
                                              ])),
                                          const SizedBox(width: 8),
                                          Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 10,
                                                      vertical: 6),
                                              decoration: BoxDecoration(
                                                  color: Theme.of(context)
                                                      .colorScheme
                                                      .primary
                                                      .withValues(alpha: .10),
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                          999)),
                                              child: Text(
                                                  orderStatusArabic(
                                                      (o['status'] ?? '')
                                                          .toString()),
                                                  style: TextStyle(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      color: Theme.of(context)
                                                          .colorScheme
                                                          .primary))),
                                        ]),
                                    const SizedBox(height: 14),
                                    Row(children: [
                                      Expanded(
                                          child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                            Text('الإجمالي',
                                                style: TextStyle(
                                                    fontSize: 11,
                                                    color: Theme.of(context)
                                                        .colorScheme
                                                        .onSurface
                                                        .withValues(
                                                            alpha: .58))),
                                            Text(
                                                formatLyd(
                                                    (o['totalLyd'] as num? ?? 0)
                                                        .toDouble()),
                                                style: TextStyle(
                                                    fontWeight: FontWeight.w900,
                                                    fontSize: 16,
                                                    color: Theme.of(context)
                                                        .colorScheme
                                                        .primary)),
                                          ])),
                                      Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 10, vertical: 7),
                                          decoration: BoxDecoration(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .surfaceContainerHighest,
                                              borderRadius:
                                                  BorderRadius.circular(12)),
                                          child: Text(
                                              (o['paymentStatus'] == 'paid')
                                                  ? 'مدفوع'
                                                  : 'الدفع عند الاستلام',
                                              style: const TextStyle(
                                                  fontSize: 11,
                                                  fontWeight:
                                                      FontWeight.w700))),
                                      const SizedBox(width: 4),
                                      Icon(Icons.arrow_back_ios_new_rounded,
                                          size: 15,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurface
                                              .withValues(alpha: .45)),
                                    ]),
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
  @override
  State<OrderDetailsPage> createState() => _OrderDetailsPageState();
}

class _OrderDetailsPageState extends State<OrderDetailsPage> {
  static const _deliveryStatuses = {
    'out_for_delivery',
    'shipped',
    'ready_for_delivery',
    'delivered',
    'failed_delivery'
  };
  Map<String, dynamic>? order;
  List<Map<String, dynamic>> timeline = [];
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

  static const _terminalOrderStatuses = {
    'delivered',
    'cancelled',
    'failed_delivery'
  };
  // V0.58: adaptive polling; retries slow down during outages to avoid network hammering.
  static const _trackingRetryPolicy = TrackingRetryPolicy();
  static const _trackingResponseClassifier = TrackingResponseClassifier();
  void _scheduleTrackingPoll({bool retry = false, Duration? delayOverride}) {
    if (!mounted ||
        _trackingSessionExpired ||
        _trackingAccessDenied ||
        _terminalOrderStatuses.contains(
            (trackingStatus ?? order?['status'] ?? '').toString())) return;
    _trackingPollController.schedule(
        retry: retry, delayOverride: delayOverride);
  }

  @override
  void initState() {
    super.initState();
    _trackingPollController = TrackingPollController(
      onPoll: () => refreshTracking(silent: true),
      isActive: () =>
          mounted &&
          !_trackingSessionExpired &&
          !_trackingAccessDenied &&
          !_terminalOrderStatuses
              .contains((trackingStatus ?? order?['status'] ?? '').toString()),
      delayForAttempt: _trackingRetryPolicy.delayForAttempt,
      nextAttempt: _trackingRetryPolicy.nextAttempt,
    );
    _listenForConnectivityRecovery();
    loadOrderNotices();
    // refreshTracking owns its next timer, including Retry-After/backoff;
    // do not add a second default timer after the initial load.
    load();
  }

  @override
  void dispose() {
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
        _recordTrackingDiagnostic(
            'CONNECTIVITY', 'تعذر قراءة حالة اتصال الشبكة');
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
      _recordTrackingDiagnostic('OFFLINE', 'انقطع اتصال الشبكة؛ انتظار عودته');
      return;
    }
    if (recovered) {
      _recordTrackingDiagnostic('ONLINE', 'عاد اتصال الشبكة؛ طلب تحديث فوري');
      if (!_trackingSessionExpired &&
          !_trackingAccessDenied &&
          !_terminalOrderStatuses.contains(
              (trackingStatus ?? order?['status'] ?? '').toString())) {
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
        final items = decoded
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        setState(() {
          orderNotices = items;
          _statusNoticesShown.addAll(items
              .map((e) => (e['status'] ?? '').toString())
              .where((s) => s.isNotEmpty));
        });
      }
    } catch (_) {/* Corrupt local history should not block tracking. */}
  }

  Future<void> saveOrderNotices() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_noticeStorageKey, jsonEncode(orderNotices));
    } catch (_) {/* Best-effort persistence. */}
  }

  Future<void> markOrderNoticesRead() async {
    if (!orderNotices.any((notice) => notice['read'] != true)) return;
    setState(() {
      orderNotices =
          orderNotices.map((notice) => {...notice, 'read': true}).toList();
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
      'message': 'تحديث الطلب: ${orderStatusArabic(status)}',
      'createdAt': DateTime.now().toIso8601String(),
      'read': false,
    };
    setState(() {
      orderNotices = [notice, ...orderNotices].take(30).toList();
    });
    saveOrderNotices();
    SharedPreferences.getInstance().then((prefs) {
      final preferenceKey = category == 'delivery'
          ? 'lunzera_notify_delivery'
          : 'lunzera_notify_order';
      final categoryEnabled = prefs.getBool(preferenceKey) ?? true;
      final statusEnabled =
          prefs.getBool('lunzera_notify_status_$status') ?? true;
      final isQuiet = _NoticeQuietHours.active(prefs);
      if (categoryEnabled && statusEnabled && !isQuiet) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
              content: Text(notice['message'] as String),
              duration: const Duration(seconds: 4)));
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
      final response = await _trackingApi.fetch(
          Uri.parse('$apiBaseUrl/orders/${widget.orderId}/tracking'),
          headers: customerHeaders());
      final data = apiResponseData(response);
      if (response.statusCode == 200 && data['tracking'] is Map) {
        final t = Map<String, dynamic>.from(data['tracking'] as Map);
        final newTimeline = (t['timeline'] as List? ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        final newStatus = (t['status'] ?? '').toString();
        final previousStatus =
            (trackingStatus ?? order?['status'] ?? '').toString();
        if (mounted)
          setState(() {
            timeline = newTimeline;
            trackingStatus = newStatus.isEmpty ? trackingStatus : newStatus;
            courierLocation = t['courierLocation'] is Map
                ? Map<String, dynamic>.from(t['courierLocation'] as Map)
                : null;
            orderDestination = t['destination'] is Map
                ? Map<String, dynamic>.from(t['destination'] as Map)
                : null;
            trackingUpdatedAt = DateTime.now();
            trackingConnectionAvailable = true;
            trackingLastSuccessAt = DateTime.now();
            timelineError = null;
          });
        _trackingAccessDenied = false;
        requestSucceeded = true;
        _recordTrackingDiagnostic('200', 'نجح تحديث بيانات التتبع');
        // Initial load is silent; persist notices only after a genuine status transition.
        if (mounted &&
            newStatus.isNotEmpty &&
            previousStatus.isNotEmpty &&
            newStatus != previousStatus) {
          recordOrderNotice(newStatus);
        }
        if (_terminalOrderStatuses.contains(newStatus))
          _trackingPollController.cancel();
      } else {
        // Retry only failures that may recover without changing user input/session.
        final responseKind =
            _trackingResponseClassifier.classify(response.statusCode);
        if (responseKind == TrackingResponseKind.authenticationRequired) {
          await handleExpiredSession(response);
          retryTracking = false;
          _trackingPollController.cancel();
          _trackingSessionExpired = true;
          _recordTrackingDiagnostic(
              'AUTH', 'انتهت جلسة العميل؛ أُوقفت المحاولات التلقائية');
        } else if (responseKind == TrackingResponseKind.accessDenied) {
          retryTracking = false;
          _trackingAccessDenied = true;
          _trackingPollController.cancel();
          _recordTrackingDiagnostic(
              '403', 'رفض الخادم صلاحية الوصول إلى بيانات التتبع');
        } else {
          retryTracking = responseKind == TrackingResponseKind.retryableFailure;
          if (retryTracking && response.statusCode == 429) {
            serverRetryAfter =
                _trackingRetryPolicy.retryAfterDelay(response.headers);
            if (serverRetryAfter != null) {
              _recordTrackingDiagnostic('RETRY_AFTER',
                  'تم احترام مهلة الخادم: ${serverRetryAfter!.inSeconds} ثانية');
            }
          }
        }
        _recordTrackingDiagnostic(
            response.statusCode.toString(), trackingFailureMessage(response));
        if (mounted)
          setState(() {
            trackingConnectionAvailable = false;
            if (!silent ||
                response.statusCode == 401 ||
                response.statusCode == 403) {
              timelineError = response.statusCode == 401
                  ? 'انتهت جلسة الدخول. سجّلي الدخول مجدداً لاستئناف متابعة الطلب.'
                  : response.statusCode == 403
                      ? 'لا تملكين صلاحية الوصول إلى بيانات تتبع هذا الطلب.'
                      : trackingFailureMessage(response);
            }
          });
      }
    } on TimeoutException {
      _networkRecoveryGate.markUnavailable();
      _recordTrackingDiagnostic('TIMEOUT', 'انتهت مهلة الاتصال (12 ثانية)');
      if (mounted)
        setState(() {
          trackingConnectionAvailable = false;
          if (!silent)
            timelineError =
                'انتهت مهلة الاتصال بخدمة التتبع. ستتم المحاولة تلقائياً.';
        });
    } catch (error) {
      // Only transport failures prove device connectivity is unavailable.
      final isTransportFailure = error is http.ClientException;
      if (isTransportFailure) _networkRecoveryGate.markUnavailable();
      _recordTrackingDiagnostic(
          isTransportFailure ? 'NETWORK' : 'TRACKING_ERROR',
          'تعذر إكمال طلب التتبع (${error.runtimeType})');
      if (mounted)
        setState(() {
          trackingConnectionAvailable = false;
          if (!silent)
            timelineError =
                'تعذر تحديث بيانات التتبع. ستتم المحاولة وفق سياسة إعادة المحاولة.';
        });
    } finally {
      _trackingRequestInFlight = false;
      if (mounted && !silent) setState(() => trackingLoading = false);
      if (mounted &&
          !_terminalOrderStatuses.contains(
              (trackingStatus ?? order?['status'] ?? '').toString())) {
        if (_trackingRefreshOnRecovery &&
            !requestSucceeded &&
            !_trackingSessionExpired &&
            !_trackingAccessDenied) {
          _trackingRefreshOnRecovery = false;
          _trackingPollController.cancel();
          Future<void>.microtask(() => refreshTracking(silent: true));
        } else if (!_trackingSessionExpired &&
            !_trackingAccessDenied &&
            (requestSucceeded || retryTracking)) {
          _trackingRefreshOnRecovery = false;
          _scheduleTrackingPoll(
              retry: !requestSucceeded, delayOverride: serverRetryAfter);
        } else {
          _trackingRefreshOnRecovery = false;
          _trackingPollController.cancel();
        }
      }
    }
  }

  Future<void> load() async {
    if (!mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final r = await http
          .get(Uri.parse('$apiBaseUrl/orders/my/${widget.orderId}'),
              headers: customerHeaders())
          .timeout(const Duration(seconds: 45));
      if (r.statusCode == 401) {
        await handleExpiredSession(r);
        _trackingSessionExpired = true;
        throw Exception(
            'انتهت جلسة الدخول. سجّلي الدخول مجدداً لعرض تفاصيل الطلب.');
      }
      if (r.statusCode == 403)
        throw Exception('لا تملكين صلاحية الوصول إلى هذا الطلب.');
      final d = apiResponseData(r);
      if (r.statusCode != 200 || d['order'] == null)
        throw Exception(d['message'] ?? 'تعذر تحميل تفاصيل الطلب');
      if (mounted)
        setState(() => order = Map<String, dynamic>.from(d['order'] as Map));
      // Reuse the guarded refresh pipeline for initial and periodic tracking.
      await refreshTracking(silent: true);
    } catch (e) {
      if (mounted)
        setState(() => error = e.toString().replaceFirst('Exception: ', ''));
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _resumeSessionAndReload() async {
    await Navigator.push(
        context, MaterialPageRoute(builder: (_) => const AuthPage()));
    if (!mounted || !CustomerSession.isLoggedIn) return;
    setState(() {
      _trackingSessionExpired = false;
      _trackingAccessDenied = false;
      timelineError = null;
      error = null;
    });
    await load();
  }

  // V0.52: Visual order progress with terminal-state handling and event timestamps.
  Widget _buildOrderProgress() {
    final current = (trackingStatus ?? order?['status'] ?? '').toString();
    const steps = <Map<String, String>>[
      {'status': 'pending', 'label': 'قيد المراجعة'},
      {'status': 'confirmed', 'label': 'تم التأكيد'},
      {'status': 'preparing', 'label': 'قيد التجهيز'},
      {'status': 'ready_for_delivery', 'label': 'جاهز للتسليم'},
      {'status': 'out_for_delivery', 'label': 'في الطريق'},
      {'status': 'delivered', 'label': 'تم التسليم'},
    ];
    final normalized = current == 'processing'
        ? 'preparing'
        : current == 'shipped'
            ? 'out_for_delivery'
            : current;
    final terminal =
        normalized == 'cancelled' || normalized == 'failed_delivery';
    final currentIndex =
        steps.indexWhere((step) => step['status'] == normalized);
    DateTime? latestTimelineAt;
    for (final event in timeline) {
      final parsed = DateTime.tryParse((event['createdAt'] ?? '').toString());
      if (parsed != null &&
          (latestTimelineAt == null || parsed.isAfter(latestTimelineAt))) {
        latestTimelineAt = parsed;
      }
    }
    final elapsedSinceEvent = latestTimelineAt == null
        ? null
        : DateTime.now().difference(latestTimelineAt).isNegative
            ? Duration.zero
            : DateTime.now().difference(latestTimelineAt);
    String elapsedLabel(Duration elapsed) {
      if (elapsed.inMinutes < 1) return 'منذ أقل من دقيقة';
      if (elapsed.inMinutes < 60) return 'منذ ${elapsed.inMinutes} دقيقة';
      final hours = elapsed.inHours;
      final minutes = elapsed.inMinutes.remainder(60);
      return minutes == 0
          ? 'منذ $hours ساعة'
          : 'منذ $hours ساعة و$minutes دقيقة';
    }

    final trackingIsStale = !terminal &&
        elapsedSinceEvent != null &&
        elapsedSinceEvent.inMinutes >= 45;
    String? eventDate(String status) {
      for (final event in timeline) {
        final eventStatus =
            (event['toStatus'] ?? event['status'] ?? event['type'] ?? '')
                .toString();
        final normalizedEvent = eventStatus == 'processing'
            ? 'preparing'
            : eventStatus == 'shipped'
                ? 'out_for_delivery'
                : eventStatus;
        if (normalizedEvent == status && event['createdAt'] != null)
          return timelineDateLabel(event['createdAt']);
      }
      return null;
    }

    return Card(
        child: Padding(
            padding: const EdgeInsets.all(16),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('ملخص تقدم الطلب',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              if (terminal)
                Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                        color: normalized == 'cancelled'
                            ? const Color(0xFFFFF1F1)
                            : const Color(0xFFFFF8E8),
                        borderRadius: BorderRadius.circular(10)),
                    child: Row(children: [
                      Icon(
                          normalized == 'cancelled'
                              ? Icons.cancel_outlined
                              : Icons.warning_amber_rounded,
                          color: normalized == 'cancelled'
                              ? Colors.redAccent
                              : Colors.orange),
                      const SizedBox(width: 8),
                      Expanded(
                          child: Text(
                              normalized == 'cancelled'
                                  ? 'تم إلغاء الطلب — توقفت مراحل التنفيذ.'
                                  : 'تعذر التسليم — يحتاج الطلب إلى متابعة.',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600)))
                    ])),
              if (!terminal && currentIndex < 0)
                Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(
                        'حالة الطلب الحالية: ${orderStatusArabic(current)}')),
              if (!terminal && elapsedSinceEvent != null)
                Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(children: [
                      Icon(
                          trackingIsStale
                              ? Icons.hourglass_bottom_rounded
                              : Icons.schedule,
                          size: 15,
                          color: trackingIsStale
                              ? Colors.orange.shade800
                              : Colors.black45),
                      const SizedBox(width: 5),
                      Expanded(
                          child: Text(
                              'منذ آخر حركة: ${elapsedLabel(elapsedSinceEvent)}',
                              style: TextStyle(
                                  fontSize: 12,
                                  color: trackingIsStale
                                      ? Colors.orange.shade900
                                      : Colors.black54)))
                    ])),
              if (trackingIsStale)
                Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                        color: const Color(0xFFFFF8E8),
                        borderRadius: BorderRadius.circular(9)),
                    child: const Row(children: [
                      Icon(Icons.info_outline, color: Colors.orange, size: 18),
                      SizedBox(width: 7),
                      Expanded(
                          child: Text(
                              'لم يصل تحديث جديد منذ فترة. قد تكون بيانات التتبع متأخرة.',
                              style: TextStyle(
                                  fontSize: 12, color: Colors.black87)))
                    ])),
              ...steps.asMap().entries.map((entry) {
                final i = entry.key;
                final step = entry.value;
                final completed =
                    !terminal && currentIndex >= 0 && i < currentIndex;
                final active = !terminal && i == currentIndex;
                final upcoming =
                    terminal || currentIndex < 0 || i > currentIndex;
                final date = eventDate(step['status']!);
                final color = completed || active
                    ? const Color(0xFFC21868)
                    : Colors.black26;
                return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                          width: 26,
                          child: Column(children: [
                            Icon(
                                completed
                                    ? Icons.check_circle
                                    : active
                                        ? Icons.radio_button_checked
                                        : Icons.circle_outlined,
                                color: color,
                                size: 20),
                            if (i < steps.length - 1)
                              Container(
                                  width: 2,
                                  height: 28,
                                  margin: const EdgeInsets.only(top: 3),
                                  color: completed
                                      ? const Color(0x66C21868)
                                      : Colors.black12),
                          ])),
                      const SizedBox(width: 8),
                      Expanded(
                          child: Padding(
                              padding: const EdgeInsets.only(bottom: 9, top: 1),
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(step['label']!,
                                        style: TextStyle(
                                            fontWeight: active
                                                ? FontWeight.bold
                                                : FontWeight.normal,
                                            color: upcoming
                                                ? Colors.black54
                                                : Colors.black87)),
                                    if (date != null)
                                      Text(date,
                                          style: const TextStyle(
                                              fontSize: 11,
                                              color: Colors.black45)),
                                    if (active)
                                      const Text('المرحلة الحالية',
                                          style: TextStyle(
                                              fontSize: 11,
                                              color: Color(0xFFC21868))),
                                  ]))),
                    ]);
              }),
            ])));
  }

  String paymentLabel(String? p) => p == 'cash_on_delivery'
      ? 'الدفع عند الاستلام'
      : p == 'card_on_delivery'
          ? 'بطاقة عند الاستلام'
          : (p ?? 'غير محدد');
  Widget summaryRow(String label, dynamic value, {bool strong = false}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child:
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(label,
              style:
                  strong ? const TextStyle(fontWeight: FontWeight.bold) : null),
          Text(formatLyd((value as num? ?? 0).toDouble()),
              style: strong
                  ? const TextStyle(
                      fontWeight: FontWeight.bold, color: Color(0xFFC21868))
                  : null),
        ]),
      );
  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
            appBar: AppBar(title: const Text('تفاصيل الطلب')),
            body: busy
                ? const Center(child: CircularProgressIndicator())
                : error != null
                    ? Center(
                        child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(error!,
                                      textAlign: TextAlign.center,
                                      style:
                                          const TextStyle(color: Colors.red)),
                                  const SizedBox(height: 12),
                                  if (_trackingSessionExpired)
                                    FilledButton.icon(
                                        onPressed: _resumeSessionAndReload,
                                        icon: const Icon(Icons.login),
                                        label:
                                            const Text('تسجيل الدخول مجدداً'))
                                  else
                                    OutlinedButton.icon(
                                        onPressed: load,
                                        icon: const Icon(Icons.refresh),
                                        label: const Text('إعادة المحاولة')),
                                ])))
                    : RefreshIndicator(
                        onRefresh: load,
                        child: ListView(
                            padding: const EdgeInsets.all(16),
                            children: [
                              Card(
                                  child: Padding(
                                      padding: const EdgeInsets.all(16),
                                      child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                                'طلب ${order?['orderNumber'] ?? ''}',
                                                style: const TextStyle(
                                                    fontSize: 20,
                                                    fontWeight:
                                                        FontWeight.bold)),
                                            const SizedBox(height: 8),
                                            Chip(
                                                label: Text(orderStatusArabic(
                                                    (trackingStatus ??
                                                            order?['status'] ??
                                                            '')
                                                        .toString()))),
                                            Text(
                                                'تاريخ الطلب: ${order?['createdAt'] ?? ''}'),
                                            Text(
                                                'حالة الدفع: ${order?['paymentStatus'] == 'paid' ? 'مدفوع' : 'غير مدفوع'}'),
                                            Text(
                                                'طريقة الدفع: ${paymentLabel(order?['paymentMethod']?.toString())}'),
                                          ]))),
                              DeliveryOtpCard(
                                  apiBaseUrl: apiBaseUrl,
                                  orderId: widget.orderId,
                                  token: CustomerSession.token),
                              Row(children: [
                                Expanded(
                                    child: OutlinedButton.icon(
                                        onPressed: () => Navigator.push(
                                            context,
                                            MaterialPageRoute(
                                                builder: (_) => TrackingPage(
                                                    apiBaseUrl: apiBaseUrl,
                                                    token:
                                                        CustomerSession.token ??
                                                            '',
                                                    orderId: widget.orderId))),
                                        icon: const Icon(Icons.map_outlined),
                                        label: const Text(
                                            'تتبع مباشر ووقت الوصول'))),
                                const SizedBox(width: 10),
                                Expanded(
                                    child: OutlinedButton.icon(
                                        onPressed: () =>
                                            showReturnRequestDialog(
                                                context,
                                                apiBaseUrl,
                                                CustomerSession.token ?? '',
                                                widget.orderId),
                                        icon: const Icon(Icons.keyboard_return),
                                        label: const Text('إرجاع أو استبدال'))),
                              ]),
                              _buildOrderProgress(),
                              Card(
                                  child: Padding(
                                      padding: const EdgeInsets.all(16),
                                      child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            _CourierTrackingMap(
                                                location: courierLocation,
                                                destination: orderDestination),
                                            const Text('مراحل الطلب',
                                                style: TextStyle(
                                                    fontSize: 17,
                                                    fontWeight:
                                                        FontWeight.bold)),
                                            const SizedBox(height: 10),
                                            if (timelineError != null)
                                              Row(children: [
                                                Expanded(
                                                    child: Text(timelineError!,
                                                        style: const TextStyle(
                                                            color: Colors
                                                                .black54))),
                                                if (!_trackingSessionExpired)
                                                  TextButton(
                                                      onPressed: () =>
                                                          refreshTracking(),
                                                      child:
                                                          const Text('إعادة'))
                                              ]),
                                            if (_trackingSessionExpired)
                                              Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                          bottom: 10),
                                                  child: SizedBox(
                                                      width: double.infinity,
                                                      child: FilledButton.icon(
                                                        onPressed:
                                                            _resumeSessionAndReload,
                                                        icon: const Icon(
                                                            Icons.login),
                                                        label: const Text(
                                                            'تسجيل الدخول لاستئناف التتبع'),
                                                      ))),
                                            if (trackingUpdatedAt != null)
                                              Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                          bottom: 8),
                                                  child: Row(children: [
                                                    const Icon(Icons.sync,
                                                        size: 14,
                                                        color: Colors.black45),
                                                    const SizedBox(width: 5),
                                                    Expanded(
                                                        child: Text(
                                                            'آخر تحديث: ${timelineDateLabel(trackingUpdatedAt!.toIso8601String())}',
                                                            style: const TextStyle(
                                                                fontSize: 12,
                                                                color: Colors
                                                                    .black45))),
                                                    if (trackingLoading)
                                                      const SizedBox(
                                                          width: 14,
                                                          height: 14,
                                                          child:
                                                              CircularProgressIndicator(
                                                                  strokeWidth:
                                                                      2))
                                                  ])),
                                            if (!const bool.fromEnvironment(
                                                    'dart.vm.product') &&
                                                trackingConnectionAvailable !=
                                                    null)
                                              Container(
                                                  margin: const EdgeInsets.only(
                                                      bottom: 10),
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 10,
                                                      vertical: 9),
                                                  decoration: BoxDecoration(
                                                      color:
                                                          trackingConnectionAvailable ==
                                                                  true
                                                              ? const Color(
                                                                  0xFFEAF7EF)
                                                              : const Color(
                                                                  0xFFFFF2E5),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              9)),
                                                  child: Row(children: [
                                                    Icon(
                                                        trackingConnectionAvailable ==
                                                                true
                                                            ? Icons
                                                                .cloud_done_outlined
                                                            : Icons
                                                                .cloud_off_outlined,
                                                        size: 18,
                                                        color:
                                                            trackingConnectionAvailable ==
                                                                    true
                                                                ? Colors.green
                                                                    .shade700
                                                                : Colors.orange
                                                                    .shade800),
                                                    const SizedBox(width: 7),
                                                    Expanded(
                                                        child: Text(
                                                            trackingConnectionAvailable ==
                                                                    true
                                                                ? 'اتصال متابعة الطلب يعمل — GPS له حالة مستقلة'
                                                                : 'تعذر الاتصال بخدمة التتبع — آخر موقع GPS قد لا يعكس الوضع الحالي',
                                                            style:
                                                                const TextStyle(
                                                                    fontSize:
                                                                        12))),
                                                    if (trackingLastSuccessAt !=
                                                        null)
                                                      Text(
                                                          'آخر نجاح: ${timelineDateLabel(trackingLastSuccessAt!.toIso8601String())}',
                                                          style:
                                                              const TextStyle(
                                                                  fontSize: 10,
                                                                  color: Colors
                                                                      .black54))
                                                  ])),
                                            if (!const bool.fromEnvironment(
                                                    'dart.vm.product') &&
                                                _trackingDiagnostics.isNotEmpty)
                                              Align(
                                                  alignment:
                                                      Alignment.centerRight,
                                                  child: TextButton.icon(
                                                    onPressed: () => setState(() =>
                                                        _trackingDiagnosticsExpanded =
                                                            !_trackingDiagnosticsExpanded),
                                                    icon: Icon(
                                                        _trackingDiagnosticsExpanded
                                                            ? Icons.expand_less
                                                            : Icons.expand_more,
                                                        size: 18),
                                                    label: Text(
                                                        _trackingDiagnosticsExpanded
                                                            ? 'إخفاء سجل التشخيص'
                                                            : 'سجل تشخيص محلي (${_trackingDiagnostics.length})'),
                                                  )),
                                            if (!const bool.fromEnvironment(
                                                    'dart.vm.product') &&
                                                _trackingDiagnosticsExpanded)
                                              Container(
                                                  margin: const EdgeInsets.only(
                                                      bottom: 8),
                                                  padding:
                                                      const EdgeInsets.all(10),
                                                  decoration: BoxDecoration(
                                                      color: const Color(
                                                          0xFFF6F6F6),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              8)),
                                                  child: Column(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .start,
                                                      children: _trackingDiagnostics
                                                          .map((entry) => Padding(
                                                              padding: const EdgeInsets.only(bottom: 6),
                                                              child: Text('${timelineDateLabel(entry['time'] ?? '')} · ${entry['code']} — ${entry['message']}', style: const TextStyle(fontSize: 11, color: Colors.black54))))
                                                          .toList())),
                                            if (timeline.isEmpty &&
                                                timelineError == null)
                                              const Text(
                                                  'لا توجد تحديثات إضافية حتى الآن.'),
                                            ...timeline
                                                .asMap()
                                                .entries
                                                .map((entry) {
                                              final index = entry.key;
                                              final event = entry.value;
                                              final date = timelineDateLabel(
                                                  event['createdAt']);
                                              final note = (event['note'] ?? '')
                                                  .toString();
                                              final isLatest =
                                                  index == timeline.length - 1;
                                              final eventType =
                                                  (event['type'] ?? '')
                                                      .toString();
                                              final eventIcon = eventType ==
                                                      'assigned'
                                                  ? Icons
                                                      .assignment_ind_outlined
                                                  : eventType == 'accepted'
                                                      ? Icons.person_outline
                                                      : (event['toStatus'] ??
                                                                      eventType)
                                                                  .toString() ==
                                                              'delivered'
                                                          ? Icons.check_circle
                                                          : (event['toStatus'] ??
                                                                          eventType)
                                                                      .toString() ==
                                                                  'out_for_delivery'
                                                              ? Icons
                                                                  .local_shipping_outlined
                                                              : (event['toStatus'] ??
                                                                              eventType)
                                                                          .toString() ==
                                                                      'failed_delivery'
                                                                  ? Icons
                                                                      .warning_amber_rounded
                                                                  : Icons
                                                                      .radio_button_checked;
                                              return Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        vertical: 5),
                                                child: Row(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      SizedBox(
                                                          width: 28,
                                                          child:
                                                              Column(children: [
                                                            Icon(eventIcon,
                                                                color: isLatest
                                                                    ? const Color(
                                                                        0xFFC21868)
                                                                    : Colors
                                                                        .black38,
                                                                size: 21),
                                                            if (index <
                                                                timeline.length -
                                                                    1)
                                                              Container(
                                                                  width: 2,
                                                                  height: 38,
                                                                  margin:
                                                                      const EdgeInsets
                                                                          .only(
                                                                          top:
                                                                              3),
                                                                  color: Colors
                                                                      .black12),
                                                          ])),
                                                      const SizedBox(width: 8),
                                                      Expanded(
                                                          child: Container(
                                                        padding:
                                                            const EdgeInsets
                                                                .symmetric(
                                                                horizontal: 11,
                                                                vertical: 9),
                                                        decoration:
                                                            BoxDecoration(
                                                          color: isLatest
                                                              ? const Color(
                                                                  0xFFFFF1F7)
                                                              : Colors
                                                                  .transparent,
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(10),
                                                          border: isLatest
                                                              ? Border.all(
                                                                  color: const Color(
                                                                      0x33C21868))
                                                              : null,
                                                        ),
                                                        child: Column(
                                                            crossAxisAlignment:
                                                                CrossAxisAlignment
                                                                    .start,
                                                            children: [
                                                              Row(children: [
                                                                Expanded(
                                                                    child: Text(
                                                                        orderTimelineLabel(
                                                                            event),
                                                                        style: TextStyle(
                                                                            fontWeight: isLatest
                                                                                ? FontWeight.bold
                                                                                : FontWeight.w600))),
                                                                if (isLatest)
                                                                  const Text(
                                                                      'آخر تحديث',
                                                                      style: TextStyle(
                                                                          fontSize:
                                                                              11,
                                                                          color: Color(
                                                                              0xFFC21868),
                                                                          fontWeight:
                                                                              FontWeight.w600)),
                                                              ]),
                                                              if (note
                                                                  .isNotEmpty)
                                                                Padding(
                                                                    padding: const EdgeInsets
                                                                        .only(
                                                                        top: 3),
                                                                    child: Text(
                                                                        note,
                                                                        style: const TextStyle(
                                                                            color:
                                                                                Colors.black54))),
                                                              if (date
                                                                  .isNotEmpty)
                                                                Padding(
                                                                    padding: const EdgeInsets
                                                                        .only(
                                                                        top: 4),
                                                                    child: Text(
                                                                        date,
                                                                        style: const TextStyle(
                                                                            fontSize:
                                                                                12,
                                                                            color:
                                                                                Colors.black45))),
                                                            ]),
                                                      )),
                                                    ]),
                                              );
                                            }),
                                          ]))),
                              if (orderNotices.isNotEmpty)
                                Card(
                                    child: Padding(
                                        padding: const EdgeInsets.all(16),
                                        child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(children: [
                                                const Icon(
                                                    Icons
                                                        .notifications_active_outlined,
                                                    color: Color(0xFFC21868)),
                                                const SizedBox(width: 8),
                                                const Expanded(
                                                    child: Text('تنبيهات الطلب',
                                                        style: TextStyle(
                                                            fontSize: 17,
                                                            fontWeight:
                                                                FontWeight
                                                                    .bold))),
                                                Text(
                                                    '${orderNotices.where((n) => n['read'] != true).length} غير مقروء',
                                                    style: const TextStyle(
                                                        fontSize: 12,
                                                        color: Colors.black54))
                                              ]),
                                              const SizedBox(height: 8),
                                              TextButton.icon(
                                                  onPressed: () {
                                                    final expand =
                                                        !noticesExpanded;
                                                    setState(() =>
                                                        noticesExpanded =
                                                            expand);
                                                    if (expand)
                                                      markOrderNoticesRead();
                                                  },
                                                  icon: Icon(noticesExpanded
                                                      ? Icons.expand_less
                                                      : Icons.expand_more),
                                                  label: Text(noticesExpanded
                                                      ? 'إخفاء التنبيهات'
                                                      : 'عرض التنبيهات')),
                                              if (noticesExpanded)
                                                ...orderNotices.map((notice) =>
                                                    Padding(
                                                        padding:
                                                            const EdgeInsets
                                                                .symmetric(
                                                                vertical: 6),
                                                        child: Row(
                                                            crossAxisAlignment:
                                                                CrossAxisAlignment
                                                                    .start,
                                                            children: [
                                                              Icon(
                                                                  notice['read'] ==
                                                                          true
                                                                      ? Icons
                                                                          .notifications_none
                                                                      : Icons
                                                                          .notifications,
                                                                  size: 18,
                                                                  color: notice[
                                                                              'read'] ==
                                                                          true
                                                                      ? Colors
                                                                          .black38
                                                                      : const Color(
                                                                          0xFFC21868)),
                                                              const SizedBox(
                                                                  width: 8),
                                                              Expanded(
                                                                  child: Column(
                                                                      crossAxisAlignment:
                                                                          CrossAxisAlignment
                                                                              .start,
                                                                      children: [
                                                                    Text(
                                                                        (notice['message'] ??
                                                                                'تحديث حالة الطلب')
                                                                            .toString(),
                                                                        style: TextStyle(
                                                                            fontWeight: notice['read'] == true
                                                                                ? FontWeight.normal
                                                                                : FontWeight.w600)),
                                                                    Text(
                                                                        timelineDateLabel((notice['createdAt'] ?? '')
                                                                            .toString()),
                                                                        style: const TextStyle(
                                                                            fontSize:
                                                                                12,
                                                                            color:
                                                                                Colors.black45))
                                                                  ])),
                                                            ]))),
                                            ]))),
                              Card(
                                  child: Padding(
                                      padding: const EdgeInsets.all(16),
                                      child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            const Text('المنتجات',
                                                style: TextStyle(
                                                    fontSize: 17,
                                                    fontWeight:
                                                        FontWeight.bold)),
                                            const SizedBox(height: 10),
                                            ...((order?['items'] as List? ?? [])
                                                .map((raw) {
                                              final item =
                                                  Map<String, dynamic>.from(
                                                      raw as Map);
                                              return Padding(
                                                  padding: const EdgeInsets
                                                      .symmetric(vertical: 8),
                                                  child: Row(children: [
                                                    Expanded(
                                                        child: Text(
                                                            '${item['productName']} × ${item['quantity']}')),
                                                    Text(formatLyd(
                                                        (item['lineTotalLyd']
                                                                    as num? ??
                                                                0)
                                                            .toDouble())),
                                                  ]));
                                            })),
                                          ]))),
                              Card(
                                  child: Padding(
                                      padding: const EdgeInsets.all(16),
                                      child: Column(children: [
                                        summaryRow('المجموع الفرعي',
                                            order?['subtotalLyd']),
                                        summaryRow('رسوم التوصيل',
                                            order?['deliveryFeeLyd']),
                                        summaryRow(
                                            'الخصم', order?['discountLyd']),
                                        const Divider(),
                                        summaryRow(
                                            'الإجمالي', order?['totalLyd'],
                                            strong: true),
                                      ]))),
                              if (order?['addressSnapshot'] != null)
                                Card(
                                    child: Padding(
                                        padding: const EdgeInsets.all(16),
                                        child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              const Text('عنوان التوصيل',
                                                  style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.bold)),
                                              const SizedBox(height: 8),
                                              Text(
                                                  '${(order!['addressSnapshot'] as Map)['label'] ?? 'عنوان التوصيل'}'),
                                              Text(
                                                  '${(order!['addressSnapshot'] as Map)['addressText'] ?? ''}'),
                                              if (((order!['addressSnapshot']
                                                              as Map)[
                                                          'buildingDetails'] ??
                                                      '')
                                                  .toString()
                                                  .isNotEmpty)
                                                Text((order!['addressSnapshot']
                                                            as Map)[
                                                        'buildingDetails']
                                                    .toString()),
                                            ]))),
                              if ((order?['couponCode'] ?? '')
                                  .toString()
                                  .isNotEmpty)
                                ListTile(
                                    title: const Text('كود الخصم'),
                                    subtitle:
                                        Text(order!['couponCode'].toString())),
                              if (order?['courierAccepted'] == true)
                                ListTile(
                                    leading: const Icon(
                                        Icons.chat_bubble_outline,
                                        color: Color(0xFFC21868)),
                                    title: const Text('محادثة المندوب'),
                                    subtitle: Text(
                                        'مراسلة ${order?['courier']?['name'] ?? 'المندوب'} المسند لطلبك'),
                                    trailing: const Icon(Icons.chevron_left),
                                    onTap: () => Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                            builder: (_) => LnmOrderChatPage(
                                                apiBaseUrl: apiBaseUrl,
                                                token: CustomerSession.token,
                                                orderId:
                                                    order!['id'].toString())))),
                              if ((order?['notes'] ?? '').toString().isNotEmpty)
                                ListTile(
                                    title: const Text('ملاحظات العميل'),
                                    subtitle: Text(order!['notes'].toString())),
                            ]))),
      );
}

void showSizeGuide(BuildContext context) {
  const rows = [
    ['صغير S', '86 سم', '66 سم'],
    ['متوسط M', '94 سم', '70 سم'],
    ['كبير L', '102 سم', '74 سم'],
    ['كبير جداً XL', '110 سم', '78 سم'],
  ];
  showModalBottomSheet(
    context: context,
    builder: (_) => Directionality(
      textDirection: TextDirection.rtl,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(children: [
                Icon(Icons.straighten),
                SizedBox(width: 8),
                Text('دليل المقاسات',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold))
              ]),
              const SizedBox(height: 6),
              const Text(
                  'القياسات تقريبية وقد تختلف بين المنتجات بمقدار 2–3 سم.',
                  style: TextStyle(fontSize: 12, color: Colors.black54)),
              const SizedBox(height: 14),
              Table(
                border: TableBorder.all(color: Colors.black12),
                defaultColumnWidth: const FlexColumnWidth(),
                children: [
                  const TableRow(children: [
                    Padding(
                        padding: EdgeInsets.all(9),
                        child: Text('المقاس',
                            style: TextStyle(fontWeight: FontWeight.bold))),
                    Padding(
                        padding: EdgeInsets.all(9),
                        child: Text('محيط الصدر',
                            style: TextStyle(fontWeight: FontWeight.bold))),
                    Padding(
                        padding: EdgeInsets.all(9),
                        child: Text('الطول',
                            style: TextStyle(fontWeight: FontWeight.bold))),
                  ]),
                  ...rows.map((r) => TableRow(
                      children: r
                          .map((c) => Padding(
                              padding: const EdgeInsets.all(9), child: Text(c)))
                          .toList())),
                ],
              ),
            ]),
      ),
    ),
  );
}

class ProductDetailPage extends StatefulWidget {
  final Product product;
  final bool isFavorite;
  final VoidCallback onFavorite;
  const ProductDetailPage(
      {super.key,
      required this.product,
      required this.isFavorite,
      required this.onFavorite});
  @override
  State<ProductDetailPage> createState() => _ProductDetailPageState();
}

class _ProductDetailPageState extends State<ProductDetailPage> {
  late bool favorite;
  int selectedQuantity = 1;
  int _imageIndex = 0;
  List<Map<String, dynamic>> variants = [];
  Map<String, dynamic>? selectedVariant;
  bool variantsLoading = false;
  String? variantsError;
  @override
  void initState() {
    super.initState();
    favorite = widget.isFavorite;
    loadVariants();
    // M1: حدث عرض منتج.
    LnmAnalytics.track('view',
        path: '/product', productId: widget.product.id);
  }

  Future<void> _setPriceAlert({bool restockOnly = false}) async {
    if (!CustomerSession.isLoggedIn) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('سجّل الدخول أولاً لتفعيل التنبيه.')));
      return;
    }
    double? value;
    if (restockOnly) {
      value = 0.001;
    } else {
      final target =
          TextEditingController(text: widget.product.price.toStringAsFixed(3));
      final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => Directionality(
                textDirection: TextDirection.rtl,
                child: AlertDialog(
                  title: const Text('تنبيه عند انخفاض السعر'),
                  content: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(
                        'السعر الحالي: ${widget.product.price.toStringAsFixed(3)} د.ل'),
                    const SizedBox(height: 10),
                    TextField(
                        controller: target,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                            labelText: 'نبهني عندما يصل إلى (د.ل)',
                            border: OutlineInputBorder())),
                  ]),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('إلغاء')),
                    FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('حفظ التنبيه')),
                  ],
                ),
              ));
      if (ok != true) return;
      value = double.tryParse(target.text.trim().replaceFirst(',', '.'));
      if (value == null || value <= 0 || value >= widget.product.price) {
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('أدخل سعراً أقل من السعر الحالي.')));
        return;
      }
    }
    try {
      final r = await http
          .post(Uri.parse('$apiBaseUrl/price-alerts'),
              headers: customerHeaders(),
              body: jsonEncode({
                'productId': widget.product.id,
                'targetPriceLyd': value,
                'notifyOnRestock': true
              }))
          .timeout(const Duration(seconds: 45));
      final d = jsonDecode(r.body) as Map<String, dynamic>;
      if (r.statusCode >= 300)
        throw Exception((d['message'] ?? 'تعذر حفظ التنبيه').toString());
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(restockOnly
                ? 'سننبهك عند عودة المنتج للمخزون.'
                : 'تم تفعيل تنبيه السعر.')));
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(e.toString().replaceFirst('Exception: ', ''))));
    }
  }

  Future<void> loadVariants() async {
    setState(() {
      variantsLoading = true;
      variantsError = null;
    });
    try {
      final response = await http
          .get(Uri.parse(
              '$apiBaseUrl/products/${widget.product.id}/available-variants'))
          .timeout(const Duration(seconds: 45));
      if (response.statusCode != 200)
        throw Exception('HTTP ${response.statusCode}');
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final loaded = (data['variants'] as List? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      if (mounted)
        setState(() {
          variants = loaded;
          selectedVariant = loaded.isNotEmpty ? loaded.first : null;
          variantsLoading = false;
        });
    } catch (_) {
      if (mounted)
        setState(() {
          variantsLoading = false;
          variantsError = 'تعذر تحميل خيارات المنتج.';
        });
    }
  }

  List<String> get variantColors => variants
      .map((v) => (v['colorName'] ?? '').toString().trim())
      .where((v) => v.isNotEmpty)
      .toSet()
      .toList();
  List<Map<String, dynamic>> get currentColorVariants =>
      selectedVariant == null ||
              (selectedVariant!['colorName'] ?? '').toString().isEmpty
          ? variants
          : variants
              .where((v) => v['colorName'] == selectedVariant!['colorName'])
              .toList();
  List<String> get variantSizes => currentColorVariants
      .map((v) => (v['sizeName'] ?? '').toString().trim())
      .where((v) => v.isNotEmpty)
      .toSet()
      .toList();
  int get variantStock =>
      (selectedVariant?['stockQuantity'] as num?)?.toInt() ?? 0;
  double get displayedPrice =>
      (selectedVariant?['priceLyd'] as num?)?.toDouble() ??
      widget.product.price;
  void selectColor(String color) {
    final matches = variants.where((v) => v['colorName'] == color).toList();
    if (matches.isNotEmpty) setState(() => selectedVariant = matches.first);
  }

  void selectSize(String size) {
    final matches =
        currentColorVariants.where((v) => v['sizeName'] == size).toList();
    if (matches.isNotEmpty) setState(() => selectedVariant = matches.first);
  }

  bool get _canAddToCart =>
      !variantsLoading &&
      variantsError == null &&
      (variants.isEmpty ||
          (selectedVariant != null && variantStock >= selectedQuantity));

  Future<void> _addToCart() async {
    final basePrice = (selectedVariant?['priceLyd'] as num?)?.toDouble() ??
        widget.product.price;
    final added = await LocalCart.add(
      widget.product,
      quantity: selectedQuantity,
      variant: selectedVariant,
      priceOverride: AppBrand.offerPrice(widget.product.id, basePrice),
    );
    if (mounted) {
      LnmTopToast.show(
          context,
          added
              ? 'تمت إضافة $selectedQuantity إلى السلة ✓'
              : 'الحد الأقصى 99 قطعة لكل خيار في السلة');
      if (added) {
        // M1: حدث إضافة منتج إلى السلة.
        LnmAnalytics.track('product_add', productId: widget.product.id,
            meta: {'quantity': selectedQuantity});
      }
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('تفاصيل المنتج'), actions: [
          IconButton(
              tooltip: 'تنبيه السعر',
              onPressed: _setPriceAlert,
              icon: const Icon(Icons.notifications_active_outlined)),
          IconButton(
              tooltip: 'مشاركة المنتج',
              onPressed: () => Share.share(
                  '${widget.product.name} — ${widget.product.price.toStringAsFixed(3)} د.ل\nمن متجر LUNZERA'),
              icon: const Icon(Icons.share_outlined)),
          IconButton(
              onPressed: () {
                widget.onFavorite();
                setState(() => favorite = !favorite);
              },
              icon: LnmAnimatedFavoriteButton(
                  active: favorite, onPressed: () {})),
        ]),
        body: ListView(padding: const EdgeInsets.only(bottom: 20), children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: Hero(
                tag: lnmProductHeroTag(widget.product.id),
                child: SizedBox(
                  height: 360,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(
                      color:
                          Theme.of(context).colorScheme.surfaceContainerHighest,
                      child: widget.product.images.isEmpty
                          ? Icon(Icons.shopping_bag_outlined,
                              size: 84,
                              color: Theme.of(context)
                                  .colorScheme
                                  .primary
                                  .withValues(alpha: .55))
                          : PageView.builder(
                              itemCount: widget.product.images.length,
                              onPageChanged: (index) =>
                                  setState(() => _imageIndex = index),
                              itemBuilder: (_, i) => Image.network(
                                mediaUrlOf(widget.product.images[i]),
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => const Center(
                                    child: Icon(Icons.broken_image_outlined,
                                        size: 56)),
                              ),
                            ),
                    ),
                    if (widget.product.images.length > 1)
                      Positioned(
                        bottom: 14,
                        left: 0,
                        right: 0,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: List.generate(
                              widget.product.images.length,
                              (index) => AnimatedContainer(
                                    duration: const Duration(milliseconds: 220),
                                    margin: const EdgeInsets.symmetric(
                                        horizontal: 3),
                                    width: _imageIndex == index ? 18 : 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      color: _imageIndex == index
                                          ? Colors.white
                                          : Colors.white.withValues(alpha: .58),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                  )),
                        ),
                      ),
                    Positioned(
                      top: 14,
                      right: 14,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: .45),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          child: Text(
                            widget.product.images.isEmpty
                                ? 'LUNZERA'
                                : '${_imageIndex + 1} / ${widget.product.images.length}',
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          ),
          Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.product.name,
                        style: const TextStyle(
                            fontSize: 24,
                            height: 1.25,
                            fontWeight: FontWeight.w900)),
                    const SizedBox(height: 8),
                    Row(children: [
                      Text(formatLyd(displayedPrice),
                          style: TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.w900,
                              color: Theme.of(context).colorScheme.primary)),
                      const SizedBox(width: 12),
                      if (widget.product.compareAtPrice != null &&
                          widget.product.compareAtPrice! > displayedPrice)
                        Text(
                            '${widget.product.compareAtPrice!.toStringAsFixed(3)} د.ل',
                            style: TextStyle(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurface
                                    .withValues(alpha: .48),
                                decoration: TextDecoration.lineThrough)),
                    ]),
                    const SizedBox(height: 12),
                    Row(children: [
                      Icon(Icons.local_shipping_outlined,
                          size: 17,
                          color: Theme.of(context).colorScheme.secondary),
                      const SizedBox(width: 6),
                      Expanded(
                          child: Text('توصيل آمن · الدفع عند الاستلام',
                              style: TextStyle(
                                  fontSize: 12,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurface
                                      .withValues(alpha: .68)))),
                      if (selectedVariant != null && variantStock > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 5),
                          decoration: BoxDecoration(
                              color: Theme.of(context)
                                  .colorScheme
                                  .primary
                                  .withValues(alpha: .10),
                              borderRadius: BorderRadius.circular(999)),
                          child: Text('متوفر',
                              style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color:
                                      Theme.of(context).colorScheme.primary)),
                        ),
                    ]),
                    if (variantsLoading)
                      const Padding(
                          padding: EdgeInsets.symmetric(vertical: 10),
                          child: LinearProgressIndicator()),
                    if (variantsError != null)
                      Row(children: [
                        Expanded(
                            child: Text(variantsError!,
                                style: const TextStyle(color: Colors.red))),
                        TextButton(
                            onPressed: loadVariants,
                            child: const Text('إعادة المحاولة'))
                      ]),
                    if (variantColors.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      const Text('اللون',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Wrap(
                          spacing: 10,
                          children: variants
                              .where((v) =>
                                  (v['colorName'] ?? '').toString().isNotEmpty)
                              .map((v) {
                            final hex = (v['colorHex'] ?? '').toString();
                            final isSel =
                                selectedVariant?['colorName'] == v['colorName'];
                            final img = (v['imageUrl'] ?? '').toString();
                            return GestureDetector(
                                onTap: () =>
                                    selectColor(v['colorName'].toString()),
                                child: Container(
                                    width: 34,
                                    height: 34,
                                    decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: _hexColor(
                                            hex.isEmpty ? '#CCCCCC' : hex),
                                        image: img.isNotEmpty
                                            ? DecorationImage(
                                                image: NetworkImage(
                                                    mediaUrlOf(img)),
                                                fit: BoxFit.cover)
                                            : null,
                                        border: Border.all(
                                            color: isSel
                                                ? const Color(0xFFC21868)
                                                : Colors.black26,
                                            width: isSel ? 3 : 1)),
                                    child: isSel
                                        ? const Icon(Icons.check,
                                            size: 16, color: Colors.white)
                                        : null));
                          }).toList()),
                    ],
                    if (variantSizes.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Row(children: [
                        const Text('المقاس',
                            style: TextStyle(fontWeight: FontWeight.bold)),
                        const SizedBox(width: 8),
                        TextButton.icon(
                            onPressed: () => showSizeGuide(context),
                            icon: const Icon(Icons.straighten, size: 16),
                            label: const Text('دليل المقاسات'))
                      ]),
                      const SizedBox(height: 4),
                      Wrap(
                          spacing: 8,
                          children: variantSizes.map((sz) {
                            final v = currentColorVariants
                                .firstWhere((v) => v['sizeName'] == sz);
                            final available =
                                ((v['stockQuantity'] as num?)?.toInt() ?? 0) >
                                    0;
                            return ChoiceChip(
                                label: Text(sz),
                                selected: selectedVariant?['sizeName'] == sz,
                                onSelected:
                                    available ? (_) => selectSize(sz) : null);
                          }).toList()),
                    ],
                    if (selectedVariant != null && variantStock <= 0)
                      Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                  onPressed: () =>
                                      _setPriceAlert(restockOnly: true),
                                  icon: const Icon(
                                      Icons.notifications_active_outlined,
                                      size: 18),
                                  label: const Text(
                                      'نبّهني عند عودة المنتج للمخزون')))),
                    if (selectedVariant != null)
                      Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Text(
                              variantStock > 0
                                  ? 'المخزون المتاح: $variantStock'
                                  : 'نفد مخزون هذا الخيار',
                              style: TextStyle(
                                  color: variantStock > 0
                                      ? Colors.green
                                      : Colors.red,
                                  fontWeight: FontWeight.w600))),
                    const SizedBox(height: 20),
                    const Text('تفاصيل المنتج',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 18)),
                    const SizedBox(height: 8),
                    Text(
                        widget.product.description.isEmpty
                            ? 'لا توجد تفاصيل إضافية لهذا المنتج.'
                            : widget.product.description,
                        style: const TextStyle(height: 1.7)),
                    ProductReviewsSection(
                        apiBaseUrl: apiBaseUrl,
                        productId: widget.product.id,
                        token: CustomerSession.token),
                    const SizedBox(height: 22),
                    Text('اختاري الكمية',
                        style: TextStyle(
                            fontWeight: FontWeight.w900,
                            color: Theme.of(context).colorScheme.onSurface)),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surface,
                        border: Border.all(
                            color: Theme.of(context)
                                .colorScheme
                                .outline
                                .withValues(alpha: .55)),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(
                            onPressed: selectedQuantity > 1
                                ? () => setState(() => selectedQuantity--)
                                : null,
                            icon: const Icon(Icons.remove_rounded)),
                        SizedBox(
                            width: 34,
                            child: Text('$selectedQuantity',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w900))),
                        IconButton(
                            onPressed: selectedQuantity < 99 &&
                                    (selectedVariant == null ||
                                        selectedQuantity < variantStock)
                                ? () => setState(() => selectedQuantity++)
                                : null,
                            icon: const Icon(Icons.add_rounded)),
                      ]),
                    ),
                  ]))
        ]),
        bottomNavigationBar: SafeArea(
          top: false,
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              border: Border(
                  top: BorderSide(
                      color: Theme.of(context)
                          .colorScheme
                          .outline
                          .withValues(alpha: .24))),
              boxShadow: [
                BoxShadow(
                    color: Colors.black.withValues(alpha: .08),
                    blurRadius: 22,
                    offset: const Offset(0, -8))
              ],
            ),
            child: Row(children: [
              Expanded(
                  child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('الإجمالي',
                      style: TextStyle(
                          fontSize: 11,
                          color: Theme.of(context)
                              .colorScheme
                              .onSurface
                              .withValues(alpha: .60))),
                  Text(formatLyd(displayedPrice * selectedQuantity),
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: Theme.of(context).colorScheme.primary)),
                ],
              )),
              FilledButton.icon(
                onPressed: _canAddToCart ? _addToCart : null,
                icon: const Icon(Icons.shopping_bag_outlined),
                label: Text(variantsLoading
                    ? 'جارٍ تحميل الخيارات'
                    : variantsError != null
                        ? 'تعذر تحميل الخيارات'
                        : variants.isNotEmpty && selectedVariant == null
                            ? 'اختاري اللون والمقاس'
                            : 'أضيفي إلى السلة'),
                style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 20, vertical: 15)),
              ),
            ]),
          ),
        ),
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
  ({double fee, String zone}) get _deliveryPricing {
    final a = addresses
        .where((x) => x['id'].toString() == addressId)
        .cast<Map<String, dynamic>>();
    final text = a.isEmpty ? '' : (a.first['addressText'] ?? '').toString();
    final lat = a.isEmpty ? null : (a.first['latitude'] as num?)?.toDouble();
    final lng = a.isEmpty ? null : (a.first['longitude'] as num?)?.toDouble();
    return AppBrand.priceDelivery(text, lat: lat, lng: lng);
  }

  final coupon = TextEditingController();
  final notes = TextEditingController();
  String deliveryWindow = 'asap';
  bool _payOnline = false; // V0.94 S1: online payment option
  bool busy = true, submitting = false;
  String? error;
  final checkoutRequestKey = createCheckoutRequestKey();

  @override
  void initState() {
    super.initState();
    loadAddresses();
  }

  @override
  void dispose() {
    coupon.dispose();
    notes.dispose();
    super.dispose();
  }

  Future<void> loadAddresses() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final response = await http
          .get(Uri.parse('$apiBaseUrl/addresses'), headers: customerHeaders())
          .timeout(const Duration(seconds: 45));
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode != 200)
        throw Exception(
            (data['message'] ?? 'تعذر تحميل عناوين التوصيل').toString());
      final loaded = (data['addresses'] as List? ?? [])
          .map((x) => Map<String, dynamic>.from(x))
          .toList();
      if (mounted)
        setState(() {
          addresses = loaded;
          addressId ??=
              loaded.isNotEmpty ? loaded.first['id'].toString() : null;
        });
    } catch (e) {
      if (mounted)
        setState(() => error = e.toString().replaceFirst('Exception: ', ''));
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> addAddress() async {
    final saved = await Navigator.push<bool>(
        context, MaterialPageRoute(builder: (_) => const AddressEditPage()));
    if (saved == true) await loadAddresses();
  }

  Future<bool> reviewServerCart() async {
    final reviewPayload = {
      'items': LocalCart.items.values
          .map((item) => {
                'productId': item['id'].toString(),
                'variantId': item['variantId'],
                'quantity': item['quantity'],
                'expectedUnitPriceLyd': (item['price'] as num).toDouble(),
              })
          .toList(),
    };
    final reviewResponse = await http
        .post(
          Uri.parse('$apiBaseUrl/cart/validate'),
          headers: customerHeaders(),
          body: jsonEncode(reviewPayload),
        )
        .timeout(const Duration(seconds: 45));
    await handleExpiredSession(reviewResponse);
    final reviewData = apiResponseData(reviewResponse);
    if (reviewResponse.statusCode < 200 ||
        reviewResponse.statusCode >= 300 ||
        reviewData['review'] == null) {
      throw Exception(
          apiErrorMessage(reviewResponse, 'تعذر مراجعة أسعار السلة والمخزون'));
    }
    final review = Map<String, dynamic>.from(reviewData['review'] as Map);
    final lines = (review['items'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final unavailable = lines
        .where((e) => e['available'] != true || e['stockConflict'] == true)
        .toList();
    if (unavailable.isNotEmpty || review['canCheckout'] != true) {
      final details = unavailable.map((e) {
        final name = e['productName'] ?? 'منتج';
        final stock = e['stockQuantity'];
        return '$name${stock is num ? ' — المتوفر: $stock' : ' — غير متاح'}';
      }).join('\n');
      if (!mounted) return false;
      await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
                title: const Text('تحديث السلة مطلوب'),
                content: Text(
                    'لا يمكن إتمام الطلب قبل معالجة العناصر التالية:\n$details'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('حسناً'))
                ],
              ));
      return false;
    }
    final changes = lines.where((e) => e['priceChanged'] == true).toList();
    if (changes.isEmpty) return true;
    final details = changes
        .map((e) =>
            "${e['productName'] ?? 'منتج'}: ${formatLyd((e['expectedUnitPriceLyd'] as num).toDouble())} ← ${formatLyd((e['currentUnitPriceLyd'] as num).toDouble())}")
        .join("\n");
    if (!mounted) return false;
    return await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
                  title: const Text('تغيرت أسعار بعض المنتجات'),
                  content: Text(
                      'تم تحديث الأسعار من السيرفر. راجعي التغييرات قبل تأكيد الطلب:\n$details'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('إلغاء')),
                    FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('موافقة ومتابعة')),
                  ],
                )) ??
        false;
  }

  Future<void> submitOrder() async {
    if (addressId == null) {
      setState(() => error = 'أضيفي أو اختاري عنوان التوصيل أولاً.');
      return;
    }
    if (LocalCart.items.isEmpty) {
      setState(() => error = 'السلة فارغة.');
      return;
    }
    setState(() {
      submitting = true;
      error = null;
    });
    try {
      // Replace the remote cart with the phone's cart to avoid stale/duplicate items.
      final resetResponse = await http
          .delete(
            Uri.parse('$apiBaseUrl/cart'),
            headers: customerHeaders(),
          )
          .timeout(const Duration(seconds: 45));
      await handleExpiredSession(resetResponse);
      if (resetResponse.statusCode < 200 || resetResponse.statusCode >= 300) {
        throw Exception(apiErrorMessage(
            resetResponse, 'تعذر تجهيز سلة السيرفر لإتمام الطلب'));
      }
      // Sync only the current local cart, then create the order.
      for (final item in LocalCart.items.values) {
        final syncPayload = {
          'productId': item['id'].toString(),
          'variantId': item['variantId'],
          'quantity': item['quantity']
        };
        final syncResponse = await http
            .post(
              Uri.parse('$apiBaseUrl/cart/items'),
              headers: customerHeaders(),
              body: jsonEncode(syncPayload),
            )
            .timeout(const Duration(seconds: 45));
        await handleExpiredSession(syncResponse);
        if (syncResponse.statusCode < 200 || syncResponse.statusCode >= 300) {
          throw Exception(apiErrorMessage(syncResponse, 'تعذر مزامنة السلة'));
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
        'paymentMethod': _payOnline ? 'online' : 'cash_on_delivery',
        'notes': notes.text.trim().isEmpty ? null : notes.text.trim(),
        'couponCode': coupon.text.trim().isEmpty ? null : coupon.text.trim(),
        'deliveryWindow': deliveryWindow,
        'idempotencyKey': checkoutRequestKey,
      };
      final response = await http
          .post(
            Uri.parse('$apiBaseUrl/orders/checkout'),
            headers: customerHeaders(),
            body: jsonEncode(checkoutPayload),
          )
          .timeout(const Duration(seconds: 30));
      await handleExpiredSession(response);
      final data = apiResponseData(response);
      if (response.statusCode < 200 ||
          response.statusCode >= 300 ||
          data['order'] == null) {
        throw Exception(apiErrorMessage(response, 'تعذر إتمام الطلب'));
      }
      final order = Map<String, dynamic>.from(data['order'] as Map);
      await LocalCart.clear();
      if (!mounted) return;
      // V0.94 S1: online payment flow after order creation.
      if (_payOnline && order['id'] != null) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => OnlinePaymentPage(
              orderId: order['id'].toString(),
              apiBaseUrl: apiBaseUrl,
              token: CustomerSession.token ?? '',
            ),
          ),
        );
        return;
      }
      Navigator.pushReplacement(context,
          MaterialPageRoute(builder: (_) => OrderSuccessPage(order: order)));
    } catch (e) {
      if (mounted)
        setState(() => error = e.toString().replaceFirst('Exception: ', ''));
    }
    if (mounted) setState(() => submitting = false);
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: const Text('إتمام الطلب')),
          body: busy
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  padding: const EdgeInsets.all(18),
                  children: [
                    Container(
                      margin: const EdgeInsets.only(bottom: 14),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .primary
                            .withValues(alpha: .07),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                            color: Theme.of(context)
                                .colorScheme
                                .primary
                                .withValues(alpha: .16)),
                      ),
                      child: Row(children: [
                        _CheckoutStepBadge(
                            number: '١', label: 'التوصيل', active: true),
                        Expanded(
                            child: Divider(
                                color: Theme.of(context)
                                    .colorScheme
                                    .primary
                                    .withValues(alpha: .32))),
                        _CheckoutStepBadge(
                            number: '٢', label: 'الدفع', active: false),
                        Expanded(
                            child: Divider(
                                color: Theme.of(context)
                                    .colorScheme
                                    .outline
                                    .withValues(alpha: .45))),
                        _CheckoutStepBadge(
                            number: '٣', label: 'التأكيد', active: false),
                      ]),
                    ),
                    Card(
                        child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Row(children: [
                                  Icon(Icons.location_on_outlined),
                                  SizedBox(width: 8),
                                  Text('عنوان التوصيل',
                                      style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w900))
                                ]),
                                const SizedBox(height: 12),
                                if (addresses.isEmpty)
                                  const Text(
                                      'لا توجد عناوين محفوظة. أضيفي عنواناً للمتابعة.')
                                else
                                  DropdownButtonFormField<String>(
                                    value: addressId,
                                    isExpanded: true,
                                    decoration: const InputDecoration(
                                        border: OutlineInputBorder(),
                                        labelText: 'اختيار عنوان'),
                                    items: addresses
                                        .map((a) => DropdownMenuItem<String>(
                                              value: a['id'].toString(),
                                              child: Text(
                                                  '${a['label'] ?? 'عنوان'} — ${a['addressText'] ?? ''}',
                                                  overflow:
                                                      TextOverflow.ellipsis),
                                            ))
                                        .toList(),
                                    onChanged: (v) =>
                                        setState(() => addressId = v),
                                  ),
                                const SizedBox(height: 10),
                                OutlinedButton.icon(
                                    onPressed: addAddress,
                                    icon: const Icon(
                                        Icons.add_location_alt_outlined),
                                    label: const Text('إضافة عنوان جديد')),
                              ],
                            ))),
                    Card(
                        child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Row(children: [
                                  Icon(Icons.schedule_rounded),
                                  SizedBox(width: 8),
                                  Text('موعد التوصيل',
                                      style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w900))
                                ]),
                                const SizedBox(height: 8),
                                DropdownButtonFormField<String>(
                                  initialValue: deliveryWindow,
                                  decoration: const InputDecoration(
                                      border: OutlineInputBorder()),
                                  items: const [
                                    DropdownMenuItem(
                                        value: 'asap',
                                        child: Text('في أقرب وقت')),
                                    DropdownMenuItem(
                                        value: 'within_2h',
                                        child: Text('خلال ساعتين')),
                                    DropdownMenuItem(
                                        value: 'tomorrow_morning',
                                        child: Text('غداً صباحاً')),
                                    DropdownMenuItem(
                                        value: 'tomorrow_evening',
                                        child: Text('غداً مساءً')),
                                  ],
                                  onChanged: (v) => setState(
                                      () => deliveryWindow = v ?? 'asap'),
                                ),
                                SwitchListTile(
                                  title: const Text('دفع إلكتروني (S1)'),
                                  value: _payOnline,
                                  onChanged: (v) => setState(() => _payOnline = v),
                                ),
                                const SizedBox(height: 16),
                                const Row(children: [
                                  Icon(Icons.payments_outlined),
                                  SizedBox(width: 8),
                                  Text('طريقة الدفع',
                                      style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w900))
                                ]),
                                const SizedBox(height: 8),
                                const ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: Icon(Icons.payments_outlined,
                                        color: Color(0xFFC21868)),
                                    title: Text('الدفع عند الاستلام'),
                                    subtitle: Text(
                                        'حالياً متاح كخيار الدفع الوحيد في التطبيق')),
                                const Divider(),
                                TextField(
                                    controller: coupon,
                                    textCapitalization:
                                        TextCapitalization.characters,
                                    decoration: const InputDecoration(
                                        labelText: 'كود الخصم (اختياري)',
                                        border: OutlineInputBorder())),
                                const SizedBox(height: 12),
                                TextField(
                                    controller: notes,
                                    maxLines: 3,
                                    decoration: const InputDecoration(
                                        labelText: 'ملاحظات الطلب (اختياري)',
                                        border: OutlineInputBorder())),
                              ],
                            ))),
                    Card(
                        child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Row(children: [
                                  Icon(Icons.receipt_long_outlined),
                                  SizedBox(width: 8),
                                  Text('ملخص الطلب',
                                      style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w900))
                                ]),
                                const SizedBox(height: 12),
                                Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      const Text('عدد القطع'),
                                      Text(LocalCart.count.toString())
                                    ]),
                                const Divider(),
                                Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      const Text('المجموع الفرعي'),
                                      Text(formatLyd(LocalCart.total))
                                    ]),
                                const Divider(),
                                Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                          'رسوم التوصيل${_deliveryPricing.zone.isEmpty ? '' : ' (${_deliveryPricing.zone})'}'),
                                      Text(formatLyd(_deliveryPricing.fee))
                                    ]),
                                const SizedBox(height: 8),
                                Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      const Text('الإجمالي التقديري',
                                          style: TextStyle(
                                              fontWeight: FontWeight.bold)),
                                      Text(
                                          formatLyd(LocalCart.total +
                                              _deliveryPricing.fee),
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              color: Color(0xFFC21868)))
                                    ]),
                              ],
                            ))),
                    const Padding(
                        padding: EdgeInsets.only(top: 4),
                        child: Text(
                            'رسوم التوصيل والخصم النهائي يحسبهما السيرفر عند إرسال الطلب.',
                            style: TextStyle(
                                fontSize: 12, color: Colors.black54))),
                    if (error != null)
                      Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(error!,
                              style: const TextStyle(color: Colors.red))),
                    const SizedBox(height: 88),
                  ],
                ),
          bottomNavigationBar: busy
              ? null
              : SafeArea(
                  top: false,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surface,
                      border: Border(
                          top: BorderSide(
                              color: Theme.of(context)
                                  .colorScheme
                                  .outline
                                  .withValues(alpha: .24))),
                      boxShadow: [
                        BoxShadow(
                            color: Colors.black.withValues(alpha: .08),
                            blurRadius: 22,
                            offset: const Offset(0, -8))
                      ],
                    ),
                    child: Row(children: [
                      Expanded(
                          child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('الإجمالي التقديري',
                              style: TextStyle(
                                  fontSize: 11,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurface
                                      .withValues(alpha: .62))),
                          Text(
                              formatLyd(LocalCart.total + _deliveryPricing.fee),
                              style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w900,
                                  color:
                                      Theme.of(context).colorScheme.primary)),
                        ],
                      )),
                      FilledButton.icon(
                        onPressed: submitting ? null : submitOrder,
                        icon: submitting
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.lock_outline_rounded),
                        label: Text(
                            submitting ? 'جارٍ تأكيد الطلب' : 'تأكيد الطلب'),
                        style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 20, vertical: 15)),
                      ),
                    ]),
                  ),
                ),
        ),
      );
}

class _CheckoutStepBadge extends StatelessWidget {
  const _CheckoutStepBadge(
      {required this.number, required this.label, required this.active});

  final String number;
  final String label;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color =
        active ? scheme.primary : scheme.onSurface.withValues(alpha: .48);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      CircleAvatar(
        radius: 14,
        backgroundColor: active ? scheme.primary : scheme.surface,
        foregroundColor: active ? scheme.onPrimary : color,
        child: Text(number,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900)),
      ),
      const SizedBox(height: 5),
      Text(label,
          style: TextStyle(
              fontSize: 10, fontWeight: FontWeight.w800, color: color)),
    ]);
  }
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
        appBar: AppBar(title: const Text('تم الطلب')),
        body: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const Icon(Icons.check_circle, size: 88, color: Color(0xFFC21868)),
            const SizedBox(height: 12),
            const Text('تم إرسال طلبك بنجاح',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold)),
            const SizedBox(height: 18),
            Card(
                child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(children: [
                      const Text('رقم الطلب',
                          style: TextStyle(color: Colors.black54)),
                      const SizedBox(height: 6),
                      SelectableText(orderNumber,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontSize: 20, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      TextButton.icon(
                          onPressed: () async {
                            await Clipboard.setData(
                                ClipboardData(text: orderNumber));
                            if (context.mounted)
                              ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                      content: Text('تم نسخ رقم الطلب')));
                          },
                          icon: const Icon(Icons.copy),
                          label: const Text('نسخ رقم الطلب')),
                    ]))),
            Card(
                child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(children: [
                      Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('رسوم التوصيل (حسب العنوان)'),
                            Text(formatLyd(AppBrand.priceDelivery('').fee))
                          ]),
                      const Divider(),
                      Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('الإجمالي',
                                style: TextStyle(fontWeight: FontWeight.bold)),
                            Text(total,
                                style: const TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFFC21868)))
                          ]),
                      const SizedBox(height: 8),
                      Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('حالة الطلب'),
                            Text(orderStatusArabic(
                                (order['status'] ?? 'pending').toString()))
                          ]),
                      Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('حالة الدفع'),
                            Text((order['paymentStatus'] == 'paid')
                                ? 'مدفوع'
                                : 'غير مدفوع — الدفع عند الاستلام')
                          ]),
                    ]))),
            const SizedBox(height: 12),
            if (orderId != null)
              SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) =>
                                OrderDetailsPage(orderId: orderId))),
                    icon: const Icon(Icons.receipt_long_outlined),
                    label: const Text('عرض تفاصيل الطلب'),
                  )),
            SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () =>
                      Navigator.popUntil(context, (route) => route.isFirst),
                  icon: const Icon(Icons.storefront_outlined),
                  label: const Text('العودة إلى المتجر'),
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
    if (!CustomerSession.isLoggedIn) {
      await Navigator.push(
          context, MaterialPageRoute(builder: (_) => const AuthPage()));
    }
    if (CustomerSession.isLoggedIn && mounted) {
      await Navigator.push(
          context, MaterialPageRoute(builder: (_) => const CheckoutPage()));
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('سلة التسوق'),
            actions: [
              if (LocalCart.items.isNotEmpty)
                IconButton(
                    tooltip: 'إفراغ السلة',
                    onPressed: () async {
                      final confirmed = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                                title: const Text('إفراغ السلة؟'),
                                content: const Text(
                                    'سيتم حذف جميع المنتجات من سلتك الحالية.'),
                                actions: [
                                  TextButton(
                                      onPressed: () =>
                                          Navigator.pop(ctx, false),
                                      child: const Text('إلغاء')),
                                  FilledButton(
                                      onPressed: () => Navigator.pop(ctx, true),
                                      child: const Text('إفراغ'))
                                ],
                              ));
                      if (confirmed == true) {
                        await LocalCart.clear();
                        if (mounted) setState(() {});
                      }
                    },
                    icon: const Icon(Icons.delete_sweep_outlined)),
            ],
          ),
          body: LocalCart.items.isEmpty
              ? Center(
                  child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Container(
                      width: 92,
                      height: 92,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Theme.of(context)
                            .colorScheme
                            .primary
                            .withValues(alpha: .10),
                      ),
                      child: Icon(Icons.shopping_bag_outlined,
                          size: 42,
                          color: Theme.of(context).colorScheme.primary),
                    ),
                    const SizedBox(height: 18),
                    const Text('سلتك تنتظر أول اختيار',
                        style: TextStyle(
                            fontSize: 20, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 7),
                    Text('تصفحي المنتجات وأضيفي ما يعجبك هنا.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurface
                                .withValues(alpha: .62))),
                    const SizedBox(height: 18),
                    FilledButton.icon(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.storefront_outlined),
                      label: const Text('متابعة التسوق'),
                    ),
                  ]),
                ))
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    ...LocalCart.items.values.map((item) {
                      final id =
                          (item['cartKey'] ?? item['variantId'] ?? item['id'])
                              .toString();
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
                                  borderRadius: BorderRadius.circular(14),
                                  child: Image.network(item['image'],
                                      width: 76,
                                      height: 76,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) =>
                                          const SizedBox(
                                              width: 76,
                                              height: 76,
                                              child: Icon(
                                                  Icons.image_not_supported))),
                                )
                              else
                                const SizedBox(
                                    width: 76,
                                    height: 76,
                                    child: Icon(Icons.shopping_bag_outlined)),
                              const SizedBox(width: 12),
                              Expanded(
                                  child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(item['name'].toString(),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w900)),
                                  const SizedBox(height: 6),
                                  Text(formatLyd(price),
                                      style: TextStyle(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .primary,
                                          fontWeight: FontWeight.w900)),
                                  const SizedBox(height: 8),
                                  Row(children: [
                                    _CartQuantityControl(
                                      quantity: quantity,
                                      onDecrease: quantity <= 1
                                          ? null
                                          : () => update(id, quantity - 1),
                                      onIncrease: quantity >= 99
                                          ? null
                                          : () => update(id, quantity + 1),
                                    ),
                                    const Spacer(),
                                    IconButton.filledTonal(
                                        tooltip: 'حذف المنتج',
                                        onPressed: () => update(id, 0),
                                        icon: const Icon(Icons.delete_outline)),
                                  ]),
                                ],
                              )),
                            ],
                          ),
                        ),
                      );
                    }),
                    const SizedBox(height: 8),
                    if (AppBrand.showDeliveryPriceInCart &&
                        AppBrand.deliveryZones.isNotEmpty)
                      Card(
                          child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Row(children: [
                                      Icon(Icons.local_shipping_outlined,
                                          size: 17, color: Color(0xFFC21868)),
                                      SizedBox(width: 6),
                                      Text('أسعار التوصيل حسب المنطقة',
                                          style: TextStyle(
                                              fontWeight: FontWeight.bold))
                                    ]),
                                    const SizedBox(height: 8),
                                    ...AppBrand.deliveryZones.map((z) =>
                                        Padding(
                                            padding: const EdgeInsets.symmetric(
                                                vertical: 3),
                                            child: Row(
                                                mainAxisAlignment:
                                                    MainAxisAlignment
                                                        .spaceBetween,
                                                children: [
                                                  Text(z['name'].toString()),
                                                  Text(
                                                      '${(z['fee'] as num).toStringAsFixed(0)} د.ل',
                                                      style: const TextStyle(
                                                          color:
                                                              Color(0xFFC21868),
                                                          fontWeight:
                                                              FontWeight.bold)),
                                                ]))),
                                    const SizedBox(height: 6),
                                    const Text(
                                        'يُحسب السعر النهائي من عنوانك عند إتمام الطلب.',
                                        style: TextStyle(
                                            fontSize: 11,
                                            color: Colors.black54)),
                                  ]))),
                  ],
                ),
          bottomNavigationBar: LocalCart.items.isEmpty
              ? null
              : SafeArea(
                  top: false,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surface,
                      border: Border(
                          top: BorderSide(
                              color: Theme.of(context)
                                  .colorScheme
                                  .outline
                                  .withValues(alpha: .24))),
                      boxShadow: [
                        BoxShadow(
                            color: Colors.black.withValues(alpha: .08),
                            blurRadius: 22,
                            offset: const Offset(0, -8))
                      ],
                    ),
                    child: Row(children: [
                      Expanded(
                          child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${LocalCart.count} قطع · مجموع المنتجات',
                              style: TextStyle(
                                  fontSize: 11,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurface
                                      .withValues(alpha: .62))),
                          Text(formatLyd(LocalCart.total),
                              style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w900,
                                  color:
                                      Theme.of(context).colorScheme.primary)),
                        ],
                      )),
                      FilledButton.icon(
                        onPressed: proceedToCheckout,
                        icon: const Icon(Icons.arrow_back_rounded),
                        label: const Text('متابعة إلى الدفع'),
                        style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 20, vertical: 15)),
                      ),
                    ]),
                  ),
                ),
        ),
      );
}

class _CartQuantityControl extends StatelessWidget {
  const _CartQuantityControl({
    required this.quantity,
    required this.onDecrease,
    required this.onIncrease,
  });

  final int quantity;
  final VoidCallback? onDecrease;
  final VoidCallback? onIncrease;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: .07),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.primary.withValues(alpha: .15)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
            onPressed: onDecrease,
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.remove_rounded, size: 18)),
        SizedBox(
            width: 24,
            child: Text('$quantity',
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w900))),
        IconButton(
            onPressed: onIncrease,
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.add_rounded, size: 18)),
      ]),
    );
  }
}

// V0.35: smooth courier marker interpolation, plus optional heading/speed details.
class _CourierTrackingMap extends StatefulWidget {
  const _CourierTrackingMap(
      {required this.location, required this.destination});
  final Map<String, dynamic>? location;
  final Map<String, dynamic>? destination;
  @override
  State<_CourierTrackingMap> createState() => _CourierTrackingMapState();
}

class _CourierTrackingMapState extends State<_CourierTrackingMap>
    with SingleTickerProviderStateMixin {
  late final AnimationController _markerController;
  late final Timer _etaStatusTimer;
  LatLng? _fromPoint;
  LatLng? _toPoint;
  LatLng? _displayPoint;
  final MapController _mapController = MapController();
  final List<LatLng> _breadcrumb = [];
  bool _followCourier = true;
  bool _mapReady = false;
  String _trailNotice = 'خط أثر الموقع';
  String _gpsUpdateStatus = 'بانتظار تحديث GPS';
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
    if (lat is! num ||
        lng is! num ||
        lat < -90 ||
        lat > 90 ||
        lng < -180 ||
        lng > 180) return null;
    return LatLng(lat.toDouble(), lng.toDouble());
  }

  double _initialZoomForDistance(double km) => km < 1
      ? 14.0
      : km < 5
          ? 12.5
          : km < 15
              ? 11.0
              : 9.5;

  LatLng _midpoint(LatLng a, LatLng b) =>
      LatLng((a.latitude + b.latitude) / 2, (a.longitude + b.longitude) / 2);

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
    final initialAccuracyPoor =
        initialAccuracy is num && initialAccuracy > _maxAcceptedAccuracyMeters;
    if (_toPoint != null && initialFresh && !initialAccuracyPoor)
      _breadcrumb.add(_toPoint!);
    if (!initialFresh) _trailNotice = 'الموقع قديم — خط الأثر مخفي';
    if (initialAccuracyPoor)
      _trailNotice = 'تم إخفاء خط الأثر بسبب ضعف دقة GPS';
    _gpsWasUnusable = !initialFresh || initialAccuracyPoor;
    _gpsUpdateStatus = initialAccuracyPoor
        ? 'دقة GPS ضعيفة — ننتظر تحديثًا أفضل'
        : (!initialFresh
            ? 'الموقع قديم — ننتظر تحديثًا حديثًا'
            : 'تحديث GPS مقبول');
    _markerController = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 850));
    // V0.55: refresh ETA stop-state presentation even between GPS updates.
    _etaStatusTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() {});
    });
    _markerController.addListener(() {
      if (_fromPoint == null || _toPoint == null) return;
      final t = Curves.easeInOut.transform(_markerController.value);
      final animatedPoint = LatLng(
        _fromPoint!.latitude + (_toPoint!.latitude - _fromPoint!.latitude) * t,
        _fromPoint!.longitude +
            (_toPoint!.longitude - _fromPoint!.longitude) * t,
      );
      setState(() => _displayPoint = animatedPoint);
      if (_followCourier && _mapReady)
        _mapController.move(animatedPoint, _trackingZoom);
    });
  }

  @override
  void didUpdateWidget(covariant _CourierTrackingMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    final incoming = _validPoint(widget.location);
    if (incoming == null) {
      _breadcrumb.clear();
      _trailNotice = 'لا توجد إحداثيات صالحة';
      _gpsUpdateStatus = 'الإحداثيات غير متاحة — ننتظر استعادة GPS';
      _gpsWasUnusable = true;
      _duplicateFixCount = 0;
      _smoothedEtaMinutes = null;
      return;
    }
    final fresh = widget.location?['isFresh'] == true;
    final accuracy = widget.location?['accuracyM'];
    final accuracyPoor =
        accuracy is num && accuracy > _maxAcceptedAccuracyMeters;
    if (!fresh || accuracyPoor) {
      // Avoid treating stale or low-quality GPS fixes as reliable motion evidence.
      _breadcrumb.clear();
      _trailNotice = accuracyPoor
          ? 'تم إخفاء خط الأثر بسبب ضعف دقة GPS'
          : 'الموقع قديم — خط الأثر مخفي';
      _gpsUpdateStatus = accuracyPoor
          ? 'تحديث مرفوض بسبب دقة GPS ضعيفة'
          : 'التحديث قديم — ننتظر موقعًا حديثًا';
      _gpsWasUnusable = true;
      _duplicateFixCount = 0;
      _smoothedEtaMinutes = null;
      return;
    }
    // V0.56: distinguish repeated fixes from accepted movement and show recovery after unusable data.
    final wasUnusable = _gpsWasUnusable;
    if (wasUnusable) {
      _gpsUpdateStatus = 'تم استعادة تحديث GPS حديث ومقبول';
      _gpsWasUnusable = false;
    }
    final distanceFromPreviousFix = _toPoint == null
        ? null
        : Distance().as(LengthUnit.Meter, _toPoint!, incoming);
    if (distanceFromPreviousFix != null && distanceFromPreviousFix <= 5) {
      _duplicateFixCount++;
      if (_duplicateFixCount >= 3)
        _gpsUpdateStatus = 'وصلت عدة تحديثات GPS متقاربة — لم نعتبرها حركة';
    } else if (distanceFromPreviousFix != null && distanceFromPreviousFix > 5) {
      _duplicateFixCount = 0;
      if (wasUnusable) _gpsUpdateStatus = 'تم استعادة تحديث GPS حديث ومقبول';
    }
    // V0.40: detect movement only from accepted, fresh GPS fixes.
    final previousMotionPoint = _lastMotionPoint;
    if (previousMotionPoint != null) {
      final movedMeters =
          Distance().as(LengthUnit.Meter, previousMotionPoint, incoming);
      // Keep the anchor at the last significant movement so small GPS jitter accumulates.
      if (movedMeters >= 25) {
        _lastMovementAt = DateTime.now();
        _lastMotionPoint = incoming;
        _duplicateFixCount = 0;
        _gpsUpdateStatus = wasUnusable
            ? 'تم استعادة الحركة بعد انقطاع التحديث'
            : 'تم رصد حركة جديدة';
        _gpsWasUnusable = false;
      }
    } else {
      _lastMovementAt = DateTime.now();
      _lastMotionPoint = incoming;
      _duplicateFixCount = 0;
      _gpsUpdateStatus =
          wasUnusable ? 'تم استعادة تحديث GPS' : 'تحديث GPS مقبول';
      _gpsWasUnusable = false;
    }
    final destination = _validPoint(widget.destination);
    if (destination != null) {
      final directKm =
          Distance().as(LengthUnit.Kilometer, incoming, destination);
      final speedValue = widget.location?['speedMps'];
      final speedKmh =
          speedValue is num && speedValue >= 0.8 && speedValue <= 16.7
              ? speedValue * 3.6
              : 18.0;
      final rawEta =
          ((directKm * 1.25 / speedKmh) * 60).ceil().clamp(1, 240).toInt();
      _smoothedEtaMinutes = _smoothedEtaMinutes == null
          ? rawEta
          : ((_smoothedEtaMinutes! * 0.65) + (rawEta * 0.35))
              .round()
              .clamp(1, 240)
              .toInt();
    } else {
      _smoothedEtaMinutes = null;
    }
    if (incoming == _toPoint) return;
    _fromPoint = _displayPoint ?? _toPoint ?? incoming;
    _toPoint = incoming;
    final jumpMeters = _breadcrumb.isEmpty
        ? 0
        : Distance().as(LengthUnit.Meter, _breadcrumb.last, incoming);
    if (jumpMeters > _maxTrailJumpMeters) {
      // Break the trail on implausible jumps instead of drawing a misleading long segment.
      _breadcrumb
        ..clear()
        ..add(incoming);
      _trailNotice = 'تم بدء خط أثر جديد بعد قفزة GPS';
    } else {
      if (_breadcrumb.isEmpty || jumpMeters >= 12) {
        _breadcrumb.add(incoming);
        if (_breadcrumb.length > 120) _breadcrumb.removeAt(0);
      }
      _trailNotice = 'خط أثر المواقع المستلمة';
    }
    if (_followCourier && _mapReady)
      _mapController.move(incoming, _trackingZoom);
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
    final directDistanceKm = point != null && destinationPoint != null
        ? Distance().as(LengthUnit.Kilometer, point, destinationPoint)
        : null;
    // V0.55: suppress ETA for long stops and show a bounded range.
    // V0.54: suppress ETA when GPS accuracy is known to be poor; distinguish
    // GPS-speed estimates from the fallback-speed estimate in the UI.
    const etaRouteFactor = 1.25;
    const etaFallbackSpeedKmh = 18.0;
    final etaSpeedFromGps = speed is num && speed >= 0.8 && speed <= 16.7;
    final etaSpeedKmh = etaSpeedFromGps ? speed * 3.6 : etaFallbackSpeedKmh;
    final accuracyKnownPoor = widget.location?['accuracyM'] is num &&
        (widget.location!['accuracyM'] as num) > _maxAcceptedAccuracyMeters;
    final stoppedLong =
        fresh && DateTime.now().difference(_lastMovementAt).inSeconds >= 90;
    final etaEligible =
        fresh && !accuracyKnownPoor && directDistanceKm != null && !stoppedLong;
    final rawEtaMinutes = etaEligible
        ? ((directDistanceKm * etaRouteFactor / etaSpeedKmh) * 60)
            .ceil()
            .clamp(1, 240)
        : null;
    // V0.55: display a bounded range around the smoothed estimate; widen when fallback speed is used.
    final etaMinutes =
        rawEtaMinutes == null ? null : (_smoothedEtaMinutes ?? rawEtaMinutes);
    final etaSpreadPercent = etaSpeedFromGps ? 0.25 : 0.35;
    final etaLowMinutes = etaMinutes == null
        ? null
        : math.max(1, (etaMinutes * (1 - etaSpreadPercent)).floor()).toInt();
    final etaHighMinutes = etaMinutes == null
        ? null
        : math.min(240, (etaMinutes * (1 + etaSpreadPercent)).ceil()).toInt();
    String etaDuration(int minutes) => minutes < 60
        ? '$minutes دقيقة'
        : '${minutes ~/ 60} ساعة و${minutes % 60} دقيقة';
    final etaLabel = etaMinutes == null ? null : etaDuration(etaMinutes);
    final etaConfidenceLabel = etaMinutes == null
        ? null
        : (etaSpeedFromGps && widget.location?['accuracyM'] is num
            ? 'متوسط — سرعة GPS ودقة الموقع متوفرتان'
            : 'منخفض — يعتمد على سرعة افتراضية أو دقة GPS غير مكتملة');
    final motionState = !fresh
        ? 'غير معروف بسبب قدم الموقع'
        : (stoppedLong
            ? 'متوقف منذ 90 ثانية تقريباً'
            : 'يتحرك أو لم يثبت توقفه');
    final destinationText =
        (widget.destination?['addressText'] ?? '').toString().trim();
    return Card(
        clipBehavior: Clip.antiAlias,
        child: Padding(
            padding: const EdgeInsets.all(12),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('موقع المندوب على الخريطة',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 8),
              if (point != null || destinationPoint != null)
                SizedBox(
                    height: 230,
                    child: Stack(children: [
                      FlutterMap(
                        mapController: _mapController,
                        options: MapOptions(
                            initialCenter:
                                point != null && destinationPoint != null
                                    ? _midpoint(point, destinationPoint)
                                    : (point ?? destinationPoint!),
                            initialZoom:
                                point != null && destinationPoint != null
                                    ? _initialZoomForDistance(Distance().as(
                                        LengthUnit.Kilometer,
                                        point,
                                        destinationPoint))
                                    : _trackingZoom,
                            onMapReady: () {
                              _mapReady = true;
                              if (_followCourier &&
                                  markerPoint != null &&
                                  destinationPoint == null)
                                _mapController.move(markerPoint, _trackingZoom);
                            }),
                        children: [
                          TileLayer(
                              urlTemplate:
                                  'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                              userAgentPackageName: 'com.lunzera.shop'),
                          if (point != null && destinationPoint != null)
                            PolylineLayer(polylines: [
                              Polyline(
                                  points: [point, destinationPoint],
                                  strokeWidth: 2.5,
                                  color: Colors.blueGrey.withValues(alpha: .65))
                            ]),
                          if (fresh &&
                              (widget.location?['accuracyM'] is! num ||
                                  (widget.location!['accuracyM'] as num) <=
                                      _maxAcceptedAccuracyMeters) &&
                              _breadcrumb.length > 1)
                            PolylineLayer(polylines: [
                              Polyline(
                                  points: List<LatLng>.from(_breadcrumb),
                                  strokeWidth: 4,
                                  color: const Color(0xFFC21868))
                            ]),
                          MarkerLayer(markers: [
                            if (markerPoint != null)
                              Marker(
                                  point: markerPoint,
                                  width: 54,
                                  height: 54,
                                  child: Transform.rotate(
                                      angle: headingValid
                                          ? (heading as num).toDouble() *
                                              math.pi /
                                              180
                                          : 0,
                                      child: Icon(Icons.navigation,
                                          size: 42,
                                          color: fresh
                                              ? const Color(0xFFC21868)
                                              : Colors.orange))),
                            if (destinationPoint != null)
                              Marker(
                                  point: destinationPoint,
                                  width: 64,
                                  height: 60,
                                  child: const Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.location_pin,
                                            size: 42, color: Colors.blue),
                                        Text('العميل',
                                            style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.bold,
                                                backgroundColor: Colors.white))
                                      ])),
                          ]),
                          RichAttributionWidget(attributions: [
                            TextSourceAttribution(
                                '© OpenStreetMap contributors',
                                onTap: () {})
                          ]),
                        ],
                      ),
                      Positioned(
                          top: 8,
                          right: 8,
                          child: Material(
                              elevation: 3,
                              borderRadius: BorderRadius.circular(8),
                              color: Colors.white,
                              child: IconButton(
                                  tooltip: _followCourier
                                      ? 'إيقاف متابعة المندوب'
                                      : 'متابعة المندوب',
                                  icon: Icon(
                                      _followCourier
                                          ? Icons.gps_fixed
                                          : Icons.gps_not_fixed,
                                      color: _followCourier
                                          ? const Color(0xFFC21868)
                                          : Colors.black54),
                                  onPressed: markerPoint == null
                                      ? null
                                      : () {
                                          setState(() {
                                            _followCourier = !_followCourier;
                                            if (_followCourier && _mapReady)
                                              _mapController.move(
                                                  markerPoint, _trackingZoom);
                                          });
                                        }))),
                    ]))
              else
                Container(
                    height: 150,
                    width: double.infinity,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: .04),
                        borderRadius: BorderRadius.circular(10)),
                    child:
                        const Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.location_searching_outlined,
                          size: 36, color: Colors.grey),
                      SizedBox(height: 8),
                      Text('لا توجد إحداثيات صالحة لعرضها الآن',
                          textAlign: TextAlign.center)
                    ])),
              const SizedBox(height: 10),
              Row(children: [
                Icon(
                    point == null
                        ? Icons.location_off
                        : (fresh
                            ? Icons.location_on
                            : Icons.location_on_outlined),
                    color: point == null
                        ? Colors.grey
                        : (fresh ? const Color(0xFFC21868) : Colors.orange)),
                const SizedBox(width: 6),
                Expanded(
                    child: Text(
                        point == null
                            ? 'الموقع غير متاح'
                            : (fresh
                                ? 'الموقع حديث'
                                : 'الموقع قديم — لا تعتمد عليه كمسار مباشر'),
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w600)))
              ]),
              if (point != null)
                Text('حالة تحديث GPS: $_gpsUpdateStatus',
                    style: TextStyle(
                        fontSize: 12,
                        color: _duplicateFixCount >= 3 || _gpsWasUnusable
                            ? Colors.orange.shade800
                            : Colors.black54)),
              if (_duplicateFixCount >= 3 && point != null)
                const Text(
                    'الإحداثيات متقاربة في عدة تحديثات متتالية؛ لا نعدّها حركة مؤكدة.',
                    style: TextStyle(fontSize: 11, color: Colors.orange)),
              if (age is num && point != null)
                Text('آخر إرسال للموقع منذ ${age.toInt()} ثانية',
                    style:
                        const TextStyle(fontSize: 12, color: Colors.black54)),
              if (speed is num && speed >= 0 && point != null)
                Text(
                    'السرعة التقريبية: ${(speed * 3.6).toStringAsFixed(1)} كم/س',
                    style:
                        const TextStyle(fontSize: 12, color: Colors.black54)),
              if (point != null)
                Text('حالة الحركة: $motionState',
                    style:
                        const TextStyle(fontSize: 12, color: Colors.black54)),
              if (headingValid && point != null)
                Text('اتجاه الحركة: ${(heading as num).round()}°',
                    style:
                        const TextStyle(fontSize: 12, color: Colors.black54)),
              if (widget.location?['accuracyM'] is num)
                Text('دقة GPS التقريبية: ${widget.location!['accuracyM']} م',
                    style:
                        const TextStyle(fontSize: 12, color: Colors.black45)),
              if (destinationPoint != null)
                Text(
                    directDistanceKm == null
                        ? 'موقع العميل متوفر'
                        : 'المسافة المباشرة للعميل: ${directDistanceKm < 1 ? (directDistanceKm * 1000).toStringAsFixed(0) + ' م' : directDistanceKm.toStringAsFixed(2) + ' كم'}',
                    style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Colors.blueGrey)),
              if (etaLabel != null && destinationPoint != null)
                Text('وقت وصول تقريبي: $etaLabel',
                    style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFFC21868))),
              if (etaLowMinutes != null &&
                  etaHighMinutes != null &&
                  destinationPoint != null &&
                  etaLowMinutes != etaHighMinutes)
                Text(
                    'نطاق وصول محتمل: ${etaDuration(etaLowMinutes)} – ${etaDuration(etaHighMinutes)}',
                    style:
                        const TextStyle(fontSize: 12, color: Colors.blueGrey)),
              if (etaConfidenceLabel != null && destinationPoint != null)
                Text('موثوقية التقدير: $etaConfidenceLabel',
                    style:
                        const TextStyle(fontSize: 11, color: Colors.black45)),
              if (destinationPoint != null && stoppedLong)
                const Text(
                    'المندوب متوقف منذ 90 ثانية تقريباً؛ أوقفنا ETA مؤقتاً حتى يتحرك أو يصل تحديث جديد.',
                    style: TextStyle(fontSize: 12, color: Colors.orange)),
              if (destinationPoint != null && !fresh)
                const Text('تعذر تقدير وقت الوصول لأن موقع المندوب قديم',
                    style: TextStyle(fontSize: 12, color: Colors.orange)),
              if (destinationPoint != null && fresh && accuracyKnownPoor)
                const Text('تم إخفاء تقدير الوصول لأن دقة GPS الحالية ضعيفة',
                    style: TextStyle(fontSize: 12, color: Colors.orange)),
              if (etaLabel != null && destinationPoint != null)
                Text(
                    etaSpeedFromGps
                        ? 'التقدير يستخدم سرعة GPS الحالية'
                        : 'التقدير يستخدم سرعة افتراضية 18 كم/س لعدم توفر سرعة GPS مناسبة',
                    style:
                        const TextStyle(fontSize: 11, color: Colors.black45)),
              if (destinationPoint != null && etaEligible)
                const Text(
                    'ETA تقريبي من المسافة المباشرة × 1.25؛ لا يحسب ازدحام المرور أو مسارات الطرق الفعلية.',
                    style: TextStyle(fontSize: 11, color: Colors.black45)),
              if (destinationText.isNotEmpty)
                Text('وجهة الطلب: $destinationText',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style:
                        const TextStyle(fontSize: 12, color: Colors.black54)),
              if (destinationPoint == null)
                const Text('لم يتم حفظ إحداثيات الوجهة لهذا الطلب',
                    style: TextStyle(fontSize: 12, color: Colors.black45)),
              const SizedBox(height: 4),
              Text(_trailNotice,
                  style: const TextStyle(fontSize: 11, color: Colors.black54)),
              const Text(
                  'خط الأثر يستبعد المواقع القديمة ودقة GPS الأضعف من 100م، ويقطع القفزات غير المعقولة فوق 2 كم. لا يمثل مسار قيادة.',
                  style: TextStyle(fontSize: 11, color: Colors.black45)),
              const Text(
                  'يتحرك المؤشر بسلاسة مع التحديثات الجديدة. بيانات الخرائط من OpenStreetMap.',
                  style: TextStyle(fontSize: 11, color: Colors.black45)),
            ])));
  }
}

// ─── «نبض» — مكوّنات واجهة المتجر المعتمدة ────────────────────────────────

String pulsePriceText(double value) => value == value.roundToDouble()
    ? value.toStringAsFixed(0)
    : value.toStringAsFixed(2);

class PulseProductCard extends StatelessWidget {
  const PulseProductCard({
    super.key,
    required this.product,
    required this.favorite,
    required this.onFavorite,
    required this.onAdd,
    required this.onOpen,
    this.compareSelected,
    this.onCompareToggle,
  });

  final Product product;
  final bool favorite;
  final VoidCallback onFavorite;
  final VoidCallback onAdd;
  final VoidCallback onOpen;
  // S5: اختيار المقارنة (اختياري حتى لا تتأثر بقية مستدعيات البطاقة).
  final bool? compareSelected;
  final VoidCallback? onCompareToggle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = LunzeraTokens.of(context);
    final price = AppBrand.offerPrice(product.id, product.price);
    final image = product.image;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: .045),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: compareSelected == true
              ? scheme.primary
              : Theme.of(context).colorScheme.outline,
          width: compareSelected == true ? 2 : 1,
        ),
      ),
      child: InkWell(
        onTap: onOpen,
        onLongPress: onCompareToggle,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // U3: انتقال hero لطيف من القائمة إلى صفحة التفاصيل.
                  Hero(
                    tag: lnmProductHeroTag(product.id),
                    child: image == null
                        ? Container(
                            decoration:
                                BoxDecoration(gradient: tokens.surfaceGradient),
                            child: Icon(Icons.shopping_bag_outlined,
                                size: 34, color: tokens.muted),
                          )
                        : Image.network(
                            mediaUrlOf(image),
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Container(
                              color: tokens.primary.withValues(alpha: .10),
                              child: Icon(Icons.image_not_supported_outlined,
                                  color: tokens.muted),
                            ),
                          ),
                  ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [Color(0x66000000), Colors.transparent],
                        stops: [0, .42],
                      ),
                    ),
                  ),
                  Positioned(
                    top: 7,
                    left: 7,
                    child: GestureDetector(
                      onTap: onFavorite,
                      child: Container(
                        width: 31,
                        height: 31,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: .38),
                          shape: BoxShape.circle,
                          border: Border.all(
                              color: Colors.white.withValues(alpha: .22)),
                        ),
                        // U3: أيقونة مفضلة متحركة.
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 240),
                          transitionBuilder: (child, animation) =>
                              ScaleTransition(scale: animation, child: child),
                          child: Icon(
                            key: ValueKey<bool>(favorite),
                            favorite
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            size: 16,
                            color: favorite
                                ? const Color(0xFFFF7AA8)
                                : Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (onCompareToggle != null)
                    Positioned(
                      top: 7,
                      right: 7,
                      child: GestureDetector(
                        onTap: onCompareToggle,
                        child: Container(
                          width: 31,
                          height: 31,
                          decoration: BoxDecoration(
                            color: compareSelected == true
                                ? scheme.primary
                                : Colors.black.withValues(alpha: .38),
                            shape: BoxShape.circle,
                            border: Border.all(
                                color: Colors.white.withValues(alpha: .22)),
                          ),
                          child: Icon(
                            compareSelected == true
                                ? Icons.check_rounded
                                : Icons.compare_arrows,
                            size: 16,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(9, 8, 9, 9),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(product.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: scheme.onSurface,
                          fontSize: 11.5,
                          height: 1.3,
                          fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: Text('${pulsePriceText(price)} د.ل',
                            maxLines: 1,
                            style: TextStyle(
                                color: scheme.primary,
                                fontSize: 12,
                                fontWeight: FontWeight.w900)),
                      ),
                      GestureDetector(
                        onTap: onAdd,
                        child: Container(
                          width: 26,
                          height: 26,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: tokens.gradient,
                          ),
                          child: const Icon(Icons.add_rounded,
                              size: 17, color: Colors.white),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class PulseBottomNav extends StatelessWidget {
  const PulseBottomNav({
    super.key,
    required this.currentIndex,
    required this.onHome,
    required this.onCategories,
    required this.onCart,
    required this.onWishlist,
    required this.onAccount,
  });

  final int currentIndex;
  final VoidCallback onHome;
  final VoidCallback onCategories;
  final VoidCallback onCart;
  final VoidCallback onWishlist;
  final VoidCallback onAccount;

  @override
  Widget build(BuildContext context) {
    final tokens = LunzeraTokens.of(context);
    final count = LocalCart.count;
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
        child: Row(
          children: [
            _item(context, 0, Icons.home_rounded, 'الرئيسية', onHome),
            _item(context, 1, Icons.grid_view_rounded, 'الأقسام', onCategories),
            Expanded(
              child: Center(
                child: GestureDetector(
                  onTap: onCart,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: tokens.gradient,
                          boxShadow: [
                            BoxShadow(
                                color: tokens.primary.withValues(alpha: .45),
                                blurRadius: 16,
                                offset: const Offset(0, 6)),
                          ],
                        ),
                        child: const Icon(Icons.shopping_cart_rounded,
                            color: Colors.white, size: 21),
                      ),
                      if (count > 0)
                        Positioned(
                          top: -3,
                          right: -3,
                          child: Container(
                            constraints: const BoxConstraints(minWidth: 17),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 4, vertical: 1),
                            decoration: const BoxDecoration(
                                color: Color(0xFFFF6B81),
                                shape: BoxShape.circle),
                            child: Text('$count',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 8,
                                    fontWeight: FontWeight.w900)),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            _item(context, 3, Icons.favorite_rounded, 'المفضلة', onWishlist),
            _item(context, 4, Icons.person_outline_rounded, 'حسابي', onAccount),
          ],
        ),
      ),
    );
  }

  Widget _item(BuildContext context, int index, IconData icon, String label, VoidCallback onTap) {
    final active = currentIndex == index;
    final tokens = LunzeraTokens.of(context);
    final color = active ? tokens.primary : tokens.muted;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 19, color: color),
            const SizedBox(height: 3),
            Text(label,
                maxLines: 1,
                style: TextStyle(
                    color: color,
                    fontSize: 8.5,
                    fontWeight: active ? FontWeight.w900 : FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}

class PulseWishlistPage extends StatefulWidget {
  const PulseWishlistPage({
    super.key,
    required this.products,
    required this.onToggle,
    required this.onAddAll,
    required this.onOpen,
    required this.onHome,
    required this.onCategories,
    required this.onCart,
    required this.onAccount,
  });

  final List<Product> products;
  final Future<void> Function(String id) onToggle;
  final Future<void> Function(List<Product> items) onAddAll;
  final void Function(Product product) onOpen;
  final VoidCallback onHome;
  final VoidCallback onCategories;
  final VoidCallback onCart;
  final VoidCallback onAccount;

  @override
  State<PulseWishlistPage> createState() => _PulseWishlistPageState();
}

class _PulseWishlistPageState extends State<PulseWishlistPage> {
  late List<Product> _items = List<Product>.from(widget.products);

  Future<void> _remove(Product p) async {
    setState(() => _items.removeWhere((x) => x.id == p.id));
    await widget.onToggle(p.id);
  }

  Future<void> _addAll() async {
    if (_items.isEmpty) return;
    await widget.onAddAll(_items);
    if (mounted) {
      LnmTopToast.show(context, 'أُضيفت ${_items.length} منتجات إلى السلة ✓');
    }
  }

  double get _total =>
      _items.fold(0, (sum, p) => sum + AppBrand.offerPrice(p.id, p.price));

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = LunzeraTokens.of(context);
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        extendBody: true,
        body: SafeArea(
          bottom: false,
          child: CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 118),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    Row(
                      children: [
                        _roundIcon(Icons.arrow_forward_rounded, widget.onHome),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('محفوظاتك',
                                  style: TextStyle(
                                      color: tokens.muted, fontSize: 10.5)),
                              Text('المفضلة · ${_items.length}',
                                  style: TextStyle(
                                      color: scheme.onSurface,
                                      fontSize: 18,
                                      fontWeight: FontWeight.w900)),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: _items.isEmpty ? null : _addAll,
                          style: TextButton.styleFrom(
                            backgroundColor:
                                tokens.primary.withValues(alpha: .14),
                            foregroundColor: scheme.primary,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 7),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(20)),
                          ),
                          child: const Text('أضف الكل للسلة',
                              style: TextStyle(
                                  fontSize: 10, fontWeight: FontWeight.w800)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: tokens.primary.withValues(alpha: .08),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                            color: tokens.primary.withValues(alpha: .16)),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.auto_awesome_rounded,
                              size: 15, color: tokens.primary),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                                'اضغطي القلب في أي منتج ليظهر هنا فوراً — بدون شريط بحث.',
                                style: TextStyle(
                                    color: tokens.muted, fontSize: 10.5)),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    if (_items.isEmpty)
                      _empty(scheme, tokens)
                    else
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: _items.length,
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          crossAxisSpacing: 10,
                          mainAxisSpacing: 10,
                          childAspectRatio: 1.25,
                        ),
                        itemBuilder: (_, i) {
                          final p = _items[i];
                          return PulseProductCard(
                            product: p,
                            favorite: true,
                            onFavorite: () => _remove(p),
                            onAdd: () async {
                              await LocalCart.add(p,
                                  priceOverride:
                                      AppBrand.offerPrice(p.id, p.price));
                              if (mounted) {
                                LnmTopToast.show(
                                    context, 'تمت الإضافة إلى السلة ✓');
                              }
                            },
                            onOpen: () => widget.onOpen(p),
                          );
                        },
                      ),
                    if (_items.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: .04),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: Theme.of(context).colorScheme.outline),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('الإجمالي المبدئي',
                                      style: TextStyle(
                                          color: tokens.muted, fontSize: 10)),
                                  const SizedBox(height: 2),
                                  Text('${pulsePriceText(_total)} د.ل',
                                      style: TextStyle(
                                          color: scheme.onSurface,
                                          fontSize: 15,
                                          fontWeight: FontWeight.w900)),
                                ],
                              ),
                            ),
                            FilledButton(
                              onPressed: _addAll,
                              style: FilledButton.styleFrom(
                                backgroundColor: scheme.primary,
                                foregroundColor: Colors.white,
                                minimumSize: const Size(0, 38),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 16),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14)),
                              ),
                              child: const Text('أضف الكل للسلة',
                                  style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800)),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ]),
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          minimum: const EdgeInsets.only(bottom: 8),
          child: PulseBottomNav(
            currentIndex: 3,
            onHome: widget.onHome,
            onCategories: widget.onCategories,
            onCart: widget.onCart,
            onWishlist: () {},
            onAccount: widget.onAccount,
          ),
        ),
      ),
    );
  }

  Widget _roundIcon(IconData icon, VoidCallback onTap) {
    return Material(
      color: Colors.white.withValues(alpha: .05),
      shape: CircleBorder(side: BorderSide(color: Theme.of(context).colorScheme.outline)),
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: SizedBox(
          width: 40,
          height: 40,
          child: Icon(icon,
              size: 19, color: Theme.of(context).colorScheme.onSurface),
        ),
      ),
    );
  }

  Widget _empty(ColorScheme scheme, LunzeraTokens tokens) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 20),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: .03),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Theme.of(context).colorScheme.outline),
      ),
      child: Column(
        children: [
          Icon(Icons.favorite_border_rounded, size: 42, color: tokens.muted),
          const SizedBox(height: 12),
          Text('لا توجد منتجات محفوظة بعد',
              style: TextStyle(
                  color: scheme.onSurface,
                  fontSize: 14,
                  fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text('اضغطي القلب على أي منتج ليظهر هنا فوراً.',
              textAlign: TextAlign.center,
              style: TextStyle(color: tokens.muted, fontSize: 11)),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: widget.onHome,
            style: FilledButton.styleFrom(
              backgroundColor: scheme.primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
            ),
            child: const Text('تسوّقي الآن'),
          ),
        ],
      ),
    );
  }
}

class PulseProductsPage extends StatefulWidget {
  const PulseProductsPage({
    super.key,
    required this.title,
    required this.initial,
    required this.isFavorite,
    required this.onToggle,
    required this.onAdd,
    required this.onOpen,
    this.categoryId,
    this.searchable = false,
  });

  final String title;
  final String? categoryId;
  final bool searchable;
  final List<Product> initial;
  final bool Function(String id) isFavorite;
  final Future<void> Function(String id) onToggle;
  final Future<void> Function(Product product) onAdd;
  final void Function(Product product) onOpen;

  @override
  State<PulseProductsPage> createState() => _PulseProductsPageState();
}

class _PulseProductsPageState extends State<PulseProductsPage> {
  late List<Product> _items = List<Product>.from(widget.initial);
  final _search = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final uri = Uri.parse('$apiBaseUrl/products').replace(queryParameters: {
        if (widget.categoryId != null) 'categoryId': widget.categoryId!,
        if (_search.text.trim().isNotEmpty) 'q': _search.text.trim(),
        'limit': '60',
      });
      final r = await http.get(uri).timeout(const Duration(seconds: 30));
      if (r.statusCode != 200) throw Exception('offline');
      final d = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      final items = (d['products'] as List? ?? [])
          .whereType<Map>()
          .map((m) => Product.fromJson(Map<String, dynamic>.from(m)))
          .toList();
      if (mounted) setState(() => _items = items);
    } catch (_) {
      if (mounted && _items.isEmpty) {
        setState(() => _error = 'تعذر تحميل المنتجات. تحققي من الاتصال.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = LunzeraTokens.of(context);
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Row(
                  children: [
                    Material(
                      color: Colors.white.withValues(alpha: .05),
                      shape: CircleBorder(side: BorderSide(color: scheme.outline)),
                      child: InkWell(
                        onTap: () => Navigator.pop(context),
                        customBorder: const CircleBorder(),
                        child: SizedBox(
                          width: 40,
                          height: 40,
                          child: Icon(Icons.arrow_forward_rounded,
                              size: 19, color: scheme.onSurface),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('LUNZERA',
                              style: TextStyle(
                                  color: tokens.muted,
                                  fontSize: 9,
                                  letterSpacing: 1.4,
                                  fontWeight: FontWeight.w800)),
                          Text(widget.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  color: scheme.onSurface,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900)),
                        ],
                      ),
                    ),
                    Text('${_items.length}',
                        style: TextStyle(
                            color: scheme.primary,
                            fontSize: 11,
                            fontWeight: FontWeight.w900)),
                  ],
                ),
              ),
              if (widget.searchable)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: TextField(
                    controller: _search,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _load(),
                    style: TextStyle(color: scheme.onSurface, fontSize: 12),
                    decoration: InputDecoration(
                      hintText: 'ابحثي عن منتج…',
                      prefixIcon: const Icon(Icons.search_rounded, size: 19),
                      suffixIcon: IconButton(
                        onPressed: () {
                          _search.clear();
                          _load();
                        },
                        icon: const Icon(Icons.close_rounded, size: 17),
                      ),
                    ),
                  ),
                ),
              if (_loading)
                LinearProgressIndicator(
                    minHeight: 2,
                    color: scheme.primary,
                    backgroundColor: scheme.primary.withValues(alpha: .12)),
              Expanded(
                child: _items.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                  _error == null
                                      ? Icons.shopping_bag_outlined
                                      : Icons.wifi_off_rounded,
                                  size: 34,
                                  color: tokens.muted),
                              const SizedBox(height: 10),
                              Text(_error ?? 'لا توجد منتجات مطابقة.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      color: tokens.muted, fontSize: 12)),
                              if (_error != null)
                                TextButton(
                                    onPressed: _load,
                                    child: const Text('إعادة المحاولة')),
                            ],
                          ),
                        ),
                      )
                    : GridView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 30),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          crossAxisSpacing: 10,
                          mainAxisSpacing: 10,
                          childAspectRatio: 1.1,
                        ),
                        itemCount: _items.length,
                        itemBuilder: (_, i) {
                          final p = _items[i];
                          return PulseProductCard(
                            product: p,
                            favorite: widget.isFavorite(p.id),
                            compareSelected:
                                ProductCompareSelection.contains(p.id),
                            onCompareToggle: () {
                              final ok = ProductCompareSelection.toggle(p);
                              if (!ok && context.mounted) {
                                LnmTopToast.show(context,
                                    'يمكن مقارنة 4 منتجات كحد أقصى',
                                    icon: Icons.compare_arrows);
                              }
                              if (mounted) setState(() {});
                            },
                            onFavorite: () async {
                              await widget.onToggle(p.id);
                              if (mounted) setState(() {});
                            },
                            onAdd: () => widget.onAdd(p),
                            onOpen: () => widget.onOpen(p),
                          );
                        },
                      ),
              ),
              // S5: شريط المقارنة في صفحة المنتجات أيضاً.
              CompareBar(onOpen: () => openProductCompare(context,
                  apiBaseUrl: apiBaseUrl)),
            ],
          ),
        ),
      ),
    );
  }
}
