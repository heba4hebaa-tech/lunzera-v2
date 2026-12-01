'use client';

import Link from 'next/link';
import { useEffect, useState } from 'react';
import { usePathname } from 'next/navigation';
import NavIcon from './nav-icon';
import { navGroups } from '../lib/nav';
import { useI18n } from '../lib/i18n';
import { api, listOf } from '../lib/api';

/** شارة عدد الموافقات المعلّقة في القائمة الجانبية (W6). */
function ApprovalsBadge({ active }: { active: boolean }) {
  const [count, setCount] = useState(0);
  const pathname = usePathname() || '/';

  useEffect(() => {
    let alive = true;
    const token = (() => { try { return sessionStorage.getItem('lunzera-admin-token') ?? ''; } catch { return ''; } })();
    if (!token) return;
    api<{ total?: number }>(`/admin/approvals?status=pending&limit=50`, { token })
      .then((d) => {
        if (!alive) return;
        const rows = listOf<any>(d, 'approvals', 'requests', 'items');
        setCount(rows.length || Number(d.total) || 0);
      })
      .catch(() => { if (alive) setCount(0); });
    return () => { alive = false; };
  }, [pathname]);

  if (!count) return null;
  return (
    <span className={active ? 'navBadge on' : 'navBadge'} aria-label={`${count} موافقة معلّقة`}>
      {count > 99 ? '99+' : count}
    </span>
  );
}

/** مبدّل اللغة في أعلى الشريط الجانبي (W8) — محفوظ في localStorage. */
function LangToggle() {
  const { lang, toggle } = useI18n();
  return (
    <button
      className="langToggle"
      onClick={toggle}
      aria-label="تغيير اللغة / Change language"
      title="تغيير اللغة / Change language"
      dir="ltr"
    >
      {lang === 'ar' ? 'EN' : 'ع'}
    </button>
  );
}

export default function AppSidebar() {
  const pathname = usePathname() || '/';
  const { t } = useI18n();

  return (
    <aside className="sidebar">
      <div className="sideBrand">
        <div className="logoMark" id="brandLogo">L<span>✦</span>NZERA</div>
        <div className="sideBrandMeta">
          <div className="sideCaption">ADMIN CONSOLE</div>
          <div className="sideLive"><i /> {t('side.live')}</div>
        </div>
        <LangToggle />
      </div>

      <nav>
        {groupsFor(pathname, t)}
      </nav>

      <div className="sideFoot">
        <div className="cpHint"><kbd>Ctrl</kbd><kbd>K</kbd> {t('side.searchHint')}</div>
        <div className="sideFootUser">
          <span className="sideAvatar">L</span>
          <div className="sideFootText">
            <b>{t('side.team')}</b>
            <small>{t('side.console')}</small>
          </div>
          <span className="sideFootDot" />
        </div>
        <div className="sideFootMeta">
          <span>{t('side.version')}</span>
          <a href="/settings">{t('side.settings')}</a>
        </div>
      </div>
    </aside>
  );

  function groupsFor(path: string, translate: (k: string) => string) {
    return navGroups.map((g) => (
      <div key={g.titleKey} className="navSection">
        <div className="navGroup">{translate(g.titleKey)}</div>
        {g.items.map((it) => {
          const active = it.href === '/' ? path === '/' : path === it.href || path.startsWith(it.href + '/');
          return (
            <Link key={it.href} href={it.href} className={active ? 'navItem active' : 'navItem'} aria-current={active ? 'page' : undefined}>
              <span className="navIcon" aria-hidden="true"><NavIcon glyph={it.glyph} /></span>
              <span className="navLabel">{translate(it.labelKey)}</span>
              {it.href === '/approvals' ? <ApprovalsBadge active={active} /> : null}
            </Link>
          );
        })}
      </div>
    ));
  }
}
