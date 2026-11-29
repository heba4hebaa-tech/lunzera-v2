'use client';

import { useCallback, useEffect, useState } from 'react';
import { useAdminToken } from '../admin-token';

const API = process.env.NEXT_PUBLIC_LUNZERA_API_URL || (process.env.NODE_ENV === 'production' ? 'https://lunzera-api-v2.onrender.com/api' : 'http://localhost:4000/api');

type Backup = { id: string; kind: string; sizeBytes: number; tableCount: number; createdAt: string };
type Schedule = { enabled: boolean; dailyHour: number; lastRunDate?: string };

export default function BackupsPage() {
  const [token] = useAdminToken();
  const [backups, setBackups] = useState<Backup[]>([]);
  const [schedule, setSchedule] = useState<Schedule>({ enabled: false, dailyHour: 3 });
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState('');
  const [error, setError] = useState('');

  const call = useCallback(async (path: string, init: RequestInit = {}) => {
    const r = await fetch(`${API}${path}`, { ...init, headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}`, ...(init.headers || {}) } });
    const d = await r.json();
    if (!r.ok) throw new Error(d.message || 'تعذر تنفيذ الطلب');
    return d;
  }, [token]);

  const load = useCallback(async () => {
    if (!token) return;
    const d = await call('/admin/backups');
    setBackups(d.backups || []);
    if (d.schedule) setSchedule(d.schedule);
  }, [token, call]);

  useEffect(() => { void load().catch((e) => setError(e.message)); }, [load]);

  async function runNow() {
    setBusy(true); setError(''); setMessage('');
    try { await call('/admin/backups/run', { method: 'POST', body: '{}' }); setMessage('تم إنشاء نسخة احتياطية.'); await load(); }
    catch (e) { setError(e instanceof Error ? e.message : 'حدث خطأ.'); }
    finally { setBusy(false); }
  }

  async function saveSchedule() {
    setBusy(true); setError(''); setMessage('');
    try { await call('/admin/backups/schedule', { method: 'PUT', body: JSON.stringify({ enabled: schedule.enabled, dailyHour: schedule.dailyHour }) }); setMessage('تم حفظ جدول النسخ الاحتياطي.'); await load(); }
    catch (e) { setError(e instanceof Error ? e.message : 'حدث خطأ.'); }
    finally { setBusy(false); }
  }

  async function download(id: string) {
    const r = await fetch(`${API}/admin/backups/${id}`, { headers: { Authorization: `Bearer ${token}` } });
    const blob = await r.blob();
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url; a.download = `lunzera-backup-${id}.json`; a.click();
    URL.revokeObjectURL(url);
  }

  async function remove(id: string) {
    setBusy(true);
    try { await call(`/admin/backups/${id}`, { method: 'DELETE' }); await load(); }
    catch (e) { setError(e instanceof Error ? e.message : 'حدث خطأ.'); }
    finally { setBusy(false); }
  }

  const btn = { padding: '10px 16px', border: 0, borderRadius: 10, background: '#d4af37', color: '#111', fontWeight: 800, cursor: 'pointer' } as const;

  return <main dir="rtl" style={{ minHeight: '100vh', background: '#0f0f14', color: '#f8f8f8', padding: 28, fontFamily: 'Arial' }}>
    <a href="/" style={{ color: '#d4af37' }}>← العودة للوحة التحكم</a>
    <h1 style={{ color: '#d4af37' }}>النسخ الاحتياطي المجدول</h1>
    <p style={{ color: '#b9aa91' }}>نسخة JSON كاملة من كل الجداول، محفوظة داخل القاعدة. نسخة يومية واحدة في الوقت المحدد (توقيت UTC).</p>

    <section style={{ background: '#1c1a17', border: '1px solid #65502f', borderRadius: 12, padding: 16, marginBottom: 18, maxWidth: 1000, display: 'flex', gap: 12, alignItems: 'center', flexWrap: 'wrap' }}>
      <button style={btn} disabled={busy || !token} onClick={runNow}>{busy ? 'جارٍ التنفيذ...' : 'إنشاء نسخة الآن'}</button>
      <label style={{ display: 'flex', gap: 8, alignItems: 'center' }}>
        <input type="checkbox" checked={schedule.enabled} onChange={(e) => setSchedule({ ...schedule, enabled: e.target.checked })} />
        تفعيل النسخ اليومي
      </label>
      <label style={{ display: 'flex', gap: 8, alignItems: 'center' }}>
        الساعة (UTC)
        <input type="number" min={0} max={23} value={schedule.dailyHour} onChange={(e) => setSchedule({ ...schedule, dailyHour: Number(e.target.value) })}
          style={{ width: 70, padding: 8, borderRadius: 8, background: '#111', color: '#fff', border: '1px solid #65502f' }} />
      </label>
      <button style={{ ...btn, background: '#8a6f2e' }} disabled={busy || !token} onClick={saveSchedule}>حفظ الجدول</button>
      {schedule.lastRunDate && <span style={{ color: '#b9aa91', fontSize: 13 }}>آخر تشغيل مجدول: {schedule.lastRunDate}</span>}
    </section>

    {message && <p style={{ color: '#8fe0a0' }}>{message}</p>}
    {error && <p style={{ color: '#ff8b8b' }}>{error}</p>}

    <table style={{ width: '100%', maxWidth: 1000, borderCollapse: 'collapse', background: '#1c1a17' }}>
      <thead><tr style={{ borderBottom: '1px solid #65502f' }}>
        <th style={{ padding: 10, textAlign: 'right' }}>التاريخ</th>
        <th style={{ padding: 10, textAlign: 'right' }}>النوع</th>
        <th style={{ padding: 10, textAlign: 'right' }}>الجداول</th>
        <th style={{ padding: 10, textAlign: 'right' }}>الحجم</th>
        <th style={{ padding: 10, textAlign: 'right' }}>إجراءات</th>
      </tr></thead>
      <tbody>
        {backups.length === 0 && <tr><td colSpan={5} style={{ padding: 16, color: '#b9aa91' }}>لا توجد نسخ بعد.</td></tr>}
        {backups.map((b) => <tr key={b.id} style={{ borderBottom: '1px solid #33281d' }}>
          <td style={{ padding: 10 }}>{new Date(b.createdAt).toLocaleString('ar-LY')}</td>
          <td style={{ padding: 10 }}>{b.kind === 'scheduled' ? 'مجدولة' : 'يدوية'}</td>
          <td style={{ padding: 10 }}>{b.tableCount}</td>
          <td style={{ padding: 10 }}>{(b.sizeBytes / 1024).toFixed(1)} KB</td>
          <td style={{ padding: 10, display: 'flex', gap: 8 }}>
            <button style={{ ...btn, padding: '6px 12px' }} onClick={() => void download(b.id)}>تنزيل</button>
            <button style={{ ...btn, padding: '6px 12px', background: '#7a3030', color: '#fff' }} disabled={busy} onClick={() => void remove(b.id)}>حذف</button>
          </td>
        </tr>)}
      </tbody>
    </table>
  </main>;
}
