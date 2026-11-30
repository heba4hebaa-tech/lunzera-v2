import { z } from 'zod';

const hex = z.string().regex(/^#[0-9a-fA-F]{6}$/);
const template = z.enum(['gold_luxe','dark_modern','ivory_editorial','emerald_luxe','rose_elegance','calm_sage','modern_navy','luxury_burgundy','custom']);
const colors = z.object({ primary:hex, secondary:hex, background:hex, text:hex }).strict();
export const designConfigSchema = z.object({
  template,
  colors,
  customTemplates: z.array(z.object({ id:z.string().min(1).max(64), name:z.string().trim().min(1).max(60), template, colors }).strict()).max(20)
}).strict();
export type DesignConfig = z.infer<typeof designConfigSchema>;
