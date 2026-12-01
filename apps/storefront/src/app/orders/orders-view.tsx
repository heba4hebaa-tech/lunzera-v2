'use client';

// قائمة طلباتي (GET /api/orders/my).

import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useCallback, useEffect, useState } from 'react';
import { api } from '../../lib/api';
import { useSession } from '../../lib/session';
import { formatDate, formatLyd, paymentLabel, statusLabel } from '../../lib/format';
import type { OrderSummary } from '../../lib/types';
import { Empty, ErrorState, Loading } from '../../components/states';

function statusPill(status: string): string {
  if (['delivered', 'completed'].includes(status)) return 'pill good';
  if (status === 'cancelled') return 'pill bad';
  return 'pill';
}

export default function OrdersView() {
  const router = useRouter();
  const { isLoggedIn, ready } = useSession();
  const [orders, setOrders] = useState<OrderSummary[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');

  const load = useCallback(async () => {
    setLoading(true);
    setError('');
    try {
      const d = await api<{ orders: OrderSummary[] }>('/orders/my');
      setOrders(d.orders || []);
    } catch (e) {
      setError(e instanceof Error ? e.message : 'تعذر تحميل الطلبات.');
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    if (!ready) return;
    if (!isLoggedIn) {
      router.replace('/auth?next=/orders');
      return;
    }
    void load();
  }, [ready, isLoggedIn, router, load]);

  if (!ready || (loading && !orders.length)) return <Loading label="جارٍ تحميل طلباتك…" />;

  return (
    <div style={{ paddingBlock: 24 }}>
      <h2 style={{ marginTop: 0 }}>طلباتي</h2>
      {error && <ErrorState message={error} onRetry={() => void load()} />}
      {!error && orders.length === 0 && (
        <Empty
          message="لا توجد طلبات بعد."
          action={
            <Link href="/products" className="btn btnPrimary btnSm">
              ابدأ التسوق
            </Link>
          }
        />
      )}
      {orders.map((o) => (
        <Link key={o.id} href={`/orders/${o.id}`} className="orderCard">
          <div>
            <div className="num">طلب #{o.orderNumber}</div>
            <div className="meta">
              {formatDate(o.createdAt)} — {paymentLabel(o.paymentMethod)}
            </div>
          </div>
          <div style={{ display: 'flex', gap: 10, alignItems: 'center', flexWrap: 'wrap' }}>
            <span className={statusPill(o.status)}>{statusLabel(o.status)}</span>
            <b>{formatLyd(o.totalLyd)}</b>
            <span className="btn btnSm">التفاصيل ←</span>
          </div>
        </Link>
      ))}
    </div>
  );
}
