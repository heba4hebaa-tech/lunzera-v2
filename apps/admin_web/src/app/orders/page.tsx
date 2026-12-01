'use client';

import { useCallback, useEffect, useState } from 'react';
import { useAdminToken } from '../admin-token';

const API = process.env.NEXT_PUBLIC_LUNZERA_API_URL || (process.env.NODE_ENV === 'production' ? 'https://lunzera-api-v2.onrender.com/api' : 'http://localhost:4000/api');

const labels: Record<string, string> = {
  pending: 'قيد الانتظار', confirmed: 'مؤكد', preparing: 'قيد التجهيز', ready_for_delivery: 'جاهز للتوصيل',
  out_for_delivery: 'في الطريق', delivered: 'تم التسليم', cancelled: 'ملغي', failed_delivery: 'فشل التسليم',
};
const nextStatuses: Record<string, string[]> = {
  pending: ['confirmed', 'cancelled'], confirmed: ['preparing', 'cancelled'], preparing: ['ready_for_delivery', 'cancelled'],
  ready_for_delivery: ['out_for_delivery', 'cancelled'], out_for_delivery: ['delivered', 'failed_delivery'],
  failed_delivery: ['ready_for_delivery', 'cancelled'], delivered: [], cancelled: [],
};
const statuses = ['', ...Object.keys(labels)];
const windows: Record<string, string> = { asap: 'أقرب وقت', within_2h: 'خلال ساعتين', tomorrow_morning: 'غداً صباحاً', tomorrow_evening: 'غداً مساءً' };

async function printInvoice(token:string,id:string){const r=await fetch(API+'/admin/orders/'+id+'/invoice',{headers:{Authorization:'Bearer '+token}});const html=await r.text();const w=window.open('','_blank');if(w){w.document.write(html);w.document.close();w.focus();w.print();}}

