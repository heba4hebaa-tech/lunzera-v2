import { Router } from 'express';
import { z } from 'zod';
import type { PoolClient } from 'pg';
import { pool } from './db';
import { requireAuth, requireAdmin } from './auth';

const router = Router();
router.use(requireAuth, requireAdmin);
const uuid = z.string().uuid();

// W4: purchase orders -------------------------------------------------------

router.get('/admin/purchase-orders', async (_req, res, next) => {
  try {
    const r = await pool.query(
      `SELECT po.*,COUNT(poi.id)::int AS "itemCount"
       FROM purchase_orders po LEFT JOIN purchase_order_items poi ON poi.po_id=po.id
       GROUP BY po.id ORDER BY po.created_at DESC LIMIT 200`,
    );
    res.json({ success: true, purchaseOrders: r.rows });
  } catch (e) { next(e); }
});

router.post('/admin/purchase-orders', async (req, res, next) => {
  const p = z.object({
    supplierName: z.string().trim().min(2).max(160),
    notes: z.string().max(2000).optional().nullable(),
    poNumber: z.string().trim().max(40).optional(),
  }).safeParse(req.body);
  if (!p.success) return res.status(400).json({ success: false, message: 'بيانات الأمر غير صحيحة.' });
  try {
    const poNumber = p.data.poNumber?.trim() || `PO-${Date.now().toString(36).toUpperCase()}`;
    const r = await pool.query(
      `INSERT INTO purchase_orders(po_number,supplier_name,notes,created_by) VALUES($1,$2,$3,$4) RETURNING *`,
      [poNumber, p.data.supplierName, p.data.notes ?? null, req.authUser!.id],
    );
    res.status(201).json({ success: true, purchaseOrder: r.rows[0] });
  } catch (e: any) {
    if (e.code === '23505') return res.status(409).json({ success: false, message: 'رقم الأمر مستخدم.' });
    next(e);
  }
});

router.get('/admin/purchase-orders/:id', async (req, res, next) => {
  const id = uuid.safeParse(req.params.id);
  if (!id.success) return res.status(400).json({ success: false, message: 'معرف الأمر غير صحيح.' });
  try {
    const po = await pool.query('SELECT * FROM purchase_orders WHERE id=$1', [id.data]);
    if (!po.rowCount) return res.status(404).json({ success: false, message: 'الأمر غير موجود.' });
    const items = await pool.query(
      `SELECT poi.*,pv.sku,p.name_ar AS "productName" FROM purchase_order_items poi
       JOIN product_variants pv ON pv.id=poi.variant_id JOIN products p ON p.id=pv.product_id WHERE poi.po_id=$1 ORDER BY poi.created_at`,
      [id.data],
    );
    res.json({ success: true, purchaseOrder: po.rows[0], items: items.rows });
  } catch (e) { next(e); }
});

router.patch('/admin/purchase-orders/:id', async (req, res, next) => {
  const id = uuid.safeParse(req.params.id);
  const p = z.object({
    status: z.enum(['draft', 'sent', 'received', 'cancelled']).optional(),
    notes: z.string().max(2000).optional().nullable(),
    supplierName: z.string().trim().min(2).max(160).optional(),
  }).safeParse(req.body);
  if (!id.success || !p.success) return res.status(400).json({ success: false, message: 'بيانات التحديث غير صحيحة.' });
  try {
    const r = await pool.query(
      `UPDATE purchase_orders SET
         status=COALESCE($2,status), notes=COALESCE($3,notes), supplier_name=COALESCE($4,supplier_name), updated_at=NOW()
       WHERE id=$1 RETURNING *`,
      [id.data, p.data.status ?? null, p.data.notes === undefined ? null : p.data.notes, p.data.supplierName ?? null],
    );
    if (!r.rowCount) return res.status(404).json({ success: false, message: 'الأمر غير موجود.' });
    res.json({ success: true, purchaseOrder: r.rows[0] });
  } catch (e) { next(e); }
});

