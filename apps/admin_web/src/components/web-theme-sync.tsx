'use client';

import { useEffect } from 'react';
import { cssVars, paletteById, type PaletteColors, type PaletteMode } from '../lib/palettes';

const API = process.env.NEXT_PUBLIC_LUNZERA_API_URL || (process.env.NODE_ENV === 'production' ? 'https://lunzera-api-v2.onrender.com/api' : 'http://localhost:4000/api');

type ThemeConfig = {
  template?: string;
  mode?: PaletteMode;
  radius?: string | number;
  colors?: Partial<PaletteColors>;
};

/**
 * يطبّق القالب المنشور (نطاق web ثم global) على لوحة الويب:
 * ألوان كاملة، وضع فاتح/غامق، وحدود وأسطح مشتقة.
 */
export default function WebThemeSync() {
  useEffect(() => {
    let cancelled = false;

    const applyTheme = (config?: ThemeConfig) => {
      if (cancelled) return;
      const base = paletteById(config?.template);
      const mode: PaletteMode = config?.mode === 'light' || config?.mode === 'dark' ? config.mode : base.mode;
      const colors = { ...base.colors, ...(config?.colors || {}) };
      const root = document.documentElement;
      Object.entries(cssVars(colors, mode)).forEach(([key, value]) => root.style.setProperty(key, value));
      root.dataset.lnMode = mode;
      root.style.colorScheme = mode;
      if (config?.radius != null) {
        const radius = typeof config.radius === 'number' ? config.radius : Number(config.radius);
        if (Number.isFinite(radius)) root.style.setProperty('--ln-radius', `${radius}px`);
      }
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
        const list = (d?.settings || []) as Array<{ scope: string; config?: ThemeConfig }>;
        const scoped = list.find((x) => x.scope === 'web');
        const global = list.find((x) => x.scope === 'global');
        applyTheme(scoped?.config || global?.config);
      })
      .catch(() => undefined);

    return () => { cancelled = true; };
  }, []);

  return null;
}
