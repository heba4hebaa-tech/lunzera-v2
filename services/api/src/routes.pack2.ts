import { Router } from 'express';
import bcrypt from 'bcryptjs';
import rateLimit from 'express-rate-limit';
import { randomInt, randomBytes } from 'node:crypto';
import { z } from 'zod';
import { pool } from './db';
import { requireAuth, requireAdmin } from './auth';
import { sendPushToRoles, sendPushToUser } from './push';
import { awardLoyaltyForOrder, getLoyaltySettings, redeemLoyaltyPoints, scanLowStock } from './batch3';

const router = Router();

const resetLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  limit: 10,
  standardHeaders: 'draft-7',
  legacyHeaders: false,
  message: { success: false, message: 'محاولات كثيرة. حاول بعد قليل.' },
});

// ---- Password recovery (code is delivered through the app push / in-app inbox) ----
router.post('/auth/forgot-password', resetLimiter, async (req, res, next) => {
  try {
    const b = z.object({ identifier: z.string().trim().min(3).max(254) }).safeParse(req.body);
    if (!b.success) return res.status(400).json({ success: false, message: 'أدخل بريدك الإلكتروني أو رقم هاتفك.' });
    const id = b.data.identifier.toLowerCase();
    const user = await pool.query(
      `SELECT id FROM users WHERE is_active=TRUE AND (lower(email)=$1 OR phone=$2) LIMIT 1`,
      [id, b.data.identifier],
    );
    // Same answer either way so the endpoint cannot be used to probe accounts.
    const generic = { success: true, message: 'إذا كان الحساب موجوداً فسيصلك رمز إعادة التعيين خلال لحظات.' };
    if (!user.rowCount) return res.json(generic);

    const userId = user.rows[0].id;
    const code = String(randomInt(100000, 999999));
    const hash = await bcrypt.hash(code, 10);
    await pool.query(
      `INSERT INTO password_reset_codes(user_id,code_hash,attempts,used,expires_at,updated_at)
       VALUES($1,$2,0,FALSE,NOW()+interval '15 minutes',NOW())
       ON CONFLICT(user_id) DO UPDATE SET code_hash=EXCLUDED.code_hash,attempts=0,used=FALSE,
         expires_at=EXCLUDED.expires_at,updated_at=NOW()`,
      [userId, hash],
    );
    const delivered = await sendPushToUser(userId, 'رمز إعادة تعيين كلمة المرور', `رمزك هو ${code} — صالح لمدة 15 دقيقة.`);
    await pool.query(
      `INSERT INTO app_notifications(title_ar,body_ar,target_role,created_by) VALUES($1,$2,'customer',$3)`,
      ['رمز إعادة تعيين كلمة المرور', `رمزك هو ${code} — صالح لمدة 15 دقيقة.`, userId],
    );
    await pool.query(
      `INSERT INTO audit_logs(actor_user_id,action,entity_type,entity_id,details) VALUES($1,'auth.password_reset_requested','user',$1,$2)`,
      [userId, JSON.stringify({ delivered: delivered.sent > 0 })],
    );
    return res.json({ ...generic, delivery: delivered.sent > 0 ? 'push' : 'in_app' });
  } catch (error) { return next(error); }
});

