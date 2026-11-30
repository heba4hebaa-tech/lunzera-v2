/**
 * كتالوج القوالب الجاهزة للوحة الويب ولوحة المظهر.
 * يجب أن تبقى المعرّفات متطابقة مع:
 * packages/lunzera_common/lib/lunzera_palettes.dart
 * services/api/src/design.policy.ts
 */
export type PaletteMode = 'light' | 'dark';

export type PaletteColors = {
  primary: string;
  secondary: string;
  background: string;
  surface: string;
  text: string;
  muted: string;
  success: string;
  warning: string;
  danger: string;
};

export type Palette = {
  id: string;
  name: string;
  mode: PaletteMode;
  radius: number;
  colors: PaletteColors;
};

export const palettes: Palette[] = [
  {
    id: 'rose_gold_luxe', name: 'وردي وذهبي — ليلي', mode: 'dark', radius: 20,
    colors: { primary: '#E9CB77', secondary: '#E23A7F', background: '#14101A', surface: '#1E1826', text: '#F7F1F8', muted: '#A99CB8', success: '#2FBF8F', warning: '#E0A03A', danger: '#E04F5F' },
  },
  {
    id: 'rose_daylight', name: 'وردي وذهبي — نهاري', mode: 'light', radius: 18,
    colors: { primary: '#C21868', secondary: '#B0802F', background: '#FFF8FB', surface: '#FFFFFF', text: '#2B1620', muted: '#8C7280', success: '#1E9C8B', warning: '#D98A2B', danger: '#C7364A' },
  },
  {
    id: 'champagne_dark', name: 'شمبانيا فاخرة', mode: 'dark', radius: 18,
    colors: { primary: '#D4AF37', secondary: '#8B45C5', background: '#0F0F14', surface: '#1A1822', text: '#F8F8F8', muted: '#A79EB0', success: '#2FBF8F', warning: '#E0A03A', danger: '#E04F5F' },
  },
  {
    id: 'dark_modern', name: 'عصري بنفسجي', mode: 'dark', radius: 18,
    colors: { primary: '#B56BFF', secondary: '#6C4BD8', background: '#171321', surface: '#211B2E', text: '#F8F5FF', muted: '#A79DBB', success: '#3ED9BF', warning: '#E0A03A', danger: '#FF6B81' },
  },
  {
    id: 'emerald_luxe', name: 'زمردي فاخر', mode: 'dark', radius: 18,
    colors: { primary: '#20A879', secondary: '#D4AF37', background: '#0C1915', surface: '#132520', text: '#F2FFF9', muted: '#9FBBB0', success: '#20A879', warning: '#E0A03A', danger: '#E04F5F' },
  },
  {
    id: 'modern_navy', name: 'كحلي عصري', mode: 'dark', radius: 18,
    colors: { primary: '#7FB2E5', secondary: '#E0A96D', background: '#101826', surface: '#182233', text: '#F4F7FB', muted: '#9DAEC4', success: '#3ED9BF', warning: '#E0A96D', danger: '#F0667A' },
  },
  {
    id: 'luxury_burgundy', name: 'نبيتي فخم', mode: 'dark', radius: 20,
    colors: { primary: '#D9A05B', secondary: '#9B4A5C', background: '#1B1116', surface: '#261A20', text: '#FBEFF0', muted: '#C0A5AC', success: '#2FBF8F', warning: '#D9A05B', danger: '#E04F5F' },
  },
  {
    id: 'graphite_teal', name: 'جرافيت وتركواز', mode: 'dark', radius: 16,
    colors: { primary: '#3ED9BF', secondary: '#E9CB77', background: '#0D1116', surface: '#161C24', text: '#F0F6F8', muted: '#94A7AE', success: '#3ED9BF', warning: '#E9CB77', danger: '#FF6B7A' },
  },
  {
    id: 'plum_glow', name: 'برقوقي متوهّج', mode: 'dark', radius: 22,
    colors: { primary: '#FF8FB4', secondary: '#C6A15B', background: '#16101F', surface: '#20182B', text: '#F9F2FB', muted: '#B5A4C2', success: '#3ED9BF', warning: '#C6A15B', danger: '#FF6B81' },
  },
  {
    id: 'forest_night', name: 'ليلي غابي', mode: 'dark', radius: 18,
    colors: { primary: '#9ACB8A', secondary: '#E2B15A', background: '#101613', surface: '#18201B', text: '#F1F7F2', muted: '#A3B5A8', success: '#9ACB8A', warning: '#E2B15A', danger: '#E06A6A' },
  },
  {
    id: 'ivory_editorial', name: 'عاجي تحريري', mode: 'light', radius: 16,
    colors: { primary: '#B88A4A', secondary: '#765C43', background: '#F5F0E7', surface: '#FFFCF6', text: '#241F1A', muted: '#7E7264', success: '#2F8F6B', warning: '#C98A2E', danger: '#B44A44' },
  },
  {
    id: 'rose_elegance', name: 'وردي أنيق', mode: 'light', radius: 20,
    colors: { primary: '#C45C7C', secondary: '#B88A4A', background: '#FDF6F3', surface: '#FFFFFF', text: '#3B2A2A', muted: '#907B7B', success: '#2F9E80', warning: '#CE8A35', danger: '#C0455C' },
  },
  {
    id: 'calm_sage', name: 'مريمي هادئ', mode: 'light', radius: 18,
    colors: { primary: '#5F8A70', secondary: '#C7B7A3', background: '#F4F7F4', surface: '#FFFFFF', text: '#27332E', muted: '#7C8B83', success: '#3F9C74', warning: '#C79A4B', danger: '#B8564F' },
  },
  {
    id: 'soft_mint', name: 'نعناعي ناعم', mode: 'light', radius: 20,
    colors: { primary: '#1E9C8B', secondary: '#7FB2A6', background: '#F2FAF7', surface: '#FFFFFF', text: '#18322D', muted: '#789189', success: '#1E9C8B', warning: '#D9A03A', danger: '#C7524F' },
  },
  {
    id: 'sand_beige', name: 'رملي دافئ', mode: 'light', radius: 18,
    colors: { primary: '#A9762F', secondary: '#C21868', background: '#FBF6EF', surface: '#FFFEFA', text: '#33281C', muted: '#8B7C6B', success: '#4E8F63', warning: '#C48A2E', danger: '#B8493F' },
  },
  {
    id: 'sky_mist', name: 'سماوي ضبابي', mode: 'light', radius: 18,
    colors: { primary: '#2F6FED', secondary: '#6FA8F5', background: '#F3F7FE', surface: '#FFFFFF', text: '#1B2A44', muted: '#7A8CA6', success: '#1E9C8B', warning: '#D99A2B', danger: '#C7455B' },
  },
  {
    id: 'cocoa_cream', name: 'كاكاوي كريمي', mode: 'light', radius: 20,
    colors: { primary: '#8A5A3B', secondary: '#C9A66B', background: '#FCF8F4', surface: '#FFFDFB', text: '#2E2118', muted: '#8B7768', success: '#4E8F63', warning: '#C08A3A', danger: '#B44A44' },
  },
  {
    id: 'paper_white', name: 'أبيض ورقي', mode: 'light', radius: 14,
    colors: { primary: '#2B2B33', secondary: '#C21868', background: '#F7F7F9', surface: '#FFFFFF', text: '#1B1B21', muted: '#7A7A88', success: '#2F8F6B', warning: '#C98A2E', danger: '#C0455C' },
  },
];

