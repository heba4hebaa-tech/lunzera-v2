'use client';
import { useEffect, useState } from 'react';
import { useAdminToken } from '../admin-token';

const API = process.env.NEXT_PUBLIC_LUNZERA_API_URL || (process.env.NODE_ENV === 'production' ? 'https://lunzera-api-v2.onrender.com/api' : 'http://localhost:4000/api');

export default function AuditPage() {
  const [token] = useAdminToken();
  const [logs, setLogs] = useState<any[]>([]);
  useEffect(() => {
    if (!token) return;
    fetch(`${API}/admin/audit-logs?limit=200`, { headers: { Authorization: `Bearer ${token}` } })
      .then((r) => r.json()).then((d) => setLogs(d.logs || [])).catch(() => {});
  }, [token]);
  return <main dir="rtl" style={{ minHeight: '100vh', background: '#0f0f14', color: '#f8f8f8', padding: 28, fontFamily: 'Arial' }}>
    <a href="/" style={{ color: '#d4af37' }}>← العودة للوحة التحكم</a>
    <h1 style={{ color: '#d4af37' }}>سجل التغييرات</h1>
    <div style={{ maxWidth: 900 }}>
      {logs.map((l) => <article key={l.id} style={{ background: '#1c1a17', border: '1px solid #65502f', borderRadius: 10, padding: 12, marginBottom: 8 }}>
        <b>{l.action}</b> <small style={{ color: '#b9aa91' }}>{l.entity_type} · {l.actor || 'System'}</small>
        <div style={{ color: '#b9aa91', fontSize: 12, direction: 'ltr', textAlign: 'left' }}>{String(l.details || '').slice(0, 200)}</div>
        <small style={{ color: '#777' }}>{new Date(l.created_at).toLocaleString('ar')}</small>
      </article>)}
      {!logs.length && <p>لا توجد سجلات.</p>}
    </div>
  </main>;
}
