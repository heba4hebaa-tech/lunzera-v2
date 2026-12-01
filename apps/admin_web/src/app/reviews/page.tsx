'use client';
import { useCallback, useEffect, useState } from 'react';
import { useAdminToken } from '../admin-token';
import { lnmConfirm } from '../../components/dialogs';

const API = process.env.NEXT_PUBLIC_LUNZERA_API_URL || (process.env.NODE_ENV === 'production' ? 'https://lunzera-api-v2.onrender.com/api' : 'http://localhost:4000/api');

export default function ReviewsPage() {
  const [token] = useAdminToken();
  const [items, setItems] = useState<any[]>([]);
  const [filter, setFilter] = useState('all');
  const call = useCallback(async (path: string, init: RequestInit = {}) => {
    const r = await fetch(`${API}${path}`, { ...init, headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}`, ...(init.headers || {}) } });
    return r.json();
  }, [token]);
  const load = useCallback(async () => { if (token) setItems((await call('/admin/reviews')).reviews || []); }, [token, call]);
  useEffect(() => { void load(); }, [load]);
  async function approve(id: string, approved: boolean) { await call(`/admin/reviews/${id}`, { method: 'PUT', body: JSON.stringify({ approved }) }); await load(); }
  async function remove(id: string) { if (!await lnmConfirm('حذف المراجعة نهائياً؟')) return; await call(`/admin/reviews/${id}`, { method: 'DELETE' }); await load(); }
  const shown = items.filter(r => filter === 'all' ? true : filter === 'pending' ? !r.is_approved : filter === 'approved' ? !!r.is_approved : Number(r.rating) <= 2);
  const avg = items.length ? (items.reduce((a, r) => a + Number(r.rating || 0), 0) / items.length) : 0;
  const pending = items.filter(r => !r.is_approved).length;
  return <main dir="rtl" style={{ minHeight: '100vh', background: '#0f0f14', color: '#f8f8f8', padding: 28, fontFamily: 'Arial' }}>
    <a href="/" style={{ color: '#d4af37' }}>← العودة للوحة التحكم</a>
    <h1 style={{ color: '#d4af37' }}>مراجعات المنتجات</h1>
    <div style={{ display: 'flex', gap: 12, flexWrap: 'wrap', margin: '14px 0 18px' }}>
      <div style={{ background: '#1c1a17', border: '1px solid #65502f', borderRadius: 12, padding: '10px 16px' }}>
        <small style={{ color: '#9e8e70' }}>متوسط التقييم</small><div style={{ fontSize: 22, color: '#d4af37', fontWeight: 800 }}>⭐ {avg.toFixed(1)}</div>
      </div>
      <div style={{ background: '#1c1a17', border: '1px solid #65502f', borderRadius: 12, padding: '10px 16px' }}>
        <small style={{ color: '#9e8e70' }}>بانتظار المراجعة</small><div style={{ fontSize: 22, color: '#d4af37', fontWeight: 800 }}>{pending}</div>
      </div>
      <div style={{ display: 'flex', gap: 6, alignItems: 'center' }}>
        {[['all','الكل'],['pending','قيد المراجعة'],['approved','معتمدة'],['low','تقييم منخفض ⭐⭐']].map(([k, label]) => (
          <button key={k} onClick={() => setFilter(k)} style={{ padding: '9px 13px', borderRadius: 10, border: '1px solid #65502f', background: filter === k ? '#d4af37' : '#1c1a17', color: filter === k ? '#111' : '#d4af37', cursor: 'pointer' }}>{label}</button>
        ))}
      </div>
    </div>
    {shown.map((r) => <article key={r.id} style={{ background: '#1c1a17', border: '1px solid #65502f', borderRadius: 10, padding: 14, marginBottom: 10 }}>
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
      <div style={{ marginTop: 10, display: 'flex', gap: 8 }}>
        <input placeholder="رد الإدارة..." defaultValue={r.reply_text || ''} onChange={(e) => { (r as any).__reply = e.target.value; }}
          style={{ flex: 1, padding: 8, borderRadius: 8, border: '1px solid #65502f', background: '#111', color: '#eee' }} />
        <button onClick={async () => { await call('/admin/reviews/' + r.id, { method: 'PUT', body: JSON.stringify({ replyText: (r as any).__reply ?? r.reply_text ?? null }) }); await load(); }}
          style={{ padding: '8px 12px', borderRadius: 8, background: '#d4af37', color: '#111', border: 0 }}>رد</button>
      </div>
      <small style={{ color: '#777' }}>{r.user} · {new Date(r.created_at).toLocaleString('ar')} · {r.is_approved ? 'معتمدة' : 'قيد المراجعة'}</small>
      <div style={{ display: 'flex', gap: 8, marginTop: 10 }}>
        {!r.is_approved && <button onClick={() => void approve(r.id, true)} style={{ padding: '8px 14px', border: 0, borderRadius: 8, background: '#2e7d32', color: '#fff' }}>اعتماد</button>}
        <button onClick={() => void remove(r.id)} style={{ padding: '8px 14px', border: 0, borderRadius: 8, background: '#a11', color: '#fff' }}>حذف</button>
      </div>
    </article>)}
    {!shown.length && <p style={{ color: '#9e8e70' }}>لا توجد مراجعات مطابقة للفلتر.</p>}
  </main>;
}
