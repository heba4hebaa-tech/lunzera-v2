'use client';

import { useCallback, useEffect, useState } from 'react';
import { useAdminToken } from '../admin-token';
import { LoadingState, EmptyState, ErrorState } from '../../components/states';

const API = process.env.NEXT_PUBLIC_LUNZERA_API_URL || (process.env.NODE_ENV === 'production' ? 'https://lunzera-api-v2.onrender.com/api' : 'http://localhost:4000/api');

type PO = { id: string; po_number: string; supplier_name: string; status: string; notes?: string | null; itemCount?: number };

export default function PurchaseOrdersPage() {
  const [token] = useAdminToken();
  const [list, setList] = useState<PO[]>([]);
  const [loading, setLoading] = useState(true); const [error, setError] = useState<string | null>(null);
  const [supplier, setSupplier] = useState(''); const [notes, setNotes] = useState('');
  const [msg, setMsg] = useState('');

  const load = useCallback(async () => {
    if (!token) return; setLoading(true); setError(null);
    try { const r = await fetch(API + '/admin/purchase-orders', { headers: { Authorization: 'Bearer ' + token } }).then(r => r.json()); setList(r.purchaseOrders || []); }
    catch { setError('تعذر التحميل'); } finally { setLoading(false); }
  }, [token]);
  useEffect(() => { void load(); }, [load]);

  async function create() {
    if (supplier.trim().length < 2) { setMsg('أدخل اسم المورد.'); return; }
    const r = await fetch(API + '/admin/purchase-orders', { method: 'POST', headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + token }, body: JSON.stringify({ supplierName: supplier.trim(), notes: notes.trim() || null }) });
    if (r.ok) { setSupplier(''); setNotes(''); setMsg('تم إنشاء الأمر.'); void load(); } else setMsg('تعذر الإنشاء.');
  }
  async function setStatus(id: string, status: string) {
    await fetch(API + '/admin/purchase-orders/' + id, { method: 'PATCH', headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + token }, body: JSON.stringify({ status }) });
    void load();
  }
  async function receive(id: string) { await fetch(API + '/admin/purchase-orders/' + id + '/receive', { method: 'POST', headers: { Authorization: 'Bearer ' + token } }); void load(); }

  if (loading) return <LoadingState />;
  if (error) return <ErrorState message={error} retry={load} />;

  return (
    <main dir="rtl" className="page">
      <h1>أوامر الشراء</h1>
      <section className="card" style={{ marginBottom: 18 }}>
        <h2>أمر جديد</h2>
        <div style={{ display: 'grid', gap: 8, maxWidth: 480 }}>
          <input placeholder="اسم المورد" value={supplier} onChange={e => setSupplier(e.target.value)} />
          <textarea placeholder="ملاحظات" value={notes} onChange={e => setNotes(e.target.value)} rows={2} />
          <button className="btn-primary" onClick={create}>إنشاء</button>
          {msg && <p className="muted">{msg}</p>}
        </div>
      </section>
      {list.length === 0 ? <EmptyState title="لا أوامر شراء" /> : (
        <table className="table"><thead><tr><th>الرقم</th><th>المورد</th><th>الحالة</th><th>البنود</th><th>إجراءات</th></tr></thead>
          <tbody>{list.map(po => (
            <tr key={po.id}><td>{po.po_number}</td><td>{po.supplier_name}</td><td>{po.status}</td><td>{po.itemCount ?? 0}</td>
              <td style={{ display: 'flex', gap: 6, flexWrap: 'wrap' }}>
                {po.status === 'draft' && <button onClick={() => setStatus(po.id, 'sent')}>إرسال</button>}
                {po.status !== 'received' && po.status !== 'cancelled' && <button onClick={() => receive(po.id)}>استلام</button>}
                {po.status !== 'cancelled' && <button onClick={() => setStatus(po.id, 'cancelled')}>إلغاء</button>}
              </td></tr>
          ))}</tbody></table>
      )}
    </main>
  );
}
