'use client';

// صفحة نجاح الطلب: رقم الطلب + رابط التتبع + حدث order_complete.
// مع الدفع الإلكتروني: استطلاع GET /payments/:id كل 3 ثوانٍ حتى paid/failed.

import Link from 'next/link';
import { useEffect, useRef, useState } from 'react';
import { api } from '../../../lib/api';
import { trackEvent } from '../../../lib/analytics';

type PayStatus = 'pending' | 'paid' | 'failed' | 'unknown';

function readParams(): { orderId: string; orderNumber: string; intent: string } {
  if (typeof window === 'undefined') return { orderId: '', orderNumber: '', intent: '' };
  const p = new URLSearchParams(window.location.search);
  return {
    orderId: p.get('orderId') || '',
    orderNumber: p.get('orderNumber') || '',
    intent: p.get('intent') || '',
  };
}

export default function SuccessView() {
  const [params] = useState(readParams);
  const [payStatus, setPayStatus] = useState<PayStatus>(params.intent ? 'pending' : 'unknown');
  const [payError, setPayError] = useState('');
  const [payUrl, setPayUrl] = useState('');
  const [attempts, setAttempts] = useState(0);
  const tracked = useRef(false);

  // حدث order_complete مرة واحدة فقط.
  useEffect(() => {
    if (tracked.current || !params.orderId) return;
    tracked.current = true;
    void trackEvent('order_complete', { orderId: params.orderId });
  }, [params.orderId]);

  // استطلاع حالة الدفع (3 ثوانٍ حتى paid/failed، حد أقصى 40 محاولة).
  useEffect(() => {
    if (!params.intent) return;
    let cancelled = false;
    let tries = 0;

    async function poll() {
      if (cancelled) return;
      tries += 1;
      setAttempts(tries);
      try {
        const d = await api<{
          status?: string;
          paymentStatus?: string;
          paymentUrl?: string;
          redirectUrl?: string;
        }>(`/payments/${params.intent}`, { auth: true });
        const status = String(d.status || d.paymentStatus || '').toLowerCase();
        if (status === 'paid' || status === 'succeeded' || status === 'success') {
          if (!cancelled) setPayStatus('paid');
          return;
        }
        if (status === 'failed' || status === 'canceled' || status === 'cancelled') {
          if (!cancelled) setPayStatus('failed');
          return;
        }
        const url = d.paymentUrl || d.redirectUrl || '';
        if (url && !payUrl) setPayUrl(url);
        if (tries < 40 && !cancelled) window.setTimeout(() => void poll(), 3000);
        else if (!cancelled && tries >= 40) setPayStatus('unknown');
      } catch (e) {
        if (cancelled) return;
        setPayError(e instanceof Error ? e.message : '');
        if (tries < 40) window.setTimeout(() => void poll(), 3000);
        else setPayStatus('unknown');
      }
    }

    void poll();
    return () => {
      cancelled = true;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [params.intent]);

  return (
    <div style={{ maxWidth: 640, margin: '0 auto', paddingBlock: 40, textAlign: 'center' }}>
      <div style={{ fontSize: 60 }}>✅</div>
      <h1 style={{ margin: '8px 0' }}>تم إنشاء طلبك!</h1>
      {params.orderNumber && (
        <p style={{ fontSize: 18 }}>
          رقم الطلب: <b className="pill">{params.orderNumber}</b>
        </p>
      )}
      <p style={{ color: 'var(--ln-muted)' }}>
        شكراً لتسوقك من LUNZERA — سيتواصل معك فريقنا لتأكيد الطلب وبدء التوصيل.
      </p>

      {params.intent && (
        <div
          className="alert info"
          style={{ textAlign: 'start', marginTop: 18 }}
          aria-live="polite"
        >
          <b>حالة الدفع الإلكتروني:</b>{' '}
          {payStatus === 'pending' && (
            <span>
              جارٍ انتظار تأكيد الدفع… (محاولة {attempts}){' '}
              <span className="spinner" style={{ display: 'inline-block', width: 14, height: 14 }} />
            </span>
          )}
          {payStatus === 'paid' && <span style={{ color: 'var(--ln-success)' }}>✓ تم الدفع بنجاح.</span>}
          {payStatus === 'failed' && (
            <span style={{ color: 'var(--ln-danger)' }}>
              ✗ فشل الدفع. يمكنك المحاولة مرة أخرى من صفحة طلباتك.
            </span>
          )}
          {payStatus === 'unknown' && (
            <span>
              تعذر تأكيد الحالة الآن — تحقق من صفحة طلباتك بعد قليل.
              {payError ? ` (${payError})` : ''}
            </span>
          )}
          {payUrl && (
            <div style={{ marginTop: 8 }}>
              <a href={payUrl} className="btn btnSm btnPrimary" target="_blank" rel="noreferrer">
                فتح بوابة الدفع
              </a>
            </div>
          )}
        </div>
      )}

      <div style={{ display: 'flex', gap: 10, justifyContent: 'center', marginTop: 22, flexWrap: 'wrap' }}>
        {params.orderId && (
          <Link href={`/orders/${params.orderId}`} className="btn btnPrimary">
            تتبّع طلبي
          </Link>
        )}
        <Link href="/orders" className="btn">
          كل طلباتي
        </Link>
        <Link href="/products" className="btn">
          متابعة التسوق
        </Link>
      </div>
    </div>
  );
}
