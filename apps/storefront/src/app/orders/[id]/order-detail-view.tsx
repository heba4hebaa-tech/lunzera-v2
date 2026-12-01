'use client';

// تفاصيل الطلب: جدول زمني للحالة + رابط خريطة المندوب + زر الفاتورة.

import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useCallback, useEffect, useState } from 'react';
import { API_BASE, api } from '../../../lib/api';
import { useSession } from '../../../lib/session';
import { formatDate, formatLyd, paymentLabel, statusLabel } from '../../../lib/format';
import type { OrderDetail } from '../../../lib/types';
import { ErrorState, Loading } from '../../../components/states';

const STEPS: Array<{ value: string; label: string }> = [
  { value: 'pending', label: 'تم استلام الطلب' },
  { value: 'confirmed', label: 'تم تأكيد الطلب' },
  { value: 'processing', label: 'قيد التجهيز' },
  { value: 'shipped', label: 'تم الشحن' },
  { value: 'out_for_delivery', label: 'خرج للتوصيل' },
  { value: 'delivered', label: 'تم التوصيل' },
];

type Tracking = {
  latitude?: number | null;
  longitude?: number | null;
  lat?: number | null;
  lng?: number | null;
  location?: { lat?: number; lng?: number; latitude?: number; longitude?: number } | null;
  address?: string | null;
  status?: string | null;
};

function stepIndex(status: string): number {
  const direct = STEPS.findIndex((s) => s.value === status);
  if (direct >= 0) return direct;
  if (status === 'completed') return STEPS.length - 1;
  return 0;
}

