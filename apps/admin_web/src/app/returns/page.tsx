'use client';
import { lnmPrompt } from '../../components/dialogs';
import { useCallback, useEffect, useState } from 'react';
import { useAdminToken } from '../admin-token';

const API = process.env.NEXT_PUBLIC_LUNZERA_API_URL || (process.env.NODE_ENV === 'production' ? 'https://lunzera-api-v2.onrender.com/api' : 'http://localhost:4000/api');

const labels: Record<string, string> = { pending: 'قيد المراجعة', approved: 'مقبول', rejected: 'مرفوض', completed: 'تم التنفيذ' };
const colors: Record<string, string> = { pending: '#e0a800', approved: '#4caf50', rejected: '#ef5350', completed: '#42a5f5' };

export default function ReturnsPage() {
  const [token] = useAdminToken();
  const [rows, setRows] = useState<any[]>([]);
  const [message, setMessage] = useState('');
  const [scan, setScan] = useState<any>(null);
  const [busy, setBusy] = useState(false);

  const call = useCallback(async (path: string, init: RequestInit = {}) => {
    const r = await fetch(`${API}${path}`, { ...init, headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}`, ...(init.headers || {}) } });
    return r.json();
  }, [token]);

  const load = useCallback(async () => {
    if (!token) return;
    const d = await call('/admin/returns');
    setRows(d.returns || []);
  }, [token, call]);

  useEffect(() => { void load(); }, [load]);

  async function decide(id: string, status: string) {
    const note = await lnmPrompt(status === 'rejected' ? 'سبب الرفض (اختياري)' : 'ملاحظة للمعميل (اختياري)') ?? '';
    setBusy(true);
    const d = await call(`/admin/returns/${id}`, { method: 'PATCH', body: JSON.stringify({ status, note }) });
    setMessage(d.message || (d.success ? 'تم التحديث.' : 'تعذر التحديث.'));
    setBusy(false);
    await load();
  }

  async function scanStock() {
    setBusy(true);
    const d = await call('/admin/inventory/low-stock-scan', { method: 'POST' });
    setScan(d);
    setBusy(false);
    setMessage(d.items?.length ? `${d.items.length} صنف تحت الحد الأدنى.` : 'كل الأصناف ضمن المخزون الآمن.');
  }

  return (
    <main dir="rtl" style={{ minHeight: '100vh', background: '#0f0f14', color: '#f8f8f8', padding: 28, fontFamily: 'Arial' }}>
      <a href="/" style={{ color: '#d4af37' }}>← العودة للوحة التحكم</a>
      <h1 style={{ color: '#d4af37' }}>الإرجاعات والمخزون</h1>

      <div style={{ display: 'flex', gap: 10, marginBottom: 16, flexWrap: 'wrap' }}>
        <button disabled={busy} onClick={() => void scanStock()} style={{ padding: '10px 18px', border: 0, borderRadius: 10, background: '#d4af37', color: '#111', fontWeight: 800, cursor: 'pointer' }}>
          فحص المخزون المنخفض وإرسال تنبيه
        </button>
        <button disabled={busy} onClick={() => void load()} style={{ padding: '10px 18px', borderRadius: 10, border: '1px solid #65502f', background: '#111', color: '#fff', cursor: 'pointer' }}>
          تحديث القائمة
        </button>
      </div>

      {message && <p style={{ color: '#d4af37' }}>{message}</p>}

      {scan && (
        <section style={{ background: '#1c1a17', border: '1px solid #65502f', borderRadius: 12, padding: 16, marginBottom: 18 }}>
          <h3 style={{ marginTop: 0 }}>نتيجة الفحص (الحد الأدنى: {scan.threshold})</h3>
          {!scan.items?.length && <p>لا توجد أصناف منخفضة المخزون.</p>}
          <ul>{(scan.items || []).map((i: any) => <li key={i.variantId}>{i.productName} — {i.color || ''} {i.size || ''} : {i.stock}</li>)}</ul>
          <small>Push: {JSON.stringify(scan.push || {})}</small>
        </section>
      )}

      <div style={{ overflowX: 'auto' }}>
        <table style={{ width: '100%', borderCollapse: 'collapse', background: '#1c1a17', borderRadius: 10 }}>
          <thead>
            <tr style={{ background: '#65502f' }}>
              {['الطلب', 'العميل', 'النوع', 'السبب', 'الحالة', 'التاريخ', 'إجراءات'].map((h) => <th key={h} style={{ padding: 10, textAlign: 'right' }}>{h}</th>)}
            </tr>
          </thead>
          <tbody>
            {rows.map((r) => (
              <tr key={r.id} style={{ borderBottom: '1px solid #2a2622' }}>
                <td style={{ padding: 10 }}>#{r.orderNumber}</td>
                <td>{r.full_name}<div style={{ color: '#aaa', fontSize: 12 }}>{r.phone || ''}</div></td>
                <td>{r.type === 'exchange' ? 'استبدال' : 'إرجاع'}</td>
                <td style={{ maxWidth: 260 }}>{r.reason}</td>
                <td><b style={{ color: colors[r.status] || '#fff' }}>{labels[r.status] || r.status}</b></td>
                <td style={{ fontSize: 12 }}>{new Date(r.created_at).toLocaleString('ar')}</td>
                <td>
                  {r.status === 'pending' ? (
                    <>
                      <button disabled={busy} onClick={() => void decide(r.id, 'approved')} style={{ marginLeft: 6, padding: '6px 10px', border: 0, borderRadius: 8, background: '#4caf50', color: '#111', cursor: 'pointer' }}>قبول</button>
                      <button disabled={busy} onClick={() => void decide(r.id, 'rejected')} style={{ padding: '6px 10px', border: 0, borderRadius: 8, background: '#ef5350', color: '#fff', cursor: 'pointer' }}>رفض</button>
                    </>
                  ) : <span style={{ color: '#aaa', fontSize: 12 }}>{r.resolution_note || 'مغلق'}</span>}
                </td>
              </tr>
            ))}
            {!rows.length && <tr><td colSpan={7} style={{ padding: 16, textAlign: 'center' }}>لا توجد طلبات إرجاع.</td></tr>}
          </tbody>
        </table>
      </div>
    </main>
  );
}
