'use client';

import { useCallback, useEffect, useMemo, useState } from 'react';
import { useAdminToken } from '../admin-token';
import { LoadingState, EmptyState, ErrorState } from '../../components/states';

const API = process.env.NEXT_PUBLIC_LUNZERA_API_URL || (process.env.NODE_ENV === 'production' ? 'https://lunzera-api-v2.onrender.com/api' : 'http://localhost:4000/api');

type CalOrder = { id: string; orderNumber: number; status: string; deliveryWindow?: string; orderDate: string; totalLyd: number; customerName?: string };

export default function DeliveryCalendarPage() {
  const [token] = useAdminToken();
  const [month, setMonth] = useState(() => new Date().toISOString().slice(0, 7));
  const [orders, setOrders] = useState<CalOrder[]>([]);
  const [loading, setLoading] = useState(true); const [error, setError] = useState<string | null>(null);

  const load = useCallback(async () => {
    if (!token) return; setLoading(true); setError(null);
    try { const r = await fetch(`${API}/admin/delivery/calendar?month=${month}`, { headers: { Authorization: 'Bearer ' + token } }).then(r => r.json()); setOrders(r.orders || []); }
    catch { setError('تعذر التحميل'); } finally { setLoading(false); }
  }, [token, month]);
  useEffect(() => { void load(); }, [load]);

  const byDay = useMemo(() => { const m = new Map<string, CalOrder[]>(); for (const o of orders) { const k = o.orderDate; (m.get(k) || m.set(k, []).get(k)!).push(o); } return m; }, [orders]);
  const [y, mo] = month.split('-').map(Number);
  const daysInMonth = new Date(y, mo, 0).getDate();
  const firstDow = new Date(y, mo - 1, 1).getDay();
  function shift(dir: number) { const d = new Date(y, mo - 1 + dir, 1); setMonth(d.toISOString().slice(0, 7)); }

  if (loading) return <LoadingState />;
  if (error) return <ErrorState message={error} retry={load} />;

  const cells: (number | null)[] = [...Array(firstDow).fill(null), ...Array.from({ length: daysInMonth }, (_, i) => i + 1)];
  return (
    <main dir="rtl" className="page">
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
        <h1>تقويم التوصيل</h1>
        <div style={{ display: 'flex', gap: 8, alignItems: 'center' }}><button onClick={() => shift(-1)}>›</button><span>{month}</span><button onClick={() => shift(1)}>‹</button></div>
      </div>
      {orders.length === 0 ? <EmptyState title="لا طلبات هذا الشهر" /> : null}
      <div style={{ display: 'grid', gridTemplateColumns: 'repeat(7,1fr)', gap: 6, marginTop: 14 }}>
        {['الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت'].map(d => <div key={d} className="muted" style={{ textAlign: 'center', fontSize: 12 }}>{d}</div>)}
        {cells.map((day, i) => { const key = day ? `${month}-${String(day).padStart(2, '0')}` : ''; const list = day ? (byDay.get(key) || []) : []; return (
          <div key={i} className="card" style={{ minHeight: 84, padding: 6 }}><div className="muted" style={{ fontSize: 11 }}>{day || ''}</div>
            {list.slice(0, 3).map(o => <div key={o.id} title={o.customerName} style={{ fontSize: 10, margin: '2px 0', padding: 2, borderRadius: 4, background: 'var(--gold,#D5AD63)', color: '#000' }}>#{o.orderNumber} {o.deliveryWindow || ''}</div>)}
            {list.length > 3 && <div className="muted" style={{ fontSize: 10 }}>+{list.length - 3}</div>}
          </div>); })}
      </div>
    </main>
  );
}
