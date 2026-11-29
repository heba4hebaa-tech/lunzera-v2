'use client';
import { useCallback, useEffect, useState } from 'react';
import { useAdminToken } from '../admin-token';

const API = process.env.NEXT_PUBLIC_LUNZERA_API_URL || (process.env.NODE_ENV === 'production' ? 'https://lunzera-api-v2.onrender.com/api' : 'http://localhost:4000/api');

export default function ReportsPage() {
  const [token] = useAdminToken();
  const [data, setData] = useState<any>(null);
  const [message, setMessage] = useState('');

  useEffect(() => {
    if (!token) return;
    fetch(`${API}/admin/dashboard`, { headers: { Authorization: `Bearer ${token}` } })
      .then((r) => r.json()).then((d) => setData(d.dashboard)).catch(() => {});
  }, [token]);

  async function download(kind: string) {
    const r = await fetch(`${API}/admin/export/${kind}`, { headers: { Authorization: `Bearer ${token}` } });
    if (!r.ok) { setMessage('تعذر التصدير.'); return; }
    const blob = await r.blob();
    const a = document.createElement('a');
    a.href = URL.createObjectURL(blob);
    a.download = `${kind}.csv`;
    a.click();
    URL.revokeObjectURL(a.href);
  }

  const stats = data ? [
    ['إجمالي الطلبات', data.orders?.total || 0], ['قيد الانتظار', data.orders?.pending || 0],
    ['المبيعات الشهرية', data.sales?.monthOrderValueLyd || 0], ['الإيرادات المسلّمة', data.sales?.deliveredRevenueLyd || 0],
    ['العملاء', data.customers || 0], ['المنتجات النشطة', data.activeProducts || 0],
  ] : [];
  const max = Math.max(1, ...stats.map((s) => Number(s[1])));

  return <main dir="rtl" style={{ minHeight: '100vh', background: '#0f0f14', color: '#f8f8f8', padding: 28, fontFamily: 'Arial' }}>
    <a href="/" style={{ color: '#d4af37' }}>← العودة للوحة التحكم</a>
    <h1 style={{ color: '#d4af37' }}>التقارير والتصدير</h1>
    <section style={{ display: 'grid', gap: 12, maxWidth: 720 }}>
      {stats.map(([label, value]) => <div key={String(label)} style={{ background: '#1c1a17', border: '1px solid #65502f', borderRadius: 10, padding: 12 }}>
        <div style={{ display: 'flex', justifyContent: 'space-between' }}><span>{label}</span><b>{String(value)}</b></div>
        <div style={{ height: 8, background: '#333', borderRadius: 8, marginTop: 8, overflow: 'hidden' }}><div style={{ height: '100%', width: `${(Number(value) / max) * 100}%`, background: '#d4af37' }} /></div>
      </div>)}
    </section>
    <section style={{ marginTop: 24, display: 'flex', gap: 10, flexWrap: 'wrap' }}>
      {['orders', 'customers', 'inventory'].map((k) => <button key={k} onClick={() => void download(k)} style={{ padding: '10px 18px', borderRadius: 10, border: 0, background: '#d4af37', color: '#111', fontWeight: 800 }}>تصدير {k}</button>)}
    </section>
    {message && <p style={{ color: '#ff8b8b' }}>{message}</p>}
  </main>;
}
