import { Router } from 'express';
import { z } from 'zod';
import { randomInt } from 'node:crypto';
import { pool } from './db';
import { requireAuth, requireAdmin } from './auth';
import { notifyUser, notifyRoles } from './order-notifications';

const router = Router();

function csv(rows: Array<Record<string, unknown>>): string {
  if (!rows.length) return '';
  const keys = Object.keys(rows[0]);
  const esc = (v: unknown) => `"${String(v ?? '').replace(/"/g, '""')}"`;
  return [keys.join(','), ...rows.map((r) => keys.map((k) => esc(r[k])).join(','))].join('\n');
}

router.get('/admin/audit-logs', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    const limit = Math.min(Math.max(Number(req.query.limit) || 100, 1), 500);
    const r = await pool.query(
      `SELECT a.id,a.action,a.entity_type,a.entity_id,a.details,a.created_at,u.full_name AS actor
       FROM audit_logs a LEFT JOIN users u ON u.id=a.actor_user_id
       ORDER BY a.created_at DESC LIMIT $1`, [limit],
    );
    return res.json({ success: true, logs: r.rows });
  } catch (e) { return next(e); }
});

router.get('/admin/export/:kind', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    const kind = String(req.params.kind);
    let rows: Array<Record<string, unknown>> = [];
    if (kind === 'orders') rows = (await pool.query('SELECT id,order_number,status,total_lyd,payment_status,created_at FROM orders ORDER BY created_at DESC LIMIT 5000')).rows;
    else if (kind === 'customers') rows = (await pool.query("SELECT id,full_name,phone,email,user_type,is_active,created_at FROM users WHERE user_type='customer' ORDER BY created_at DESC LIMIT 5000")).rows;
    else if (kind === 'inventory') rows = (await pool.query(`SELECT p.name_ar,p.sku,v.color,v.size,b.quantity FROM inventory_balances b JOIN product_variants v ON v.id=b.variant_id JOIN products p ON p.id=v.product_id ORDER BY p.name_ar LIMIT 5000`)).rows;
    else return res.status(404).json({ success: false, message: 'نوع التصدير غير معروف.' });
    res.setHeader('Content-Type', 'text/csv; charset=utf-8');
    res.setHeader('Content-Disposition', `attachment; filename="${kind}.csv"`);
    return res.send('\uFEFF' + csv(rows));
  } catch (e) { return next(e); }
});

router.get('/products/:id/reviews', async (req, res, next) => {
  try {
    const r = await pool.query(
      `SELECT r.id,r.rating,r.body_ar,r.created_at,r.image_urls AS "imageUrls",r.reply_text AS "replyText",r.replied_at AS "repliedAt",u.full_name FROM product_reviews r
       JOIN users u ON u.id=r.user_id WHERE r.product_id=$1 AND r.is_approved=TRUE ORDER BY r.created_at DESC LIMIT 50`,
      [req.params.id],
    );
    return res.json({ success: true, reviews: r.rows });
  } catch (e) { return next(e); }
});

const reviewImage = z.string().trim().max(2048).refine(
  (v) => v.startsWith('/api/media/') || /^https?:\/\//.test(v),
  { message: 'رابط الصورة غير مقبول.' },
);

router.post('/products/:id/reviews', requireAuth, async (req, res, next) => {
  try {
    const b = z.object({
      rating: z.number().int().min(1).max(5),
      bodyAr: z.string().trim().min(3).max(2000),
      imageUrls: z.array(reviewImage).max(5).optional(),
      photoUrls: z.array(reviewImage).max(5).optional(),
    }).safeParse(req.body);
    if (!b.success) return res.status(400).json({ success: false, message: 'بيانات المراجعة غير صحيحة.' });
    await pool.query(
      `INSERT INTO product_reviews(product_id,user_id,rating,body_ar,is_approved,image_urls) VALUES($1,$2,$3,$4,FALSE,$5)
       ON CONFLICT(product_id,user_id) DO UPDATE SET rating=EXCLUDED.rating,body_ar=EXCLUDED.body_ar,image_urls=EXCLUDED.image_urls,is_approved=FALSE,created_at=NOW()`,
      [req.params.id, req.authUser!.id, b.data.rating, b.data.bodyAr, JSON.stringify((b.data.imageUrls || b.data.photoUrls || []).slice(0, 5))],
    );
    return res.json({ success: true, message: 'تم إرسال المراجعة للمراجعة.' });
  } catch (e) { return next(e); }
});

router.get('/admin/reviews', requireAuth, requireAdmin, async (_req, res, next) => {
  try {
    const r = await pool.query(`SELECT r.*,p.name_ar AS product,u.full_name AS user FROM product_reviews r JOIN products p ON p.id=r.product_id JOIN users u ON u.id=r.user_id ORDER BY r.created_at DESC LIMIT 200`);
    return res.json({ success: true, reviews: r.rows });
  } catch (e) { return next(e); }
});

