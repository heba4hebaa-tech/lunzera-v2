import { Router } from 'express';
import { z } from 'zod';
import { pool } from './db';
import { requireAuth, requireAdmin } from './auth';

const router = Router();

// public list of active stores
router.get('/stores', async (_req, res, next) => {
  try {
    const r = await pool.query('SELECT id,name,slug FROM stores WHERE is_active=TRUE ORDER BY created_at');
    return res.json({ success: true, stores: r.rows });
  } catch (error) { return next(error); }
});

router.get('/admin/stores', requireAuth, requireAdmin, async (_req, res, next) => {
  try {
    const r = await pool.query('SELECT * FROM stores ORDER BY created_at');
    return res.json({ success: true, stores: r.rows });
  } catch (error) { return next(error); }
});

const storeSchema = z.object({
  name: z.string().trim().min(2).max(160),
  slug: z.string().trim().min(2).max(80).regex(/^[a-z0-9-]+$/).optional(),
  isActive: z.boolean().optional(),
});

router.post('/admin/stores', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    const p = storeSchema.safeParse(req.body);
    if (!p.success) return res.status(400).json({ success: false, message: 'بيانات المتجر غير صحيحة.' });
    const slug = p.data.slug || p.data.name.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '') || 'store';
    const r = await pool.query('INSERT INTO stores(name,slug,is_active) VALUES($1,$2,$3) RETURNING *', [p.data.name, slug, p.data.isActive ?? true]);
    return res.status(201).json({ success: true, store: r.rows[0] });
  } catch (error: any) {
    if (error?.code === '23505') return res.status(409).json({ success: false, message: 'slug مستخدم.' });
    return next(error);
  }
});

router.put('/admin/stores/:id', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    const p = storeSchema.partial().safeParse(req.body);
    if (!p.success) return res.status(400).json({ success: false, message: 'بيانات المتجر غير صحيحة.' });
    const r = await pool.query(
      `UPDATE stores SET name=COALESCE($2,name), slug=COALESCE($3,slug), is_active=COALESCE($4,is_active) WHERE id=$1 RETURNING *`,
      [req.params.id, p.data.name ?? null, p.data.slug ?? null, p.data.isActive ?? null],
    );
    if (!r.rowCount) return res.status(404).json({ success: false, message: 'المتجر غير موجود.' });
    return res.json({ success: true, store: r.rows[0] });
  } catch (error) { return next(error); }
});

router.delete('/admin/stores/:id', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    await pool.query('UPDATE products SET store_id=NULL WHERE store_id=$1', [req.params.id]);
    await pool.query('UPDATE orders SET store_id=NULL WHERE store_id=$1', [req.params.id]);
    await pool.query('UPDATE users SET store_id=NULL WHERE store_id=$1', [req.params.id]);
    await pool.query('DELETE FROM stores WHERE id=$1', [req.params.id]);
    return res.json({ success: true });
  } catch (error) { return next(error); }
});

// assign a product to a store
router.put('/admin/stores/:id/products/:productId', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    const r = await pool.query('UPDATE products SET store_id=$1 WHERE id=$2 RETURNING id', [req.params.id, req.params.productId]);
    if (!r.rowCount) return res.status(404).json({ success: false, message: 'المنتج غير موجود.' });
    return res.json({ success: true });
  } catch (error) { return next(error); }
});

// per-store inventory
router.get('/admin/stores/:id/inventory', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    const r = await pool.query(
      `SELECT p.id AS "productId", p.name_ar AS "nameAr", p.sku,
              COALESCE(si.quantity,0)::int AS "storeQuantity"
       FROM products p LEFT JOIN store_inventory si ON si.product_id=p.id AND si.store_id=$1
       ORDER BY p.name_ar`,
      [req.params.id],
    );
    return res.json({ success: true, items: r.rows });
  } catch (error) { return next(error); }
});

router.put('/admin/stores/:id/inventory/:productId', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    const p = z.object({ quantity: z.number().int().min(0).max(10_000_000) }).safeParse(req.body);
    if (!p.success) return res.status(400).json({ success: false, message: 'الكمية غير صحيحة.' });
    await pool.query(
      `INSERT INTO store_inventory(store_id,product_id,quantity,updated_at) VALUES($1,$2,$3,NOW())
       ON CONFLICT(store_id,product_id) DO UPDATE SET quantity=EXCLUDED.quantity, updated_at=NOW()`,
      [req.params.id, req.params.productId, p.data.quantity],
    );
    return res.json({ success: true });
  } catch (error) { return next(error); }
});

// orders for a store
router.get('/admin/stores/:id/orders', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    const r = await pool.query('SELECT * FROM orders WHERE store_id=$1 ORDER BY created_at DESC LIMIT 100', [req.params.id]);
    return res.json({ success: true, orders: r.rows });
  } catch (error) { return next(error); }
});

// assign a staff member to a store (NULL store_id = all stores)
router.put('/admin/stores/:id/staff/:userId', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    const r = await pool.query(`UPDATE users SET store_id=$1 WHERE id=$2 AND user_type IN ('admin','staff','courier') RETURNING id`, [req.params.id, req.params.userId]);
    if (!r.rowCount) return res.status(404).json({ success: false, message: 'الموظف غير موجود.' });
    return res.json({ success: true });
  } catch (error) { return next(error); }
});

router.delete('/admin/stores/:id/staff/:userId', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    await pool.query('UPDATE users SET store_id=NULL WHERE id=$1', [req.params.userId]);
    return res.json({ success: true });
  } catch (error) { return next(error); }
});

export default router;
