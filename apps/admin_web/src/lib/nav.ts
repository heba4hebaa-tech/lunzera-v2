/** بنية التنقّل المشتركة بين القائمة الجانبية ولوحة الأوامر (Ctrl+K). */

export type NavItem = { href: string; labelKey: string; glyph: string };
export type NavGroup = { titleKey: string; items: NavItem[] };

export const navGroups: NavGroup[] = [
  {
    titleKey: 'nav.ops',
    items: [
      { href: '/', labelKey: 'nav.dashboard', glyph: '⌂' },
      { href: '/orders', labelKey: 'nav.orders', glyph: '▤' },
      { href: '/staff', labelKey: 'nav.staff', glyph: '♧' },
      { href: '/stores', labelKey: 'nav.stores', glyph: '▧' },
      { href: '/reports', labelKey: 'nav.reports', glyph: '◷' },
      { href: '/analytics', labelKey: 'nav.analytics', glyph: '◎' },
      { href: '/purchase-orders', labelKey: 'nav.purchaseOrders', glyph: '▤(' },
      { href: '/approvals', labelKey: 'nav.approvals', glyph: '✓' },
      { href: '/delivery-calendar', labelKey: 'nav.deliveryCalendar', glyph: '▦' },
    ],
  },
  {
    titleKey: 'nav.sales',
    items: [
      { href: '/crm', labelKey: 'nav.crm', glyph: '♙' },
      { href: '/offers', labelKey: 'nav.offers', glyph: '★' },
      { href: '/marketing', labelKey: 'nav.marketing', glyph: '♬' },
      { href: '/returns', labelKey: 'nav.returns', glyph: '↩' },
    ],
  },
  {
    titleKey: 'nav.catalog',
    items: [
      { href: '/products', labelKey: 'nav.products', glyph: '◇' },
      { href: '/catalog', labelKey: 'nav.categories', glyph: '✧' },
      { href: '/colors', labelKey: 'nav.colors', glyph: '♥' },
      { href: '/media', labelKey: 'nav.media', glyph: '▧' },
    ],
  },
  {
    titleKey: 'nav.comms',
    items: [
      { href: '/social/inbox', labelKey: 'nav.inbox', glyph: '✉' },
      { href: '/social/center', labelKey: 'nav.socialCenter', glyph: '◎' },
      { href: '/assistant', labelKey: 'nav.assistant', glyph: '✧' },
    ],
  },
  {
    titleKey: 'nav.design',
    items: [
      { href: '/appearance', labelKey: 'nav.appearance', glyph: '✦' },
      { href: '/banners', labelKey: 'nav.banners', glyph: '▣' },
      { href: '/reviews', labelKey: 'nav.reviews', glyph: '★' },
      { href: '/abandoned', labelKey: 'nav.abandoned', glyph: '『' },
      { href: '/price-alerts', labelKey: 'nav.priceAlerts', glyph: '◷' },
      { href: '/notifications', labelKey: 'nav.notifications', glyph: '✉' },
    ],
  },
  {
    titleKey: 'nav.system',
    items: [
      { href: '/settings', labelKey: 'nav.settings', glyph: '⚙' },
      { href: '/roles', labelKey: 'nav.roles', glyph: '▣' },
      { href: '/support', labelKey: 'nav.support', glyph: '☎' },
      { href: '/health', labelKey: 'nav.health', glyph: '◷' },
      { href: '/backups', labelKey: 'nav.backups', glyph: '▤' },
      { href: '/audit', labelKey: 'nav.audit', glyph: '☰' },
    ],
  },
];

export const navItems: NavItem[] = navGroups.flatMap((g) => g.items);