export default function OrderDetailView({ orderId }: { orderId: string }) {
  const router = useRouter();
  const { isLoggedIn, ready } = useSession();
  const [order, setOrder] = useState<OrderDetail | null>(null);
  const [tracking, setTracking] = useState<Tracking | null>(null);
  const [error, setError] = useState('');
  const [loading, setLoading] = useState(true);
  const [invoiceBusy, setInvoiceBusy] = useState(false);

  const load = useCallback(async () => {
    setLoading(true);
    setError('');
    try {
      const d = await api<{ order: OrderDetail }>(`/orders/my/${orderId}`);
      setOrder(d.order);
      const t = await api<Tracking>(`/orders/${orderId}/tracking`, { auth: true }).catch(
        () => null
      );
      setTracking(t);
    } catch (e) {
      setError(e instanceof Error ? e.message : 'تعذر تحميل الطلب.');
    } finally {
      setLoading(false);
    }
  }, [orderId]);

  useEffect(() => {
    if (!ready) return;
    if (!isLoggedIn) {
      router.replace(`/auth?next=/orders/${orderId}`);
      return;
    }
    void load();
  }, [ready, isLoggedIn, router, load, orderId]);

  async function openInvoice() {
    setInvoiceBusy(true);
    try {
      const res = await fetch(`${API_BASE}/orders/${orderId}/invoice`, {
        headers: { Accept: 'text/html,application/xhtml+xml,application/json' },
      });
      if (!res.ok) throw new Error('تعذر فتح الفاتورة.');
      const blob = await res.blob();
      const url = URL.createObjectURL(blob);
      window.open(url, '_blank', 'noopener');
      window.setTimeout(() => URL.revokeObjectURL(url), 60_000);
    } catch {
      // مسار احتياطي: فتح الرابط مباشرة في تبويب جديد.
      window.open(`${API_BASE}/orders/${orderId}/invoice`, '_blank', 'noopener');
    } finally {
      setInvoiceBusy(false);
    }
  }

  if (!ready || loading) return <Loading label="جارٍ تحميل الطلب…" />;
  if (error && !order) return <ErrorState message={error} onRetry={() => void load()} />;
  if (!order) return <ErrorState message="الطلب غير موجود." />;

  // إحداثيات المندوب من استجابة التتبع (صور مختلفة ممكنة).
  const lat = tracking?.latitude ?? tracking?.lat ?? tracking?.location?.latitude ?? tracking?.location?.lat ?? null;
  const lng = tracking?.longitude ?? tracking?.lng ?? tracking?.location?.longitude ?? tracking?.location?.lng ?? null;
  const hasCoords = typeof lat === 'number' && typeof lng === 'number' && !Number.isNaN(lat) && !Number.isNaN(lng);
  const mapsUrl = hasCoords
    ? `https://www.google.com/maps?q=${lat},${lng}`
    : null;

  const current = stepIndex(order.status);
  const cancelled = order.status === 'cancelled';

  return (
    <div style={{ paddingBlock: 24 }}>
      <div style={{ display: 'flex', justifyContent: 'space-between', gap: 12, flexWrap: 'wrap', alignItems: 'center' }}>
        <div>
          <h2 style={{ margin: 0 }}>طلب #{order.orderNumber}</h2>
          <div className="meta" style={{ color: 'var(--ln-muted)', fontSize: 13 }}>
            {formatDate(order.createdAt)} — {paymentLabel(order.paymentMethod)} —{' '}
            {order.paymentStatus === 'paid' ? 'مدفوع' : 'غير مدفوع بعد'}
          </div>
        </div>
        <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
          <button className="btn btnSm" onClick={() => void openInvoice()} disabled={invoiceBusy}>
            {invoiceBusy ? 'جارٍ الفتح…' : '🧾 فاتورة الطلب'}
          </button>
          <Link href="/orders" className="btn btnSm">
            كل الطلبات
          </Link>
        </div>
      </div>

      {cancelled && <div className="alert error" style={{ marginTop: 14 }}>هذا الطلب ملغي.</div>}

      <div className="checkoutGrid" style={{ marginTop: 18 }}>
        <div>
          <section className="block">
            <h3>حالة الطلب</h3>
            <ul className="timeline">
              {STEPS.map((step, i) => (
                <li
                  key={step.value}
                  className={`${i <= current ? 'done' : ''}${i === current ? ' current' : ''}`}
                >
                  {step.label}
                  {i === current && (
                    <span className="when">الحالة الحالية: {statusLabel(order.status)}</span>
                  )}
                </li>
              ))}
            </ul>
          </section>

          <section className="block">
            <h3>المنتجات</h3>
            {order.items.map((item, i) => (
              <div className="summaryRow" key={i}>
                <span>
                  {item.productName} <span className="pill">×{item.quantity}</span>
                </span>
                <span>{formatLyd(item.lineTotalLyd)}</span>
              </div>
            ))}
          </section>

          <section className="block">
            <h3>العنوان</h3>
            <p style={{ margin: 0 }}>
              {order.addressSnapshot?.label ? <b>{order.addressSnapshot.label} — </b> : null}
              {order.addressSnapshot?.addressText}
              {order.addressSnapshot?.buildingDetails
                ? ` (${order.addressSnapshot.buildingDetails})`
                : ''}
            </p>
            {mapsUrl && (
              <a
                className="btn btnSm"
                href={mapsUrl}
                target="_blank"
                rel="noreferrer"
                style={{ marginTop: 10 }}
              >
                📍 فتح العنوان في خرائط Google
              </a>
            )}
            {order.courier && (
              <p style={{ margin: '10px 0 0', fontSize: 13, color: 'var(--ln-muted)' }}>
                المندوب: {order.courier.name}
                {order.courier.phone ? ` — ${order.courier.phone}` : ''}
              </p>
            )}
            {order.notes && (
              <p style={{ margin: '10px 0 0', fontSize: 13, color: 'var(--ln-muted)' }}>
                ملاحظاتك: {order.notes}
              </p>
            )}
          </section>
        </div>

        <aside className="summaryCard">
          <h3>الملخص المالي</h3>
          <div className="summaryRow">
            <span>المجموع الفرعي</span>
            <span>{formatLyd(order.subtotalLyd)}</span>
          </div>
          <div className="summaryRow">
            <span>رسوم التوصيل</span>
            <span>{formatLyd(order.deliveryFeeLyd)}</span>
          </div>
          <div className="summaryRow">
            <span>الخصم {order.couponCode ? `(${order.couponCode})` : ''}</span>
            <span>-{formatLyd(order.discountLyd)}</span>
          </div>
          <div className="summaryRow total">
            <span>الإجمالي</span>
            <span className="val">{formatLyd(order.totalLyd)}</span>
          </div>
          <span className={`pill ${order.status === 'delivered' || order.status === 'completed' ? 'good' : ''}`}>
            {statusLabel(order.status)}
          </span>
          <Link href="/products" className="btn btnBlock" style={{ marginTop: 14 }}>
            طلب مشابه
          </Link>
        </aside>
      </div>
    </div>
  );
}
