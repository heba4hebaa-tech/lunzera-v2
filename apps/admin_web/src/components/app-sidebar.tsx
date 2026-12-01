'use client';

import Link from 'next/link';
import { usePathname } from 'next/navigation';
import NavIcon from './nav-icon';

type Item = { href: string; label: string; glyph: string };
type Group = { title: string; items: Item[] };

const groups: Group[] = [
  {
    title: 'العمليات',
    items: [
      { href: '/', label: 'لوحة التحكم', glyph: '⌂' },
      { href: '/orders', label: 'الطلبات', glyph: '▤' },
      { href: '/staff', label: 'الموظفون والمندوبون', glyph: '♧' },
      { href: '/stores', label: 'الفروع والمتاجر', glyph: '▧' },
      { href: '/reports', label: 'التقارير', glyph: '◷' },
    ],
  },
  {
    title: 'المبيعات',
    items: [
      { href: '/crm', label: 'العملاء CRM', glyph: '♙' },
      { href: '/offers', label: 'العروض المحدودة', glyph: '★' },
      { href: '/marketing', label: 'التسويق والحملات', glyph: '♬' },
      { href: '/returns', label: 'المرتجعات', glyph: '↩' },
    ],
  },
  {
    title: 'الكتالوج',
    items: [
      { href: '/products', label: 'المنتجات', glyph: '◇' },
      { href: '/catalog', label: 'التصنيفات والكوبونات', glyph: '✧' },
      { href: '/colors', label: 'الألوان الجاهزة', glyph: '♥' },
      { href: '/media', label: 'مكتبة الوسائط', glyph: '▧' },
    ],
  },
  {
    title: 'التواصل',
    items: [
      { href: '/social/inbox', label: 'الصندوق الموحد', glyph: '✉' },
      { href: '/social/center', label: 'مركز السوشيال ميديا', glyph: '◎' },
      { href: '/assistant', label: 'مساعد الذكاء الاصطناعي', glyph: '✧' },
    ],
  },
  {
    title: 'التجربة',
    items: [
      { href: '/appearance', label: 'إعدادات المظهر', glyph: '✦' },
      { href: '/banners', label: 'البانرات والإعلانات', glyph: '▣' },
      { href: '/reviews', label: 'المراجعات', glyph: '★' },
      { href: '/abandoned', label: 'السلات المهجورة', glyph: '『' },
      { href: '/price-alerts', label: 'تنبيهات الأسعار', glyph: '◷' },
      { href: '/notifications', label: 'الإشعارات', glyph: '✉' },
    ],
  },
  {
    title: 'النظام',
    items: [
      { href: '/settings', label: 'الإعدادات', glyph: '⚙' },
      { href: '/roles', label: 'الأدوار والصلاحيات', glyph: '▣' },
      { href: '/support', label: 'تذاكر الدعم', glyph: '☎' },
      { href: '/health', label: 'صحة النظام', glyph: '◷' },
      { href: '/backups', label: 'النسخ الاحتياطي', glyph: '▤' },
      { href: '/audit', label: 'سجل التدقيق', glyph: '☰' },
    ],
  },
];

export default function AppSidebar() {
  const pathname = usePathname() || '/';
  return (
    <aside className="sidebar">
      <div className="sideBrand">
        <div className="logoMark" id="brandLogo">L<span>✦</span>NZERA</div>
        <div className="sideBrandMeta">
          <div className="sideCaption">ADMIN CONSOLE</div>
          <div className="sideLive"><i /> متصل · مباشر</div>
        </div>
      </div>

      <nav>
        {groups.map((g) => (
          <div key={g.title} className="navSection">
            <div className="navGroup">{g.title}</div>
            {g.items.map((it) => {
              const active = it.href === '/' ? pathname === '/' : pathname === it.href || pathname.startsWith(it.href + '/');
              return (
                <Link key={it.href} href={it.href} className={active ? 'navItem active' : 'navItem'}>
                  <span className="navIcon"><NavIcon glyph={it.glyph} /></span>
                  <span className="navLabel">{it.label}</span>
                </Link>
              );
            })}
          </div>
        ))}
      </nav>

      <div className="sideFoot">
        <div className="sideFootUser">
          <span className="sideAvatar">L</span>
          <div className="sideFootText">
            <b>فريق LUNZERA</b>
            <small>لوحة الإدارة · LYD</small>
          </div>
          <span className="sideFootDot" />
        </div>
        <div className="sideFootMeta">
          <span>الإصدار 2.0</span>
          <a href="/settings">الإعدادات</a>
        </div>
      </div>
    </aside>
  );
}
