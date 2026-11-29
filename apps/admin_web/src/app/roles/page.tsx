'use client';
import { useEffect, useState } from 'react';
import { useAdminToken } from '../admin-token';

const API = process.env.NEXT_PUBLIC_LUNZERA_API_URL || (process.env.NODE_ENV === 'production' ? 'https://lunzera-api-v2.onrender.com/api' : 'http://localhost:4000/api');

export default function RolesPage() {
  const [token] = useAdminToken();
  const [data, setData] = useState<any>(null);
  const [message, setMessage] = useState('');
  async function load() {
    if (!token) return;
    const d = await fetch(`${API}/admin/roles`, { headers: { Authorization: `Bearer ${token}` } }).then((r) => r.json());
    setData(d);
  }
  useEffect(() => { void load(); }, [token]);
  async function toggle(roleId: string, permId: string, active: boolean) {
    const ids: string[] = (data?.assigned || []).filter((a: any) => a.role_id === roleId).map((a: any) => a.permission_id);
    const next = active ? [...new Set([...ids, permId])] : ids.filter((x) => x !== permId);
    await fetch(`${API}/admin/roles/${roleId}/permissions`, { method: 'PUT', headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` }, body: JSON.stringify({ permissionIds: next }) });
    setMessage('تم حفظ الصلاحيات.');
    await load();
  }
  return <main dir="rtl" style={{ minHeight: '100vh', background: '#0f0f14', color: '#f8f8f8', padding: 28, fontFamily: 'Arial' }}>
    <a href="/" style={{ color: '#d4af37' }}>← العودة للوحة التحكم</a>
    <h1 style={{ color: '#d4af37' }}>الأدوار والصلاحيات</h1>
    {message && <p style={{ color: '#8fe0a0' }}>{message}</p>}
    <div style={{ overflowX: 'auto' }}>
      <table style={{ borderCollapse: 'collapse', width: '100%' }}>
        <thead><tr><th>الصلاحية</th>{(data?.roles || []).map((r: any) => <th key={r.id}>{r.name}</th>)}</tr></thead>
        <tbody>{(data?.permissions || []).map((p: any) => <tr key={p.id}>
          <td style={{ padding: 8 }}>{p.description_ar || p.permission_key}</td>
          {(data?.roles || []).map((r: any) => {
            const on = (data?.assigned || []).some((a: any) => a.role_id === r.id && a.permission_id === p.id);
            return <td key={r.id} style={{ textAlign: 'center' }}><input type="checkbox" checked={on} onChange={(e) => void toggle(r.id, p.id, e.target.checked)} /></td>;
          })}
        </tr>)}</tbody>
      </table>
    </div>
  </main>;
}
