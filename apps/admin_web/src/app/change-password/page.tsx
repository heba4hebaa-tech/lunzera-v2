'use client';
import { useState, useEffect } from 'react';
import { useAdminToken } from '../admin-token';

const API = process.env.NEXT_PUBLIC_LUNZERA_API_URL || (process.env.NODE_ENV === 'production' ? 'https://lunzera-api-v2.onrender.com/api' : 'http://localhost:4000/api');

export default function ChangePasswordPage() {
  const [token] = useAdminToken();
  const [current, setCurrent] = useState('');
  const [next, setNext] = useState('');
  const [confirm, setConfirm] = useState('');
  const [busy, setBusy] = useState(false);
  const [mfaEnabled, setMfaEnabled] = useState(false);
  const [message, setMessage] = useState('');
  const [error, setError] = useState('');

    useEffect(() => {
    if (!token) return;
    fetch(`${API}/auth/mfa/status`, { headers: { Authorization: `Bearer ${token}` } })
      .then((r) => r.json())
      .then((d) => setMfaEnabled(Boolean(d.mfaEnabled)))
      .catch(() => undefined);
  }, [token]);

  async function toggleMfa() {
    setBusy(true); setError(''); setMessage('');
    try {
      const r = await fetch(`${API}/auth/mfa/${mfaEnabled ? 'disable' : 'enable'}`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` },
        body: '{}'
      });
      const d = await r.json();
      if (!r.ok) throw new Error(d.message || 'تعذر تحديث التحقق بخطوتين.');
      setMfaEnabled(!mfaEnabled);
      setMessage(d.message || '');
    } catch (e) { setError(e instanceof Error ? e.message : 'حدث خطأ.'); }
    finally { setBusy(false); }
  }

async function submit(e: React.FormEvent) {
    e.preventDefault();
    setError(''); setMessage('');
    if (next.length < 10) { setError('كلمة المرور الجديدة يجب ألا تقل عن 10 أحرف.'); return; }
    if (next !== confirm) { setError('تأكيد كلمة المرور غير مطابق.'); return; }
    if (!token) { setError('سجّل الدخول أولاً من الصفحة الرئيسية.'); return; }
    setBusy(true);
    try {
      const r = await fetch(`${API}/auth/change-password`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` },
        body: JSON.stringify({ currentPassword: current, newPassword: next })
      });
      const d = await r.json();
      if (!r.ok) throw new Error(d.message || 'تعذر تغيير كلمة المرور.');
      setMessage(d.message || 'تم تغيير كلمة المرور بنجاح.');
      setCurrent(''); setNext(''); setConfirm('');
    } catch (e) { setError(e instanceof Error ? e.message : 'حدث خطأ.'); }
    finally { setBusy(false); }
  }

  return <main dir="rtl" style={{ minHeight: '100vh', background: '#0f0f14', color: '#f8f8f8', padding: 32, fontFamily: 'Arial' }}>
    <a href="/" style={{ color: '#d4af37' }}>← العودة إلى لوحة التحكم</a>
    <h1 style={{ marginTop: 24, color: '#d4af37' }}>تغيير كلمة المرور</h1>
    <p style={{ color: '#b9aa91' }}>غيّر كلمة مرور حساب المدير/الموظف الحالي. تسري فوراً في التطبيقات والموقع.</p>
    <form onSubmit={submit} style={{ maxWidth: 520, background: '#1c1a17', border: '1px solid #65502f', borderRadius: 16, padding: 24, display: 'grid', gap: 14 }}>
      <label>كلمة المرور الحالية<input value={current} onChange={e => setCurrent(e.target.value)} type="password" autoComplete="current-password" style={{ width: '100%', boxSizing: 'border-box', padding: 12, borderRadius: 10, border: '1px solid #65502f', background: '#111', color: '#fff' }} /></label>
      <label>كلمة المرور الجديدة (10 أحرف على الأقل)<input value={next} onChange={e => setNext(e.target.value)} type="password" autoComplete="new-password" style={{ width: '100%', boxSizing: 'border-box', padding: 12, borderRadius: 10, border: '1px solid #65502f', background: '#111', color: '#fff' }} /></label>
      <label>تأكيد كلمة المرور الجديدة<input value={confirm} onChange={e => setConfirm(e.target.value)} type="password" autoComplete="new-password" style={{ width: '100%', boxSizing: 'border-box', padding: 12, borderRadius: 10, border: '1px solid #65502f', background: '#111', color: '#fff' }} /></label>
      <label style={{ display: 'flex', gap: 10, alignItems: 'center', background: '#111', padding: 12, borderRadius: 10, border: '1px solid #65502f', cursor: 'pointer' }}>
        <input type="checkbox" checked={mfaEnabled} onChange={toggleMfa} disabled={busy || !token} style={{ width: 18, height: 18 }} />
        <span>التحقق بخطوتين (MFA): إرسال رمز من 6 أرقام عند كل تسجيل دخول</span>
      </label>
      <button disabled={busy || !token} style={{ padding: '12px 20px', border: 0, borderRadius: 10, background: '#d4af37', color: '#111', fontWeight: 800, cursor: 'pointer' }}>{busy ? 'جارٍ الحفظ...' : 'حفظ كلمة المرور الجديدة'}</button>
      {error && <p style={{ color: '#ff8b8b' }}>{error}</p>}
      {message && <p style={{ color: '#8fe0a0' }}>{message}</p>}
    </form>
  </main>;
}
