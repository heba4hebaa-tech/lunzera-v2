'use client';
import { useAdminToken } from '../admin-token';
import { useCallback, useEffect, useMemo, useState } from 'react';
import type { CSSProperties } from 'react';
import { palettes, cssVars, type Palette, type PaletteColors, type PaletteMode } from '../../lib/palettes';

type Scope = 'global' | 'customer' | 'admin' | 'courier' | 'web';
type PreviewTarget = Exclude<Scope, 'global'>;
type Theme = {
  template: string;
  mode: PaletteMode;
  radius: number;
  colors: PaletteColors;
  customTemplates: Palette[];
};

const API = process.env.NEXT_PUBLIC_LUNZERA_API_URL || (process.env.NODE_ENV === 'production' ? 'https://lunzera-api-v2.onrender.com/api' : 'http://localhost:4000/api');

const scopes: { id: Scope; name: string; hint: string }[] = [
  { id: 'global', name: 'الهوية العامة', hint: 'كل التطبيقات ما لم يُخصّص لها قالب' },
  { id: 'customer', name: 'تطبيق العميل', hint: 'العروض · السلة · الدفع · التتبّع' },
  { id: 'admin', name: 'تطبيق الإدارة', hint: 'لوحة التحكم · الطلبات · المخزون' },
  { id: 'courier', name: 'تطبيق المندوب', hint: 'المهام · الخريطة · التحصيل' },
  { id: 'web', name: 'لوحة الويب', hint: 'هذه الواجهة وكل صفحات الإدارة' },
];

const colorFields: { key: keyof PaletteColors; label: string }[] = [
  { key: 'primary', label: 'الأساسي' },
  { key: 'secondary', label: 'الثانوي' },
  { key: 'background', label: 'الخلفية' },
  { key: 'surface', label: 'الأسطح' },
  { key: 'text', label: 'النص' },
  { key: 'muted', label: 'المكتوم' },
  { key: 'success', label: 'النجاح' },
  { key: 'warning', label: 'التنبيه' },
  { key: 'danger', label: 'الخطر' },
];

const fromPalette = (p: Palette, customTemplates: Palette[] = []): Theme => ({
  template: p.id,
  mode: p.mode,
  radius: p.radius,
  colors: { ...p.colors },
  customTemplates,
});

const defaults: Theme = fromPalette(palettes[0]);

function luminance(hex: string) {
  const n = parseInt(hex.replace('#', ''), 16);
  const ch = [(n >> 16) & 255, (n >> 8) & 255, n & 255].map((v) => {
    const s = v / 255;
    return s <= 0.03928 ? s / 12.92 : Math.pow((s + 0.055) / 1.055, 2.4);
  });
  return 0.2126 * ch[0] + 0.7152 * ch[1] + 0.0722 * ch[2];
}

function contrast(a: string, b: string) {
  const l1 = luminance(a), l2 = luminance(b);
  const hi = Math.max(l1, l2), lo = Math.min(l1, l2);
  return (hi + 0.05) / (lo + 0.05);
}

function rate(value: number) {
  return value >= 4.5 ? 'ap-good' : value >= 3 ? 'ap-warn' : 'ap-bad';
}

function normalize(raw: any): Theme {
  if (!raw) return defaults;
  const base = palettes.find((p) => p.id === raw.template) || palettes[0];
  return {
    template: typeof raw.template === 'string' ? raw.template : base.id,
    mode: raw.mode === 'light' || raw.mode === 'dark' ? raw.mode : base.mode,
    radius: typeof raw.radius === 'number' ? raw.radius : base.radius,
    colors: { ...base.colors, ...(raw.colors || {}) },
    customTemplates: Array.isArray(raw.customTemplates) ? raw.customTemplates : [],
  };
}

