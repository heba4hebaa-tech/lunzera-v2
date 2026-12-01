import { Router } from 'express';
import { z } from 'zod';
import { pool } from './db';
import { requireAuth } from './auth';

const router = Router();

/** S2/A1: per-user notification preferences (categories from migration 047). */
export const NOTIFICATION_CATEGORIES = ['orders', 'delivery', 'payment', 'promotions'] as const;
export const NOTIFICATION_DEFAULTS: Record<string, boolean> = {
  orders: true, delivery: true, payment: true, promotions: true,
};

router.get('/notifications/prefs', requireAuth, async (req, res, next) => {
  try {
    const r = await pool.query('SELECT category,enabled FROM notification_prefs WHERE user_id=$1', [req.authUser!.id]);
    const prefs: Record<string, boolean> = { ...NOTIFICATION_DEFAULTS };
    for (const row of r.rows) prefs[row.category] = row.enabled !== false;
    return res.json({ success: true, prefs });
  } catch (error) { return next(error); }
});

router.put('/notifications/prefs', requireAuth, async (req, res, next) => {
  const body = z.object({
    category: z.enum(NOTIFICATION_CATEGORIES).optional(),
    enabled: z.boolean().optional(),
    prefs: z.record(z.boolean()).optional(),
  }).refine((v) => Boolean(v.category || v.prefs), { message: 'حدّد فئة أو قائمة تفضيلات.' }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ success: false, message: 'تفضيلات الإشعارات غير صحيحة.' });
  try {
    const updates: Array<[string, boolean]> = [];
    if (body.data.category && typeof body.data.enabled === 'boolean') updates.push([body.data.category, body.data.enabled]);
    for (const [key, value] of Object.entries(body.data.prefs || {})) {
      if ((NOTIFICATION_CATEGORIES as readonly string[]).includes(key) && typeof value === 'boolean') updates.push([key, value]);
    }
    if (!updates.length) return res.status(400).json({ success: false, message: 'لا توجد فئات صالحة للتحديث.' });
    for (const [category, enabled] of updates) {
      await pool.query(
        `INSERT INTO notification_prefs(user_id,category,enabled,updated_at) VALUES($1,$2,$3,NOW())
         ON CONFLICT(user_id,category) DO UPDATE SET enabled=EXCLUDED.enabled,updated_at=NOW()`,
        [req.authUser!.id, category, enabled],
      );
    }
    const prefs: Record<string, boolean> = { ...NOTIFICATION_DEFAULTS };
    for (const [category, enabled] of updates) prefs[category] = enabled;
    return res.json({ success: true, message: 'تم حفظ تفضيلات الإشعارات.', prefs });
  } catch (error) { return next(error); }
});

export default router;