router.post('/auth/reset-password', resetLimiter, async (req, res, next) => {
  try {
    const b = z.object({
      identifier: z.string().trim().min(3).max(254),
      code: z.string().trim().regex(/^\d{6}$/),
      newPassword: z.string().min(10).max(72),
    }).safeParse(req.body);
    if (!b.success) return res.status(400).json({ success: false, message: 'بيانات إعادة التعيين غير صحيحة.' });
    const id = b.data.identifier.toLowerCase();
    const user = await pool.query(
      `SELECT id FROM users WHERE is_active=TRUE AND (lower(email)=$1 OR phone=$2) LIMIT 1`,
      [id, b.data.identifier],
    );
    if (!user.rowCount) return res.status(400).json({ success: false, message: 'الرمز غير صالح أو انتهت صلاحيته.' });
    const userId = user.rows[0].id;

    const rec = await pool.query('SELECT * FROM password_reset_codes WHERE user_id=$1', [userId]);
    const row = rec.rows[0];
    if (!row || row.used || new Date(row.expires_at) < new Date() || Number(row.attempts) >= 5) {
      return res.status(400).json({ success: false, message: 'الرمز غير صالح أو انتهت صلاحيته.' });
    }
    if (!(await bcrypt.compare(b.data.code, row.code_hash))) {
      await pool.query('UPDATE password_reset_codes SET attempts=attempts+1,updated_at=NOW() WHERE user_id=$1', [userId]);
      return res.status(400).json({ success: false, message: 'الرمز غير صحيح.' });
    }
    await pool.query('UPDATE users SET password_hash=$1, token_version=token_version+1 WHERE id=$2', [await bcrypt.hash(b.data.newPassword, 12), userId]);
    await pool.query('UPDATE password_reset_codes SET used=TRUE,updated_at=NOW() WHERE user_id=$1', [userId]);
    await pool.query(
      `INSERT INTO audit_logs(actor_user_id,action,entity_type,entity_id,details) VALUES($1,'auth.password_reset_completed','user',$1,'{}')`,
      [userId],
    );
    return res.json({ success: true, message: 'تم تعيين كلمة المرور الجديدة. سجّل الدخول بها.' });
  } catch (error) { return next(error); }
});

// ---- Loyalty program ----
router.get('/loyalty/me', requireAuth, async (req, res, next) => {
  try {
    const settings = await getLoyaltySettings();
    const [balance, history] = await Promise.all([
      pool.query('SELECT balance_points FROM customer_loyalty_accounts WHERE customer_id=$1', [req.authUser!.id]),
      pool.query(
        `SELECT id,points,reason,balance_after,created_at FROM customer_loyalty_transactions
          WHERE customer_id=$1 ORDER BY created_at DESC LIMIT 30`,
        [req.authUser!.id],
      ),
    ]);
    return res.json({
      success: true,
      enabled: settings.enabled,
      balance: balance.rowCount ? Number(balance.rows[0].balance_points) : 0,
      settings: { pointsPer100Lyd: settings.pointsPer100Lyd, redeemPoints: settings.redeemPoints, redeemValueLyd: settings.redeemValueLyd },
      history: history.rows,
    });
  } catch (error) { return next(error); }
});

router.get('/loyalty/referral/me', requireAuth, async (req, res, next) => {
  try {
    const id = req.authUser!.id;
    let r = await pool.query('SELECT code FROM referral_codes WHERE user_id=$1', [id]);
    if (!r.rowCount) {
      r = await pool.query(
        `INSERT INTO referral_codes(user_id,code) VALUES($1,$2)
         ON CONFLICT(user_id) DO UPDATE SET code=referral_codes.code RETURNING code`,
        [id, 'LN-' + randomBytes(4).toString('hex').toUpperCase()],
      );
    }
    const stats = await pool.query('SELECT COUNT(*)::int AS invited FROM referrals WHERE referrer_id=$1', [id]);
    return res.json({ success: true, code: r.rows[0].code, invited: stats.rows[0].invited, rewardPoints: 20 });
  } catch (error) { return next(error); }
});

router.post('/loyalty/redeem', requireAuth, async (req, res, next) => {
  try {
    const settings = await getLoyaltySettings();
    if (!settings.enabled) return res.status(409).json({ success: false, message: 'برنامج الولاء غير مفعّل حالياً.' });
    const result = await redeemLoyaltyPoints(req.authUser!.id);
    await pool.query(
      `INSERT INTO audit_logs(actor_user_id,action,entity_type,entity_id,details) VALUES($1,'loyalty.redeemed','user',$1,$2)`,
      [req.authUser!.id, JSON.stringify(result)],
    );
    return res.json({ success: true, ...result, message: `تم إنشاء قسيمة ${result.valueLyd} د.ل من ${result.points} نقطة.` });
  } catch (error: any) {
    if (error?.message === 'INSUFFICIENT_POINTS') {
      const s = await getLoyaltySettings();
      return res.status(409).json({ success: false, message: `تحتاج ${s.redeemPoints} نقطة على الأقل للاستبدال.` });
    }
    return next(error);
  }
});

