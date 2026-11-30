'use client';
import { useCallback, useEffect, useState } from 'react';
import { useAdminToken } from '../admin-token';

const API = process.env.NEXT_PUBLIC_LUNZERA_API_URL || (process.env.NODE_ENV === 'production' ? 'https://lunzera-api-v2.onrender.com/api' : 'http://localhost:4000/api');
type Staff = { id: string; fullName: string; phone?: string | null; email?: string | null; userType: string; isActive: boolean; storeId?: string | null };
const empty = { fullName: '', phone: '', email: '', password: '', userType: 'staff' };

export default function StaffPage() {
  const [token] = useAdminToken();
  const [list, setList] = useState<Staff[]>([]);
  const [form, setForm] = useState({ ...empty });
  const [editing, setEditing] = useState<string | null>(null);
  const [pwdFor, setPwdFor] = useState<string | null>(null);
  const [newPwd, setNewPwd] = useState('');
  const [msg, setMsg] = useState('');
  const call = useCallback(async (path: string, init: RequestInit = {}) => {
    const r = await fetch(`${API}${path}`, { ...init, headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}`, ...(init.headers || {}) } });
    const d = await r.json(); if (!r.ok) throw new Error(d.message || 'تعذر تنفيذ الطلب'); return d;
  }, [token]);
  const load = useCallback(async () => { setList((await call('/admin/staff')).staff || []); }, [call]);
  useEffect(() => { if (token) void load().catch(e => setMsg(e.message)); }, [token, load]);

  async function save() {
    try {
      if (editing) {
        await call(`/admin/staff/${editing}`, { method: 'PUT', body: JSON.stringify({ fullName: form.fullName, phone: form.phone || null, email: form.email || null, userType: form.userType }) });
        setMsg('تم تعديل الموظف');
      } else {
        await call('/admin/staff', { method: 'POST', body: JSON.stringify({ ...form, phone: form.phone || undefined, email: form.email || undefined }) });
        setMsg('تمت إضافة الموظف');
      }
      setForm({ ...empty }); setEditing(null); await load();
    } catch (e) { setMsg(e instanceof Error ? e.message : 'تعذر الحفظ'); }
  }
  async function toggle(s: Staff) {
    try { await call(`/admin/staff/${s.id}`, { method: 'PUT', body: JSON.stringify({ isActive: !s.isActive }) }); await load(); }
    catch (e) { setMsg(e instanceof Error ? e.message : 'تعذر التعديل'); }
  }
  async function changePwd() {
    if (!pwdFor) return;
    try { await call(`/admin/staff/${pwdFor}/password`, { method: 'PUT', body: JSON.stringify({ newPassword: newPwd }) }); setMsg('تم تغيير كلمة المرور'); setPwdFor(null); setNewPwd(''); }
    catch (e) { setMsg(e instanceof Error ? e.message : 'تعذر التغيير'); }
  }
  const inp = { padding: 10, borderRadius: 9, border: '1px solid #65502f', background: '#111', color: '#fff' } as const;

  return <main dir="rtl" style={{ minHeight: '100vh', background: '#0f0f14', color: '#f8f8f8', padding: 28, fontFamily: 'Arial' }}>
    <a href="/" style={{ color: '#d4af37' }}>← العودة للوحة التحكم</a>
    <h1 style={{ color: '#d4af37' }}>إدارة الموظفين والمندوبين</h1>
    {msg && <p style={{ color: '#8fe0a0' }}>{msg}</p>}
    <section style={{ background: '#1c1a17', border: '1px solid #65502f', borderRadius: 12, padding: 16, display: 'flex', gap: 8, flexWrap: 'wrap', maxWidth: 900, marginBottom: 18 }}>
      <input style={inp} placeholder="الاسم الكامل" value={form.fullName} onChange={e => setForm({ ...form, fullName: e.target.value })} />
      <input style={inp} placeholder="رقم الهاتف" value={form.phone} onChange={e => setForm({ ...form, phone: e.target.value })} />
      <input style={inp} placeholder="البريد (اختياري)" value={form.email} onChange={e => setForm({ ...form, email: e.target.value })} />
      <select style={inp} value={form.userType} onChange={e => setForm({ ...form, userType: e.target.value })}><option value="staff">موظف</option><option value="courier">مندوب</option><option value="admin">مدير</option></select>
      {!editing && <input style={inp} type="password" placeholder="كلمة مرور (10 أحرف)" value={form.password} onChange={e => setForm({ ...form, password: e.target.value })} />}
      <button onClick={save} style={{ padding: '10px 16px', border: 0, borderRadius: 9, background: '#d4af37', color: '#111', fontWeight: 800, cursor: 'pointer' }}>{editing ? 'حفظ التعديل' : 'إضافة موظف'}</button>
      {editing && <button onClick={() => { setEditing(null); setForm({ ...empty }); }} style={{ padding: '10px 16px', background: 'transparent', color: '#d4af37', border: '1px solid #d4af37', borderRadius: 9, cursor: 'pointer' }}>إلغاء</button>}
    </section>
    <table style={{ width: '100%', maxWidth: 1000, borderCollapse: 'collapse', background: '#1c1a17' }}>
      <thead><tr><th style={{ padding: 10, textAlign: 'right' }}>الاسم</th><th>الهاتف</th><th>الدور</th><th>الحالة</th><th>إجراءات</th></tr></thead>
      <tbody>{list.map(s => <tr key={s.id} style={{ borderBottom: '1px solid #33281d' }}>
        <td style={{ padding: 10 }}>{s.fullName}</td><td>{s.phone || s.email || '—'}</td><td>{s.userType === 'courier' ? 'مندوب' : s.userType === 'admin' ? 'مدير' : 'موظف'}</td>
        <td>{s.isActive ? 'نشط' : 'موقف'}</td>
        <td style={{ padding: 10, display: 'flex', gap: 6 }}>
          <button onClick={() => { setEditing(s.id); setForm({ fullName: s.fullName, phone: s.phone || '', email: s.email || '', password: '', userType: s.userType }); }} style={{ background: '#8a6f2e', border: 0, borderRadius: 8, color: '#fff', padding: '6px 10px', cursor: 'pointer' }}>تعديل</button>
          <button onClick={() => setPwdFor(s.id)} style={{ background: '#8a6f2e', border: 0, borderRadius: 8, color: '#fff', padding: '6px 10px', cursor: 'pointer' }}>كلمة المرور</button>
          <button onClick={() => toggle(s)} style={{ background: '#7a3030', border: 0, borderRadius: 8, color: '#fff', padding: '6px 10px', cursor: 'pointer' }}>{s.isActive ? 'تعطيل' : 'تفعيل'}</button>
        </td>
      </tr>)}</tbody>
    </table>
    {pwdFor && <div style={{ marginTop: 18, background: '#1c1a17', border: '1px solid #65502f', borderRadius: 12, padding: 16, maxWidth: 500 }}>
      <h3>كلمة مرور جديدة</h3>
      <input style={inp} type="password" placeholder="10 أحرف على الأقل" value={newPwd} onChange={e => setNewPwd(e.target.value)} />
      <button onClick={changePwd} style={{ marginInlineStart: 8, padding: '10px 16px', border: 0, borderRadius: 9, background: '#d4af37', fontWeight: 800, cursor: 'pointer' }}>حفظ</button>
      <button onClick={() => setPwdFor(null)} style={{ marginInlineStart: 8, background: 'transparent', color: '#d4af37', border: 0, cursor: 'pointer' }}>إلغاء</button>
    </div>}
  </main>;
}
