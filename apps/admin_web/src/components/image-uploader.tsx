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
      const dataUrl = await new Promise<string>((resolve, reject) => {
        const reader = new FileReader();
        reader.onload = () => resolve(String(reader.result));
        reader.onerror = () => reject(new Error('تعذر قراءة الصورة.'));
        reader.readAsDataURL(file);
      });
      const dataBase64 = dataUrl.split(',')[1] || '';
      let thumbBase64: string | undefined;
      try {
        const img = new Image();
        await new Promise<void>((resolve) => { img.onload = () => resolve(); img.onerror = () => resolve(); img.src = dataUrl; });
        if (img.width > 0) {
          const scale = Math.min(1, 320 / img.width);
          const canvas = document.createElement('canvas');
          canvas.width = Math.max(1, Math.round(img.width * scale));
          canvas.height = Math.max(1, Math.round(img.height * scale));
          canvas.getContext('2d')?.drawImage(img, 0, 0, canvas.width, canvas.height);
          thumbBase64 = canvas.toDataURL('image/webp', 0.7).split(',')[1] || undefined;
        }
      } catch { /* thumbnail is optional */ }
      const r = await fetch(`${API}/admin/media/upload`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` },
        body: JSON.stringify({ fileName: file.name, contentType: file.type, dataBase64, thumbBase64 }),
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
