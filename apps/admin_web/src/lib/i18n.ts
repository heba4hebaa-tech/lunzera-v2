'use client';

/**
 * i18n بسيط للوحة الإدارة (W8):
 * - لغتان: `ar` (افتراضي) و `en`.
 * - `useI18n()` يوفّر: اللغة الحالية، `t(key)` للترجمة، ومبدّل اللغة.
 * - الاختيار محفوظ في localStorage['lunzera_lang'].
 * - التراجع: اللغة الحالية ← العربية ← المفتاح نفسه (fallback).
 */
import { createContext, useCallback, useContext, useEffect, useMemo, useState, type ReactNode } from 'react';

export type Lang = 'ar' | 'en';
export const LANG_KEY = 'lunzera_lang';

type Dict = Record<string, string>;

const ar: Dict = {
  // ——— عام ———
  'common.search': 'بحث',
  'common.save': 'حفظ',
  'common.cancel': 'إلغاء',
  'common.add': 'إضافة',
  'common.delete': 'حذف',
  'common.loading': 'جارٍ التحميل...',
  'common.error': 'حدث خطأ',
  'common.retry': 'إعادة المحاولة',
  'common.close': 'إغلاق',
  'common.confirm': 'تأكيد',
  'common.create': 'إنشاء',
  'common.edit': 'تعديل',
  'common.refresh': 'تحديث',
  'common.all': 'الكل',
  'common.actions': 'إجراءات',
  'common.status': 'الحالة',
  'common.date': 'التاريخ',
  'common.total': 'الإجمالي',
  'common.name': 'الاسم',
  'common.notes': 'ملاحظات',
  'common.quantity': 'الكمية',
  'common.price': 'السعر',
  'common.prev': 'السابق',
  'common.next': 'التالي',
  'common.noData': 'لا توجد بيانات لعرضها حالياً',
  'common.loadingData': 'جارٍ تحميل البيانات...',
  'common.today': 'اليوم',
  'common.export': 'تصدير',
  'common.import': 'استيراد',
  'common.reason': 'السبب',
  'common.approve': 'قبول',
  'common.reject': 'رفض',
  'common.send': 'إرسال',
  'common.print': 'طباعة',
  'common.type': 'النوع',
  'common.customer': 'العميل',
  'common.product': 'المنتج',
  'common.page': 'صفحة',
  'common.of': 'من',
  'common.results': 'نتيجة',
  'common.pending': 'بانتظار',
  'common.decision': 'القرار',
  'common.recipients': 'المستلمون',
  'common.frequency': 'التكرار',

  // ——— القائمة الجانبية ———
  'nav.ops': 'العمليات',
  'nav.sales': 'المبيعات',
  'nav.catalog': 'الكتالوج',
  'nav.comms': 'التواصل',
  'nav.design': 'التجربة',
  'nav.system': 'النظام',
  'nav.dashboard': 'لوحة التحكم',
  'nav.orders': 'الطلبات',
  'nav.staff': 'الموظفون والمندوبون',
  'nav.stores': 'الفروع والمتاجر',
  'nav.reports': 'التقارير',
  'nav.analytics': 'التحليلات',
  'nav.purchaseOrders': 'أوامر الشراء',
  'nav.approvals': 'الموافقات',
  'nav.deliveryCalendar': 'تقويم التوصيل',
  'nav.crm': 'العملاء CRM',
  'nav.offers': 'العروض المحدودة',
  'nav.marketing': 'التسويق والحملات',
  'nav.returns': 'المرتجعات',
  'nav.products': 'المنتجات',
  'nav.categories': 'التصنيفات والكوبونات',
  'nav.colors': 'الألوان الجاهزة',
  'nav.media': 'مكتبة الوسائط',
  'nav.inbox': 'الصندوق الموحد',
  'nav.socialCenter': 'مركز السوشيال ميديا',
  'nav.assistant': 'مساعد الذكاء الاصطناعي',
  'nav.appearance': 'إعدادات المظهر',
  'nav.banners': 'البانرات والإعلانات',
  'nav.reviews': 'المراجعات',
  'nav.abandoned': 'السلات المهجورة',
  'nav.priceAlerts': 'تنبيهات الأسعار',
  'nav.notifications': 'الإشعارات',
  'nav.settings': 'الإعدادات',
  'nav.roles': 'الأدوار والصلاحيات',
  'nav.support': 'تذاكر الدعم',
  'nav.health': 'صحة النظام',
  'nav.backups': 'النسخ الاحتياطي',
  'nav.audit': 'سجل التدقيق',
  'side.live': 'متصل · مباشر',
  'side.team': 'فريق LUNZERA',
  'side.console': 'لوحة الإدارة · LYD',
  'side.version': 'الإصدار 2.0',
  'side.settings': 'الإعدادات',
  'side.searchHint': 'بحث سريع · Ctrl+K',

  // ——— عناوين الصفحات ———
  'page.dashboard': 'لوحة التحكم',
  'page.orders': 'إدارة الطلبات',
  'page.reports': 'التقارير والتحليلات',
  'page.analytics': 'التحليلات',
  'page.purchaseOrders': 'أوامر الشراء',
  'page.approvals': 'لوحة الموافقات',
  'page.deliveryCalendar': 'تقويم التوصيل',
  'page.returns': 'الإرجاعات والمخزون',
  'page.reviews': 'مراجعات المنتجات',
  'page.settings': 'الإعدادات',
  'page.appearance': 'استوديو التصميم',
  'page.customize': 'تخصيص اللوحة',
  'page.widgets': 'بطاقات اللوحة',

  // ——— لوحة التحكم (W1) ———
  'dash.customize': 'تخصيص اللوحة',
  'dash.sections': 'أقسام اللوحة',
  'dash.cards': 'بطاقات المؤشرات',
  'dash.secHero': 'البانر الترحيبي',
  'dash.secKpis': 'شبكة المؤشرات',
  'dash.secSales': 'نشاط المبيعات',
  'dash.secQuick': 'وصول سريع',
  'dash.secRecent': 'أحدث الطلبات',
  'dash.reset': 'إعادة الضبط',
  'dash.moveUp': 'تحريك لأعلى',
  'dash.moveDown': 'تحريك لأسفل',
  'dash.show': 'إظهار البطاقة',
  'dash.hide': 'إخفاء البطاقة',
  'dash.widgetHint': 'رتّب الأقسام والبطاقات وأخفِ ما لا تحتاجه — يُحفظ الترتيب تلقائياً في هذا المتصفح.',
  'kpi.totalOrders': 'إجمالي الطلبات',
  'kpi.pendingOrders': 'طلبات قيد الانتظار',
  'kpi.customers': 'العملاء',
  'kpi.activeProducts': 'منتجات نشطة',
  'kpi.monthRevenue': 'إيراد الشهر',
  'kpi.deliveredRevenue': 'إيراد المسلَّم',
  'kpi.todayOrders': 'طلبات اليوم',
  'kpi.lowStock': 'مخزون منخفض',

  // ——— حالات الطلبات ———
  'status.pending': 'قيد الانتظار',
  'status.confirmed': 'مؤكد',
  'status.preparing': 'قيد التجهيز',
  'status.ready_for_delivery': 'جاهز للتوصيل',
  'status.out_for_delivery': 'في الطريق',
  'status.delivered': 'تم التسليم',
  'status.cancelled': 'ملغي',
  'status.failed_delivery': 'فشل التسليم',
  'status.approved': 'مقبول',
  'status.rejected': 'مرفوض',
  'status.completed': 'تم التنفيذ',
  'status.draft': 'مسودة',
  'status.sent': 'مُرسل',
  'status.received': 'مستلم',
  'status.open': 'مفتوح',

  // ——— لغة الواجهة ———
  'lang.switch': 'English',
  'lang.current': 'اللغة العربية',
  'lang.label': 'تغيير اللغة',
};