router.put('/admin/reviews/:id', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    const b = z.object({ approved: z.boolean().optional(), replyText: z.string().trim().max(2000).optional().nullable() }).safeParse(req.body);
    if (!b.success) return res.status(400).json({ success: false, message: 'بيانات غير صحيحة.' });
    if (b.data.approved !== undefined) await pool.query('UPDATE product_reviews SET is_approved=$2 WHERE id=$1', [req.params.id, b.data.approved]);
    if (b.data.replyText !== undefined) await pool.query('UPDATE product_reviews SET reply_text=$2,replied_at=NOW() WHERE id=$1', [req.params.id, b.data.replyText]).catch(() => undefined);
    return res.json({ success: true });
  } catch (e) { return next(e); }
});

router.delete('/admin/reviews/:id', requireAuth, requireAdmin, async (req, res, next) => {
  try { await pool.query('DELETE FROM product_reviews WHERE id=$1', [req.params.id]); return res.json({ success: true }); }
  catch (e) { return next(e); }
});

router.get('/admin/roles', requireAuth, requireAdmin, async (_req, res, next) => {
  try {
    const [roles, perms, assigned] = await Promise.all([
      pool.query('SELECT id,name FROM roles ORDER BY name'),
      pool.query('SELECT id,permission_key,description_ar FROM permissions ORDER BY permission_key'),
      pool.query('SELECT role_id,permission_id FROM role_permissions'),
    ]);
    return res.json({ success: true, roles: roles.rows, permissions: perms.rows, assigned: assigned.rows });
  } catch (e) { return next(e); }
});

router.put('/admin/roles/:id/permissions', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    const b = z.object({ permissionIds: z.array(z.string().uuid()) }).safeParse(req.body);
    if (!b.success) return res.status(400).json({ success: false, message: 'بيانات غير صحيحة.' });
    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      await client.query('DELETE FROM role_permissions WHERE role_id=$1', [req.params.id]);
      for (const pid of b.data.permissionIds) await client.query('INSERT INTO role_permissions(role_id,permission_id) VALUES($1,$2) ON CONFLICT DO NOTHING', [req.params.id, pid]);
      await client.query('COMMIT');
    } catch (e) { await client.query('ROLLBACK'); throw e; }
    finally { client.release(); }
    return res.json({ success: true });
  } catch (e) { return next(e); }
});

// Delivery proof: a one-time OTP shown to the customer and entered by the courier.
router.post('/admin/orders/:id/delivery-otp', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    const otp = String(randomInt(100000, 999999));
    await pool.query('UPDATE orders SET delivery_otp=$2 WHERE id=$1', [req.params.id, otp]);
    return res.json({ success: true, otp });
  } catch (e) { return next(e); }
});

router.get('/orders/:id/delivery-otp', requireAuth, async (req, res, next) => {
  try {
    const role = req.authUser!.userType;
    const r = await pool.query(
      `SELECT delivery_otp FROM orders WHERE id=$1 AND ($2 IN ('admin','staff','courier') OR customer_id=$3)`,
      [req.params.id, role, req.authUser!.id],
    );
    const otp = r.rows[0]?.delivery_otp ?? null;
    return res.json({ success: true, otp });
  } catch (e) { return next(e); }
});

router.post('/delivery/jobs/:id/complete', requireAuth, async (req, res, next) => {
  try {
    const b = z.object({ otp: z.string().length(6), proofImageUrl: z.string().max(2048).optional().nullable(), note: z.string().max(500).optional() }).safeParse(req.body);
    if (!b.success) return res.status(400).json({ success: false, message: 'أدخل رمز التسليم الصحيح.' });
    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      const a = await client.query('SELECT order_id FROM courier_assignments WHERE id=$1 AND courier_id=$2 FOR UPDATE', [req.params.id, req.authUser!.id]);
      if (!a.rowCount) { await client.query('ROLLBACK'); return res.status(403).json({ success: false, message: 'المهمة غير مخصصة لك.' }); }
      const o = await client.query('SELECT delivery_otp FROM orders WHERE id=$1 FOR UPDATE', [a.rows[0].order_id]);
      if (!o.rows[0]?.delivery_otp || o.rows[0].delivery_otp !== b.data.otp) { await client.query('ROLLBACK'); return res.status(400).json({ success: false, message: 'رمز التسليم غير صحيح.' }); }
      await client.query("UPDATE orders SET status='delivered',delivery_otp=NULL,proof_image_url=$2 WHERE id=$1", [a.rows[0].order_id, b.data.proofImageUrl || null]);
      await client.query("UPDATE courier_assignments SET status='delivered',completed_at=NOW() WHERE id=$1", [req.params.id]);
      await client.query("INSERT INTO delivery_events(order_id,courier_id,event_type,note) VALUES($1,$2,'delivered',$3)", [a.rows[0].order_id, req.authUser!.id, b.data.note || null]);
      await client.query('COMMIT');
      void notifyRoles(['admin','staff'],'تم تسليم الطلب',`تم تأكيد تسليم الطلب (#${a.rows[0].order_id}) وإغلاق المهمة.`);
      void notifyUser((await pool.query('SELECT customer_id FROM orders WHERE id=$1',[a.rows[0].order_id])).rows[0]?.customer_id || '', 'تم تسليم طلبك', 'شكراً لتسوقك من LUNZERA ❤ وصل طلبك بنجاح. نتمنى لك يوماً سعيداً!').catch(()=>undefined);
      return res.json({ success: true });
    } catch (e) { await client.query('ROLLBACK'); throw e; }
    finally { client.release(); }
  } catch (e) { return next(e); }
});

