// تحليلات LUNZERA (M1):
// 1) أحداث محلية POST /api/analytics/events مع session_id.
// 2) حقن GA4 + Meta Pixel عبر مكوّن AnalyticsScripts عند توفر المفاتاح.

import { API_BASE } from './api';

const SESSION_KEY = 'lunzera_analytics_session';

export function getAnalyticsSessionId(): string {
  if (typeof window === 'undefined') return '';
  try {
    let id = window.localStorage.getItem(SESSION_KEY);
    if (!id) {
      id =
        's-' +
        (typeof crypto !== 'undefined' && 'randomUUID' in crypto
          ? crypto.randomUUID()
          : Date.now().toString(36) + Math.random().toString(36).slice(2));
      window.localStorage.setItem(SESSION_KEY, id);
    }
    return id;
  } catch {
    return '';
  }
}

type EventMeta = Record<string, unknown>;

/** تسجيل حدث تحليلات (view / product_add / cart_start / checkout_start / order_complete). */
export async function trackEvent(
  eventType:
    | 'view'
    | 'product_add'
    | 'cart_start'
    | 'checkout_start'
    | 'order_complete',
  meta: EventMeta & { productId?: string; orderId?: string } = {}
): Promise<void> {
  const payload = {
    sessionId: getAnalyticsSessionId(),
    eventType,
    path: typeof window !== 'undefined' ? window.location.pathname + window.location.search : '/',
    productId: meta.productId,
    orderId: meta.orderId,
    meta,
  };
  try {
    await fetch(`${API_BASE}/analytics/events`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
      body: JSON.stringify(payload),
      keepalive: true,
    });
  } catch {
    /* التحليلات لا يجب أن تكسر تجربة المستخدم */
  }
  ga4Event(
    eventType === 'view'
      ? 'view_item'
      : eventType === 'product_add'
        ? 'add_to_cart'
        : eventType === 'order_complete'
          ? 'purchase'
          : 'begin_checkout',
    meta
  );
  metaEvent(
    eventType === 'order_complete' ? 'Purchase' : eventType === 'product_add' ? 'AddToCart' : 'ViewContent',
    meta
  );
}

declare global {
  interface Window {
    gtag?: (...args: unknown[]) => void;
    dataLayer?: unknown[];
    fbq?: (...args: unknown[]) => void;
    _fbq?: unknown;
  }
}

export function ga4Event(name: string, params?: Record<string, unknown>): void {
  try {
    if (typeof window !== 'undefined' && typeof window.gtag === 'function') {
      window.gtag('event', name, params || {});
    }
  } catch {
    /* ignore */
  }
}

export function metaEvent(name: string, params?: Record<string, unknown>): void {
  try {
    if (typeof window !== 'undefined' && typeof window.fbq === 'function') {
      window.fbq('track', name, params || {});
    }
  } catch {
    /* ignore */
  }
}