router.post('/admin/purchase-orders/:id/items', async (req, res, next) => {
  const id = uuid.safeParse(req.params.id);
  const p = z.object({ variantId: uuid, quantity: z.number().positive(), unitCostLyd: z.number().min(0) }).safeParse(req.body);
  if (!id.success || !p.success) return res.status(400).json({ success: false, message: 'بيانات البند غير صحيحة.' });
  try {
    const v = await pool.query('SELECT id FROM product_variants WHERE id=$1 LIMIT 1', [p.data.variantId]);
    if (!v.rowCount) return res.status(404).json({ success: false, message: 'المتغير غير موجود.' });
    const r = await pool.query(
      `INSERT INTO purchase_order_items(po_id,variant_id,quantity,unit_cost_lyd) VALUES($1,$2,$3,$4) RETURNING *`,
      [id.data, p.data.variantId, p.data.quantity, p.data.unitCostLyd],
    );
    res.status(201).json({ success: true, item: r.rows[0] });
  } catch (e) { next(e); }
});

router.delete('/admin/purchase-orders/:id/items/:itemId', async (req, res, next) => {
  const id = uuid.safeParse(req.params.id), item = uuid.safeParse(req.params.itemId);
  if (!id.success || !item.success) return res.status(400).json({ success: false, message: 'معرف غير صحيح.' });
  try { await pool.query('DELETE FROM purchase_order_items WHERE id=$1 AND po_id=$2', [item.data, id.data]); res.json({ success: true }); }
  catch (e) { next(e); }
});

/** Mark received + add inventory for each item (audit + movement recorded like /admin/inventory adjust). */
router.post('/admin/purchase-orders/:id/receive', async (req, res, next) => {
  const id = uuid.safeParse(req.params.id);
  if (!id.success) return res.status(400).json({ success: false, message: 'معرف الأمر غير صحيح.' });
  let client: PoolClient | undefined;
  try {
    client = await pool.connect();
    await client.query('BEGIN');
    const po = await client.query("SELECT id,status FROM purchase_orders WHERE id=$1 FOR UPDATE", [id.data]);
    if (!po.rowCount) { await client.query('ROLLBACK'); return res.status(404).json({ success: false, message: 'الأمر غير موجود.' }); }
    if (po.rows[0].status === 'received') { await client.query('ROLLBACK'); return res.status(409).json({ success: false, message: 'تم استلام هذا الأمر مسبقاً.' }); }
    const items = await client.query('SELECT variant_id,quantity FROM purchase_order_items WHERE po_id=$1', [id.data]);
    for (const item of items.rows) {
      const stock = await client.query('SELECT product_id,stock_quantity FROM product_variants WHERE id=$1 FOR UPDATE', [item.variant_id]);
      if (!stock.rowCount) continue;
      const before = Number(stock.rows[0].stock_quantity);
      const after = before + Number(item.quantity);
      await client.query('UPDATE product_variants SET stock_quantity=$2 WHERE id=$1', [item.variant_id, after]);
      await client.query(
        `INSERT INTO inventory_movements(product_id,variant_id,movement_type,quantity_delta,before_qty,after_qty,reason,actor_user_id)
         VALUES($1,$2,'restock',$3,$4,$5,$6,$7)`,
        [stock.rows[0].product_id, item.variant_id, Number(item.quantity), before, after, `purchase_order:${id.data}`, req.authUser!.id],
      ).catch(() => undefined);
    }
    await client.query("UPDATE purchase_orders SET status='received',updated_at=NOW() WHERE id=$1", [id.data]);
    await client.query('COMMIT');
    res.json({ success: true, received: items.rowCount });
  } catch (e) { if (client) { try { await client.query('ROLLBACK'); } catch { /* ignore */ } } next(e); }
  finally { client?.release(); }
});

export default router;