const en: Dict = {
  'common.search': 'Search',
  'common.save': 'Save',
  'common.cancel': 'Cancel',
  'common.add': 'Add',
  'common.delete': 'Delete',
  'common.loading': 'Loading...',
  'common.error': 'Something went wrong',
  'common.retry': 'Retry',
  'common.close': 'Close',
  'common.confirm': 'Confirm',
  'common.create': 'Create',
  'common.edit': 'Edit',
  'common.refresh': 'Refresh',
  'common.all': 'All',
  'common.actions': 'Actions',
  'common.status': 'Status',
  'common.date': 'Date',
  'common.total': 'Total',
  'common.name': 'Name',
  'common.notes': 'Notes',
  'common.quantity': 'Qty',
  'common.price': 'Price',
  'common.prev': 'Previous',
  'common.next': 'Next',
  'common.noData': 'Nothing to show yet',
  'common.loadingData': 'Loading data...',
  'common.today': 'Today',
  'common.export': 'Export',
  'common.import': 'Import',
  'common.reason': 'Reason',
  'common.approve': 'Approve',
  'common.reject': 'Reject',
  'common.send': 'Send',
  'common.print': 'Print',
  'common.type': 'Type',
  'common.customer': 'Customer',
  'common.product': 'Product',
  'common.page': 'Page',
  'common.of': 'of',
  'common.results': 'results',
  'common.pending': 'Pending',
  'common.decision': 'Decision',
  'common.recipients': 'Recipients',
  'common.frequency': 'Frequency',

  'nav.ops': 'Operations',
  'nav.sales': 'Sales',
  'nav.catalog': 'Catalog',
  'nav.comms': 'Communication',
  'nav.design': 'Experience',
  'nav.system': 'System',
  'nav.dashboard': 'Dashboard',
  'nav.orders': 'Orders',
  'nav.staff': 'Staff & Couriers',
  'nav.stores': 'Stores',
  'nav.reports': 'Reports',
  'nav.analytics': 'Analytics',
  'nav.purchaseOrders': 'Purchase Orders',
  'nav.approvals': 'Approvals',
  'nav.deliveryCalendar': 'Delivery Calendar',
  'nav.crm': 'Customers CRM',
  'nav.offers': 'Flash Offers',
  'nav.marketing': 'Marketing',
  'nav.returns': 'Returns',
  'nav.products': 'Products',
  'nav.categories': 'Categories & Coupons',
  'nav.colors': 'Color Presets',
  'nav.media': 'Media Library',
  'nav.inbox': 'Unified Inbox',
  'nav.socialCenter': 'Social Center',
  'nav.assistant': 'AI Assistant',
  'nav.appearance': 'Appearance',
  'nav.banners': 'Banners',
  'nav.reviews': 'Reviews',
  'nav.abandoned': 'Abandoned Carts',
  'nav.priceAlerts': 'Price Alerts',
  'nav.notifications': 'Notifications',
  'nav.settings': 'Settings',
  'nav.roles': 'Roles & Permissions',
  'nav.support': 'Support Tickets',
  'nav.health': 'System Health',
  'nav.backups': 'Backups',
  'nav.audit': 'Audit Log',
  'side.live': 'Live',
  'side.team': 'LUNZERA Team',
  'side.console': 'Admin console · LYD',
  'side.version': 'Version 2.0',
  'side.settings': 'Settings',
  'side.searchHint': 'Quick search · Ctrl+K',

  'page.dashboard': 'Dashboard',
  'page.orders': 'Order Management',
  'page.reports': 'Reports & Analytics',
  'page.analytics': 'Analytics',
  'page.purchaseOrders': 'Purchase Orders',
  'page.approvals': 'Approvals',
  'page.deliveryCalendar': 'Delivery Calendar',
  'page.returns': 'Returns & Inventory',
  'page.reviews': 'Product Reviews',
  'page.settings': 'Settings',
  'page.appearance': 'Design Studio',
  'page.customize': 'Customize Dashboard',
  'page.widgets': 'Dashboard cards',

  'dash.customize': 'Customize dashboard',
  'dash.sections': 'Dashboard sections',
  'dash.cards': 'KPI cards',
  'dash.secHero': 'Welcome banner',
  'dash.secKpis': 'KPI grid',
  'dash.secSales': 'Sales activity',
  'dash.secQuick': 'Quick links',
  'dash.secRecent': 'Recent orders',
  'dash.reset': 'Reset',
  'dash.moveUp': 'Move up',
  'dash.moveDown': 'Move down',
  'dash.show': 'Show card',
  'dash.hide': 'Hide card',
  'dash.widgetHint': 'Reorder and hide sections and cards — the layout is saved in this browser.',
  'kpi.totalOrders': 'Total orders',
  'kpi.pendingOrders': 'Pending orders',
  'kpi.customers': 'Customers',
  'kpi.activeProducts': 'Active products',
  'kpi.monthRevenue': 'Month revenue',
  'kpi.deliveredRevenue': 'Delivered revenue',
  'kpi.todayOrders': "Today's orders",
  'kpi.lowStock': 'Low stock',

  'status.pending': 'Pending',
  'status.confirmed': 'Confirmed',
  'status.preparing': 'Preparing',
  'status.ready_for_delivery': 'Ready for delivery',
  'status.out_for_delivery': 'Out for delivery',
  'status.delivered': 'Delivered',
  'status.cancelled': 'Cancelled',
  'status.failed_delivery': 'Failed delivery',
  'status.approved': 'Approved',
  'status.rejected': 'Rejected',
  'status.completed': 'Completed',
  'status.draft': 'Draft',
  'status.sent': 'Sent',
  'status.received': 'Received',
  'status.open': 'Open',

  'lang.switch': 'العربية',
  'lang.current': 'English',
  'lang.label': 'Change language',
};

