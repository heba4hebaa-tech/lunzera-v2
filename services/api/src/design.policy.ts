import { z } from 'zod';

const hex = z.string().regex(/^#[0-9a-fA-F]{6}$/);

/**
 * القوالب المتاحة في إعدادات المظهر.
 * المعرّفات مطابقة لكتالوج التطبيقات:
 * packages/lunzera_common/lib/lunzera_palettes.dart
 * ولوحة الويب: apps/admin_web/src/lib/palettes.ts
 */
export const designTemplateIds = [
  'rose_gold_luxe',
  'rose_daylight',
  'champagne_dark',
  'dark_modern',
  'emerald_luxe',
  'modern_navy',
  'luxury_burgundy',
  'graphite_teal',
  'plum_glow',
  'forest_night',
  'ivory_editorial',
  'rose_elegance',
  'calm_sage',
  'soft_mint',
  'sand_beige',
  'sky_mist',
  'cocoa_cream',
  'paper_white',
  'gold_luxe',
  'custom',
] as const;

const template = z.enum(designTemplateIds);

// الألوان الأساسية الأربعة إلزامية، وبقية الرموز اختيارية لتوافق الإصدارات السابقة.
const colors = z
  .object({
    primary: hex,
    secondary: hex,
    background: hex,
    text: hex,
    surface: hex.optional(),
    muted: hex.optional(),
    success: hex.optional(),
    warning: hex.optional(),
    danger: hex.optional(),
  })
  .strict();

const base = {
  template,
  mode: z.enum(['light', 'dark']).optional(),
  radius: z.number().min(0).max(32).optional(),
  colors,
};

export const designConfigSchema = z
  .object({
    ...base,
    customTemplates: z
      .array(z.object({ id: z.string().min(1).max(64), name: z.string().trim().min(1).max(60), ...base }).strict())
      .max(20),
  })
  .strict();

export type DesignConfig = z.infer<typeof designConfigSchema>;
