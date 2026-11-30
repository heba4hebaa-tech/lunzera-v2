'use client';

import Link from 'next/link';
import { usePathname } from 'next/navigation';
import NavIcon from './nav-icon';

type Item = { href: string; label: string; glyph: string };
type Group = { title: string; items: Item[] };

const groups: Group[] = [
  {
    title: 'الرئيسية',
    items: [
      { href: '/', label: 'لوحة التحكم', glyph: '⌂' },
      { href: '/reports', label: 'التقارير', glyph: '◷' },
    ],
  },
  {
    title: 'المبيعات',
    items: [
      { href: '/orders', label: 'الطلبات', glyph: '▤' },
      { href: '/returns', label: 'المرتجعات', glyph: '↩' },
      { href: '/offers', label: 'العروض المحدودة', glyph: '★' },
      { href: '/marketing', label: 'التسويق والحملات', glyph: '♬' },
      { href: '/crm', label: 'العملاء CRM', glyph: '♙' },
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
    title: 'الفريق',
    items: [
      { href: '/staff', label: 'إدارة الموظفين', glyph: '♧' },
      { href: '/stores', label: 'الفروع والمتاجر', glyph: '▧' },
      { href: '/roles', label: 'الأدوار والصلاحيات', glyph: '▣' },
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
    title: 'التصميم والنمو',
    items: [
      { href: '/appearance', label: 'إعدادات المظهر', glyph: '✦' },
      { href: '/banners', label: 'البانرات والإعلانات', glyph: '▤' },
      { href: '/reviews', label: 'المراجعات', glyph: '★' },
      { href: '/abandoned', label: 'السلات المهجورة', glyph: '🛒' },
      { href: '/price-alerts', label: 'تنبيهات الأسعار', glyph: '◷' },
      { href: '/notifications', label: 'الإشعارات', glyph: '✉' },
    ],
  },
  {
    title: 'النظام',
    items: [
      { href: '/settings', label: 'الإعدادات', glyph: '⚙' },
      { href: '/support', label: 'تذاكر الدعم', glyph: '☎' },
      { href: '/health', label: 'صحة النظام', glyph: '◷' },
      { href: '/backups', label: 'النسخ الاحتياطي', glyph: '▤' },
      { href: '/audit', label: 'سجل التدقيق', glyph: '☰' },
      { href: '/change-password', label: 'تغيير كلمة المرور', glyph: '🔒' },
    ],
  },
];

export default function AppSidebar() {
  const pathname = usePathname() || '/';
  return (
    <aside className="sidebar">
      <div className="logoMark" id="brandLogo">L<span>✦</span>NZERA</div>
      <div className="sideCaption">مركز إدارة المتجر</div>
      <nav>
        {groups.map((g) => (
          <div key={g.title} style={{ display: 'contents' }}>
            <div className="navGroup">{g.title}</div>
            {g.items.map((it) => {
              const active = it.href === '/' ? pathname === '/' : pathname === it.href || pathname.startsWith(it.href + '/');
              return (
                <Link key={it.href} href={it.href} className={active ? 'navItem active' : 'navItem'}>
                  <span className="navIcon"><NavIcon glyph={it.glyph} /></span>
                  {it.label}
                </Link>
              );
            })}
          </div>
        ))}
      </nav>
      <div className="sideBottom">
        <span className="onlineDot" /> متصل بخدمة LUNZERA
        <br /><small>الإصدار 2.0 · العملة LYD</small>
      </div>
    </aside>
  );
}
