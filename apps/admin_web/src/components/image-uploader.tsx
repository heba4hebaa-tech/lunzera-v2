'use client';
import { useRef, useState } from 'react';

const API = process.env.NEXT_PUBLIC_LUNZERA_API_URL || (process.env.NODE_ENV === 'production' ? 'https://lunzera-api-v2.onrender.com/api' : 'http://localhost:4000/api');

type Props = { onUploaded: (url: string) => void; label?: string };

export default function ImageUploader({ onUploaded, label = 'رفع صورة من الهاتف' }: Props) {
  const input = useRef<HTMLInputElement>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');

  async function pick(file?: File) {
    if (!file) return;
    setError('');
    if (!['image/jpeg', 'image/png', 'image/webp', 'image/avif'].includes(file.type)) { setError('الصور المدعومة: JPG و PNG و WebP.'); return; }
    if (file.size > 4 * 1024 * 1024) { setError('حجم الصورة يجب أن يكون أقل من 4 ميجابايت.'); return; }
    const token = typeof window !== 'undefined' ? sessionStorage.getItem('lunzera-admin-token') || '' : '';
    if (!token) { setError('سجّل الدخول أولاً.'); return; }
    setBusy(true);
    try {
      const dataBase64 = await new Promise<string>((resolve, reject) => {
        const reader = new FileReader();
        reader.onload = () => resolve(String(reader.result).split(',')[1] || '');
        reader.onerror = () => reject(new Error('تعذر قراءة الصورة.'));
        reader.readAsDataURL(file);
      });
      const r = await fetch(`${API}/admin/media/upload`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` },
        body: JSON.stringify({ fileName: file.name, contentType: file.type, dataBase64 }),
      });
      const d = await r.json();
      if (!r.ok) throw new Error(d.message || 'تعذر رفع الصورة.');
      onUploaded(`${API.replace(/\/$/, '')}/media/${d.id}`);
    } catch (e) { setError(e instanceof Error ? e.message : 'تعذر رفع الصورة.'); }
    finally { setBusy(false); if (input.current) input.current.value = ''; }
  }

  return <span style={{ display: 'inline-flex', alignItems: 'center', gap: 8, flexWrap: 'wrap' }}>
    <input ref={input} type="file" accept="image/jpeg,image/png,image/webp,image/avif" hidden onChange={(e) => void pick(e.target.files?.[0])} />
    <button type="button" onClick={() => input.current?.click()} disabled={busy} style={{ padding: '9px 14px', border: 0, borderRadius: 9, background: '#65502f', color: '#fff', fontWeight: 700, cursor: 'pointer' }}>
      {busy ? 'جارٍ الرفع...' : label}
    </button>
    {error && <small style={{ color: '#ff8b8b' }}>{error}</small>}
  </span>;
}
