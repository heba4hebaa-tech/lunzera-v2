'use client';

import { useCallback, useEffect, useState } from 'react';
import { useAdminToken } from '../admin-token';
import { LoadingState, EmptyState, ErrorState } from '../../components/states';

const API = process.env.NEXT_PUBLIC_LUNZERA_API_URL || (process.env.NODE_ENV === 'production' ? 'https://lunzera-api-v2.onrender.com/api' : 'http://localhost:4000/api');

type Approval = { id: string; kind: string; entity_type: string; reason: string; status: string; requestedByName?: string; created_at: string };

export default function ApprovalsPage() {
  const [token] = useAdminToken();
  const [list, setList] = useState<Approval[]>([]);
  const [filter, setFilter] = useState<string>('pending');
  const [loading, setLoading] = useState(true); const [error, setError] = useState<string | null>(null);

  const load = useCallback(async () => {
    if (!token) return; setLoading(true); setError(null);
    try { const r = await fetch(`${API}/admin/approvals?status=${filter}`, { headers: { Authorization: 'Bearer ' + token } }).then(r => r.json()); setList(r.approvals || []); }
    catch { setError('تعذر التحميل'); } finally { setLoading(false); }
  }, [token, filter]);
  useEffect(() => { void load(); }, [load]);

  async function decide(id: string, decision: 'approved' | 'rejected') {
    await fetch(API + '/admin/approvals/' + id, { method: 'PATCH', headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + token }, body: JSON.stringify({ decision }) });
    void load();
  }

  if (loading) return <LoadingState />;
  if (error) return <ErrorState message={error} retry={load} />;

  return (
    <main dir="rtl" className="page">
      <h1>الموافقات</h1>
      <div style={{ display: 'flex', gap: 8, margin: '12px 0' }}>
        {['pending', 'approved', 'rejected', ''].map(f => <button key={f || 'all'} className={filter === f ? 'chip active' : 'chip'} onClick={() => setFilter(f)}>{f === '' ? 'الكل' : f === 'pending' ? 'قيد الانتظار' : f === 'approved' ? 'موافق عليه' : 'مرفوض'}</button>)}
      </div>
      {list.length === 0 ? <EmptyState title="لا طلبات" /> : list.map(a => (
        <article key={a.id} className="card" style={{ marginBottom: 12 }}>
          <div style={{ display: 'flex', justifyContent: 'space-between', flexWrap: 'wrap', gap: 8 }}>
            <div><strong>{a.kind === 'discount' ? 'خصم' : 'سعر'}</strong> · {a.entity_type}<p className="muted" style={{ margin: '6px 0' }}>{a.reason}</p><small className="muted">طلب بواسطة {a.requestedByName || '—'} · {new Date(a.created_at).toLocaleString('ar-LY')}</small></div>
            {a.status === 'pending' && <div style={{ display: 'flex', gap: 8, alignItems: 'flex-start' }}><button className="btn-primary" onClick={() => decide(a.id, 'approved')}>موافقة</button><button onClick={() => decide(a.id, 'rejected')}>رفض</button></div>}
          </div>
        </article>
      ))}
    </main>
  );
}
