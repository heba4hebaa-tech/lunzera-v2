'use client';

import { useEffect } from 'react';

const API = process.env.NEXT_PUBLIC_LUNZERA_API_URL || (process.env.NODE_ENV === 'production' ? 'https://lunzera-api-v2.onrender.com/api' : 'http://localhost:4000/api');

export default function WebThemeSync() {
  useEffect(() => {
    let cancelled = false;
    const apply = (colors: { primary?: string; secondary?: string; background?: string; text?: string }) => {
      if (cancelled) return;
      const root = document.documentElement;
      if (colors.primary) root.style.setProperty('--ln-primary', colors.primary);
      if (colors.secondary) root.style.setProperty('--ln-secondary', colors.secondary);
      if (colors.background) root.style.setProperty('--ln-bg', colors.background);
      if (colors.text) root.style.setProperty('--ln-text', colors.text);
    };
    fetch(`${API}/settings/general`, { headers: { Accept: 'application/json' } })
      .then((r) => r.json())
      .then((d) => {
        if (cancelled) return;
        const name = typeof d?.value?.storeName === 'string' ? d.value.storeName.trim() : '';
        const logoSrc = typeof d?.value?.logoUrl === 'string' ? d.value.logoUrl.trim() : '';
        if (name) {
          document.title = name + ' Admin';
          const el = document.getElementById('brandLogo');
          if (el && !logoSrc) el.textContent = name;
        }
        if (logoSrc) {
          const el = document.getElementById('brandLogo');
          if (el) {
            el.innerHTML = '';
            const img = document.createElement('img');
            img.src = logoSrc.startsWith('http') ? logoSrc : API.replace(/\/api$/, '') + logoSrc;
            img.alt = name || 'LUNZERA';
            img.className = 'brandLogoImg';
            el.appendChild(img);
          }
        }
      })
      .catch(() => undefined);
    fetch(`${API}/design-settings`, { headers: { Accept: 'application/json' } })
      .then((r) => r.json())
      .then((d) => {
        const list = (d?.settings || []) as Array<{ scope: string; config?: { colors?: Record<string, string> } }>;
        const scoped = list.find((x) => x.scope === 'web');
        const global = list.find((x) => x.scope === 'global');
        apply(scoped?.config?.colors || global?.config?.colors || {});
      })
      .catch(() => undefined);
    return () => { cancelled = true; };
  }, []);
  return null;
}
