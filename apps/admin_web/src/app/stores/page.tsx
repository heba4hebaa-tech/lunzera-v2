'use client';

import { useCallback, useEffect, useState } from 'react';
import { useAdminToken } from '../admin-token';
import { lnmConfirm } from '../../components/dialogs';

const API = process.env.NEXT_PUBLIC_LUNZERA_API_URL || (process.env.NODE_ENV === 'production' ? 'https://lunzera-api-v2.onrender.com/api' : 'http://localhost:4000/api');

type Store = { id: string; name: string; slug: string; is_active: boolean };

export default function StoresPage() {
  const [token] = useAdminToken();
  const [stores, setStores] = useState<Store[]>([]);
  const [selected, setSelected] = useState<Store | null>(null);
  const [inventory, setInventory] = useState<any[]>([]);
  const [orders, setOrders] = useState<any[]>([]);
  const [name, setName] = useState('');
  const [slug, setSlug] = useState('');
  const [editing, setEditing] = useState<string | null>(null);
  const [notice, setNotice] = useState('');
  const [busy, setBusy] = useState(false);

  const call = useCallback(async (path: string, init: RequestInit = {}) => {
    const r = await fetch(API + path, {
      ...init,
      headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + token, ...(init.headers || {}) },
    });
    const d = await r.json();
    if (!r.ok) throw new Error(d.message || 'تعذر تنفيذ العملية');
    return d;
  }, [token]);

  const load = useCallback(async () => {
    if (!token) return;
    setBusy(true);
    try {
      const d = await call('/admin/stores');
      setStores(d.stores || []);
    } catch (e) {
      setNotice(e instanceof Error ? e.message : 'تعذر تحميل المتاجر');
    } finally {
      setBusy(false);
    }
  }, [token, call]);

  useEffect(() => { void load(); }, [load]);

  async function loadStore(s: Store) {
    setSelected(s);
    try {
      const [inv, ord] = await Promise.all([
        call('/admin/stores/' + s.id + '/inventory'),
        call('/admin/stores/' + s.id + '/orders'),
      ]);
      setInventory(inv.items || []);
      setOrders(ord.orders || []);
    } catch (e) {
      setNotice(e instanceof Error ? e.message : 'تعذر تحميل بيانات المتجر');
    }
  }

  async function save() {
    if (name.trim().length < 2) { setNotice('اكتب اسماً صحيحاً للمتجر.'); return; }
    setBusy(true);
    try {
      const body = JSON.stringify({ name: name.trim(), slug: slug.trim() || undefined, isActive: true });
      if (editing) await call('/admin/stores/' + editing, { method: 'PUT', body });
      else await call('/admin/stores', { method: 'POST', body });
      setName(''); setSlug(''); setEditing(null);
      setNotice('تم حفظ المتجر.');
      await load();
    } catch (e) {
      setNotice(e instanceof Error ? e.message : 'تعذر حفظ المتجر');
    } finally { setBusy(false); }
  }

  async function remove(s: Store) {
    if (!await lnmConfirm('حذف المتجر: سيتم فصل المنتجات والطلبات الموافقة من هذا المتجر. هل تريد المتابعة؟')) return;
    try {
      await call('/admin/stores/' + s.id, { method: 'DELETE' });
      if (selected?.id === s.id) { setSelected(null); setInventory([]); setOrders([]); }
      await load();
    } catch (e) { setNotice(e instanceof Error ? e.message : 'تعذر حذف المتجر'); }
  }

  async function setQty(productId: string, current: number) {
    const raw = window.prompt('الكمية الجديدة في هذا الفرع', String(current));
    if (raw == null) return;
    const qty = Number(raw);
    if (!Number.isInteger(qty) || qty < 0) { setNotice('أدخل كمية صحيحة.'); return; }
    try {
      await call('/admin/stores/' + selected!.id + '/inventory/' + productId, {
        method: 'PUT', body: JSON.stringify({ quantity: qty }),
      });
      await loadStore(selected!);
    } catch (e) { setNotice(e instanceof Error ? e.message : 'تعذر تحديث الكمية'); }
  }

  return (
    <main dir="rtl" style={{ minHeight: '100vh', padding: 24 }}>
      {notice && <div className="alert error">{notice}<button onClick={() => setNotice('')}>×</button></div>}
      <section className="contentCard">
        <div className="sectionHead"><div><h3>الفروع والمتاجر</h3><p>إدارة المتاجر، مخزون كل فرع، وطلباته</p></div></div>
        <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap', marginBottom: 16 }}>
          <input value={name} onChange={e => setName(e.target.value)} placeholder="اسم المتجر / الفرع" style={{ border: '1px solid #edd6e2', borderRadius: 10, padding: 9, minWidth: 220 }} />
          <input value={slug} onChange={e => setSlug(e.target.value)} placeholder="slug (اختياري)" style={{ border: '1px solid #edd6e2', borderRadius: 10, padding: 9, minWidth: 160 }} />
          <button className="softButton" onClick={save} disabled={busy}>{editing ? 'حفظ التعديل' : 'إضافة متجر'}</button>
          {(editing || name || slug) && <button className="softButton" onClick={() => { setEditing(null); setName(''); setSlug(''); }}>إلغاء</button>}
        </div>
        <div style={{ display: 'grid', gap: 10 }}>
          {stores.map(s => (
            <div key={s.id} style={{ display: 'flex', alignItems: 'center', gap: 12, border: '1px solid #f1dce7', borderRadius: 14, padding: 12 }}>
              <div style={{ flex: 1 }}>
                <b>{s.name}</b> <span style={{ color: '#a18a98', fontSize: 12 }}>/{s.slug}</span>
                <div style={{ fontSize: 11, color: s.is_active ? '#287d5d' : '#a45b70' }}>{s.is_active ? 'نشط' : 'موقوف'}</div>
              </div>
              <button className="miniButton" onClick={() => loadStore(s)}>تفاصيل</button>
              <button className="miniButton" onClick={() => { setEditing(s.id); setName(s.name); setSlug(s.slug); }}>تعديل</button>
              <button className="miniButton" onClick={() => remove(s)}>حذف</button>
            </div>
          ))}
          {!stores.length && !busy && <div className="emptyState">لا توجد متاجر بعد. أضف أول متجر من الأعلى.</div>}
        </div>
      </section>

      {selected && (
        <section className="contentCard" style={{ marginTop: 18 }}>
          <div className="sectionHead">
            <div><h3>{selected.name}</h3><p>مخزون الفرع وآخر طلباته</p></div>
            <button className="miniButton" onClick={() => setSelected(null)}>إغلاق</button>
          </div>
          <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit,minmax(220px,1fr))', gap: 10, marginBottom: 18 }}>
            <div className="statCard"><div className="statTitle">منتجات في المخزون</div><div className="statValue">{inventory.length}</div></div>
            <div className="statCard"><div className="statTitle">طلبات الفرع</div><div className="statValue">{orders.length}</div></div>
            <div className="statCard"><div className="statTitle">إجمالي الكمية</div><div className="statValue">{inventory.reduce((a, i) => a + Number(i.storeQuantity || 0), 0)}</div></div>
          </div>
          <div className="tableWrap">
            <table><thead><tr><th>المنتج</th><th>SKU</th><th>الكمية في الفرع</th><th>إجراء</th></tr></thead>
              <tbody>{inventory.map(i => (
                <tr key={i.productId}><td>{i.nameAr}</td><td>{i.sku || '—'}</td><td><b>{i.storeQuantity}</b></td>
                  <td><button className="miniButton" onClick={() => setQty(i.productId, i.storeQuantity)}>تعديل الكمية</button></td></tr>
              ))}</tbody></table>
            {!inventory.length && <div className="emptyState">لا توجد منتجات مرتبطة بهذا الفرع.</div>}
          </div>
        </section>
      )}
    </main>
  );
}
