'use client';
import { useCallback, useEffect, useState } from 'react';
import { useAdminToken } from '../admin-token';

const API = process.env.NEXT_PUBLIC_LUNZERA_API_URL || (process.env.NODE_ENV === 'production' ? 'https://lunzera-api-v2.onrender.com/api' : 'http://localhost:4000/api');

export default function ReviewsPage() {
  const [token] = useAdminToken();
  const [items, setItems] = useState<any[]>([]);
  const call = useCallback(async (path: string, init: RequestInit = {}) => {
    const r = await fetch(`${API}${path}`, { ...init, headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}`, ...(init.headers || {}) } });
    return r.json();
  }, [token]);
  const load = useCallback(async () => { if (token) setItems((await call('/admin/reviews')).reviews || []); }, [token, call]);
  useEffect(() => { void load(); }, [load]);
  async function approve(id: string, approved: boolean) { await call(`/admin/reviews/${id}`, { method: 'PUT', body: JSON.stringify({ approved }) }); await load(); }
  async function remove(id: string) { await call(`/admin/reviews/${id}`, { method: 'DELETE' }); await load(); }
  return <main dir="rtl" style={{ minHeight: '100vh', background: '#0f0f14', color: '#f8f8f8', padding: 28, fontFamily: 'Arial' }}>
    <a href="/" style={{ color: '#d4af37' }}>← العودة للوحة التحكم</a>
    <h1 style={{ color: '#d4af37' }}>مراجعات المنتجات</h1>
    {items.map((r) => <article key={r.id} style={{ background: '#1c1a17', border: '1px solid #65502f', borderRadius: 10, padding: 14, marginBottom: 10 }}>
      <div style={{ display: 'flex', justifyContent: 'space-between' }}><b>{r.product}</b><span>⭐ {r.rating}</span></div>
      <p style={{ color: '#b9aa91' }}>{r.body_ar}</p>
      {Array.isArray(r.image_urls) && r.image_urls.length > 0 && (
        <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap', marginBottom: 8 }}>
          {r.image_urls.map((u: string) => {
            const full = u.startsWith('http') ? u : API.replace(/\/api$/, '') + u;
            return <a key={u} href={full} target="_blank" rel="noreferrer"><img src={full} alt="" style={{ width: 70, height: 70, objectFit: 'cover', borderRadius: 8 }} /></a>;
          })}
        </div>
      )}
      <small style={{ color: '#777' }}>{r.user} · {new Date(r.created_at).toLocaleString('ar')} · {r.is_approved ? 'معتمدة' : 'قيد المراجعة'}</small>
      <div style={{ display: 'flex', gap: 8, marginTop: 10 }}>
        {!r.is_approved && <button onClick={() => void approve(r.id, true)} style={{ padding: '8px 14px', border: 0, borderRadius: 8, background: '#2e7d32', color: '#fff' }}>اعتماد</button>}
        <button onClick={() => void remove(r.id)} style={{ padding: '8px 14px', border: 0, borderRadius: 8, background: '#a11', color: '#fff' }}>حذف</button>
      </div>
    </article>)}
    {!items.length && <p>لا توجد مراجعات.</p>}
  </main>;
}
