'use client';
import { useCallback, useEffect, useState } from 'react';
import { useAdminToken } from '../admin-token';

const API = process.env.NEXT_PUBLIC_LUNZERA_API_URL || (process.env.NODE_ENV === 'production' ? 'https://lunzera-api-v2.onrender.com/api' : 'http://localhost:4000/api');
type Color = { id: string; nameAr: string; nameEn: string; hex: string };

export default function ColorsPage() {
  const [token] = useAdminToken();
  const [colors, setColors] = useState<Color[]>([]);
  const [nameAr, setNameAr] = useState('');
  const [nameEn, setNameEn] = useState('');
  const [hex, setHex] = useState('#E53935');
  const [msg, setMsg] = useState('');
  const call = useCallback(async (path: string, init: RequestInit = {}) => {
    const r = await fetch(`${API}${path}`, { ...init, headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}`, ...(init.headers || {}) } });
    const d = await r.json(); if (!r.ok) throw new Error(d.message || 'تعذر تنفيذ الطلب'); return d;
  }, [token]);
  const load = useCallback(async () => { setColors((await call('/colors')).colors || []); }, [call]);
  useEffect(() => { void load().catch(() => undefined); }, [load]);

  return <main dir="rtl" style={{ minHeight: '100vh', background: '#0f0f14', color: '#f8f8f8', padding: 28, fontFamily: 'Arial' }}>
    <a href="/" style={{ color: '#d4af37' }}>← العودة للوحة التحكم</a>
    <h1 style={{ color: '#d4af37' }}>الألوان الجاهزة</h1>
    <p style={{ color: '#b9aa91' }}>تُستخدم عند Creating متغيرات المنتجات، ويظهر اللون كلون في تطبيق العملاء.</p>
    <section style={{ display: 'flex', gap: 8, flexWrap: 'wrap', marginBottom: 20, maxWidth: 760, background: '#1c1a17', border: '1px solid #65502f', borderRadius: 12, padding: 16 }}>
      <input value={nameAr} onChange={e => setNameAr(e.target.value)} placeholder="اسم اللون بالعربية" style={{ padding: 10, borderRadius: 8, background: '#111', color: '#fff', border: '1px solid #65502f' }} />
      <input value={nameEn} onChange={e => setNameEn(e.target.value.toLowerCase())} placeholder="slug (red)" dir="ltr" style={{ padding: 10, borderRadius: 8, background: '#111', color: '#fff', border: '1px solid #65502f' }} />
      <input type="color" value={hex} onChange={e => setHex(e.target.value)} style={{ width: 52, height: 40, border: 0, background: 'transparent' }} />
      <button style={{ padding: '9px 16px', border: 0, borderRadius: 9, background: '#d4af37', color: '#111', fontWeight: 800, cursor: 'pointer' }}
        onClick={async () => { try { await call('/admin/colors', { method: 'POST', body: JSON.stringify({ nameAr, nameEn, hex }) }); setNameAr(''); setNameEn(''); setMsg('تمت إضافة اللون'); await load(); } catch (e) { setMsg(e instanceof Error ? e.message : 'تعذر الحفظ'); } }}>
        إضافة لون
      </button>
      {msg && <span style={{ color: '#8fe0a0' }}>{msg}</span>}
    </section>
    <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fill,minmax(180px,1fr))', gap: 12, maxWidth: 900 }}>
      {colors.map(c => <div key={c.id} style={{ display: 'flex', alignItems: 'center', gap: 10, background: '#1c1a17', border: '1px solid #65502f', borderRadius: 12, padding: 12 }}>
        <span style={{ width: 30, height: 30, borderRadius: '50%', background: c.hex, border: '1px solid #ffffff44' }} />
        <div><div>{c.nameAr}</div><small dir="ltr" style={{ color: '#b9aa91' }}>{c.nameEn} · {c.hex}</small></div>
      </div>)}
    </div>
  </main>;
}
