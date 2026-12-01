'use client';

/**
 * لوحة الأوامر Ctrl+K (W9):
 * - بحث فوري (fuzzy) في صفحات التنقّل + بحث حيّ في الطلبات.
 * - تنقّل بالأسهم، Enter للفتح، Esc للإغلاق.
 */
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { useRouter } from 'next/navigation';
import { navItems } from '../lib/nav';
import { useI18n } from '../lib/i18n';
import { api, getToken } from '../lib/api';

type Result =
  | { kind: 'nav'; id: string; href: string; label: string }
  | { kind: 'order'; id: string; orderNumber: string; customer: string; status: string };

/** مطابقة فوضوية بسيطة: تجاهل الحروف كبيرة/صغيرة + تسلسل حروف متتابع. */
function fuzzy(haystack: string, needle: string): boolean {
  const h = haystack.toLowerCase();
  const n = needle.trim().toLowerCase();
  if (!n) return true;
  if (h.includes(n)) return true;
  let i = 0;
  for (const ch of h) {
    if (ch === n[i]) i++;
    if (i === n.length) return true;
  }
  return false;
}

export default function CommandPalette() {
  const { t } = useI18n();
  const router = useRouter();
  const [open, setOpen] = useState(false);
  const [query, setQuery] = useState('');
  const [orders, setOrders] = useState<Result[]>([]);
  const [ordersBusy, setOrdersBusy] = useState(false);
  const [active, setActive] = useState(0);
  const inputRef = useRef<HTMLInputElement>(null);
  const listRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'k') {
        e.preventDefault();
        setOpen((v) => !v);
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, []);

  useEffect(() => {
    if (open) {
      setQuery('');
      setOrders([]);
      setActive(0);
      setTimeout(() => inputRef.current?.focus(), 30);
    }
  }, [open]);

  // بحث حيّ في الطلبات (fetch عند الكتابة مع debounce).
  useEffect(() => {
    if (!open || query.trim().length < 2) {
      setOrders([]);
      return;
    }
    const token = getToken();
    if (!token) return;
    let cancelled = false;
    const timer = setTimeout(() => {
      setOrdersBusy(true);
      api<{ orders?: any[] }>(`/admin/orders?q=${encodeURIComponent(query.trim())}&limit=6`, { token })
        .then((d) => {
          if (cancelled) return;
          setOrders(
            (d.orders || []).slice(0, 6).map((o) => ({
              kind: 'order' as const,
              id: String(o.id),
              orderNumber: String(o.orderNumber ?? o.id),
              customer: String(o.customerName || '—'),
              status: String(o.status || ''),
            })),
          );
        })
        .catch(() => { if (!cancelled) setOrders([]); })
        .finally(() => { if (!cancelled) setOrdersBusy(false); });
    }, 260);
    return () => { cancelled = true; clearTimeout(timer); };
  }, [open, query]);

  const navResults: Result[] = useMemo(() => {
    const list = navItems.map((it) => ({ kind: 'nav' as const, id: it.href, href: it.href, label: t(it.labelKey) }));
    if (!query.trim()) return list;
    return list.filter((r) => fuzzy(r.label, query) || fuzzy(r.id, query));
  }, [query, t]);

  const results: Result[] = useMemo(() => (query.trim().length >= 2 ? [...navResults, ...orders] : navResults), [navResults, orders, query]);

  useEffect(() => { setActive(0); }, [query, orders.length]);

  useEffect(() => {
    const el = listRef.current?.querySelector<HTMLElement>('[data-active="true"]');
    el?.scrollIntoView({ block: 'nearest' });
  }, [active, results.length]);

  const go = useCallback((r: Result) => {
    setOpen(false);
    if (r.kind === 'nav') {
      router.push(r.href);
    } else {
      try {
        sessionStorage.setItem('lunzera_open_order', r.id);
      } catch { /* ignore */ }
      router.push('/orders');
    }
  }, [router]);

  const onKeyDown = (e: React.KeyboardEvent) => {
    if (e.key === 'Escape') { e.preventDefault(); setOpen(false); }
    else if (e.key === 'ArrowDown') { e.preventDefault(); setActive((i) => (i + 1) % Math.max(1, results.length)); }
    else if (e.key === 'ArrowUp') { e.preventDefault(); setActive((i) => (i - 1 + results.length) % Math.max(1, results.length)); }
    else if (e.key === 'Enter') { e.preventDefault(); const r = results[active]; if (r) go(r); }
  };

  return (
    <>
      <button
        className="cpFab"
        aria-label={`${t('common.search')} (Ctrl+K)`}
        title={`${t('common.search')} · Ctrl+K`}
        onClick={() => setOpen(true)}
      >
        <span aria-hidden="true">⌕</span>
        <span className="cpFabText">{t('common.search')}</span>
        <kbd>Ctrl+K</kbd>
      </button>

      {open && (
        <div className="cpOverlay" onClick={() => setOpen(false)} role="presentation">
          <div
            className="cpModal"
            role="dialog"
            aria-modal="true"
            aria-label={t('common.search')}
            onClick={(e) => e.stopPropagation()}
          >
            <div className="cpInputRow">
              <span className="cpMag" aria-hidden="true">⌕</span>
              <input
                ref={inputRef}
                value={query}
                onChange={(e) => setQuery(e.target.value)}
                onKeyDown={onKeyDown}
                placeholder={`${t('common.search')}... (${t('nav.orders')})`}
                aria-label={t('common.search')}
                autoComplete="off"
              />
              <button className="cpClose" aria-label={t('common.close')} onClick={() => setOpen(false)}>×</button>
            </div>
            <div className="cpList" ref={listRef} role="listbox" aria-label={t('common.search')}>
              {results.map((r, i) => (
                <button
                  key={r.kind + r.id}
                  role="option"
                  aria-selected={i === active}
                  data-active={i === active}
                  className={i === active ? 'cpItem active' : 'cpItem'}
                  onMouseEnter={() => setActive(i)}
                  onClick={() => go(r)}
                >
                  <span className="cpIcon" aria-hidden="true">{r.kind === 'nav' ? '▸' : '▤'}</span>
                  <span className="cpMain">
                    <b>{r.kind === 'nav' ? r.label : `#${r.orderNumber}`}</b>
                    <small>{r.kind === 'nav' ? r.id : `${r.customer}${r.status ? ' · ' + t('status.' + r.status) : ''}`}</small>
                  </span>
                  <span className="cpKind">{r.kind === 'nav' ? 'صفحة' : t('nav.orders')}</span>
                </button>
              ))}
              {ordersBusy && <div className="cpBusy">{t('common.loadingData')}</div>}
              {!results.length && !ordersBusy && <div className="cpBusy">{t('common.noData')}</div>}
            </div>
            <div className="cpFoot">
              <span><kbd>↑</kbd><kbd>↓</kbd> تنقّل</span>
              <span><kbd>Enter</kbd> فتح</span>
              <span><kbd>Esc</kbd> {t('common.close')}</span>
            </div>
          </div>
        </div>
      )}
    </>
  );
}
