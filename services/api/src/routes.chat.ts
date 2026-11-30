import { Router } from 'express';
import { z } from 'zod';
import { pool } from './db';
import { requireAuth } from './auth';
import { notifyUser } from './order-notifications';

const router = Router();
router.use(requireAuth);

async function access(orderId: string, userId: string) {
  const r = await pool.query(
    `SELECT o.id,o.customer_id,o.order_number,u.full_name AS customer_name,u.phone AS customer_phone,
            (SELECT ca.courier_id FROM courier_assignments ca WHERE ca.order_id=o.id
              ORDER BY ca.assigned_at DESC LIMIT 1) AS courier_id
     FROM orders o JOIN users u ON u.id=o.customer_id WHERE o.id=$1`,
    [orderId],
  );
  if (!r.rowCount) return null;
  const row = r.rows[0];
  const isCustomer = row.customer_id === userId;
  const isCourier = row.courier_id === userId;
  if (!isCustomer && !isCourier) return null;
  return { row, isCustomer, isCourier };
}

router.get('/orders/:id/chat', async (req, res, next) => {
  try {
    const id = z.string().uuid().safeParse(req.params.id);
    if (!id.success) return res.status(400).json({ success: false, message: 'معرف الطلب غير صحيح.' });
    const ctx = await access(id.data, req.authUser!.id);
    if (!ctx) return res.status(403).json({ success: false, message: 'غير مسموح لك بالوصول إلى هذه المحادثة.' });

    const [messages, courier] = await Promise.all([
      pool.query(
        `SELECT id,sender_id,receiver_id,text,created_at,read_at FROM order_chat_messages
         WHERE order_id=$1 ORDER BY created_at ASC LIMIT 200`,
        [id.data],
      ),
      ctx.row.courier_id
        ? pool.query('SELECT full_name,phone FROM users WHERE id=$1', [ctx.row.courier_id])
        : Promise.resolve({ rows: [] as any[] }),
    ]);

    await pool.query(
      'UPDATE order_chat_messages SET read_at=NOW() WHERE order_id=$1 AND receiver_id=$2 AND read_at IS NULL',
      [id.data, req.authUser!.id],
    );

    return res.json({
      success: true,
      orderNumber: String(ctx.row.order_number),
      customerName: ctx.row.customer_name,
      customerPhone: ctx.row.customer_phone,
      courierName: courier.rows[0]?.full_name ?? null,
      courierPhone: courier.rows[0]?.phone ?? null,
      messages: messages.rows.map((m: any) => ({
        id: m.id, senderId: m.sender_id, receiverId: m.receiver_id,
        text: m.text, createdAt: m.created_at, mine: m.sender_id === req.authUser!.id,
      })),
    });
  } catch (error) { return next(error); }
});

router.post('/orders/:id/chat', async (req, res, next) => {
  try {
    const id = z.string().uuid().safeParse(req.params.id);
    const body = z.object({ text: z.string().trim().min(1).max(1000) }).safeParse(req.body);
    if (!id.success || !body.success) return res.status(400).json({ success: false, message: 'بيانات الرسالة غير صحيحة.' });
    const ctx = await access(id.data, req.authUser!.id);
    if (!ctx) return res.status(403).json({ success: false, message: 'غير مسموح لك بالمراسلة في هذا الطلب.' });
    const receiverId = ctx.isCustomer ? ctx.row.courier_id : ctx.row.customer_id;
    if (!receiverId) return res.status(409).json({ success: false, message: 'لا يوجد مندوب مسند إلى هذا الطلب بعد.' });

    const r = await pool.query(
      `INSERT INTO order_chat_messages(order_id,sender_id,receiver_id,text) VALUES($1,$2,$3,$4)
       RETURNING id,text,created_at`,
      [id.data, req.authUser!.id, receiverId, body.data.text],
    );
    void notifyUser(receiverId, 'رسالة جديدة بخصوص طلبك', body.data.text.slice(0, 80));
    return res.status(201).json({ success: true, message: { id: r.rows[0].id, text: r.rows[0].text, createdAt: r.rows[0].created_at } });
  } catch (error) { return next(error); }
});

export default router;
