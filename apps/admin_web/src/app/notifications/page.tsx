'use client';
import { useCallback, useEffect, useState } from 'react';
import { useAdminToken } from '../admin-token';
import ImageUploader from '../../components/image-uploader';

const API = process.env.NEXT_PUBLIC_LUNZERA_API_URL || (process.env.NODE_ENV === 'production' ? 'https://lunzera-api-v2.onrender.com/api' : 'http://localhost:4000/api');
type Notification = { id: string; title_ar: string; body_ar: string; target_role: string; image_url?: string; created_at: string };

export default function NotificationsPage() {
  const [token] = useAdminToken();
  const [items, setItems] = useState<Notification[]>([]);
  const [title, setTitle] = useState(''); const [body, setBody] = useState('');
  const [role, setRole] = useState('all'); const [image, setImage] = useState('');
  const [message, setMessage] = useState(''); const [error, setError] = useState('');

  const call = useCallback(async (path: string, init: RequestInit = {}) => {
    const r = await fetch(`${API}${path}`, { ...init, headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}`, ...(init.headers || {}) } });
    const d = await r.json();
    if (!r.ok) throw new Error(d.message || 'تعذر تنفيذ الطلب.');
    return d;
  }, [token]);
  const load = useCallback(async () => { if (!token) return; try { const d = await call('/admin/notifications'); setItems(d.notifications || []); } catch (e) { setError(e instanceof Error ? e.message : 'تعذر التحميل.'); } }, [token, call]);
  useEffect(() => { void load(); }, [load]);

  async function save() {
    setError(''); setMessage('');
    if (!title.trim() || !body.trim()) { setError('أدخل العنوان والنص.'); return; }
    try {
      await call('/admin/notifications', { method: 'POST', body: JSON.stringify({ titleAr: title, bodyAr: body, targetRole: role, imageUrl: image || null }) });
      setTitle(''); setBody(''); setImage(''); setMessage('تم إرسال التنبيه.'); await load();
    } catch (e) { setError(e instanceof Error ? e.message : 'تعذر الإرسال.'); }
  }
  async function remove(id: string) { try { await call(`/admin/notifications/${id}`, { method: 'DELETE' }); await load(); } catch (e) { setError(e instanceof Error ? e.message : 'تعذر الحذف.'); } }

  return <main dir="rtl" style={{ minHeight: '100vh', background: '#0f0f14', color: '#f8f8f8', padding: 28, fontFamily: 'Arial' }}>
    <a href="/" style={{ color: '#d4af37' }}>← العودة إلى لوحة التحكم</a>
    <h1 style={{ color: '#d4af37' }}>التنبيهات والإشعارات</h1>
    <section style={{ maxWidth: 720, background: '#1c1a17', border: '1px solid #65502f', borderRadius: 16, padding: 24, display: 'grid', gap: 12 }}>
      <input value={title} onChange={(e) => setTitle(e.target.value)} placeholder="عنوان التنبيه" style={{ padding: 11, borderRadius: 10, border: '1px solid #65502f', background: '#111', color: '#fff' }} />
      <textarea rows={3} value={body} onChange={(e) => setBody(e.target.value)} placeholder="نص التنبيه" style={{ padding: 11, borderRadius: 10, border: '1px solid #65502f', background: '#111', color: '#fff' }} />
      <select value={role} onChange={(e) => setRole(e.target.value)} style={{ padding: 11, borderRadius: 10, background: '#111', color: '#fff' }}>
        <option value="all">الجميع</option><option value="customer">العملاء</option><option value="admin">المدير</option><option value="staff">الموظفون</option><option value="courier">المندوبون</option>
      </select>
      <div><ImageUploader label="إرفاق صورة (اختياري)" onUploaded={setImage} />{image && <img src={image} alt="" style={{ width: 70, height: 50, objectFit: 'cover', marginTop: 8, borderRadius: 8 }} />}</div>
      <button onClick={() => void save()} style={{ padding: '12px 20px', border: 0, borderRadius: 10, background: '#d4af37', color: '#111', fontWeight: 800, cursor: 'pointer' }}>إرسال التنبيه</button>
      {message && <p style={{ color: '#8fe0a0' }}>{message}</p>}{error && <p style={{ color: '#ff8b8b' }}>{error}</p>}
    </section>
    <section style={{ marginTop: 24 }}>
      <h2>السجل ({items.length})</h2>
      {items.map((n) => <article key={n.id} style={{ background: '#1c1a17', border: '1px solid #65502f', borderRadius: 12, padding: 14, marginBottom: 10 }}>
        <div style={{ display: 'flex', justifyContent: 'space-between' }}><b>{n.title_ar}</b><button onClick={() => void remove(n.id)} style={{ border: 0, background: '#a11', color: '#fff', borderRadius: 8, padding: '6px 10px' }}>حذف</button></div>
        <p style={{ color: '#b9aa91', margin: '6px 0' }}>{n.body_ar}</p><small style={{ color: '#777' }}>{n.target_role} · {new Date(n.created_at).toLocaleString('ar')}</small>
      </article>)}
    </section>
  </main>;
}