const dicts: Record<Lang, Dict> = { ar, en };

export type I18nCtx = {
  lang: Lang;
  setLang: (l: Lang) => void;
  toggle: () => void;
  t: (key: string) => string;
};

const Ctx = createContext<I18nCtx>({
  lang: 'ar',
  setLang: () => undefined,
  toggle: () => undefined,
  t: (key: string) => key,
});

function readStoredLang(): Lang {
  if (typeof window === 'undefined') return 'ar';
  try {
    const raw = localStorage.getItem(LANG_KEY);
    return raw === 'en' ? 'en' : 'ar';
  } catch {
    return 'ar';
  }
}

export function I18nProvider({ children }: { children: ReactNode }) {
  const [lang, setLangState] = useState<Lang>('ar');

  useEffect(() => {
    setLangState(readStoredLang());
  }, []);

  useEffect(() => {
    if (typeof document === 'undefined') return;
    document.documentElement.lang = lang;
    // نُبقي اتجاه RTL لأن الواجهة كلها مبنية عليه؛ الترجمة فقط تتغيّر.
  }, [lang]);

  const setLang = useCallback((l: Lang) => {
    setLangState(l);
    try {
      localStorage.setItem(LANG_KEY, l);
    } catch {
      /* ignore */
    }
  }, []);

  const toggle = useCallback(() => {
    setLangState((prev) => {
      const next: Lang = prev === 'ar' ? 'en' : 'ar';
      try {
        localStorage.setItem(LANG_KEY, next);
      } catch {
        /* ignore */
      }
      return next;
    });
  }, []);

  const t = useCallback(
    (key: string) => dicts[lang]?.[key] ?? ar[key] ?? key,
    [lang],
  );

  const value = useMemo<I18nCtx>(() => ({ lang, setLang, toggle, t }), [lang, setLang, toggle, t]);

  return <Ctx.Provider value={value}>{children}</Ctx.Provider>;
}

export function useI18n(): I18nCtx {
  return useContext(Ctx);
}