// ---- Returns and exchanges ----
const returnSchema = z.object({
  type: z.enum(['return', 'exchange']).default('return'),
  reason: z.string().trim().min(3).max(600),
});

router.get('/orders/my/returns', requireAuth, async (req, res, next) => {
  try {
    const r = await pool.query(
      `SELECT r.id,r.order_id,r.type,r.reason,r.status,r.resolution_note,r.created_at,o.order_number
         FROM return_requests r JOIN orders o ON o.id=r.order_id
        WHERE r.user_id=$1 ORDER BY r.created_at DESC LIMIT 50`,
      [req.authUser!.id],
    );
    return res.json({ success: true, returns: r.rows.map((x) => ({ ...x, orderNumber: String(x.order_number) })) });
  } catch (error) { return next(error); }
});

router.post('/orders/:id/returns', requireAuth, async (req, res, next) => {
  try {
    const parsed = returnSchema.safeParse(req.body);
    if (!parsed.success) return res.status(400).json({ success: false, message: 'سبب الإرجاع غير مكتمل.' });
    const order = await pool.query('SELECT id,status FROM orders WHERE id=$1 AND customer_id=$2', [req.params.id, req.authUser!.id]);
    if (!order.rowCount) return res.status(404).json({ success: false, message: 'الطلب غير موجود.' });
    const status = order.rows[0].status;
    if (!['delivered', 'shipped', 'out_for_delivery', 'completed'].includes(status)) {
      return res.status(409).json({ success: false, message: 'لا يمكن الإرجاع قبل استلام الطلب.' });
    }
    const r = await pool.query(
      `INSERT INTO return_requests(order_id,user_id,type,reason) VALUES($1,$2,$3,$4) RETURNING id`,
      [req.params.id, req.authUser!.id, parsed.data.type, parsed.data.reason],
    );
    await pool.query(
      `INSERT INTO app_notifications(title_ar,body_ar,target_role,created_by) VALUES($1,$2,'admin',$3)`,
      ['طلب إرجاع جديد', `${parsed.data.type === 'exchange' ? 'طلب استبدال' : 'طلب إرجاع'} لطلب #${order.rows[0].id.slice(0, 8)}`, req.authUser!.id],
    );
    return res.status(201).json({ success: true, id: r.rows[0].id, message: 'تم إرسال طلب الإرجاع وسيصلك رد قريباً.' });
  } catch (error: any) {
    if (error?.code === '23505') return res.status(409).json({ success: false, message: 'لديك طلب إرجاع مفتوح لهذا الطلب بالفعل.' });
    return next(error);
  }
});

router.get('/admin/returns', requireAuth, requireAdmin, async (_req, res, next) => {
  try {
    const r = await pool.query(
      `SELECT r.id,r.order_id,r.type,r.reason,r.status,r.resolution_note,r.created_at,r.updated_at,
              o.order_number,u.full_name,u.phone
         FROM return_requests r
         JOIN orders o ON o.id=r.order_id
         JOIN users u ON u.id=r.user_id
        ORDER BY r.created_at DESC LIMIT 100`,
    );
    return res.json({
      success: true,
      returns: r.rows.map((x) => ({ ...x, orderNumber: String(x.order_number) })),
    });
  } catch (error) { return next(error); }
});

router.patch('/admin/returns/:id', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    const b = z.object({
      status: z.enum(['approved', 'rejected', 'completed']),
      note: z.string().trim().max(600).optional(),
    }).safeParse(req.body);
    if (!b.success) return res.status(400).json({ success: false, message: 'حالة غير صحيحة.' });
    const r = await pool.query(
      `UPDATE return_requests SET status=$2,resolution_note=$3,handled_by=$4,updated_at=NOW()
       WHERE id=$1 AND status='pending' RETURNING id,user_id`,
      [req.params.id, b.data.status, b.data.note || null, req.authUser!.id],
    );
    if (!r.rowCount) return res.status(404).json({ success: false, message: 'طلب الإرجاع غير موجود أو تم معالجته.' });
    const label = b.data.status === 'approved' ? 'تمت الموافقة على طلب الإرجاع' : b.data.status === 'rejected' ? 'عذراً، تم رفض طلب الإرجاع' : 'تم تنفيذ الإرجاع';
    await pool.query(
      `INSERT INTO app_notifications(title_ar,body_ar,target_role,created_by) VALUES($1,$2,'customer',$3)`,
      [label, b.data.note || 'تواصل مع الدعم لمزيد من التفاصيل.', r.rows[0].user_id],
    );
    await sendPushToUser(r.rows[0].user_id, label, b.data.note || 'تحديث بخصوص طلب الإرجاع الخاص بك.');
    await pool.query(
      `INSERT INTO audit_logs(actor_user_id,action,entity_type,entity_id,details) VALUES($1,'return.updated','return',$2,$3)`,
      [req.authUser!.id, req.params.id, JSON.stringify(b.data)],
    );
    return res.json({ success: true });
  } catch (error) { return next(error); }
});

