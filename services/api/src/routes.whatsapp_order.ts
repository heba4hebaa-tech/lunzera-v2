import { Router } from 'express';
import { z } from 'zod';
import type { PoolClient } from 'pg';
import { pool } from './db';
import { requireAuth, requireAdmin } from './auth';

const router = Router();
const uuid = z.string().uuid();

// B2: create an order from a WhatsApp conversation (cash on delivery). -------

const itemSchema = z.object({ productId: uuid, variantId: uuid.optional().nullable(), quantity: z.number().positive().max(99) });
const bodySchema = z.object({
  customerId: uuid.optional(),
  addressId: uuid.optional().nullable(),
  items: z.array(itemSchema).min(1).max(50),
  notes: z.string().trim().max(1000).optional().nullable(),
});

router.post('/admin/whatsapp/conversations/:id/create-order', requireAuth, requireAdmin, async (req, res, next) => {
  const id = uuid.safeParse(req.params.id);
  const body = bodySchema.safeParse(req.body);
  if (!id.success || !body.success) return res.status(400).json({ success: false, message: 'بيانات الطلب غير صحيحة.' });
  let client: PoolClient | undefined;
  try {
    const conversation = await pool.query("SELECT id,participant_psid FROM social_conversations WHERE id=$1 AND provider='whatsapp' LIMIT 1", [id.data]);
    if (!conversation.rowCount) return res.status(404).json({ success: false, message: 'المحادثة غير موجودة.' });

    // Resolve customer: explicit, or match conversation phone to a registered customer.
    let customerId = body.data.customerId ?? null;
    if (!customerId) {
      const phone = String(conversation.rows[0].participant_psid || '').trim();
      const found = await pool.query("SELECT id FROM users WHERE phone=$1 AND user_type='customer' AND is_active=TRUE LIMIT 1", [phone]);
      customerId = found.rows[0]?.id ?? null;
    }
    if (!customerId) return res.status(400).json({ success: false, message: 'لم يتم العثور على عميل مسجّل. حدد customerId.' });

    client = await pool.connect();
    await client.query('BEGIN');

    // Resolve address (optional; orders.address_id is nullable).
    let addressId: string | null = body.data.addressId ?? null;
    let snapshot: Record<string, unknown> = {};
    if (addressId) {
      const addr = await client.query('SELECT id,label,address_text,latitude,longitude,building_details FROM addresses WHERE id=$1 AND user_id=$2', [addressId, customerId]);
      if (addr.rowCount) {
        const a = addr.rows[0];
        snapshot = { label: a.label, addressText: a.address_text, latitude: a.latitude == null ? null : Number(a.latitude), longitude: a.longitude == null ? null : Number(a.longitude), buildingDetails: a.building_details };
      }
    } else {
      const def = await client.query('SELECT id,label,address_text,latitude,longitude,building_details FROM addresses WHERE user_id=$1 ORDER BY is_default DESC NULLS LAST, created_at DESC LIMIT 1', [customerId]);
      if (def.rowCount) {
        const a = def.rows[0]; addressId = a.id;
        snapshot = { label: a.label, addressText: a.address_text, latitude: a.latitude == null ? null : Number(a.latitude), longitude: a.longitude == null ? null : Number(a.longitude), buildingDetails: a.building_details };
      }
    }

    // Compute totals + validate stock.
    let subtotal = 0;
    const lines: Array<{ productId: string; variantId: string | null; name: string; quantity: number; unit: number }> = [];
    for (const item of body.data.items) {
      const p = await client.query(
        `SELECT p.id,p.name_ar,p.price_lyd,p.is_active,pv.id AS variant_id,pv.is_active AS variant_active,pv.stock_quantity,pv.price_lyd AS variant_price_lyd
         FROM products p LEFT JOIN product_variants pv ON pv.id=$2 AND pv.product_id=p.id WHERE p.id=$1 LIMIT 1`,
        [item.productId, item.variantId ?? null],
      );
      if (!p.rowCount || !p.rows[0].is_active) { await client.query('ROLLBACK'); return res.status(400).json({ success: false, message: 'منتج غير موجود أو غير نشط.' }); }
      const row = p.rows[0];
      if (item.variantId && (!row.variant_active || Number(row.stock_quantity) < Number(item.quantity))) { await client.query('ROLLBACK'); return res.status(409).json({ success: false, message: `المخزون غير كافٍ لـ ${row.name_ar}.` }); }
      const unit = item.variantId && row.variant_price_lyd != null ? Number(row.variant_price_lyd) : Number(row.price_lyd);
      subtotal += unit * Number(item.quantity);
      lines.push({ productId: item.productId, variantId: item.variantId ?? null, name: row.name_ar, quantity: Number(item.quantity), unit });
    }
    subtotal = Number(subtotal.toFixed(3));
    const total = subtotal;

    const order = await client.query(
      `INSERT INTO orders(customer_id,address_id,address_snapshot,status,subtotal_lyd,delivery_fee_lyd,discount_lyd,total_lyd,payment_method,payment_status,notes)
       VALUES($1,$2,$3,'pending',$4,0,0,$4,'cash_on_delivery','unpaid',$5) RETURNING id,order_number`,
      [customerId, addressId, JSON.stringify(snapshot), total, body.data.notes ?? 'طلب عبر واتساب'],
    );
    const orderId = order.rows[0].id;
    for (const line of lines) {
      await client.query(
        `INSERT INTO order_items(order_id,product_id,variant_id,product_name_snapshot,quantity,unit_price_lyd,line_total_lyd) VALUES($1,$2,$3,$4,$5,$6,$7)`,
        [orderId, line.productId, line.variantId, line.name, line.quantity, line.unit, Number((line.unit * line.quantity).toFixed(3))],
      );
      if (line.variantId) {
        const upd = await client.query('UPDATE product_variants SET stock_quantity=stock_quantity-$2 WHERE id=$1 AND stock_quantity>=$2 RETURNING id', [line.variantId, line.quantity]);
        if (!upd.rowCount) throw new Error('STOCK_CONFLICT');
      }
    }
    await client.query(`INSERT INTO order_status_events(order_id,from_status,to_status,actor_user_id,note) VALUES($1,NULL,'pending',$2,'طلب عبر واتساب')`, [orderId, req.authUser!.id]);
    await client.query('COMMIT');

    // Reply in conversation with order confirmation (best effort — requires WhatsApp config).
    const orderNumber = order.rows[0].order_number;
    const text = `✅ تم استلام طلبك #${orderNumber} بقيمة ${total.toFixed(3)} د.ل. سنتواصل معك للتأكيد.`;
    await client.query(`INSERT INTO social_messages(conversation_id,direction,message_text,delivery_status,sent_by) VALUES($1,'outbound',$2,'pending',$3)`, [id.data, text, req.authUser!.id]).catch(() => undefined);

    res.status(201).json({ success: true, orderId, orderNumber, totalLyd: total });
  } catch (e: any) {
    if (client) { try { await client.query('ROLLBACK'); } catch { /* ignore */ } }
    if (e?.message === 'STOCK_CONFLICT') return res.status(409).json({ success: false, message: 'المخزون غير كافٍ.' });
    next(e);
  } finally { client?.release(); }
});

export default router;