export default function OrdersPage() {
  const [token] = useAdminToken();
  const [rows, setRows] = useState<any[]>([]);
  const [query, setQuery] = useState('');
  const [status, setStatus] = useState('');
  const [page, setPage] = useState(1);
  const [pagination, setPagination] = useState<any>({ page: 1, pages: 1, total: 0 });
  const [busy, setBusy] = useState(false);
  const [notice, setNotice] = useState('');
  const [detail, setDetail] = useState<any>(null);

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
    setNotice('');
    try {
      const params = new URLSearchParams({ q: query, page: String(page), limit: '25' });
      if (status) params.set('status', status);
      const d = await call('/admin/orders?' + params.toString());
      setRows(d.orders || []);
      setPagination(d.pagination || { page: 1, pages: 1, total: 0 });
    } catch (e) {
      setNotice(e instanceof Error ? e.message : 'تعذر تحميل الطلبات');
    } finally {
      setBusy(false);
    }
  }, [token, query, status, page, call]);

  useEffect(() => { void load(); }, [load]);

  async function changeStatus(id: string, next: string) {
    try {
      await call('/admin/orders/' + id + '/status', { method: 'PATCH', body: JSON.stringify({ status: next }) });
      setNotice('تم تحديث حالة الطلب بنجاح');
      await load();
    } catch (e) {
      setNotice(e instanceof Error ? e.message : 'تعذر تحديث الطلب');
    }
  }

  async function openDetail(id: string) {
    try {
      const d = await call('/admin/orders/' + id);
      setDetail(d.order || d);
    } catch (e) {
      setNotice(e instanceof Error ? e.message : 'تعذر تحميل تفاصيل الطلب');
    }
  }

  const money = (v: any) => Number(v || 0).toFixed(3) + ' د.ل';

  return (
    <main dir="rtl" style={{ minHeight: '100vh', padding: 24 }}>
      <section className="contentCard">
        <div className="sectionHead">
          <div><h3>إدارة الطلبات</h3><p>بحث، تصفية، تحديث حالة، وعرض تفاصيل الطلبات</p></div>
          <div className="searchBox">
            <input value={query} onChange={e => { setQuery(e.target.value); setPage(1); }} placeholder="اسم العميل أو رقم الطلب" />
            <select value={status} onChange={e => { setStatus(e.target.value); setPage(1); }} style={{ border: '1px solid #edd6e2', borderRadius: 10, padding: '8px 10px' }}>
              {statuses.map(s => <option key={s} value={s}>{s ? (labels[s] || s) : 'كل الحالات'}</option>)}
            </select>
            <button onClick={load}>بحث</button>
          </div>
        </div>
        {notice && <div className="alert error">{notice}<button onClick={() => setNotice('')}>×</button></div>}
        <div className="tableWrap">
          <table>
            <thead><tr><th>رقم الطلب</th><th>العميل</th><th>الهاتف</th><th>التاريخ</th><th>الإجمالي</th><th>الحالة</th><th>وقت التوصيل</th><th>الدفع</th><th>إجراءات</th></tr></thead>
            <tbody>
              {rows.map(o => (
                <tr key={o.id}>
                  <td><b>#{o.orderNumber}</b> <button title='طباعة الفاتورة' onClick={()=>void printInvoice(token,o.id)} style={{marginInlineStart:6}}>🖨️</button></td>
                  <td>{o.customerName || '—'}</td>
                  <td dir="ltr">{o.phone || '—'}</td>
                  <td>{o.createdAt ? new Date(o.createdAt).toLocaleDateString('ar-LY') : '—'}</td>
                  <td><b>{money(o.totalLyd)}</b></td>
                  <td><span className={'statusPill' + (o.status === 'delivered' ? ' good' : '')}>{labels[o.status] || o.status}</span></td>
                  <td>{windows[o.deliveryWindow || 'asap'] || o.deliveryWindow || '—'}</td>
                  <td>{o.paymentStatus === 'paid' ? 'مدفوع' : (o.paymentMethod === 'cash_on_delivery' ? 'عند الاستلام' : o.paymentStatus || '—')}</td>
                  <td>
                    <button className="miniButton" onClick={() => openDetail(o.id)}>تفاصيل</button>
                    <select defaultValue="" style={{ marginInlineStart: 6 }} disabled={!nextStatuses[o.status]?.length}
                      onChange={e => { if (e.target.value) void changeStatus(o.id, e.target.value); e.target.value = ''; }}>
                      <option value="">تغيير الحالة</option>
                      {(nextStatuses[o.status] || []).map(s => <option key={s} value={s}>{labels[s]}</option>)}
                    </select>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
          {!rows.length && !busy && <div className="emptyState">لا توجد طلبات مطابقة للبحث.</div>}
          {busy && <div className="loading">جارٍ تحميل الطلبات...</div>}
        </div>
        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginTop: 14, fontSize: 13 }}>
          <span>الإجمالي: {pagination.total} طلب</span>
          <span style={{ display: 'flex', gap: 8, alignItems: 'center' }}>
            <button className="miniButton" disabled={page <= 1} onClick={() => setPage(p => p - 1)}>السابق</button>
            <span>صفحة {pagination.page} من {pagination.pages}</span>
            <button className="miniButton" disabled={page >= pagination.pages} onClick={() => setPage(p => p + 1)}>التالي</button>
          </span>
        </div>
      </section>

      {detail && (
        <div onClick={() => setDetail(null)} style={{ position: 'fixed', inset: 0, background: 'rgba(20,10,20,.5)', display: 'grid', placeItems: 'center', zIndex: 30, padding: 20 }}>
          <div onClick={e => e.stopPropagation()} className="contentCard" style={{ maxWidth: 560, width: '100%', maxHeight: '85vh', overflow: 'auto' }}>
            <div className="sectionHead"><div><h3>تفاصيل الطلب #{detail.orderNumber}</h3><p>{detail.customerName || '—'}</p></div>
              <button className="miniButton" onClick={() => setDetail(null)}>إغلاق</button></div>
            <div style={{ display: 'grid', gap: 10, fontSize: 13 }}>
              <div>الحالة: <b>{labels[detail.status] || detail.status}</b></div>
              <div>الإجمالي: <b>{money(detail.totalLyd)}</b></div>
              {detail.addressSnapshot && <div>العنوان: {detail.addressSnapshot.addressText || JSON.stringify(detail.addressSnapshot)}</div>}
              {detail.notes && <div>ملاحظات: {detail.notes}</div>}
              {Array.isArray(detail.items) && <div><b>المنتجات:</b>{detail.items.map((it: any, i: number) => <div key={i} style={{ padding: '4px 0' }}>- {it.nameAr || it.productName || it.name || 'منتج'} × {it.quantity}</div>)}</div>}
            </div>
          </div>
        </div>
      )}
    </main>
  );
}
