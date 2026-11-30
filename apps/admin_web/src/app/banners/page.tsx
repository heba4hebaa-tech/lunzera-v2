'use client';
import { useCallback, useEffect, useState } from 'react';
import { useAdminToken } from '../admin-token';
import ImageUploader from '../../components/image-uploader';

const API = process.env.NEXT_PUBLIC_LUNZERA_API_URL || (process.env.NODE_ENV === 'production' ? 'https://lunzera-api-v2.onrender.com/api' : 'http://localhost:4000/api');
type Banner = { id: string; title_ar: string; subtitle_ar?: string; image_url: string; target_url?: string; placement: string; audience?: string; is_active: boolean; sort_order: number };

export default function BannersPage() {
  const [token] = useAdminToken();
  const [banners, setBanners] = useState<Banner[]>([]);
  const [title, setTitle] = useState(''); const [subtitle, setSubtitle] = useState('');
  const [image, setImage] = useState(''); const [target, setTarget] = useState('');
  const [placement, setPlacement] = useState('all'); const [audience, setAudience] = useState('all'); const [abGroup, setAbGroup] = useState(''); const [active, setActive] = useState(true);
  const [startsAt, setStartsAt] = useState(''); const [endsAt, setEndsAt] = useState('');
  const [message, setMessage] = useState(''); const [error, setError] = useState('');
  const [editing, setEditing] = useState<string | null>(null); const [abStats, setAbStats] = useState<any[]>([]);

  const call = useCallback(async (path: string, init: RequestInit = {}) => {
    const r = await fetch(`${API}${path}`, { ...init, headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}`, ...(init.headers || {}) } });
    const d = await r.json();
    if (!r.ok) throw new Error(d.message || 'تعذر تنفيذ الطلب.');
    return d;
  }, [token]);
  const load = useCallback(async () => { if (!token) return; try { const [d, s] = await Promise.all([call('/admin/banners'), call('/admin/banners/ab-stats').catch(() => ({ stats: [] }))]); setBanners(d.banners || []); setAbStats(s.groups || s.stats || s.rows || []); } catch (e) { setError(e instanceof Error ? e.message : 'تعذر التحميل.'); } }, [token, call]);
  useEffect(() => { void load(); }, [load]);

  async function save() {
    setError(''); setMessage('');
    if (!title.trim() || !image) { setError('أدخل العنوان وارفع صورة.'); return; }
    try {
      const payload = { titleAr: title, subtitleAr: subtitle || null, imageUrl: image, targetUrl: target || null, placement, audience, isActive: active, sortOrder: 0,
        startsAt: startsAt ? new Date(startsAt).toISOString() : null,
        endsAt: endsAt ? new Date(endsAt).toISOString() : null, abGroup: abGroup.trim() || null };
      await call(editing ? '/admin/banners/' + editing : '/admin/banners', { method: editing ? 'PUT' : 'POST', body: JSON.stringify(payload) });
      setTitle(''); setSubtitle(''); setImage(''); setTarget(''); setStartsAt(''); setEndsAt(''); setAbGroup('');
      setMessage(editing ? 'تم تعديل الإعلان.' : 'تمت إضافة الإعلان.'); setEditing(null); await load();
    } catch (e) { setError(e instanceof Error ? e.message : 'تعذر الحفظ.'); }
  }
  async function remove(id: string) { try { await call(`/admin/banners/${id}`, { method: 'DELETE' }); await load(); } catch (e) { setError(e instanceof Error ? e.message : 'تعذر الحذف.'); } }
  function edit(b: Banner) {
    const x = b as any;
    setEditing(b.id); setTitle(b.title_ar); setSubtitle(b.subtitle_ar || ''); setImage(b.image_url);
    setTarget(b.target_url || ''); setPlacement(b.placement); setAudience(b.audience || 'all');
    setAbGroup(x.ab_group || ''); setActive(b.is_active);
    setStartsAt(x.starts_at ? String(x.starts_at).slice(0, 16) : '');
    setEndsAt(x.ends_at ? String(x.ends_at).slice(0, 16) : '');
    window.scrollTo({ top: 0, behavior: 'smooth' });
  }

  return <main dir="rtl" style={{ minHeight: '100vh', background: '#0f0f14', color: '#f8f8f8', padding: 28, fontFamily: 'Arial' }}>
    <a href="/" style={{ color: '#d4af37' }}>← العودة إلى لوحة التحكم</a>
    <h1 style={{ color: '#d4af37' }}>البانرات الإعلانية</h1>
    <section style={{ maxWidth: 720, background: '#1c1a17', border: '1px solid #65502f', borderRadius: 16, padding: 24, display: 'grid', gap: 12 }}>
      <input value={title} onChange={(e) => setTitle(e.target.value)} placeholder="عنوان الإعلان" style={{ padding: 11, borderRadius: 10, border: '1px solid #65502f', background: '#111', color: '#fff' }} />
      <input value={subtitle} onChange={(e) => setSubtitle(e.target.value)} placeholder="وصف مختصر" style={{ padding: 11, borderRadius: 10, border: '1px solid #65502f', background: '#111', color: '#fff' }} />
      <input value={abGroup} onChange={(e) => setAbGroup(e.target.value)} placeholder="مجموعة A/B اختبارية (اختياري، مثال: home-banner)" style={{ padding: 11, borderRadius: 10, border: '1px solid #65502f', background: '#111', color: '#fff' }} /><div><ImageUploader label="رفع صورة الإعلان" onUploaded={setImage} />{image && <img src={image} alt="معاينة" style={{ width: 90, height: 60, objectFit: 'cover', marginTop: 8, borderRadius: 8 }} />}</div>
      <input value={target} onChange={(e) => setTarget(e.target.value)} placeholder="رابط عند الضغط (اختياري)" dir="ltr" style={{ padding: 11, borderRadius: 10, border: '1px solid #65502f', background: '#111', color: '#fff' }} />
      <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
        <label>يبدأ من<input type="datetime-local" value={startsAt} onChange={(e) => setStartsAt(e.target.value)} style={{ padding: 10, borderRadius: 10, background: '#111', color: '#fff' }} /></label>
        <label>ينتهي في<input type="datetime-local" value={endsAt} onChange={(e) => setEndsAt(e.target.value)} style={{ padding: 10, borderRadius: 10, background: '#111', color: '#fff' }} /></label>
      </div>
      <select value={placement} onChange={(e) => setPlacement(e.target.value)} style={{ padding: 11, borderRadius: 10, background: '#111', color: '#fff' }}>
        <option value="all">كل التطبيقات</option><option value="shop">تطبيق العملاء</option><option value="admin">تطبيق الإدارة</option><option value="delivery">تطبيق المندوب</option>
      </select>
      <select value={audience} onChange={(e) => setAudience(e.target.value)} style={{ padding: 11, borderRadius: 10, background: '#111', color: '#fff' }}>
        <option value="all">يظهر للجميع</option><option value="customer">العملاء فقط</option><option value="admin">الإدارة فقط</option><option value="courier">المندوبين فقط</option><option value="staff">الموظفون فقط</option>
      </select>
      <label><input type="checkbox" checked={active} onChange={(e) => setActive(e.target.checked)} /> مفعّل</label>
      <button onClick={() => void save()} style={{ padding: '12px 20px', border: 0, borderRadius: 10, background: '#d4af37', color: '#111', fontWeight: 800, cursor: 'pointer' }}>{editing ? 'حفظ التعديلات' : 'إضافة الإعلان'}</button>
      {editing && <button onClick={() => { setEditing(null); setTitle(''); setSubtitle(''); setImage(''); setTarget(''); setAbGroup(''); }} style={{ padding: '10px 18px', border: '1px solid #65502f', borderRadius: 10, background: 'transparent', color: '#d4af37', cursor: 'pointer' }}>إلغاء التعديل</button>}
      {message && <p style={{ color: '#8fe0a0' }}>{message}</p>}{error && <p style={{ color: '#ff8b8b' }}>{error}</p>}
    </section>
    <section style={{ marginTop: 24 }}>
      <h2>الإعلانات الحالية ({banners.length})</h2>
      {banners.map((b) => <article key={b.id} style={{ display: 'flex', gap: 14, alignItems: 'center', background: '#1c1a17', border: '1px solid #65502f', borderRadius: 12, padding: 12, marginBottom: 10 }}>
        <img src={b.image_url} alt="" style={{ width: 70, height: 50, objectFit: 'cover', borderRadius: 8 }} />
        <div style={{ flex: 1 }}><b>{b.title_ar}</b><div style={{ color: '#b9aa91', fontSize: 13 }}>{b.subtitle_ar} · {b.placement} · {b.audience && b.audience !== 'all' ? `لـ${b.audience}` : 'للجميع'} · {b.is_active ? 'مفعّل' : 'موقف'}</div></div>
        <button onClick={() => edit(b)} style={{ padding: '8px 12px', border: '1px solid #65502f', borderRadius: 8, background: 'transparent', color: '#d4af37' }}>تعديل</button>
        <button onClick={() => void remove(b.id)} style={{ padding: '8px 12px', border: 0, borderRadius: 8, background: '#a11', color: '#fff' }}>حذف</button>
      </article>)}
    </section>
    <section style={{ marginTop: 24 }}>
      <h2>نتائج اختبار A/B</h2>
      {abStats.length === 0 && <p style={{ color: '#b9aa91' }}>لا توجد مجموعات اختبار بعد. اكتب اسماً في حقل «مجموعة A/B اختبارية» لإعلانين أو أكثر بنفس الاسم.</p>}
      {abStats.map((g: any) => (
        <div key={g.group} style={{ background: '#1c1a17', border: '1px solid #65502f', borderRadius: 14, padding: 16, marginBottom: 12 }}>
          <b style={{ color: '#d4af37' }}>{g.group}</b>
          <div className="tableWrap" style={{ marginTop: 10 }}>
            <table><thead><tr><th>الإعلان</th><th>ظهور</th><th>نقرات</th><th>CTR</th><th>الأفضل</th></tr></thead>
              <tbody>{(g.variants || []).map((v: any) => (
                <tr key={v.id}><td>{v.title_ar}</td><td>{v.impressions}</td><td>{v.click_count}</td><td>{(Number(v.ctr) * 100).toFixed(2)}%</td><td>{v.id === g.leader ? '✓ الأعلى' : '—'}</td></tr>
              ))}</tbody></table>
          </div>
        </div>
      ))}
    </section>
  </main>;
}
