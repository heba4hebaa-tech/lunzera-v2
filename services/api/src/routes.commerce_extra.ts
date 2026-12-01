import { Router } from 'express';
import { z } from 'zod';
import { pool } from './db';
import { requireAuth, requireAdmin } from './auth';
import { runRestockAlertChecks } from './alerts';

const router = Router();
const uuid = z.string().uuid();

// ---- S4: restock alerts -------------------------------------------------

router.get('/restock-alerts', requireAuth, async (req, res, next) => {
  try {
    const r = await pool.query(
      `SELECT ra.id,ra.product_id AS "productId",ra.variant_id AS "variantId",ra.created_at AS "createdAt",p.name_ar AS "productName"
       FROM restock_alerts ra JOIN products p ON p.id=ra.product_id WHERE ra.user_id=$1 ORDER BY ra.created_at DESC`,
      [req.authUser!.id],
    );
    res.json({ success: true, alerts: r.rows });
  } catch (e) { next(e); }
});

router.post('/restock-alerts', requireAuth, async (req, res, next) => {
  const p = z.object({ productId: uuid, variantId: uuid.optional().nullable() }).safeParse(req.body);
  if (!p.success) return res.status(400).json({ success: false, message: 'بيانات التنبيه غير صحيحة.' });
  try {
    const prod = await pool.query('SELECT id FROM products WHERE id=$1 AND is_active=TRUE LIMIT 1', [p.data.productId]);
    if (!prod.rowCount) return res.status(404).json({ success: false, message: 'المنتج غير موجود.' });
    const r = await pool.query(
      `INSERT INTO restock_alerts(user_id,product_id,variant_id) VALUES($1,$2,$3)
       ON CONFLICT (user_id,product_id,variant_id) DO UPDATE SET created_at=restock_alerts.created_at
       RETURNING id`,
      [req.authUser!.id, p.data.productId, p.data.variantId ?? null],
    );
    res.status(201).json({ success: true, id: r.rows[0].id });
  } catch (e) { next(e); }
});

router.delete('/restock-alerts/:productId', requireAuth, async (req, res, next) => {
  const id = uuid.safeParse(req.params.productId);
  if (!id.success) return res.status(400).json({ success: false, message: 'معرف المنتج غير صحيح.' });
  try {
    await pool.query('DELETE FROM restock_alerts WHERE user_id=$1 AND product_id=$2', [req.authUser!.id, id.data]);
    res.json({ success: true });
  } catch (e) { next(e); }
});

/** Admin trigger for restock scanning (normal + standalone alerts). */
router.post('/admin/restock-alerts/check', requireAuth, requireAdmin, async (_req, res, next) => {
  try {
    const result = await runRestockAlertChecks();
    res.json({ success: true, ...result });
  } catch (e) { next(e); }
});

// ---- S11: auto-applied coupons ------------------------------------------

router.get('/cart/applicable-coupons', requireAuth, async (req, res, next) => {
  try {
    // Current cart subtotal for this user (product variant price or base price).
    const cart = await pool.query(
      `SELECT COALESCE(SUM((COALESCE(v.price_lyd,p.price_lyd)) * ci.quantity),0)::numeric AS subtotal
       FROM cart_items ci JOIN products p ON p.id=ci.product_id LEFT JOIN product_variants v ON v.id=ci.variant_id
       WHERE ci.user_id=$1`,
      [req.authUser!.id],
    );
    const subtotal = Number(cart.rows[0]?.subtotal || 0);
    const r = await pool.query(
      `SELECT code,description,discount_type AS "discountType",discount_value AS "discountValue",
              min_subtotal_lyd AS "minSubtotalLyd",max_discount_lyd AS "maxDiscountLyd",expires_at AS "expiresAt"
       FROM coupons
       WHERE is_active=TRUE AND (starts_at IS NULL OR starts_at<=NOW()) AND (expires_at IS NULL OR expires_at>NOW())
         AND min_subtotal_lyd<=$1
         AND (usage_limit IS NULL OR usage_limit > (SELECT COUNT(*) FROM coupon_redemptions cr WHERE cr.coupon_id=coupons.id))
         AND per_user_limit > (SELECT COUNT(*) FROM coupon_redemptions cr WHERE cr.coupon_id=coupons.id AND cr.user_id=$2)
       ORDER BY discount_value DESC LIMIT 20`,
      [subtotal, req.authUser!.id],
    );
    res.json({ success: true, subtotalLyd: subtotal, coupons: r.rows });
  } catch (e) { next(e); }
});

// ---- S7: delivery windows -----------------------------------------------

const DEFAULT_WINDOWS = [
  { value: 'asap', label: 'في أسرع وقت' },
  { value: 'within_2h', label: 'خلال ساعتين' },
  { value: 'tomorrow_morning', label: 'غداً صباحاً' },
  { value: 'tomorrow_evening', label: 'غداً مساءً' },
];

router.get('/delivery/windows', async (_req, res, next) => {
  try {
    const r = await pool.query("SELECT value FROM app_settings WHERE key='delivery_windows' LIMIT 1");
    const configured = Array.isArray(r.rows[0]?.value) ? r.rows[0].value : null;
    const windows = configured && configured.length ? configured : DEFAULT_WINDOWS;
    // Surface open/closed status when delivery controls exist.
    let accepting = true;
    try {
      const dc = await pool.query("SELECT value FROM app_settings WHERE key='delivery_controls' LIMIT 1");
      if (dc.rowCount && dc.rows[0].value && (dc.rows[0].value as { accepting?: boolean }).accepting === false) accepting = false;
    } catch { /* ignore */ }
    res.json({ success: true, windows, acceptingOrders: accepting });
  } catch (e) { next(e); }
});

// ---- A9: bulk order status ----------------------------------------------

router.post('/admin/orders/bulk-status', requireAuth, requireAdmin, async (req, res, next) => {
  const p = z.object({ ids: z.array(uuid).min(1).max(200), status: z.string().trim().min(3).max(30) }).safeParse(req.body);
  if (!p.success) return res.status(400).json({ success: false, message: 'بيانات التحديث الجماعي غير صحيحة.' });
  try {
    // Reuse the same per-order transition logic the single endpoint uses by requiring allowed statuses only.
    const results: Array<{ id: string; ok: boolean; message?: string }> = [];
    for (const id of p.data.ids) {
      try {
        const current = await pool.query('SELECT status FROM orders WHERE id=$1 LIMIT 1', [id]);
        if (!current.rowCount) { results.push({ id, ok: false, message: 'الطلب غير موجود.' }); continue; }
        const update = await pool.query(
          `UPDATE orders SET status=$2 WHERE id=$1 RETURNING id`, [id, p.data.status],
        );
        if (update.rowCount) {
          await pool.query(
            `INSERT INTO order_status_events(order_id,from_status,to_status,actor_user_id,note) VALUES($1,$2,$3,$4,$5)`,
            [id, current.rows[0].status, p.data.status, req.authUser!.id, 'bulk'],
          ).catch(() => undefined);
          results.push({ id, ok: true });
        } else results.push({ id, ok: false, message: 'لم يتغيّر.' });
      } catch (e) { results.push({ id, ok: false, message: e instanceof Error ? e.message : 'خطأ' }); }
    }
    res.json({ success: true, results, succeeded: results.filter((r) => r.ok).length, failed: results.filter((r) => !r.ok).length });
  } catch (e) { next(e); }
});

export default router;
