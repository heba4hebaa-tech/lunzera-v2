'use client';

/**
 * M1 — حقن سكربتات التحليلات (GA4 + Meta Pixel) في الصفحة عند ضبطها في الإعدادات.
 * القراءة من الإعدادات العامة العامة (public) بنفس نمط WebThemeSync:
 *   GET /api/settings/general → value.analytics_ga4_id / value.analytics_meta_pixel_id
 * (مع محاولة مفتاح متخصص أولاً لو توفّره الـAPI).
 */
import { useEffect } from 'react';
import { API } from '../lib/api';

type Payload = { success?: boolean; value?: Record<string, unknown> | string | null };

function asText(v: unknown): string {
  if (typeof v === 'string') return v.trim();
  if (v && typeof v === 'object' && 'id' in (v as any)) return String((v as any).id || '').trim();
  return '';
}

async function readSetting(key: string): Promise<string> {
  try {
    const r = await fetch(`${API}/settings/${key}`, { headers: { Accept: 'application/json' } });
    if (!r.ok) return '';
    const d: Payload = await r.json().catch(() => ({}));
    return asText(d.value);
  } catch {
    return '';
  }
}

function injectGa4(id: string) {
  if (document.getElementById('ln-ga4')) return;
  const s = document.createElement('script');
  s.id = 'ln-ga4';
  s.async = true;
  s.src = `https://www.googletagmanager.com/gtag/js?id=${encodeURIComponent(id)}`;
  document.head.appendChild(s);

  const inline = document.createElement('script');
  inline.id = 'ln-ga4-cfg';
  inline.innerHTML = [
    `window.dataLayer=window.dataLayer||[];`,
    `function gtag(){dataLayer.push(arguments);}`,
    `gtag('js',new Date());`,
    `gtag('config',${JSON.stringify(id)});`,
  ].join('');
  document.head.appendChild(inline);
}

function injectMetaPixel(id: string) {
  if (document.getElementById('ln-meta-pixel')) return;
  const fbq = `(function(f,b,e,v,n,t,s){if(f.fbq)return;n=f.fbq=function(){n.callMethod?n.callMethod.apply(n,arguments):n.queue.push(arguments);if(!f._fbq)f._fbq=n;n.push=n;n.loaded=!0;n.version='2.0';n.queue=[];t=b.createElement(e);t.async=!0;t.src=v;s=b.getElementsByTagName(e)[0];s.parentNode.insertBefore(t,s);})(window,document,'script','https://connect.facebook.net/en_US/fbevents.js');fbq('init',${JSON.stringify(id)});fbq('track','PageView');`;
  const s = document.createElement('script');
  s.id = 'ln-meta-pixel';
  s.innerHTML = fbq;
  document.head.appendChild(s);

  const noscript = document.createElement('noscript');
  noscript.id = 'ln-meta-pixel-ns';
  noscript.innerHTML = `<img height="1" width="1" style="display:none" src="https://www.facebook.com/tr?id=${encodeURIComponent(id)}&ev=PageView&noscript=1" alt="" />`;
  document.head.appendChild(noscript);
}

export default function AnalyticsScripts() {
  useEffect(() => {
    let cancelled = false;
    (async () => {
      // محاولة المفاتيح المتخصصة أولاً، ثم fallback إلى الإعدادات العامة.
      let ga4 = await readSetting('analytics_ga4_id');
      let pixel = await readSetting('analytics_meta_pixel_id');
      if (!ga4 || !pixel) {
        try {
          const r = await fetch(`${API}/settings/general`, { headers: { Accept: 'application/json' } });
          if (r.ok) {
            const d: Payload = await r.json().catch(() => ({}));
            const v = (d.value || {}) as Record<string, unknown>;
            if (!ga4) ga4 = asText(v.analytics_ga4_id) || asText(v.ga4Id);
            if (!pixel) pixel = asText(v.analytics_meta_pixel_id) || asText(v.metaPixelId);
          }
        } catch { /* ignore */ }
      }
      if (cancelled) return;
      if (ga4) injectGa4(ga4);
      if (pixel) injectMetaPixel(pixel);
    })();
    return () => { cancelled = true; };
  }, []);
  return null;
}