export const paletteById = (id?: string | null) => palettes.find((p) => p.id === id) || palettes[0];

/** رموز CSS المشتقة من اللوحة — تستخدمها لوحة الويب ولوحة المعاينة. */
export function cssVars(colors: Partial<PaletteColors>, mode: PaletteMode = 'dark') {
  const base = paletteById(undefined).colors;
  const c = { ...base, ...colors };
  const mix = (hex: string, amount: number, withWhite = mode === 'dark') => {
    const n = parseInt(hex.replace('#', ''), 16);
    const r = (n >> 16) & 255, g = (n >> 8) & 255, b = n & 255;
    const t = withWhite ? 255 : 0;
    const m = (v: number) => Math.round(v + (t - v) * amount).toString(16).padStart(2, '0');
    return `#${m(r)}${m(g)}${m(b)}`;
  };
  return {
    '--ln-primary': c.primary,
    '--ln-secondary': c.secondary,
    '--ln-bg': c.background,
    '--ln-text': c.text,
    '--ln-surface': c.surface,
    '--ln-muted': c.muted,
    '--ln-success': c.success,
    '--ln-warning': c.warning,
    '--ln-danger': c.danger,
    '--ln-border': mode === 'dark' ? 'rgba(255,255,255,.14)' : mix(c.primary, 0.78, false),
    '--ln-soft': mode === 'dark' ? 'rgba(255,255,255,.06)' : mix(c.primary, 0.92, true),
    '--ln-elev': mode === 'dark' ? '0 30px 60px -40px #000' : '0 24px 40px -32px rgba(0,0,0,.35)',
  } as Record<string, string>;
}
