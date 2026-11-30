'use client';

import { useCallback, useEffect, useState } from 'react';
import { useAdminToken } from '../admin-token';

const API = process.env.NEXT_PUBLIC_LUNZERA_API_URL || (process.env.NODE_ENV === 'production' ? 'https://lunzera-api-v2.onrender.com/api' : 'http://localhost:4000/api');

export default function PriceAlertsPage() {
  const [token] = useAdminToken();
  const [alerts, setAlerts] = useState<any[]>([]);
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
    // Customers' alerts are read directly from the database through a lightweight admin view.
    try {
      const d = await call('/admin/price-alerts');
      setAlerts(d.alerts || []);
    } catch (e) {
      setMessage(e instanceof Error ? e.message : 'تعذر تحميل التنبيهات.');
    } finally { setBusy(false); }
  }, [token, call]);

  useEffect(() => { void load(); }, [load]);

  async function check() {
    setBusy(true);
    setMessage('');
    try {
      const d = await call('/admin/price-alerts/check', { method: 'POST', body: '{}' });
      setMessage(d.message || 'تم الفحص.');
      await load();
    } catch (e) {
      setMessage(e instanceof Error ? e.message : 'تعذر إرسال التنبيهات.');
    } finally { setBusy(false); }
  }

  return (
    <main dir="rtl" style={{ minHeight: '100vh', background: '#0f0f14', color: '#f8f8f8', padding: 28, fontFamily: 'Arial' }}>
      <a href="/" style={{ color: '#d4af37' }}>← العودة إلى لوحة التحكم</a>
      <h1 style={{ color: '#d4af37', margin: '12px 0 4px' }}>تنبيهات انخفاض السعر</h1>
      <p style={{ color: '#9e8e70', fontSize: 13 }}>العملاء الذين ينتظرون وصول منتجات إلى سعر محدد</p>
      {message && <div className="alert error">{message}<button onClick={() => setMessage('')}>×</button></div>}
      <div style={{ margin: '18px 0', display: 'flex', gap: 10 }}>
        <button className="softButton" onClick={() => void load()} disabled={busy}>تحديث</button>
        <button onClick={() => void check()} disabled={busy} style={{ padding: '10px 18px', border: 0, borderRadius: 10, background: '#d4af37', color: '#111', fontWeight: 800, cursor: 'pointer' }}>
          فحص وإرسال التنبيهات المستحقة
        </button>
      </div>
      <div className="tableWrap" style={{ maxWidth: 900 }}>
        <table><thead><tr><th>العميل</th><th>المنتج</th><th>السعر المستهدف</th><th>السعر الحالي</th><th>الحالة</th></tr></thead>
          <tbody>{alerts.map(a => {
            const reached = Number(a.currentPriceLyd) <= Number(a.targetPriceLyd);
            return <tr key={a.id || a.productId}>
              <td>{a.customerName || a.email || a.phone || '—'}</td>
              <td>{a.nameAr}</td>
              <td>{Number(a.targetPriceLyd).toFixed(3)} د.ل</td>
              <td>{Number(a.currentPriceLyd).toFixed(3)} د.ل</td>
              <td><span className={'statusPill' + (reached ? ' good' : '')}>{reached ? 'تم الوصول ✓' : 'قيد الانتظار'}</span></td>
            </tr>;
          })}</tbody></table>
        {!alerts.length && !busy && <div className="emptyState">لا توجد تنبيهات سعر حالياً.</div>}
      </div>
    </main>
  );
}