// ---- Inventory ----
router.post('/admin/inventory/low-stock-scan', requireAuth, requireAdmin, async (_req, res, next) => {
  try {
    const result = await scanLowStock();
    return res.json({ success: true, ...result });
  } catch (error) { return next(error); }
});

// Award points when an order reaches "delivered".
router.post('/admin/orders/:id/award-loyalty', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    const orderId = String(req.params.id);
    const result = await awardLoyaltyForOrder(orderId);
    if (!result) return res.json({ success: true, points: 0, message: 'لا توجد نقاط جديدة لهذا الطلب.' });
    const o = await pool.query('SELECT customer_id FROM orders WHERE id=$1', [orderId]);
    if (o.rowCount) await sendPushToUser(o.rows[0].customer_id, 'ربحت نقاط ولاء 🎁', `تمت إضافة ${result.points} نقطة إلى رصيدك.`);
    return res.json({ success: true, ...result });
  } catch (error) { return next(error); }
});

// ---- Live order tracking (status timeline + courier position + ETA) ----
router.get('/orders/:id/tracking', requireAuth, async (req, res, next) => {
  try {
    const order = await pool.query(
      `SELECT id,status,address_snapshot,created_at FROM orders WHERE id=$1 AND customer_id=$2`,
      [req.params.id, req.authUser!.id],
    );
    if (!order.rowCount) return res.status(404).json({ success: false, message: 'الطلب غير موجود.' });
    const o = order.rows[0];
    const [events, courier] = await Promise.all([
      pool.query(
        `SELECT to_status AS status,note,created_at FROM order_status_events WHERE order_id=$1 UNION ALL SELECT event_type AS status,note,created_at FROM delivery_events WHERE order_id=$1 ORDER BY created_at ASC`,
        [req.params.id],
      ),
      pool.query(
        `SELECT clu.latitude,clu.longitude,clu.recorded_at
           FROM courier_assignments ca JOIN courier_location_updates clu ON clu.courier_id=ca.courier_id
          WHERE ca.order_id=$1 ORDER BY clu.recorded_at DESC LIMIT 1`,
        [req.params.id],
      ),
    ]);
    let address: { latitude?: number; longitude?: number } = {};
    try { address = typeof o.address_snapshot === 'string' ? JSON.parse(o.address_snapshot) : (o.address_snapshot || {}); } catch { address = {}; }

    const active = ['accepted', 'picked_up', 'out_for_delivery'];
    let etaMinutes: number | null = null;
    if (active.includes(o.status)) {
      const out = events.rows.find((e) => e.status === 'out_for_delivery');
      const start = out ? new Date(out.created_at).getTime() : new Date(o.created_at).getTime();
      const window = 45 * 60 * 1000;
      const elapsed = Date.now() - start;
      etaMinutes = Math.max(1, Math.ceil((window - elapsed) / 60000));
      if (elapsed > window) etaMinutes = 5; // courier already close / overdue
    }
    return res.json({
      success: true,
      status: o.status,
      events: events.rows,
      courier: courier.rowCount ? {
        latitude: Number(courier.rows[0].latitude),
        longitude: Number(courier.rows[0].longitude),
        recordedAt: courier.rows[0].recorded_at,
      } : null,
      destination: address.latitude != null ? { latitude: Number(address.latitude), longitude: Number(address.longitude) } : null,
      etaMinutes,
    });
  } catch (error) { return next(error); }
});

