'use client';
import { useCallback, useEffect, useState } from 'react';
import { useAdminToken } from '../admin-token';

const API = process.env.NEXT_PUBLIC_LUNZERA_API_URL || (process.env.NODE_ENV === 'production' ? 'https://lunzera-api-v2.onrender.com/api' : 'http://localhost:4000/api');

export default function SupportPage() {
  const [token] = useAdminToken();
  const [threads, setThreads] = useState<any[]>([]);
  const [active, setActive] = useState<string | null>(null);
  const [messages, setMessages] = useState<any[]>([]);
  const [reply, setReply] = useState('');
  const call = useCallback(async (path: string, init: RequestInit = {}) => {
    const r = await fetch(`${API}${path}`, { ...init, headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}`, ...(init.headers || {}) } });
    return r.json();
  }, [token]);
  const load = useCallback(async () => { if (token) setThreads((await call('/admin/support/threads')).threads || []); }, [token, call]);
  const open = useCallback(async (id: string) => { setActive(id); setMessages((await call(`/admin/support/threads/${id}/messages`)).messages || []); }, [call]);
  useEffect(() => { void load(); }, [load]);
  async function send() {
    if (!active || !reply.trim()) return;
    await call(`/admin/support/threads/${active}/messages`, { method: 'POST', body: JSON.stringify({ body: reply }) });
    setReply(''); await open(active); await load();
  }
  return <main dir="rtl" style={{ minHeight: '100vh', background: '#0f0f14', color: '#f8f8f8', padding: 28, fontFamily: 'Arial' }}>
    <a href="/" style={{ color: '#d4af37' }}>← العودة للوحة التحكم</a>
    <h1 style={{ color: '#d4af37' }}>مركز الدعم الفني</h1>
    <div style={{ display: 'grid', gridTemplateColumns: '300px 1fr', gap: 16, maxWidth: 1000 }}>
      <div>{threads.map((t) => <button key={t.id} onClick={() => void open(t.id)} style={{ display: 'block', width: '100%', textAlign: 'right', padding: 12, marginBottom: 8, borderRadius: 10, border: '1px solid #65502f', background: active === t.id ? '#d4af37' : '#1c1a17', color: active === t.id ? '#111' : '#fff' }}>
        <b>{t.full_name}</b><small style={{ display: 'block' }}>{t.phone || t.email || ''} · {t.messages} رسائل · {t.status}</small>
      </button>)}{!threads.length && <p>لا توجد محادثات.</p>}</div>
      <div style={{ background: '#1c1a17', border: '1px solid #65502f', borderRadius: 12, padding: 16 }}>
        {active ? <>
          <div style={{ maxHeight: 400, overflow: 'auto', marginBottom: 12 }}>
            {messages.map((m) => <div key={m.id} style={{ marginBottom: 8, padding: 10, borderRadius: 10, background: m.is_staff ? '#2c4b35' : '#2a2622' }}>
              <small style={{ color: '#aaa' }}>{m.is_staff ? 'الدعم' : 'العميل'} · {new Date(m.created_at).toLocaleString('ar')}</small><div>{m.body}</div>
            </div>)}
          </div>
          <textarea rows={3} value={reply} onChange={(e) => setReply(e.target.value)} placeholder="اكتب ردك..." style={{ width: '100%', padding: 10, borderRadius: 10, background: '#111', color: '#fff' }} />
          <button onClick={() => void send()} style={{ marginTop: 8, padding: '10px 18px', border: 0, borderRadius: 10, background: '#d4af37', color: '#111', fontWeight: 800 }}>إرسال الرد</button>
        </> : <p>اختر محادثة لعرضها.</p>}
      </div>
    </div>
  </main>;
}
