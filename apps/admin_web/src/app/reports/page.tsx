'use client';

import { useCallback, useEffect, useState } from 'react';
import { useAdminToken } from '../admin-token';

const API = process.env.NEXT_PUBLIC_LUNZERA_API_URL || (process.env.NODE_ENV === 'production' ? 'https://lunzera-api-v2.onrender.com/api' : 'http://localhost:4000/api');
const statusLabels: Record<string, string> = {
  pending: 'قيد الانتظار', confirmed: 'مؤكد', preparing: 'قيد التجهيز', ready_for_delivery: 'جاهز للتوصيل',
  out_for_delivery: 'في الطريق', delivered: 'تم التسليم', cancelled: 'ملغي', failed_delivery: 'فشل التسليم',
};
const statusColors: Record<string, string> = {
  pending: '#D4AF37', confirmed: '#9B6BFF', preparing: '#2B5BD7', ready_for_delivery: '#E0A96D',
  out_for_delivery: '#6C4BD8', delivered: '#16A34A', cancelled: '#E5484D', failed_delivery: '#B06A3C',
};

export default function ReportsPage() {
  const [token] = useAdminToken();
  const [data, setData] = useState<any>(null);
  const [message, setMessage] = useState('');

  useEffect(() => {
    if (!token) return;
    fetch(API + '/admin/dashboard', { headers: { Authorization: 'Bearer ' + token } })
      .then(r => r.json()).then(d => setData(d.dashboard)).catch(() => setMessage('تعذر تحميل التقرير.'));
  }, [token]);

  async function download(kind: string) {
    const r = await fetch(API + '/admin/export/' + kind, { headers: { Authorization: 'Bearer ' + token } });
    if (!r.ok) { setMessage('تعذر التصدير.'); return; }
    const blob = await r.blob();
    const a = document.createElement('a');
    a.href = URL.createObjectURL(blob);
    a.download = kind + '.csv';
    a.click();
    URL.revokeObjectURL(a.href);
  }

  const series: any[] = data?.salesSeries || [];
  const statuses: Record<string, number> = data?.orderStatuses || {};
  const statusEntries = Object.entries(statuses).filter(([, n]) => Number(n) > 0);
  const statusTotal = statusEntries.reduce((a, [, n]) => a + Number(n), 0) || 1;
  const maxRevenue = Math.max(0, ...series.map(s => Number(s.revenue) || 0));
  const totalRevenue = series.reduce((a, s) => a + (Number(s.revenue) || 0), 0);

  let offset = 0;
  const donut = statusEntries.map(([key, n]) => {
    const pct = (Number(n) / statusTotal) * 100;
    const seg = { key, pct, color: statusColors[key] || '#888', offset };
    offset -= pct;
    return seg;
  });

  return (
    <main dir="rtl" style={{ minHeight: '100vh', background: '#0f0f14', color: '#f8f8f8', padding: 28, fontFamily: 'Arial' }}>
      <a href="/" style={{ color: '#d4af37' }}>← العودة إلى لوحة التحكم</a>
      <h1 style={{ color: '#d4af37', margin: '12px 0 4px' }}>التقارير والتحليلات</h1>
      <p style={{ color: '#9e8e70', marginBottom: 22, fontSize: 13 }}>مؤشرات حقيقية من قاعدة البيانات · آخر 7 أيام</p>
      {message && <div className="alert error">{message}</div>}

      <section style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit,minmax(190px,1fr))', gap: 12, marginBottom: 20 }}>
        {[
          ['إجمالي الطلبات', data?.orders?.total],
          ['طلبات اليوم', data?.sales?.todayOrders],
          ['قيمة الطلبات هذا الشهر', data?.sales?.monthOrderValueLyd],
          ['إيرادات المُسلَّم', data?.sales?.deliveredRevenueLyd],
          ['العملاء النشطون', data?.customers],
          ['متغيرات منخفضة المخزون', data?.lowStockVariants],
        ].map(([label, value]) => (
          <div key={String(label)} style={{ background: '#1c1a17', border: '1px solid #65502f', borderRadius: 14, padding: 16 }}>
            <div style={{ color: '#9e8e70', fontSize: 12 }}>{label}</div>
            <div style={{ fontSize: 24, fontWeight: 800, color: '#d4af37', marginTop: 6 }}>
              {value == null ? '—' : Number(value).toLocaleString('ar-LY')}
            </div>
          </div>
        ))}
      </section>

      <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit,minmax(320px,1fr))', gap: 18 }}>
        <section style={{ background: '#1c1a17', border: '1px solid #65502f', borderRadius: 16, padding: 20 }}>
          <h2 style={{ fontSize: 17, marginBottom: 4 }}>الإيرادات خلال 7 أيام</h2>
          <p style={{ color: '#9e8e70', fontSize: 12, marginBottom: 16 }}>الإجمالي: {totalRevenue.toLocaleString('ar-LY')} د.ل</p>
          <div style={{ display: 'flex', alignItems: 'flex-end', gap: 8, height: 180 }}>
            {series.length ? series.map((s: any) => (
              <div key={s.day} title={s.day + ' — ' + s.revenue + ' د.ل'} style={{ flex: 1, textAlign: 'center' }}>
                <div style={{ fontSize: 10, color: '#d4af37', marginBottom: 4 }}>{Number(s.revenue) > 0 ? Math.round(Number(s.revenue)) : ''}</div>
                <div style={{ height: maxRevenue > 0 ? Math.max(4, (Number(s.revenue) / maxRevenue) * 140) : 4, background: 'linear-gradient(180deg,#d4af37,#a11d5c)', borderRadius: '6px 6px 0 0' }} />
                <div style={{ fontSize: 10, color: '#9e8e70', marginTop: 6 }}>{String(s.day).slice(5)}</div>
              </div>
            )) : <div style={{ color: '#9e8e70', margin: 'auto' }}>لا توجد بيانات كافية</div>}
          </div>
        </section>

        <section style={{ background: '#1c1a17', border: '1px solid #65502f', borderRadius: 16, padding: 20 }}>
          <h2 style={{ fontSize: 17, marginBottom: 4 }}>توزيع حالات الطلبات</h2>
          <p style={{ color: '#9e8e70', fontSize: 12, marginBottom: 16 }}>إجمالي الطلبات: {statusTotal}</p>
          <div style={{ display: 'flex', alignItems: 'center', gap: 24, flexWrap: 'wrap' }}>
            <svg width="150" height="150" viewBox="0 0 42 42">
              <circle cx="21" cy="21" r="15.9" fill="none" stroke="#33302b" strokeWidth="7" />
              {donut.map(d => (
                <circle key={d.key} cx="21" cy="21" r="15.9" fill="none" stroke={d.color} strokeWidth="7"
                  strokeDasharray={d.pct + ' ' + (100 - d.pct)} strokeDashoffset={d.offset} />
              ))}
              <text x="21" y="20.5" textAnchor="middle" fontSize="7" fontWeight="900" fill="#d4af37">{statusTotal}</text>
              <text x="21" y="27" textAnchor="middle" fontSize="3" fill="#9e8e70">طلب</text>
            </svg>
            <div style={{ display: 'grid', gap: 6, fontSize: 12 }}>
              {statusEntries.map(([key, n]) => (
                <div key={key}><span style={{ display: 'inline-block', width: 9, height: 9, borderRadius: 3, background: statusColors[key] || '#888', marginInlineEnd: 8 }} />
                  {statusLabels[key] || key} — {n} ({((Number(n) / statusTotal) * 100).toFixed(0)}%)</div>
              ))}
              {!statusEntries.length && <span style={{ color: '#9e8e70' }}>لا توجد طلبات بعد</span>}
            </div>
          </div>
        </section>
      </div>

      <section style={{ marginTop: 24, display: 'flex', gap: 10, flexWrap: 'wrap' }}>
        {['orders', 'customers', 'products', 'audit'].map(k => (
          <button key={k} onClick={() => void download(k)} style={{ padding: '11px 18px', border: '1px solid #65502f', borderRadius: 10, background: '#1c1a17', color: '#d4af37', cursor: 'pointer' }}>
            تصدير {k === 'orders' ? 'الطلبات' : k === 'customers' ? 'العملاء' : k === 'products' ? 'المنتجات' : 'سجل التدقيق'} CSV
          </button>
        ))}
      </section>
    </main>
  );
}
