'use client';

import { useCallback, useEffect, useState } from 'react';
import { useAdminToken } from '../admin-token';
import { LoadingState, EmptyState, ErrorState } from '../../components/states';

const API = process.env.NEXT_PUBLIC_LUNZERA_API_URL || (process.env.NODE_ENV === 'production' ? 'https://lunzera-api-v2.onrender.com/api' : 'http://localhost:4000/api');

type Schedule = { id: string; name: string; frequency: string; recipients: string[]; is_active: boolean; last_sent_at?: string | null };
type Outbox = { id: string; subject: string; status: string; created_at: string };

export default function ReportSchedulesPage() {
  const [token] = useAdminToken();
  const [schedules, setSchedules] = useState<Schedule[]>([]);
  const [outbox, setOutbox] = useState<Outbox[]>([]);
  const [name, setName] = useState(''); const [freq, setFreq] = useState('daily'); const [recipients, setRecipients] = useState('');
  const [loading, setLoading] = useState(true); const [error, setError] = useState<string | null>(null);

  const load = useCallback(async () => {
    if (!token) return; setLoading(true); setError(null);
    try { const r = await fetch(API + '/admin/report-schedules', { headers: { Authorization: 'Bearer ' + token } }).then(r => r.json()); setSchedules(r.schedules || []); setOutbox(r.outbox || []); }
    catch { setError('تعذر التحميل'); } finally { setLoading(false); }
  }, [token]);
  useEffect(() => { void load(); }, [load]);

  async function create() {
    if (name.trim().length < 2) return;
    await fetch(API + '/admin/report-schedules', { method: 'POST', headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + token }, body: JSON.stringify({ name: name.trim(), frequency: freq, recipients: recipients.split(',').map(s => s.trim()).filter(Boolean) }) });
    setName(''); setRecipients(''); void load();
  }
  async function remove(id: string) { await fetch(API + '/admin/report-schedules/' + id, { method: 'DELETE', headers: { Authorization: 'Bearer ' + token } }); void load(); }

  if (loading) return <LoadingState />;
  if (error) return <ErrorState message={error} retry={load} />;

  return (
    <main dir="rtl" className="page">
      <h1>التقارير المجدولة</h1>
      <section className="card" style={{ marginBottom: 18 }}>
        <h2>جدولة جديدة</h2>
        <div style={{ display: 'grid', gap: 8, maxWidth: 480 }}>
          <input placeholder="اسم التقرير" value={name} onChange={e => setName(e.target.value)} />
          <select value={freq} onChange={e => setFreq(e.target.value)}><option value="daily">يومي</option><option value="weekly">أسبوعي</option><option value="monthly">شهري</option></select>
          <input placeholder="المستلمون (بريد، مفصول بفاصلة)" value={recipients} onChange={e => setRecipients(e.target.value)} />
          <button className="btn-primary" onClick={create}>حفظ</button>
        </div>
      </section>
      {schedules.length === 0 ? <EmptyState title="لا جدولات" /> : <ul className="list">{schedules.map(s => <li key={s.id}><span>{s.name} · {s.frequency}</span><button onClick={() => remove(s.id)}>حذف</button></li>)}</ul>}
      <h2 style={{ marginTop: 24 }}>صندوق المخرجات</h2>
      {outbox.length === 0 ? <EmptyState title="لا مخرجات بعد" /> : <ul className="list">{outbox.map(o => <li key={o.id}><span>{o.subject}</span><span className="muted">{o.status}</span></li>)}</ul>}
    </main>
  );
}
