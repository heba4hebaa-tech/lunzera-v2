import { Router } from 'express';
import { z } from 'zod';
import { pool } from './db';
import { requireAuth, requireAdmin } from './auth';
import { renderInvoiceHtml, type InvoiceData, type InvoiceItem } from './invoice';

const router = Router();
const uuid = z.string().uuid();

async function buildInvoice(orderId: string): Promise<InvoiceData | null> {
  const order = await pool.query(
    `SELECT o.id,o.order_number,o.customer_id,o.status,o.payment_method,o.payment_status,o.coupon_code,
            o.subtotal_lyd,o.delivery_fee_lyd,o.discount_lyd,o.total_lyd,o.created_at,o.gift_message,o.gift_wrap,o.gift_wrap_fee_lyd,
            o.address_snapshot,o.offer_discount_lyd,u.full_name,u.phone
     FROM orders o LEFT JOIN users u ON u.id=o.customer_id WHERE o.id=$1 LIMIT 1`,
    [orderId],
  );
  if (!order.rowCount) return null;
  const o = order.rows[0];
  const items = await pool.query(
    `SELECT product_name_snapshot,quantity,unit_price_lyd,line_total_lyd FROM order_items WHERE order_id=$1 ORDER BY product_name_snapshot`,
    [orderId],
  );
  const timeline = await pool.query(
    `SELECT to_status AS status,created_at FROM order_status_events WHERE order_id=$1 ORDER BY created_at ASC`,
    [orderId],
  ).catch(() => ({ rows: [] as Array<{ status: string; created_at: string }> }));
  const invoiceItems: InvoiceItem[] = items.rows.map((r) => ({
    productName: r.product_name_snapshot,
    quantity: Number(r.quantity),
    unitPriceLyd: Number(r.unit_price_lyd),
    lineTotalLyd: Number(r.line_total_lyd ?? Number(r.quantity) * Number(r.unit_price_lyd)),
  }));
  return {
    orderNumber: o.order_number,
    createdAt: o.created_at,
    status: o.status,
    paymentMethod: o.payment_method,
    paymentStatus: o.payment_status ?? null,
    customerName: o.full_name ?? null,
    customerPhone: o.phone ?? null,
    address: (o.address_snapshot as Record<string, unknown> | null) ?? null,
    couponCode: o.coupon_code ?? null,
    giftMessage: o.gift_message ?? null,
    giftWrap: o.gift_wrap === true,
    subtotalLyd: Number(o.subtotal_lyd),
    deliveryFeeLyd: Number(o.delivery_fee_lyd),
    discountLyd: Number(o.discount_lyd) + Number(o.offer_discount_lyd ?? 0),
    giftWrapFeeLyd: Number(o.gift_wrap_fee_lyd ?? 0),
    totalLyd: Number(o.total_lyd),
    items: invoiceItems,
    timeline: (timeline.rows as Array<{ status: string; created_at: string }>).map((t) => ({ status: t.status, createdAt: t.created_at })),
  };
}

/** U5: printable invoice for the order owner. */
router.get('/orders/:id/invoice', requireAuth, async (req, res, next) => {
  const id = uuid.safeParse(req.params.id);
  if (!id.success) return res.status(400).json({ success: false, message: 'معرف الطلب غير صحيح.' });
  try {
    const order = await pool.query('SELECT customer_id FROM orders WHERE id=$1 LIMIT 1', [id.data]);
    if (!order.rowCount) return res.status(404).json({ success: false, message: 'الطلب غير موجود.' });
    if (order.rows[0].customer_id !== req.authUser!.id && req.authUser!.userType !== 'admin' && req.authUser!.userType !== 'staff') {
      return res.status(403).json({ success: false, message: 'لا صلاحية لعرض هذه الفاتورة.' });
    }
    const data = await buildInvoice(id.data);
    if (!data) return res.status(404).json({ success: false, message: 'الطلب غير موجود.' });
    res.setHeader('Content-Type', 'text/html; charset=utf-8');
    return res.send(renderInvoiceHtml(data));
  } catch (e) { return next(e); }
});

/** U5: printable invoice for admins. */
router.get('/admin/orders/:id/invoice', requireAuth, requireAdmin, async (req, res, next) => {
  const id = uuid.safeParse(req.params.id);
  if (!id.success) return res.status(400).json({ success: false, message: 'معرف الطلب غير صحيح.' });
  try {
    const data = await buildInvoice(id.data);
    if (!data) return res.status(404).json({ success: false, message: 'الطلب غير موجود.' });
    res.setHeader('Content-Type', 'text/html; charset=utf-8');
    return res.send(renderInvoiceHtml(data));
  } catch (e) { return next(e); }
});

export default router;