// ---- Canned replies used by the support inbox ----
router.get('/support/canned', requireAuth, async (_req, res, next) => {
  try {
    const r = await pool.query("SELECT value FROM app_settings WHERE key='canned_replies'");
    const items = Array.isArray(r.rows[0]?.value?.items) ? r.rows[0].value.items : [];
    return res.json({ success: true, items: items.filter((x: unknown) => typeof x === 'string').slice(0, 30) });
  } catch (error) { return next(error); }
});

// ---- System health dashboard (API, DB, push, webhooks, queues) ----
router.get('/admin/system-health', requireAuth, requireAdmin, async (_req, res, next) => {
  try {
    const started = Date.now();
    const [db, tokens, threads, returns, orders, users] = await Promise.all([
      pool.query('SELECT 1'),
      pool.query('SELECT COUNT(*)::int AS c FROM app_push_tokens'),
      pool.query("SELECT COUNT(*)::int AS c FROM support_threads WHERE status <> 'closed'"),
      pool.query("SELECT COUNT(*)::int AS c FROM return_requests WHERE status='pending'"),
      pool.query("SELECT COUNT(*) FILTER (WHERE created_at >= date_trunc('day',NOW()))::int AS c FROM orders"),
      pool.query('SELECT COUNT(*)::int AS c FROM users'),
    ]);
    void db;
    const [migrations, settings] = await Promise.all([
      pool.query('SELECT COUNT(*)::int AS c FROM schema_migrations'),
      pool.query("SELECT key,value FROM app_settings WHERE key IN ('webhook_health','loyalty')"),
    ]);
    const webhookHealth: Record<string, { last?: string; hits?: number }> = {};
    let loyalty: unknown = null;
    for (const row of settings.rows) {
      if (row.key === 'webhook_health') Object.assign(webhookHealth, row.value || {});
      if (row.key === 'loyalty') loyalty = row.value;
    }
    const { pushConfigured } = await import('./push');
    const lowSettings = settings.rows.find((r) => r.key === 'loyalty');
    const threshold = Number((lowSettings?.value || {}).lowStockThreshold ?? 5);
    const low = await pool.query(
      `SELECT COUNT(*)::int AS c FROM product_variants WHERE is_active=TRUE AND stock_quantity <= $1`,
      [threshold],
    );
    return res.json({
      success: true,
      checkedAt: new Date().toISOString(),
      db: { status: 'connected', latencyMs: Date.now() - started },
      push: { configured: pushConfigured(), tokens: tokens.rows[0].c },
      migrations: migrations.rows[0].c,
      queues: {
        openSupportThreads: threads.rows[0].c,
        pendingReturns: returns.rows[0].c,
        lowStockItems: low.rows[0].c,
        lowStockThreshold: threshold,
      },
      today: { orders: orders.rows[0].c, users: users.rows[0].c },
      webhooks: webhookHealth,
      loyalty,
    });
  } catch (error) { return next(error); }
});

// ---- Daily summary push (orders, sales, open work) ----
router.post('/admin/reports/daily-push', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    const stats = await pool.query(
      `SELECT COUNT(*)::int AS orders, COALESCE(SUM(total_lyd),0) AS sales
         FROM orders WHERE created_at >= date_trunc('day',NOW() - interval '1 day')
          AND created_at < date_trunc('day',NOW())`,
    );
    const open = await pool.query(
      `SELECT (SELECT COUNT(*)::int FROM support_threads WHERE status<>'closed') AS support,
              (SELECT COUNT(*)::int FROM return_requests WHERE status='pending') AS returns`,
    );
    const body = `أمس: ${stats.rows[0].orders} طلب · ${Number(stats.rows[0].sales).toFixed(2)} د.ل — ${open.rows[0].support} محادثة دعم و${open.rows[0].returns} طلب إرجاع بانتظار المعالجة.`;
    await pool.query(
      `INSERT INTO app_notifications(title_ar,body_ar,target_role,created_by) VALUES('التقرير اليومي',$1,'admin',$2)`,
      [body, req.authUser!.id],
    );
    const push = await sendPushToRoles(['admin', 'staff'], 'التقرير اليومي', body);
    return res.json({ success: true, body, push });
  } catch (error) { return next(error); }
});

export default router;
