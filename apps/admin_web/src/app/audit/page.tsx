'use client';

import { useEffect, useMemo, useState } from 'react';
import { useAdminToken } from '../admin-token';

const API = process.env.NEXT_PUBLIC_LUNZERA_API_URL || (process.env.NODE_ENV === 'production' ? 'https://lunzera-api-v2.onrender.com/api' : 'http://localhost:4000/api');

export default function AuditPage() {
  const [token] = useAdminToken();
  const [logs, setLogs] = useState<any[]>([]);
  const [query, setQuery] = useState('');
  const [action, setAction] = useState('');
  const [page, setPage] = useState(1);
  const [error, setError] = useState('');

  useEffect(() => {
    if (!token) return;
    fetch(API + '/admin/audit-logs?limit=500', { headers: { Authorization: 'Bearer ' + token } })
      .then(r => r.json()).then(d => setLogs(d.logs || [])).catch(() => setError('تعذر تحميل السجل.'));
  }, [token]);

  const actions = useMemo(() => [...new Set(logs.map(l => String(l.action || '')))].filter(Boolean), [logs]);
  const filtered = useMemo(() => {
    const q = query.trim().toLowerCase();
    return logs.filter(l => {
      if (action && l.action !== action) return false;
      if (!q) return true;
      return [l.action, l.entity_type, l.actor, l.details].some(v => String(v || '').toLowerCase().includes(q));
    });
  }, [logs, query, action]);

  const perPage = 25;
  const pages = Math.max(1, Math.ceil(filtered.length / perPage));
  const current = Math.min(page, pages);
  const shown = filtered.slice((current - 1) * perPage, current * perPage);

  return (
    <main dir="rtl" style={{ minHeight: '100vh', background: '#0f0f14', color: '#f8f8f8', padding: 28, fontFamily: 'Arial' }}>
      <a href="/" style={{ color: '#d4af37' }}>← العودة إلى لوحة التحكم</a>
      <h1 style={{ color: '#d4af37' }}>سجل التدقيق</h1>
      <p style={{ color: '#9e8e70', fontSize: 13 }}>{filtered.length} حدث مطابق من أصل {logs.length}</p>
      {error && <div className="alert error">{error}</div>}
      <div style={{ display: 'flex', gap: 10, flexWrap: 'wrap', margin: '14px 0 18px' }}>
        <input value={query} onChange={e => { setQuery(e.target.value); setPage(1); }} placeholder="بحث في الإجراءات والتفاصيل"
          style={{ padding: 10, borderRadius: 10, border: '1px solid #65502f', background: '#111', color: '#fff', minWidth: 260 }} />
        <select value={action} onChange={e => { setAction(e.target.value); setPage(1); }}
          style={{ padding: 10, borderRadius: 10, border: '1px solid #65502f', background: '#111', color: '#fff' }}>
          <option value="">كل الإجراءات</option>
          {actions.map(a => <option key={a} value={a}>{a}</option>)}
        </select>
      </div>
      <div style={{ maxWidth: 980 }}>
        {shown.map(l => (
          <article key={l.id} style={{ background: '#1c1a17', border: '1px solid #65502f', borderRadius: 10, padding: 12, marginBottom: 8 }}>
            <div style={{ display: 'flex', justifyContent: 'space-between', gap: 10 }}>
              <b style={{ color: '#d4af37' }}>{l.action}</b>
              <small style={{ color: '#777' }}>{new Date(l.created_at).toLocaleString('ar-LY')}</small>
            </div>
            <small style={{ color: '#b9aa91' }}>{l.entity_type} · {l.actor || 'النظام'}</small>
            {l.details && <details style={{ marginTop: 6 }}>
              <summary style={{ cursor: 'pointer', color: '#b9aa91', fontSize: 12 }}>التفاصيل</summary>
              <pre style={{ direction: 'ltr', textAlign: 'left', whiteSpace: 'pre-wrap', wordBreak: 'break-all', fontSize: 11, color: '#a89bb0', background: '#111', padding: 10, borderRadius: 8 }}>{String(l.details)}</pre>
            </details>}
          </article>
        ))}
        {!shown.length && <p style={{ color: '#9e8e70' }}>لا توجد سجلات مطابقة.</p>}
      </div>
      <div style={{ display: 'flex', gap: 10, alignItems: 'center', marginTop: 16, fontSize: 13 }}>
        <button className="softButton" disabled={current <= 1} onClick={() => setPage(p => p - 1)}>السابق</button>
        <span>صفحة {current} من {pages}</span>
        <button className="softButton" disabled={current >= pages} onClick={() => setPage(p => p + 1)}>التالي</button>
      </div>
    </main>
  );
}