// Support chat between customers and admins.
router.post('/support/threads', requireAuth, async (req, res, next) => {
  try {
    const r = await pool.query(
      `INSERT INTO support_threads(user_id) VALUES($1)
       ON CONFLICT DO NOTHING RETURNING id`, [req.authUser!.id],
    );
    if (!r.rowCount) {
      const existing = await pool.query('SELECT id FROM support_threads WHERE user_id=$1 ORDER BY created_at DESC LIMIT 1', [req.authUser!.id]);
      return res.json({ success: true, threadId: existing.rows[0].id });
    }
    return res.json({ success: true, threadId: r.rows[0].id });
  } catch (e) { return next(e); }
});

router.get('/support/messages', requireAuth, async (req, res, next) => {
  try {
    const r = await pool.query(
      `SELECT m.id,m.body,m.is_staff,m.created_at FROM support_messages m
       JOIN support_threads t ON t.id=m.thread_id WHERE t.user_id=$1 ORDER BY m.created_at LIMIT 200`,
      [req.authUser!.id],
    );
    return res.json({ success: true, messages: r.rows });
  } catch (e) { return next(e); }
});

router.post('/support/messages', requireAuth, async (req, res, next) => {
  try {
    const b = z.object({ body: z.string().trim().min(1).max(2000) }).safeParse(req.body);
    if (!b.success) return res.status(400).json({ success: false, message: 'اكتب رسالة صحيحة.' });
    const t = await pool.query('SELECT id FROM support_threads WHERE user_id=$1 ORDER BY created_at DESC LIMIT 1', [req.authUser!.id]);
    if (!t.rowCount) return res.status(400).json({ success: false, message: 'ابدأ محادثة أولاً.' });
    await pool.query('INSERT INTO support_messages(thread_id,sender_id,body,is_staff) VALUES($1,$2,$3,FALSE)', [t.rows[0].id, req.authUser!.id, b.data.body]);
    await pool.query('UPDATE support_threads SET updated_at=NOW() WHERE id=$1', [t.rows[0].id]);
    return res.json({ success: true });
  } catch (e) { return next(e); }
});

router.get('/admin/support/threads', requireAuth, requireAdmin, async (_req, res, next) => {
  try {
    const r = await pool.query(
      `SELECT t.id,t.subject,t.status,t.created_at,t.updated_at,u.full_name,u.phone,u.email,
        (SELECT COUNT(*)::int FROM support_messages m WHERE m.thread_id=t.id) AS messages
       FROM support_threads t JOIN users u ON u.id=t.user_id ORDER BY t.updated_at DESC LIMIT 100`,
    );
    return res.json({ success: true, threads: r.rows });
  } catch (e) { return next(e); }
});

router.get('/admin/support/threads/:id/messages', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    const r = await pool.query('SELECT id,body,is_staff,created_at FROM support_messages WHERE thread_id=$1 ORDER BY created_at LIMIT 300', [req.params.id]);
    return res.json({ success: true, messages: r.rows });
  } catch (e) { return next(e); }
});

router.post('/admin/support/threads/:id/messages', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    const b = z.object({ body: z.string().trim().min(1).max(2000) }).safeParse(req.body);
    if (!b.success) return res.status(400).json({ success: false, message: 'اكتب رداً صحيحاً.' });
    await pool.query('INSERT INTO support_messages(thread_id,sender_id,body,is_staff) VALUES($1,$2,$3,TRUE)', [req.params.id, req.authUser!.id, b.data.body]);
    await pool.query('UPDATE support_threads SET status=\'replied\',updated_at=NOW() WHERE id=$1', [req.params.id]);
    const u = await pool.query('SELECT user_id FROM support_threads WHERE id=$1', [req.params.id]);
    if (u.rowCount) {
      const { sendPushToRoles } = await import('./push');
      await sendPushToRoles(['all'], 'رد من الدعم', b.data.body.slice(0, 120));
    }
    return res.json({ success: true });
  } catch (e) { return next(e); }
});

export default router;
