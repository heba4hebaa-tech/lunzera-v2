'use client';

import { useCallback, useEffect, useState } from 'react';
import { useAdminToken } from '../admin-token';
import { LoadingState, EmptyState, ErrorState } from '../../components/states';
import { useI18n } from '../../lib/i18n';

const API = process.env.NEXT_PUBLIC_LUNZERA_API_URL || (process.env.NODE_ENV === 'production' ? 'https://lunzera-api-v2.onrender.com/api' : 'http://localhost:4000/api');

type Overview = {
  revenueSeries?: Array<{ day: string; revenue: number }>;
  topProducts?: Array<{ name: string; quantity: number; revenue: number }>;
  heatmap?: Array<{ dow: number; hour: number; count: number }>;
  repeatRate?: number;
  comparison?: { revenueChangePct?: number; ordersChangePct?: number };
  totalRevenueLyd?: number; orders?: number; aovLyd?: number;
};
type Funnel = Record<string, number>;

export default function AnalyticsPage() {
  const { t } = useI18n();
  const [token] = useAdminToken();
  const [days, setDays] = useState(30);
  const [data, setData] = useState<Overview | null>(null);
  const [funnel, setFunnel] = useState<Funnel>({});
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  const load = useCallback(async () => {
    if (!token) return; setLoading(true); setError(null);
    try {
      const [o, f] = await Promise.all([
        fetch(`${API}/admin/analytics/overview?days=${days}`, { headers: { Authorization: 'Bearer ' + token } }).then(r => r.json()),
        fetch(`${API}/admin/analytics/funnel?days=${days}`, { headers: { Authorization: 'Bearer ' + token } }).then(r => r.json()),
      ]);
      setData(o.overview || o); setFunnel(f.funnel || f || {});
    } catch { setError(t('common.error')); } finally { setLoading(false); }
  }, [token, days, t]);

  useEffect(() => { void load(); }, [load]);

  if (loading) return <LoadingState />;
  if (error) return <ErrorState message={error} retry={load} />;

  const series = data?.revenueSeries || data?.heatmap && [] || [];
  const revenueSeries = (data?.revenueSeries || []) as Array<{ day: string; revenue: number }>;
  const maxRev = Math.max(1, ...revenueSeries.map(s => Number(s.revenue) || 0));
  const topProducts = data?.topProducts || [];
  const funnelEntries = Object.entries(funnel).filter(([, v]) => typeof v === 'number');
  const heat = data?.heatmap || [];

  return (
    <main dir="rtl" className="page analytics-page">
      <header style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: 12 }}>
        <div><h1>التحليلات</h1><p className="muted">إيرادات، تحويلات، وأداء المنتجات</p></div>
        <div style={{ display: 'flex', gap: 8 }}>
          {[7, 30, 90].map(d => <button key={d} className={days === d ? 'chip active' : 'chip'} onClick={() => setDays(d)}>{d} يوم</button>)}
        </div>
      </header>

      <section className="kpi-grid" style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit,minmax(180px,1fr))', gap: 12, margin: '18px 0' }}>
        <Kpi label="إجمالي الإيرادات" value={fmt(data?.totalRevenueLyd)} suffix="د.ل" />
        <Kpi label="عدد الطلبات" value={fmt(data?.orders)} />
        <Kpi label="متوسط قيمة الطلب" value={fmt(data?.aovLyd)} suffix="د.ل" />
        <Kpi label="معدل العملاء المتكررين" value={data?.repeatRate != null ? Math.round((data.repeatRate as number) * 100) + '%' : '—'} />
      </section>

      <section className="card" style={{ marginBottom: 18 }}>
        <h2>الإيرادات اليومية</h2>
        {revenueSeries.length ? (
          <svg viewBox={`0 0 ${revenueSeries.length * 14} 120`} style={{ width: '100%', height: 160 }} preserveAspectRatio="none" aria-label="منحنى الإيرادات">
            {revenueSeries.map((s, i) => {
              const h = ((Number(s.revenue) || 0) / maxRev) * 100;
              return <rect key={s.day} x={i * 14 + 2} y={110 - h} width={10} height={h} rx={2} fill="var(--gold,#D5AD63)"><title>{s.day}: {s.revenue}</title></rect>;
            })}
          </svg>
        ) : <EmptyState title="لا بيانات بعد" />}
      </section>

      <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit,minmax(320px,1fr))', gap: 18 }}>
        <section className="card">
          <h2>أفضل المنتجات</h2>
          {topProducts.length ? <ul className="list">{topProducts.slice(0, 10).map((p, i) => <li key={i}><span>{p.name}</span><span className="muted">{fmt(p.revenue)} · {p.quantity}</span></li>)}</ul> : <EmptyState title="لا بيانات" />}
        </section>
        <section className="card">
          <h2>قمع التحويل</h2>
          {funnelEntries.length ? <ul className="list">{funnelEntries.map(([k, v]) => <li key={k}><span>{k}</span><span className="muted">{v}</span></li>)}</ul> : <EmptyState title="لا أحداث بعد" />}
        </section>
        <section className="card">
          <h2>خريطة الطلبات (يوم × ساعة)</h2>
          {heat.length ? <Heatmap cells={heat} /> : <EmptyState title="لا بيانات" />}
        </section>
      </div>
      {series.length === 0 && null}
    </main>
  );
}

function Kpi({ label, value, suffix }: { label: string; value: string; suffix?: string }) {
  return <div className="card kpi"><div className="muted">{label}</div><div className="kpi-value">{value}{suffix ? ` ${suffix}` : ''}</div></div>;
}
function fmt(n: unknown): string { const v = Number(n); return Number.isFinite(v) ? v.toLocaleString('ar-LY', { maximumFractionDigits: 2 }) : '—'; }

function Heatmap({ cells }: { cells: Array<{ dow: number; hour: number; count: number }> }) {
  const max = Math.max(1, ...cells.map(c => c.count));
  const days = ['الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت'];
  return (
    <div style={{ overflowX: 'auto' }}>
      <table className="heatmap" style={{ borderCollapse: 'collapse', fontSize: 10 }}>
        <tbody>
          {days.map((d, dow) => (
            <tr key={dow}>
              <th style={{ padding: 2 }}>{d}</th>
              {Array.from({ length: 24 }, (_, h) => { const c = cells.find(x => x.dow === dow && x.hour === h)?.count || 0; const a = c / max; return <td key={h} title={`${d} ${h}:00 — ${c}`} style={{ width: 14, height: 14, background: `rgba(213,173,99,${a})`, border: '1px solid var(--line,#333)' }} />; })}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}
