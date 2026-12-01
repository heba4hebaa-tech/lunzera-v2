'use client';

// السلة: عناصر محلية + كوبونات قابلة للتطبيق (عند تسجيل الدخول) + إجمالي.

import Link from 'next/link';
import { useEffect, useState } from 'react';
import { api } from '../../lib/api';
import { useCart } from '../../lib/cart';
import { useSession } from '../../lib/session';
import { formatLyd } from '../../lib/format';
import { trackEvent } from '../../lib/analytics';
import type { Coupon } from '../../lib/types';
import { Empty } from '../../components/states';

export default function CartView() {
  const { items, subtotal, setQuantity, remove, ready } = useCart();
  const { isLoggedIn } = useSession();
  const [coupons, setCoupons] = useState<Coupon[]>([]);
  const [couponErr, setCouponErr] = useState('');

  useEffect(() => {
    if (!isLoggedIn) return;
    api<{ coupons?: Coupon[] } | Coupon[]>('/cart/applicable-coupons')
      .then((d) => setCoupons(Array.isArray(d) ? d : d.coupons || []))
      .catch((e) => setCouponErr(e instanceof Error ? e.message : ''));
  }, [isLoggedIn]);

  useEffect(() => {
    if (items.length) void trackEvent('cart_start', { itemCount: items.length, value: subtotal });
    // نسجل مرة واحدة عند أول تحميل للسلة غير الفارغة.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [ready]);

  if (ready && items.length === 0) {
    return (
      <div style={{ paddingBlock: 30 }}>
        <h2 style={{ marginTop: 0 }}>سلة التسوق</h2>
        <Empty
          message="سلتك فارغة حالياً."
          action={
            <Link href="/products" className="btn btnPrimary btnSm">
              تصفّح المنتجات
            </Link>
          }
        />
      </div>
    );
  }

  return (
    <div style={{ paddingBlock: 22 }}>
      <h2 style={{ marginTop: 0 }}>سلة التسوق</h2>

      {coupons.length > 0 && (
        <div className="alert success">
          🎁 كوبونات يمكنك تطبيقها: {coupons.map((c) => c.code).join('، ')}
        </div>
      )}
      {couponErr && <div className="alert info">{couponErr}</div>}

      <div className="cartLayout">
        <div>
          {items.map((item) => (
            <div className="lineItem" key={item.cartKey}>
              <div className="thumb">
                {item.image ? (
                  // eslint-disable-next-line @next/next/no-img-element
                  <img src={item.image} alt={item.name} />
                ) : (
                  <span>🛍️</span>
                )}
              </div>
              <div>
                <h4>{item.name}</h4>
                <div className="sub">{formatLyd(item.price)} للقطعة</div>
                <div className="sub">
                  الإجمالي: <b>{formatLyd(item.price * item.quantity)}</b>
                </div>
              </div>
              <div className="lineEnd">
                <div className="qtyBox">
                  <button
                    onClick={() => setQuantity(item.cartKey, item.quantity - 1)}
                    aria-label="إنقاص الكمية"
                  >
                    −
                  </button>
                  <span>{item.quantity}</span>
                  <button
                    onClick={() => setQuantity(item.cartKey, item.quantity + 1)}
                    aria-label="زيادة الكمية"
                  >
                    +
                  </button>
                </div>
                <button className="btn btnSm btnDanger" onClick={() => remove(item.cartKey)}>
                  حذف
                </button>
              </div>
            </div>
          ))}
        </div>

        <aside className="summaryCard">
          <h3>ملخص الطلب</h3>
          <div className="summaryRow">
            <span>عدد القطع</span>
            <span>{items.reduce((s, i) => s + i.quantity, 0)}</span>
          </div>
          <div className="summaryRow">
            <span>المجموع الفرعي</span>
            <span>{formatLyd(subtotal)}</span>
          </div>
          <div className="summaryRow total">
            <span>الإجمالي (قبل الرسوم)</span>
            <span className="val">{formatLyd(subtotal)}</span>
          </div>
          <Link href="/checkout" className="btn btnPrimary btnBlock" style={{ marginTop: 12 }}>
            إتمام الشراء
          </Link>
          {!isLoggedIn && (
            <p style={{ fontSize: 12.5, color: 'var(--ln-muted)', textAlign: 'center' }}>
              يُفضّل تسجيل الدخول قبل إتمام الطلب.
            </p>
          )}
          <Link href="/products" className="btn btnBlock" style={{ marginTop: 8 }}>
            متابعة التسوق
          </Link>
        </aside>
      </div>
    </div>
  );
}
