'use client';

import { useCallback, useEffect, useState } from 'react';
import { useAdminToken } from '../admin-token';

const API = process.env.NEXT_PUBLIC_LUNZERA_API_URL || (process.env.NODE_ENV === 'production' ? 'https://lunzera-api-v2.onrender.com/api' : 'http://localhost:4000/api');

type Cart = { userId: string; customer: string; email?: string; phone?: string; items: number; valueLyd: number; lastActive: string };

export default function AbandonedCartsPage() {
  const [token] = useAdminToken();
  const [carts, setCarts] = useState<Cart[]>([]);
  const [hours, setHours] = useState(1);
  const [message, setMessage] = useState('');
  const [busy, setBusy] = useState(false);

  const call = useCallback(async (path: string, init: RequestInit = {}) => {
    const r = await fetch(API + path, {
      ...init,
      headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + token, ...(init.headers || {}) },
    });
    const d = await r.json();
    if (!r.ok) throw new Error(d.message || 'تعذر تنفيذ العملية');
    return d;
  }, [token]);

  const load = useCallback(async () => {
    if (!token) return;
    setBusy(true);
    try {
      const d = await call('/admin/abandoned-carts?hours=' + hours);
      setCarts(d.carts || []);
    } catch (e) {
      setMessage(e instanceof Error ? e.message : 'تعذر تحميل السلات.');
    } finally { setBusy(false); }
  }, [token, hours, call]);

  useEffect(() => { void load(); }, [load]);

  async function notifyAll() {
    setBusy(true);
    setMessage('');
    try {
      const d = await call('/admin/abandoned-carts/notify', { method: 'POST', body: JSON.stringify({ hours }) });
      setMessage(d.message || 'تم الإرسال.');
      await load();
    } catch (e) {
      setMessage(e instanceof Error ? e.message : 'تعذر إرسال التذاكر.');
    } finally { setBusy(false); }
  }

  const totalValue = carts.reduce((a, c) => a + Number(c.valueLyd || 0), 0);

  return (
    <main dir="rtl" style={{ minHeight: '100vh', background: '#0f0f14', color: '#f8f8f8', padding: 28, fontFamily: 'Arial' }}>
      <a href="/" style={{ color: '#d4af37' }}>← العودة إلى لوحة التحكم</a>
      <h1 style={{ color: '#d4af37', margin: '12px 0 4px' }}>السلات المهجورة</h1>
      <p style={{ color: '#9e8e70', fontSize: 13 }}>عملاء أضافوا منتجات إلى السلة ولم يكملوا الطلب</p>
      {message && <div className="alert error">{message}<button onClick={() => setMessage('')}>×</button></div>}

      <div style={{ display: 'flex', gap: 10, flexWrap: 'wrap', margin: '18px 0', alignItems: 'center' }}>
        <label style={{ fontSize: 13 }}>بدءاً من قبل
          <select value={hours} onChange={e => setHours(Number(e.target.value))} style={{ marginInlineStart: 8, padding: 9, borderRadius: 9, background: '#111', color: '#fff', border: '1px solid #65502f' }}>
            <option value={1}>ساعة</option><option value={3}>3 ساعات</option><option value={12}>12 ساعة</option><option value={24}>يوم</option><option value={72}>3 أيام</option>
          </select>
        </label>
        <button className="softButton" onClick={() => void load()} disabled={busy}>تحديث</button>
        <button onClick={() => void notifyAll()} disabled={busy || !carts.length}
          style={{ padding: '10px 18px', border: 0, borderRadius: 10, background: '#d4af37', color: '#111', fontWeight: 800, cursor: 'pointer' }}>
          إرسال تذكير للجميع ({carts.length})
        </button>
      </div>

      <div style={{ display: 'grid', gap: 10, maxWidth: 900 }}>
        <div style={{ display: 'flex', gap: 12 }}>
          <div className="statCard" style={{ flex: 1 }}><div className="statTitle">العملاء</div><div className="statValue">{carts.length}</div></div>
          <div className="statCard" style={{ flex: 1 }}><div className="statTitle">قيمة السلات</div><div className="statValue">{totalValue.toFixed(0)} د.ل</div></div>
        </div>
        {carts.map(c => (
          <article key={c.userId} style={{ background: '#1c1a17', border: '1px solid #65502f', borderRadius: 12, padding: 14 }}>
            <div style={{ display: 'flex', justifyContent: 'space-between' }}>
              <b>{c.customer || 'عميل'}</b>
              <span style={{ color: '#d4af37' }}>{Number(c.valueLyd).toFixed(0)} د.ل</span>
            </div>
            <div style={{ color: '#b9aa91', fontSize: 12, marginTop: 6 }}>
              {c.items} منتجات · آخر نشاط: {new Date(c.lastActive).toLocaleString('ar-LY')}
              {c.phone ? ` · ${c.phone}` : c.email ? ` · ${c.email}` : ''}
            </div>
          </article>
        ))}
        {!carts.length && !busy && <div className="emptyState">لا توجد سلات مهجورة في هذه الفترة.</div>}
      </div>
    </main>
  );
}
