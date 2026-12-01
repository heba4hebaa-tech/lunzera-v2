'use client';

// صفحة إتمام الطلب: عنوان + نافذة توصيل + كوبون + هدية + طريقة دفع + ملاحظات.
// المزامنة: السلة المحلية ترفع إلى خادم السلة أولاً (POST /cart/items) ثم
// POST /orders/checkout بمفتاح idempotency لكل جلسة.

import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useCallback, useEffect, useState, type FormEvent } from 'react';
import { api, uuid } from '../../lib/api';
import { useCart } from '../../lib/cart';
import { useSession } from '../../lib/session';
import { formatLyd } from '../../lib/format';
import { trackEvent } from '../../lib/analytics';
import type { Address, Coupon, DeliveryWindow } from '../../lib/types';
import { Loading } from '../../components/states';

const CHECKOUT_KEY = 'lunzera_checkout_key';

const DEFAULT_WINDOWS: DeliveryWindow[] = [
  { value: 'asap', label: 'في أقرب وقت' },
  { value: 'within_2h', label: 'خلال ساعتين' },
  { value: 'tomorrow_morning', label: 'غداً صباحاً' },
  { value: 'tomorrow_evening', label: 'غداً مساءً' },
];

export default function CheckoutView() {
  const router = useRouter();
  const { items, subtotal, clear, syncToServer, ready } = useCart();
  const { isLoggedIn, user, ready: sessionReady } = useSession();

  const [addresses, setAddresses] = useState<Address[]>([]);
  const [addressId, setAddressId] = useState('');
  const [showAddressForm, setShowAddressForm] = useState(false);
  const [newLabel, setNewLabel] = useState('');
  const [newAddressText, setNewAddressText] = useState('');
  const [newBuilding, setNewBuilding] = useState('');

  const [windows, setWindows] = useState<DeliveryWindow[]>(DEFAULT_WINDOWS);
  const [deliveryWindow, setDeliveryWindow] = useState('asap');

  const [couponCode, setCouponCode] = useState('');
  const [coupons, setCoupons] = useState<Coupon[]>([]);

  const [giftMessage, setGiftMessage] = useState('');
  const [giftWrap, setGiftWrap] = useState(false);

  const [paymentMethod, setPaymentMethod] = useState<'cash_on_delivery' | 'online'>(
    'cash_on_delivery'
  );
  const [notes, setNotes] = useState('');

  const [error, setError] = useState('');
  const [submitting, setSubmitting] = useState(false);
  const [idemKey, setIdemKey] = useState('');

  // مفتاح idempotency ثابت لكل جلسة checkout (يسمح بإعادة المحاولة بأمان).
  useEffect(() => {
    try {
      let key = window.sessionStorage.getItem(CHECKOUT_KEY);
      if (!key) {
        key = uuid();
        window.sessionStorage.setItem(CHECKOUT_KEY, key);
      }
      setIdemKey(key);
    } catch {
      setIdemKey(uuid());
    }
  }, []);

  const loadAddresses = useCallback(async () => {
    try {
      const d = await api<{ addresses: Address[] }>('/addresses');
      setAddresses(d.addresses || []);
      setAddressId((prev) => prev || d.addresses?.[0]?.id || '');
      if (!d.addresses?.length) setShowAddressForm(true);
    } catch (e) {
      setError(e instanceof Error ? e.message : 'تعذر تحميل العناوين.');
    }
  }, []);

  useEffect(() => {
    if (!sessionReady) return;
    if (!isLoggedIn) {
      router.replace('/auth?next=/checkout');
      return;
    }
    void loadAddresses();
    api<{ windows?: DeliveryWindow[] } | Record<string, unknown>>('/delivery/windows')
      .then((d) => {
        const arr = Array.isArray(d)
          ? (d as DeliveryWindow[])
          : ((d as { windows?: DeliveryWindow[] }).windows ||
            (Array.isArray((d as { values?: DeliveryWindow[] }).values)
              ? (d as { values: DeliveryWindow[] }).values
              : null));
        if (arr && arr.length) setWindows(arr);
      })
      .catch(() => undefined);
    api<{ coupons?: Coupon[] } | Coupon[]>('/cart/applicable-coupons')
      .then((d) => setCoupons(Array.isArray(d) ? d : d.coupons || []))
      .catch(() => undefined);
  }, [sessionReady, isLoggedIn, router, loadAddresses]);

  // مراقبة السلة: إن فارغة بعد جاهزية البيانات، أعد التوجيه للسلة.
  useEffect(() => {
    if (ready && sessionReady && isLoggedIn && items.length === 0 && !submitting) {
      router.replace('/cart');
    }
  }, [ready, sessionReady, isLoggedIn, items.length, submitting, router]);

  async function addAddress(e: FormEvent) {
    e.preventDefault();
    setError('');
    try {
      const d = await api<{ id: string }>('/addresses', {
        method: 'POST',
        body: {
          label: newLabel.trim() || null,
          addressText: newAddressText.trim(),
          buildingDetails: newBuilding.trim() || null,
          isDefault: addresses.length === 0,
        },
      });
      setShowAddressForm(false);
      setNewLabel('');
      setNewAddressText('');
      setNewBuilding('');
      setAddressId(d.id);
      await loadAddresses();
      setAddressId(d.id);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'تعذر حفظ العنوان.');
    }
  }

  async function submit(e: FormEvent) {
    e.preventDefault();
    setError('');
    if (!addressId) {
      setError('اختر عنوان التوصيل أولاً.');
      return;
    }
    setSubmitting(true);
    try {
      await trackEvent('checkout_start', {
        itemCount: items.length,
        value: subtotal,
        paymentMethod,
      });

      // 1) رفع السلة المحلية إلى خادم السلة (عند تسجيل الدخول) — سلوك shop_mobile.
      await syncToServer();

      // 2) إنشاء الطلب بمفتاح idempotency.
      const d = await api<{ order: { id: string; orderNumber: string } }>('/orders/checkout', {
        method: 'POST',
        body: {
          addressId,
          paymentMethod,
          notes: notes.trim() || null,
          couponCode: couponCode.trim() || null,
          deliveryWindow,
          idempotencyKey: idemKey,
          giftMessage: giftMessage.trim() || null,
          giftWrap,
        },
      });
      const order = d.order;

      // 3) الدفع الإلكتروني: إنشاء نيّة دفع ثم المتابعة لصفحة النجاح للانتظار.
      let intent = '';
      if (paymentMethod === 'online') {
        try {
          const pi = await api<{ paymentIntentId: string }>('/payments/intent', {
            method: 'POST',
            body: { orderId: order.id },
          });
          intent = pi.paymentIntentId || '';
        } catch (err) {
          // الطلب أُنشئ بنجاح — نعرض رسالة ونترك المستخدم يتابع من طلباته.
          setError(
            (err instanceof Error ? err.message : 'تعذر إنشاء الدفع الإلكتروني.') +
              ' — تم إنشاء طلبك، تابع من صفحة طلباتي.'
          );
          setSubmitting(false);
          return;
        }
      }

      clear();
      try {
        window.sessionStorage.removeItem(CHECKOUT_KEY);
      } catch {
        /* ignore */
      }

      const qs = new URLSearchParams({ orderId: order.id, orderNumber: order.orderNumber });
      if (intent) qs.set('intent', intent);
      router.push(`/checkout/success?${qs.toString()}`);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'تعذر إتمام الطلب.');
      setSubmitting(false);
    }
  }

  if (!sessionReady || (isLoggedIn && !ready)) return <Loading label="جارٍ تجهيز الطلب…" />;

  return (
    <div style={{ paddingBlock: 22 }}>
      <h2 style={{ marginTop: 0 }}>إتمام الطلب</h2>
      {error && <div className="alert error">{error}</div>}

      <form className="checkoutGrid" onSubmit={submit}>
        <div>
          <section className="block">
            <h3>١. عنوان التوصيل</h3>
            {addresses.length > 0 && (
              <div className="choiceList" style={{ marginBottom: 12 }}>
                {addresses.map((a) => (
                  <label
                    key={a.id}
                    className={`choice${addressId === a.id ? ' active' : ''}`}
                  >
                    <input
                      type="radio"
                      name="address"
                      checked={addressId === a.id}
                      onChange={() => setAddressId(a.id)}
                    />
                    <span>
                      <span className="t">{a.label || 'عنوان'}</span>
                      <span className="d" style={{ display: 'block' }}>
                        {a.addressText}
                        {a.buildingDetails ? ` — ${a.buildingDetails}` : ''}
                      </span>
                    </span>
                  </label>
                ))}
              </div>
            )}
            {showAddressForm ? (
              <div>
                <div className="field">
                  <label htmlFor="alabel">اسم العنوان (اختياري)</label>
                  <input
                    id="alabel"
                    value={newLabel}
                    onChange={(e) => setNewLabel(e.target.value)}
                    placeholder="المنزل / العمل"
                    maxLength={80}
                  />
                </div>
                <div className="field">
                  <label htmlFor="atext">العنوان الكامل *</label>
                  <textarea
                    id="atext"
                    required
                    minLength={5}
                    rows={2}
                    value={newAddressText}
                    onChange={(e) => setNewAddressText(e.target.value)}
                    placeholder="المدينة، الحي، الشارع…"
                  />
                </div>
                <div className="field">
                  <label htmlFor="abuild">تفاصيل المبنى</label>
                  <input
                    id="abuild"
                    value={newBuilding}
                    onChange={(e) => setNewBuilding(e.target.value)}
                    placeholder="رقم الطابق / الشقة"
                    maxLength={500}
                  />
                </div>
                <div style={{ display: 'flex', gap: 8 }}>
                  <button className="btn btnPrimary btnSm" type="button" onClick={(e) => void addAddress(e)}>
                    حفظ العنوان
                  </button>
                  {addresses.length > 0 && (
                    <button
                      className="btn btnSm"
                      type="button"
                      onClick={() => setShowAddressForm(false)}
                    >
                      إلغاء
                    </button>
                  )}
                </div>
              </div>
            ) : (
              <button className="btn btnSm" type="button" onClick={() => setShowAddressForm(true)}>
                + إضافة عنوان جديد
              </button>
            )}
          </section>

          <section className="block">
            <h3>٢. موعد التوصيل</h3>
            <div className="choiceList">
              {windows.map((w) => (
                <label
                  key={w.value}
                  className={`choice${deliveryWindow === w.value ? ' active' : ''}`}
                >
                  <input
                    type="radio"
                    name="window"
                    checked={deliveryWindow === w.value}
                    onChange={() => setDeliveryWindow(w.value)}
                    disabled={w.open === false}
                  />
                  <span>
                    <span className="t">{w.label || w.value}</span>
                    {w.description && (
                      <span className="d" style={{ display: 'block' }}>
                        {w.description}
                      </span>
                    )}
                    {w.open === false && <span className="d">— مغلق حالياً</span>}
                  </span>
                </label>
              ))}
            </div>
          </section>

          <section className="block">
            <h3>٣. الكوبون والهدايا</h3>
            {coupons.length > 0 && (
              <div className="alert success">
                كوبونات متاحة الآن: {coupons.map((c) => c.code).join('، ')}
              </div>
            )}
            <div className="field">
              <label htmlFor="coupon">رمز الكوبون</label>
              <div style={{ display: 'flex', gap: 8 }}>
                <input
                  id="coupon"
                  value={couponCode}
                  onChange={(e) => setCouponCode(e.target.value.toUpperCase())}
                  placeholder="SAVE10"
                  maxLength={48}
                />
                <button
                  className="btn btnSm"
                  type="button"
                  onClick={() => coupons[0] && setCouponCode(coupons[0].code)}
                  disabled={!coupons.length}
                >
                  استخدام المقترح
                </button>
              </div>
            </div>
            <div className="field">
              <label htmlFor="gift">رسالة هدية (حتى 500 حرف)</label>
              <textarea
                id="gift"
                rows={2}
                maxLength={500}
                value={giftMessage}
                onChange={(e) => setGiftMessage(e.target.value)}
                placeholder="كل سنة وأنت طيب 🎁"
              />
            </div>
            <label className="choice">
              <input
                type="checkbox"
                checked={giftWrap}
                onChange={(e) => setGiftWrap(e.target.checked)}
              />
              <span>
                <span className="t">تغليف هدية</span>
                <span className="d" style={{ display: 'block' }}>
                  تُضاف رسوم التغليف إلى الإجمالي حسب إعدادات المتجر.
                </span>
              </span>
            </label>
          </section>

          <section className="block">
            <h3>٤. طريقة الدفع</h3>
            <div className="choiceList">
              <label
                className={`choice${paymentMethod === 'cash_on_delivery' ? ' active' : ''}`}
              >
                <input
                  type="radio"
                  name="pay"
                  checked={paymentMethod === 'cash_on_delivery'}
                  onChange={() => setPaymentMethod('cash_on_delivery')}
                />
                <span>
                  <span className="t">💵 الدفع عند الاستلام</span>
                  <span className="d" style={{ display: 'block' }}>
                    ادفع نقداً عند وصول الطلب.
                  </span>
                </span>
              </label>
              <label className={`choice${paymentMethod === 'online' ? ' active' : ''}`}>
                <input
                  type="radio"
                  name="pay"
                  checked={paymentMethod === 'online'}
                  onChange={() => setPaymentMethod('online')}
                />
                <span>
                  <span className="t">💳 دفع إلكتروني</span>
                  <span className="d" style={{ display: 'block' }}>
                    يتم تحويلك لبوابة الدفع بعد إنشاء الطلب.
                  </span>
                </span>
              </label>
            </div>
          </section>

          <section className="block">
            <h3>٥. ملاحظات</h3>
            <div className="field">
              <label htmlFor="notes">ملاحظات للطلب</label>
              <textarea
                id="notes"
                rows={3}
                maxLength={1000}
                value={notes}
                onChange={(e) => setNotes(e.target.value)}
                placeholder="تعليمات خاصة…"
              />
            </div>
          </section>
        </div>

        <aside className="summaryCard">
          <h3>ملخص الطلب</h3>
          <div className="summaryRow">
            <span>المنتجات ({items.length})</span>
            <span>{formatLyd(subtotal)}</span>
          </div>
          <div className="summaryRow">
            <span>رسوم التوصيل</span>
            <span style={{ color: 'var(--ln-muted)' }}>تُحسب عند التأكيد</span>
          </div>
          <div className="summaryRow total">
            <span>الإجمالي التقديري</span>
            <span className="val">{formatLyd(subtotal)}</span>
          </div>
          <p style={{ fontSize: 12.5, color: 'var(--ln-muted)' }}>
            مرحباً {user?.fullName || ''} — سيُخصم المبلغ بعد تأكيد الطلب من الإدارة.
          </p>
          <button className="btn btnPrimary btnBlock" type="submit" disabled={submitting}>
            {submitting ? 'جارٍ إتمام الطلب…' : 'تأكيد الطلب'}
          </button>
          <Link href="/cart" className="btn btnBlock" style={{ marginTop: 8 }}>
            العودة للسلة
          </Link>
        </aside>
      </form>
    </div>
  );
}
