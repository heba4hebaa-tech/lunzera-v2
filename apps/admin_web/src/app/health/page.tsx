'use client';
import { useCallback, useEffect, useState } from 'react';
import { useAdminToken } from '../admin-token';

const API = process.env.NEXT_PUBLIC_LUNZERA_API_URL || (process.env.NODE_ENV === 'production' ? 'https://lunzera-api-v2.onrender.com/api' : 'http://localhost:4000/api');

const channelLabels: Record<string, string> = { meta: 'Messenger / Facebook', whatsapp: 'WhatsApp Cloud', instagram: 'Instagram' };

function ago(iso?: string) {
  if (!iso) return 'لم يصل شيء بعد';
  const diff = Date.now() - new Date(iso).getTime();
  const m = Math.round(diff / 60000);
  if (m < 1) return 'الآن';
  if (m < 60) return `قبل ${m} دقيقة`;
  const h = Math.round(m / 60);
  if (h < 24) return `قبل ${h} ساعة`;
  return `قبل ${Math.round(h / 24)} يوم`;
}

export default function HealthPage() {
  const [token] = useAdminToken();
  const [data, setData] = useState<any>(null);
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);
  const [report, setReport] = useState('');

  const load = useCallback(async () => {
    if (!token) return;
    try {
      const r = await fetch(`${API}/admin/system-health`, { headers: { Authorization: `Bearer ${token}` } });
      const d = await r.json();
      if (!r.ok) throw new Error(d.message || 'تعذر جلب البيانات');
      setData(d);
      setError('');
    } catch (e) { setError(e instanceof Error ? e.message : 'خطأ'); }
  }, [token]);

  useEffect(() => { void load(); }, [load]);

  async function sendDaily() {
    setBusy(true);
    try {
      const r = await fetch(`${API}/admin/reports/daily-push`, { method: 'POST', headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` } });
      const d = await r.json();
      setReport(d.body || d.message || 'تم الإرسال.');
    } catch (e) { setReport(e instanceof Error ? e.message : 'تعذر الإرسال'); }
    finally { setBusy(false); }
  }

  const card = (title: string, value: any, hint?: string) => (
    <div style={{ background: '#1c1a17', border: '1px solid #65502f', borderRadius: 14, padding: 18, minWidth: 180 }}>
      <div style={{ color: '#b9aa91', fontSize: 13 }}>{title}</div>
      <div style={{ fontSize: 26, fontWeight: 800, color: '#d4af37', marginTop: 6 }}>{value}</div>
      {hint && <div style={{ color: '#8a8175', fontSize: 12, marginTop: 4 }}>{hint}</div>}
    </div>
  );

  return (
    <main dir="rtl" style={{ minHeight: '100vh', background: '#0f0f14', color: '#f8f8f8', padding: 28, fontFamily: 'Arial' }}>
      <a href="/" style={{ color: '#d4af37' }}>← العودة للوحة التحكم</a>
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
        <h1 style={{ color: '#d4af37' }}>صحة النظام</h1>
        <button onClick={() => void load()} style={{ padding: '9px 16px', borderRadius: 10, border: '1px solid #65502f', background: '#111', color: '#fff', cursor: 'pointer' }}>تحديث</button>
      </div>

      {error && <p style={{ color: '#ff8b8b' }}>{error}</p>}
      {!data && !error && <p>جارٍ التحميل...</p>}

      {data && (
        <>
          <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit,minmax(190px,1fr))', gap: 14, marginBottom: 20 }}>
            {card('قاعدة البيانات', data.db?.status === 'connected' ? 'متصلة' : 'غير متصلة', String(data.db?.latencyMs ?? '-') + ' ms')}
            {card('Firebase Push', data.push?.configured ? 'مُهيأ' : 'غير مُهيأ', String(data.push?.tokens ?? 0) + ' جهاز مسجّل')}
            {card('الترحيلات', data.migrations, 'عدد ملفات القاعدة المطبقة')}
            {card('طلبات اليوم', data.today?.orders, String(data.today?.users ?? 0) + ' مستخدم')}
            {card('محادثات دعم مفتوحة', data.queues?.openSupportThreads)}
            {card('إرجاعات معلّقة', data.queues?.pendingReturns)}
            {card('أصناف منخفضة', data.queues?.lowStockItems, String('الحد الأدنى ' + (data.queues?.lowStockThreshold ?? '-')))}
          </div>

          <section style={{ background: '#1c1a17', border: '1px solid #65502f', borderRadius: 14, padding: 18, marginBottom: 18 }}>
            <h3 style={{ marginTop: 0, color: '#d4af37' }}>حالة استقبال الـ Webhooks</h3>
            {Object.keys(data.webhooks || {}).length === 0 && <p>لم يصل أي webhook بعد. التحقق من Meta/WhatsApp/Instagram سيُسجَّل هنا تلقائياً.</p>}
            <ul style={{ paddingLeft: 18 }}>
              {Object.entries(data.webhooks || {}).map(([key, v]: [string, any]) => (
                <li key={key} style={{ marginBottom: 6 }}>
                  <b>{channelLabels[key] || key}</b> — آخر استقبال: {ago(v?.last)} · {v?.hits ?? 0} طلب منذ بداية التشغيل
                </li>
              ))}
            </ul>
          </section>

          <section style={{ background: '#1c1a17', border: '1px solid #65502f', borderRadius: 14, padding: 18 }}>
            <h3 style={{ marginTop: 0, color: '#d4af37' }}>التقرير اليومي</h3>
            <p style={{ color: '#b9aa91' }}>يرسل ملخص مبيعات وطلبات أمس مع أعمال الدعم والإرجاعات إلى المدراء عبر Push.</p>
            <button disabled={busy} onClick={() => void sendDaily()} style={{ padding: '10px 18px', border: 0, borderRadius: 10, background: '#d4af37', color: '#111', fontWeight: 800, cursor: 'pointer' }}>
              {busy ? 'جارٍ الإرسال...' : 'إرسال التقرير الآن'}
            </button>
            {report && <p style={{ color: '#8fe0a0' }}>{report}</p>}
          </section>
        </>
      )}
    </main>
  );
}