export default function AppearancePage() {
  const [token] = useAdminToken();
  const [scope, setScope] = useState<Scope>('global');
  const [previewTarget, setPreviewTarget] = useState<PreviewTarget>('customer');
  const [theme, setTheme] = useState<Theme>(defaults);
  const [drafts, setDrafts] = useState<Record<string, Theme>>({});
  const [notice, setNotice] = useState('');
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);
  const [filter, setFilter] = useState<'all' | PaletteMode>('all');
  const [templateName, setTemplateName] = useState('');

  const request = useCallback(async (path: string, init: RequestInit = {}) => {
    const r = await fetch(`${API}${path}`, {
      ...init,
      headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}`, ...init.headers },
    });
    const d = await r.json();
    if (!r.ok) throw new Error(d.message || 'تعذر تنفيذ العملية');
    return d;
  }, [token]);

  const load = useCallback(async () => {
    try {
      setBusy(true);
      const d = await request('/admin/design-settings');
      const map: Record<string, Theme> = {};
      for (const x of d.settings || []) map[x.scope] = normalize(x.draft);
      setDrafts(map);
      setTheme(map[scope] || defaults);
      setError('');
    } catch (e) {
      const raw = e instanceof Error ? e.message : '';
      setError(/failed to fetch|networkerror|load failed/i.test(raw)
        ? 'تعذّر الاتصال بالخادم — تُعرض القوالب الافتراضية، ويمكنك الحفظ والنشر بعد عودة الاتصال.'
        : raw || 'تعذر تحميل الإعدادات');
    } finally {
      setBusy(false);
    }
  }, [request, scope]);

  useEffect(() => { if (token) load(); /* eslint-disable-next-line react-hooks/exhaustive-deps */ }, [token]);

  function selectScope(s: Scope) {
    setScope(s);
    setTheme(drafts[s] || defaults);
    setNotice('');
    setError('');
  }

  function applyPalette(p: Palette) {
    setTheme((t) => ({ ...t, template: p.id, mode: p.mode, radius: p.radius, colors: { ...p.colors } }));
    setNotice('');
  }

  function updateColor(key: keyof PaletteColors, value: string) {
    setTheme((t) => ({ ...t, colors: { ...t.colors, [key]: value }, template: 'custom' }));
  }

  async function saveDraft() {
    try {
      setBusy(true);
      await request(`/admin/design-settings/${scope}/draft`, { method: 'PUT', body: JSON.stringify(theme) });
      setDrafts((v) => ({ ...v, [scope]: theme }));
      setNotice('تم حفظ المسودة — لم تُنشر بعد');
      setError('');
    } catch (e) {
      setError(e instanceof Error ? e.message : 'تعذر حفظ المسودة');
    } finally {
      setBusy(false);
    }
  }

  async function publish() {
    try {
      setBusy(true);
      await request(`/admin/design-settings/${scope}/draft`, { method: 'PUT', body: JSON.stringify(theme) });
      await request(`/admin/design-settings/${scope}/publish`, { method: 'POST', body: '{}' });
      setDrafts((v) => ({ ...v, [scope]: theme }));
      setNotice('تم النشر — تظهر التغييرات في التطبيقات خلال دقيقة');
      setError('');
    } catch (e) {
      setError(e instanceof Error ? e.message : 'تعذر نشر التصميم');
    } finally {
      setBusy(false);
    }
  }

  function saveCustom() {
    if (!templateName.trim()) return;
    const item: Palette = {
      id: `custom-${Date.now()}`,
      name: templateName.trim(),
      mode: theme.mode,
      radius: theme.radius,
      colors: { ...theme.colors },
    };
    setTheme((t) => ({ ...t, template: item.id, customTemplates: [...t.customTemplates, item] }));
    setTemplateName('');
  }

  const shell = useMemo(() => cssVars(theme.colors, theme.mode) as CSSProperties, [theme]);
  const visible = palettes.filter((p) => filter === 'all' || p.mode === filter);
  const ratio = contrast(theme.colors.primary, theme.colors.background);
  const textRatio = contrast(theme.colors.text, theme.colors.background);

  return (
    <main dir="rtl" className="ap-page" style={shell}>
      <div className="ap-wrap">
        <header className="ap-head">
          <div className="ap-brand">
            <div className="ap-logo">L</div>
            <div>
              <div className="ap-eyebrow">LUNZERA · APPEARANCE STUDIO</div>
              <h1>استوديو التصميم</h1>
        <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap', margin: '10px 0' }}>
          <button className="ap-btn" onClick={async () => { const r = await fetch(API + '/admin/design-settings/export', { headers: { Authorization: 'Bearer ' + token } }); const j = await r.json(); const blob = new Blob([JSON.stringify(j, null, 2)], { type: 'application/json' }); const a = document.createElement('a'); a.href = URL.createObjectURL(blob); a.download = 'lunzera-theme.json'; a.click(); }}>⬇️ تصدير الثيم (W11)</button>
          <button className="ap-btn" onClick={async () => { const r = await fetch(API + '/design-settings/tokens'); const j = await r.json(); const blob = new Blob([JSON.stringify(j.tokens || j, null, 2)], { type: 'application/json' }); const a = document.createElement('a'); a.href = URL.createObjectURL(blob); a.download = 'lunzera-design-tokens.json'; a.click(); }}>🎨 تصدير Figma Tokens (U6)</button>
          <label className="ap-btn" style={{ cursor: 'pointer' }}>⬆️ استيراد الثيم (W11)<input type="file" accept="application/json" hidden onChange={async (e) => { const f = e.target.files?.[0]; if (!f) return; const text = await f.text(); try { const payload = JSON.parse(text); await fetch(API + '/admin/design-settings/import', { method: 'POST', headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + token }, body: JSON.stringify(payload.scopes ? payload : { scopes: payload }) }); window.location.reload(); } catch { /* invalid file */ } }} /></label>
        </div>
              <p>اختر قالباً جاهزاً أو خصّص الألوان لكل تطبيق، ثم احفظ مسودة وانشر عند الاعتماد.</p>
            </div>
          </div>
          <div className="ap-actions">
            <a className="ap-ghost" href="/">← لوحة الإدارة</a>
            <button className="ap-ghost" disabled={busy} onClick={saveDraft}>حفظ مسودة</button>
            <button className="ap-primary" disabled={busy} onClick={publish}>{busy ? 'جارٍ…' : 'اعتماد ونشر'}</button>
          </div>
        </header>

        <nav className="ap-tabs">
          {scopes.map((s) => (
            <button key={s.id} className={scope === s.id ? 'ap-tab on' : 'ap-tab'} onClick={() => selectScope(s.id)}>
              <b>{s.name}</b>
              <span>{s.hint}</span>
            </button>
          ))}
        </nav>

        {(notice || error) && <div className={error ? 'ap-banner err' : 'ap-banner ok'}>{error || notice}</div>}

        <div className="ap-grid">
          <div className="ap-col">
            <section className="ap-card">
              <div className="ap-cardhead">
                <div>
                  <h2>القوالب الجاهزة</h2>
                  <p>{palettes.length} قالباً · فاتح وغامق · جاهز للنشر بضغطة</p>
                </div>
                <div className="ap-seg">
                  {(['all', 'light', 'dark'] as const).map((f) => (
                    <button key={f} className={filter === f ? 'on' : ''} onClick={() => setFilter(f)}>
                      {f === 'all' ? 'الكل' : f === 'light' ? 'فاتح' : 'غامق'}
                    </button>
                  ))}
                </div>
              </div>
              <div className="ap-palettes">
                {visible.map((p) => (
                  <button key={p.id} className={theme.template === p.id ? 'ap-swatch on' : 'ap-swatch'} onClick={() => applyPalette(p)}>
                    <span
                      className="ap-swatchface"
                      style={{
                        background: `radial-gradient(120% 120% at 20% 0%, ${p.colors.primary}55, transparent 55%), linear-gradient(150deg, ${p.colors.background}, ${p.colors.surface})`,
                        borderColor: p.colors.primary,
                      }}
                    >
                      <i style={{ background: p.colors.primary }} />
                      <i style={{ background: p.colors.secondary }} />
                      <i style={{ background: p.colors.surface, borderColor: p.colors.text + '44' }} />
                      <em style={{ color: p.colors.text }}>{p.mode === 'light' ? 'فاتح' : 'غامق'}</em>
                    </span>
                    <b>{p.name}</b>
                  </button>
                ))}
              </div>
            </section>

            <section className="ap-card">
              <div className="ap-cardhead">
                <div>
                  <h2>تخصيص دقيق</h2>
                  <p>تعديل أي لون يحوّل القالب إلى «مخصّص»</p>
                </div>
                <div className="ap-seg">
                  <button className={theme.mode === 'light' ? 'on' : ''} onClick={() => setTheme((t) => ({ ...t, mode: 'light' }))}>فاتح</button>
                  <button className={theme.mode === 'dark' ? 'on' : ''} onClick={() => setTheme((t) => ({ ...t, mode: 'dark' }))}>غامق</button>
                </div>
              </div>
              <div className="ap-colors">
                {colorFields.map((f) => (
                  <label key={f.key} className="ap-color">
                    <span>{f.label}</span>
                    <span className="ap-colorval" dir="ltr">{theme.colors[f.key]}</span>
                    <input type="color" value={theme.colors[f.key]} onChange={(e) => updateColor(f.key, e.target.value)} />
                  </label>
                ))}
              </div>
              <div className="ap-radius">
                <label htmlFor="radius">انحناء الزوايا · {theme.radius}px</label>
                <input
                  id="radius"
                  type="range"
                  min={0}
                  max={32}
                  value={theme.radius}
                  onChange={(e) => setTheme((t) => ({ ...t, radius: Number(e.target.value) }))}
                />
              </div>
              <div className="ap-checks">
                <span className={rate(ratio)}>تباين الزر مع الخلفية {ratio.toFixed(2)}:1</span>
                <span className={rate(textRatio)}>تباين النص {textRatio.toFixed(2)}:1</span>
                <span className="ap-neutral">{theme.mode === 'dark' ? 'وضع ليلي' : 'وضع نهاري'}</span>
              </div>
            </section>

            <section className="ap-card">
              <div className="ap-cardhead">
                <div>
                  <h2>قوالبي المحفوظة</h2>
                  <p>احفظ تركيبة الألوان الحالية كقالب يعود بضغطة</p>
                </div>
              </div>
              <div className="ap-saverow">
                <input value={templateName} onChange={(e) => setTemplateName(e.target.value)} placeholder="اسم القالب (مثال: وردي الصيف)" />
                <button className="ap-ghost" onClick={saveCustom}>حفظ كقالب</button>
                <button className="ap-ghost" onClick={() => applyPalette(palettes[0])}>استعادة الافتراضي</button>
              </div>
              <div className="ap-saved">
                {theme.customTemplates.length === 0 && <span className="ap-empty">لا توجد قوالب مخصصة بعد.</span>}
                {theme.customTemplates.map((t) => (
                  <span key={t.id} className="ap-savedchip">
                    <button onClick={() => applyPalette(t)}>
                      <i style={{ background: t.colors.primary }} />
                      {t.name}
                    </button>
                    <button
                      className="ap-del"
                      aria-label={`حذف ${t.name}`}
                      onClick={() => setTheme((v) => ({ ...v, customTemplates: v.customTemplates.filter((x) => x.id !== t.id) }))}
                    >×</button>
                  </span>
                ))}
              </div>
            </section>
          </div>

          <aside className="ap-preview">
            <div className="ap-cardhead">
              <div>
                <h2>معاينة حيّة</h2>
                <p>نفس اللوحة على كل الأسطح قبل النشر</p>
              </div>
            </div>
            <div className="ap-seg wide">
              {scopes.filter((s) => s.id !== 'global').map((s) => (
                <button key={s.id} className={previewTarget === s.id ? 'on' : ''} onClick={() => setPreviewTarget(s.id as PreviewTarget)}>
                  {s.name.replace('تطبيق ', '')}
                </button>
              ))}
            </div>
            <Preview theme={theme} target={previewTarget} />
            <div className="ap-meta">
              <div><span>القالب</span><b dir="ltr">{theme.template}</b></div>
              <div><span>الوضع</span><b>{theme.mode === 'light' ? 'فاتح' : 'غامق'}</b></div>
              <div><span>الزوايا</span><b>{theme.radius}px</b></div>
            </div>
          </aside>
        </div>
      </div>
    </main>
  );
}

function Preview({ theme, target }: { theme: Theme; target: PreviewTarget }) {
  const c = theme.colors;
  const r = theme.radius;
  const grad = `linear-gradient(140deg, ${c.primary}, ${c.secondary})`;
  const soft = (color: string) => `${color}1f`;
  return (
    <div className="ap-phone" style={{ background: c.background, color: c.text, borderColor: `${c.primary}66` }}>
      <div className="ap-phonetop" style={{ borderColor: `${c.primary}33`, color: c.muted }}>
        <span style={{ color: c.primary }}>LUNZERA</span>
        <span>{target === 'courier' ? 'المهام' : target === 'admin' ? 'لوحة الإدارة' : target === 'web' ? 'لوحة الويب' : 'المتجر'}</span>
      </div>
      {target === 'customer' && (
        <>
          <div className="ap-hero" style={{ background: grad, borderRadius: r }}>
            <small>مجموعة السهرة</small>
            <strong>خصم 25% على الإطلالات الفاخرة</strong>
            <em style={{ background: c.background, color: c.text }}>تسوّقي الآن</em>
          </div>
          <div className="ap-chips">
            <span style={{ background: soft(c.primary), color: c.primary, borderColor: `${c.primary}44` }}>فساتين</span>
            <span style={{ background: soft(c.secondary), color: c.secondary, borderColor: `${c.secondary}44` }}>عطور</span>
            <span style={{ background: soft(c.muted), color: c.muted, borderColor: `${c.muted}44` }}>حقائب</span>
          </div>
          <div className="ap-cards2">
            {['فستان مطرّز', 'حقيبة جلدية'].map((n, i) => (
              <div key={n} style={{ background: c.surface, borderColor: `${c.primary}2e`, borderRadius: r }}>
                <div style={{ background: i ? `linear-gradient(140deg, ${c.secondary}55, ${c.primary}22)` : `linear-gradient(140deg, ${c.primary}55, ${c.secondary}22)`, borderRadius: Math.max(0, r - 6) }} />
                <b>{n}</b>
                <small style={{ color: c.primary }}>{(480 - i * 160).toLocaleString('en-US')} د.ل</small>
              </div>
            ))}
          </div>
          <div className="ap-navbar" style={{ background: c.surface, borderColor: `${c.text}14` }}>
            {['الرئيسية', 'الأقسام', 'السلة', 'حسابي'].map((x, i) => (
              <span key={x} style={{ color: i === 0 ? c.primary : c.muted }}>{x}</span>
            ))}
          </div>
        </>
      )}
      {target === 'courier' && (
        <>
          <div className="ap-greet">
            <div><small style={{ color: c.muted }}>مساء الخير</small><strong>أحمد المبروك</strong></div>
            <span className="ap-dot" style={{ background: c.success }} />
          </div>
          <div className="ap-stats3">
            {[['6', 'مهام اليوم'], ['145', 'تحصيل'], ['4.9', 'تقييم']].map(([v, l]) => (
              <div key={l} style={{ background: c.surface, borderColor: `${c.primary}2e`, borderRadius: r }}>
                <b style={{ color: c.primary }}>{v}</b><small style={{ color: c.muted }}>{l}</small>
              </div>
            ))}
          </div>
          <div className="ap-task" style={{ background: `linear-gradient(160deg, ${c.secondary}33, ${c.surface})`, borderColor: `${c.secondary}55`, borderRadius: r }}>
            <div className="ap-tasktop"><span>مهمة #1024</span><em style={{ background: c.secondary, color: '#fff' }}>في الطريق</em></div>
            <small style={{ color: c.muted }}>حي الأندلس · عمارة 4 · الدور 2</small>
            <div className="ap-progress" style={{ background: `${c.text}1a` }}><i style={{ background: grad, width: '68%' }} /></div>
            <div className="ap-btns">
              <span style={{ background: c.surface, color: c.text, borderColor: `${c.text}22` }}>الخريطة</span>
              <span style={{ background: grad, color: c.background }}>وصلت ✓</span>
            </div>
          </div>
        </>
      )}
      {target === 'admin' && (
        <>
          <div className="ap-greet">
            <div><small style={{ color: c.muted }}>الأحد · 30 نوفمبر</small><strong>لوحة التحكم</strong></div>
            <span className="ap-pill" style={{ background: soft(c.success), color: c.success }}>مباشر</span>
          </div>
          <div className="ap-adminhero" style={{ background: `linear-gradient(150deg, ${c.surface}, ${c.primary}18)`, borderColor: `${c.primary}44`, borderRadius: r }}>
            <small style={{ color: c.muted }}>إيرادات اليوم</small>
            <b style={{ color: c.primary }}>12,450 د.ل</b>
            <div className="ap-bars">
              {[42, 58, 36, 72, 64, 90, 52].map((h, i) => (
                <i key={i} style={{ height: `${h}%`, background: i === 5 ? grad : `${c.primary}66` }} />
              ))}
            </div>
          </div>
          <div className="ap-kpis">
            {[['1,248', 'الطلبات'], ['24', 'اليوم'], ['9', 'تجهيز'], ['12', 'مخزون']].map(([v, l], i) => (
              <div key={l} style={{ background: c.surface, borderColor: i === 3 ? `${c.warning}66` : `${c.primary}2e`, borderRadius: r }}>
                <b>{v}</b><small style={{ color: c.muted }}>{l}</small>
              </div>
            ))}
          </div>
          <div className="ap-row" style={{ background: c.surface, borderColor: `${c.primary}2e`, borderRadius: r }}>
            <span>#1024 · مريم الفيتوري</span>
            <span style={{ color: c.primary }}>210 د.ل</span>
          </div>
        </>
      )}
      {target === 'web' && (
        <>
          <div className="ap-greet">
            <div><small style={{ color: c.muted }}>LUNZERA ADMIN</small><strong>نظرة عامة</strong></div>
            <span className="ap-pill" style={{ background: soft(c.primary), color: c.primary }}>اليوم</span>
          </div>
          <div className="ap-kpis">
            {[['1,248', 'طلبات'], ['512K', 'مبيعات'], ['8,420', 'عملاء'], ['320', 'منتجات']].map(([v, l]) => (
              <div key={l} style={{ background: c.surface, borderColor: `${c.primary}2e`, borderRadius: r }}>
                <b style={{ color: c.primary }}>{v}</b><small style={{ color: c.muted }}>{l}</small>
              </div>
            ))}
          </div>
          <div className="ap-adminhero" style={{ background: `linear-gradient(150deg, ${c.surface}, ${c.secondary}18)`, borderColor: `${c.secondary}44`, borderRadius: r }}>
            <small style={{ color: c.muted }}>أداء الأسبوع</small>
            <div className="ap-bars">
              {[36, 52, 44, 70, 58, 88, 62].map((h, i) => (
                <i key={i} style={{ height: `${h}%`, background: `linear-gradient(180deg, ${c.secondary}, ${c.primary})` }} />
              ))}
            </div>
          </div>
          <div className="ap-row" style={{ background: c.surface, borderColor: `${c.primary}2e`, borderRadius: r }}>
            <span>صندوق التواصل</span><span style={{ color: c.success }}>5 غير مقروءة</span>
          </div>
        </>
      )}
    </div>
  );
}
