'use client';

// M1: حقن GA4 و Meta Pixel من الإعدادات العامة (GET /api/settings/:key).

import { useEffect } from 'react';
import { API_BASE } from '../lib/api';

async function readSetting(key: string): Promise<string> {
  try {
    const res = await fetch(`${API_BASE}/settings/${key}`, {
      headers: { Accept: 'application/json' },
    });
    const data = await res.json();
    const value = data?.value;
    if (typeof value === 'string') return value.trim();
    if (value && typeof value === 'object') {
      const candidate = value.id ?? value.value ?? value[key] ?? '';
      return typeof candidate === 'string' ? candidate.trim() : '';
    }
    return '';
  } catch {
    return '';
  }
}

export default function AnalyticsScripts() {
  useEffect(() => {
    let cancelled = false;

    (async () => {
      const [ga4, pixel] = await Promise.all([
        readSetting('analytics_ga4_id'),
        readSetting('analytics_meta_pixel_id'),
      ]);
      if (cancelled) return;

      if (ga4) {
        const script = document.createElement('script');
        script.async = true;
        script.src = `https://www.googletagmanager.com/gtag/js?id=${encodeURIComponent(ga4)}`;
        document.head.appendChild(script);
        window.dataLayer = window.dataLayer || [];
        const gtag = (...args: unknown[]) => {
          window.dataLayer!.push(args);
        };
        window.gtag = gtag;
        gtag('js', new Date());
        gtag('config', ga4, { anonymize_ip: true });
      }

      if (pixel) {
        const script = document.createElement('script');
        script.async = true;
        script.src = 'https://connect.facebook.net/en_US/fbevents.js';
        document.head.appendChild(script);
        type Fbq = ((...a: unknown[]) => void) & { q?: unknown[][] };
        const fbq: Fbq = (...args: unknown[]) => {
          const w = window as unknown as { fbq?: Fbq; _fbq?: unknown };
          if (!w._fbq) w._fbq = fbq;
          fbq.q = fbq.q || [];
          fbq.q.push(args);
        };
        window.fbq = fbq as typeof window.fbq;
        fbq('init', pixel);
        fbq('track', 'PageView');
      }
    })().catch(() => undefined);

    return () => {
      cancelled = true;
    };
  }, []);

  return null;
}
