import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:lunzera_common/lnm_animations.dart';

/// S15/U7 — شاشات تعريفية أول تشغيل: 3 شرائح تُعرض مرة واحدة فقط.
class OnboardingPage extends StatefulWidget {
  const OnboardingPage({super.key, this.onDone});

  final VoidCallback? onDone;

  static const String _seenKey = 'lunzera_onboarded';

  /// هل يجب عرض الشرائح؟ (مرة واحدة فقط وبعد أول تشغيل)
  static Future<bool> shouldShow() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_seenKey) != true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> markShown() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_seenKey, true);
    } catch (_) {}
  }

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _Slide {
  const _Slide(this.icon, this.title, this.body);
  final IconData icon;
  final String title;
  final String body;
}

const _slides = <_Slide>[
  _Slide(
    Icons.storefront_outlined,
    'مرحباً بك في LUNZERA',
    'تسوّقي منتجاتك المفضلة بأسعار واضحة وتوصيل سريع إلى باب منزلك.',
  ),
  _Slide(
    Icons.local_shipping_outlined,
    'تابعي طلبك لحظة بلحظة',
    'خريطة مباشرة للمندوب وتحديثات فورية لحالة طلبك حتى التسليم.',
  ),
  _Slide(
    Icons.card_giftcard_outlined,
    'نقاط وإحالات ومكافآت',
    'اكسب نقاطاً مع كل طلب، شاركي كود دعواتك، ونبّهكنا لانخفاض الأسعار.',
  ),
];

class _OnboardingPageState extends State<OnboardingPage> {
  final _controller = PageController();
  int _index = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    await OnboardingPage.markShown();
    widget.onDone?.call();
  }

  void _next() {
    if (_index >= _slides.length - 1) {
      _finish();
      return;
    }
    _controller.nextPage(
        duration: const Duration(milliseconds: 340), curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: _finish,
                  child: const Text('تخطي'),
                ),
              ),
              Expanded(
                child: PageView.builder(
                  controller: _controller,
                  itemCount: _slides.length,
                  onPageChanged: (i) => setState(() => _index = i),
                  itemBuilder: (_, i) {
                    final slide = _slides[i];
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(30, 10, 30, 10),
                      child: LnmFadeIn(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              width: 150,
                              height: 150,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: LinearGradient(colors: [
                                  scheme.primary.withValues(alpha: .16),
                                  scheme.secondary.withValues(alpha: .12),
                                ]),
                                border: Border.all(
                                    color: scheme.primary
                                        .withValues(alpha: .30)),
                              ),
                              child:
                                  Icon(slide.icon, size: 64, color: scheme.primary),
                            ),
                            const SizedBox(height: 30),
                            Text(
                              slide.title,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  fontSize: 23, fontWeight: FontWeight.w900),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              slide.body,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  fontSize: 14,
                                  height: 1.7,
                                  color: scheme.onSurface
                                      .withValues(alpha: .68)),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              // مؤشرات الشرائح
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(_slides.length, (i) {
                  final active = i == _index;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 240),
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    width: active ? 26 : 9,
                    height: 9,
                    decoration: BoxDecoration(
                      color: active
                          ? scheme.primary
                          : scheme.primary.withValues(alpha: .25),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  );
                }),
              ),
              Padding(
                padding: const EdgeInsets.all(22),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _next,
                    child: Padding(
                      padding: const EdgeInsets.all(13),
                      child: Text(_index >= _slides.length - 1
                          ? 'ابدئي التسوق'
                          : 'التالي'),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
