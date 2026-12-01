import { Router } from 'express';
import { z } from 'zod';
import { pool } from './db';
import { requireAuth, requireAdmin } from './auth';
import { hasAdminAccess } from './access.policy';

const router = Router();
const uuid = z.string().uuid();
const admin = [requireAuth, requireAdmin];

// ---- D5: courier ratings -------------------------------------------------

/** Customer rates the courier after delivery. */
router.post('/orders/:id/rate-courier', requireAuth, async (req, res, next) => {
  const id = uuid.safeParse(req.params.id);
  const p = z.object({ rating: z.number().int().min(1).max(5), comment: z.string().trim().max(500).optional() }).safeParse(req.body);
  if (!id.success || !p.success) return res.status(400).json({ success: false, message: 'بيانات التقييم غير صحيحة.' });
  try {
    const order = await pool.query(
      `SELECT customer_id,status,(SELECT courier_id FROM courier_assignments WHERE order_id=orders.id ORDER BY assigned_at DESC LIMIT 1) AS courier_id
       FROM orders WHERE id=$1 LIMIT 1`,
      [id.data],
    );
    if (!order.rowCount) return res.status(404).json({ success: false, message: 'الطلب غير موجود.' });
    const o = order.rows[0];
    if (o.customer_id !== req.authUser!.id) return res.status(403).json({ success: false, message: 'لا صلاحية.' });
    if (o.status !== 'delivered') return res.status(400).json({ success: false, message: 'لا يمكن التقييم قبل التسليم.' });
    if (!o.courier_id) return res.status(400).json({ success: false, message: 'لا يوجد مندوب معيّن.' });
    await pool.query(
      `INSERT INTO courier_ratings(order_id,courier_id,customer_id,rating,comment) VALUES($1,$2,$3,$4,$5)
       ON CONFLICT (order_id) DO UPDATE SET rating=EXCLUDED.rating,comment=EXCLUDED.comment`,
      [id.data, o.courier_id, req.authUser!.id, p.data.rating, p.data.comment ?? null],
    );
    res.status(201).json({ success: true });
  } catch (e) { next(e); }
});

/** Courier: my ratings (average + recent). */
router.get('/courier/ratings', requireAuth, async (req, res, next) => {
  try {
    const id = req.authUser!.id;
    const [agg, list] = await Promise.all([
      pool.query('SELECT COALESCE(AVG(rating),0)::numeric AS avg, COUNT(*)::int AS count FROM courier_ratings WHERE courier_id=$1', [id]),
      pool.query('SELECT rating,comment,created_at AS "createdAt" FROM courier_ratings WHERE courier_id=$1 ORDER BY created_at DESC LIMIT 50', [id]),
    ]);
    res.json({ success: true, average: Number(agg.rows[0].avg), count: agg.rows[0].count, ratings: list.rows });
  } catch (e) { next(e); }
});

/** Admin: courier ratings. */
router.get('/admin/couriers/:id/ratings', ...admin, async (req, res, next) => {
  const id = uuid.safeParse(req.params.id);
  if (!id.success) return res.status(400).json({ success: false, message: 'معرف المندوب غير صحيح.' });
  try {
    const [agg, list] = await Promise.all([
      pool.query('SELECT COALESCE(AVG(rating),0)::numeric AS avg, COUNT(*)::int AS count FROM courier_ratings WHERE courier_id=$1', [id.data]),
      pool.query('SELECT rating,comment,created_at AS "createdAt" FROM courier_ratings WHERE courier_id=$1 ORDER BY created_at DESC LIMIT 50', [id.data]),
    ]);
    res.json({ success: true, average: Number(agg.rows[0].avg), count: agg.rows[0].count, ratings: list.rows });
  } catch (e) { next(e); }
});

// ---- D6: courier shifts --------------------------------------------------

const shiftSchema = z.object({
  dayOfWeek: z.number().int().min(0).max(6),
  startsAt: z.string().regex(/^\d{2}:\d{2}$/),
  endsAt: z.string().regex(/^\d{2}:\d{2}$/),
});

function courierOnly(req: Parameters<typeof requireAuth>[0], res: Parameters<typeof requireAdmin>[1], next: Parameters<typeof requireAdmin>[2]): void {
  requireAuth(req, res, (err?: unknown) => {
    if (err) return next(err);
    if (req.authUser!.userType !== 'courier' && !hasAdminAccess(req.authUser!.userType)) return void res.status(403).json({ success: false, message: 'للمندوبين فقط.' });
    next();
  });
}

router.get('/courier/shifts', courierOnly, async (req, res, next) => {
  try {
    const r = await pool.query(
      `SELECT id,day_of_week AS "dayOfWeek",starts_at AS "startsAt",ends_at AS "endsAt",is_active AS "isActive"
       FROM courier_shifts WHERE courier_id=$1 ORDER BY day_of_week, starts_at`,
      [req.authUser!.id],
    );
    res.json({ success: true, shifts: r.rows });
  } catch (e) { next(e); }
});

router.post('/courier/shifts', courierOnly, async (req, res, next) => {
  const p = shiftSchema.safeParse(req.body);
  if (!p.success) return res.status(400).json({ success: false, message: 'بيانات الوردية غير صحيحة.' });
  try {
    const r = await pool.query(
      `INSERT INTO courier_shifts(courier_id,day_of_week,starts_at,ends_at) VALUES($1,$2,$3,$4) RETURNING id`,
      [req.authUser!.id, p.data.dayOfWeek, p.data.startsAt, p.data.endsAt],
    );
    res.status(201).json({ success: true, id: r.rows[0].id });
  } catch (e) { next(e); }
});

router.delete('/courier/shifts/:id', courierOnly, async (req, res, next) => {
  const id = uuid.safeParse(req.params.id);
  if (!id.success) return res.status(400).json({ success: false, message: 'معرف الوردية غير صحيح.' });
  try {
    await pool.query('DELETE FROM courier_shifts WHERE id=$1 AND courier_id=$2', [id.data, req.authUser!.id]);
    res.json({ success: true });
  } catch (e) { next(e); }
});

/** Admin: view shifts (optional courier filter). */
router.get('/admin/courier-shifts', ...admin, async (req, res, next) => {
  try {
    const courierId = typeof req.query.courierId === 'string' ? req.query.courierId : null;
    const r = await pool.query(
      `SELECT cs.id,cs.courier_id AS "courierId",u.full_name AS "courierName",cs.day_of_week AS "dayOfWeek",
              cs.starts_at AS "startsAt",cs.ends_at AS "endsAt",cs.is_active AS "isActive"
       FROM courier_shifts cs JOIN users u ON u.id=cs.courier_id
       WHERE ($1::uuid IS NULL OR cs.courier_id=$1::uuid) ORDER BY cs.courier_id, cs.day_of_week, cs.starts_at`,
      [courierId],
    );
    res.json({ success: true, shifts: r.rows });
  } catch (e) { next(e); }
});

// ---- D4: earnings summary -----------------------------------------------

router.get('/courier/earnings', requireAuth, async (req, res, next) => {
  try {
    const id = req.authUser!.id;
    const isAdmin = hasAdminAccess(req.authUser!.userType);
    const courierId = isAdmin && typeof req.query.courierId === 'string' ? req.query.courierId : id;
    // completed deliveries with courier fee (courier_fee_lyd added in migration 040; fallback 0).
    const r = await pool.query(
      `SELECT
         COUNT(*)::int AS "totalDeliveries",
         COALESCE(SUM(COALESCE(o.courier_fee_lyd,0)),0)::numeric AS "totalEarningsLyd",
         COALESCE(SUM(COALESCE(o.courier_fee_lyd,0)) FILTER (WHERE o.created_at >= NOW() - interval '7 days'),0)::numeric AS "weeklyEarningsLyd",
         COALESCE(SUM(COALESCE(o.courier_fee_lyd,0)) FILTER (WHERE o.created_at >= NOW() - interval '30 days'),0)::numeric AS "monthlyEarningsLyd"
       FROM orders o JOIN courier_assignments ca ON ca.order_id=o.id
       WHERE ca.courier_id=$1 AND o.status='delivered'`,
      [courierId],
    );
    const row = r.rows[0];
    res.json({
      success: true,
      totalDeliveries: row.totalDeliveries,
      totalEarningsLyd: Number(row.totalEarningsLyd),
      weeklyEarningsLyd: Number(row.weeklyEarningsLyd),
      monthlyEarningsLyd: Number(row.monthlyEarningsLyd),
    });
  } catch (e) {
    // courier_fee_lyd may not exist on older schemas; retry minimal.
    try {
      const id = req.authUser!.id;
      const r = await pool.query(
        `SELECT COUNT(*)::int AS "totalDeliveries", 0::numeric AS "totalEarningsLyd", 0::numeric AS "weeklyEarningsLyd", 0::numeric AS "monthlyEarningsLyd"
         FROM orders o JOIN courier_assignments ca ON ca.order_id=o.id WHERE ca.courier_id=$1 AND o.status='delivered'`, [id]);
      const row = r.rows[0];
      return res.json({ success: true, totalDeliveries: row.totalDeliveries, totalEarningsLyd: 0, weeklyEarningsLyd: 0, monthlyEarningsLyd: 0 });
    } catch (e2) { return next(e2); }
  }
});

// ---- W12: delivery calendar ----------------------------------------------

router.get('/admin/delivery/calendar', ...admin, async (req, res, next) => {
  try {
    const month = typeof req.query.month === 'string' && /^\d{4}-\d{2}$/.test(req.query.month) ? req.query.month : new Date().toISOString().slice(0, 7);
    const r = await pool.query(
      `SELECT o.id,o.order_number AS "orderNumber",o.status,o.delivery_window AS "deliveryWindow",
              DATE(o.created_at)::text AS "orderDate",o.total_lyd AS "totalLyd",o.customer_id AS "customerId",
              (SELECT ca.courier_id FROM courier_assignments ca WHERE ca.order_id=o.id ORDER BY ca.assigned_at DESC LIMIT 1) AS "courierId",
              u.full_name AS "customerName"
       FROM orders o LEFT JOIN users u ON u.id=o.customer_id
       WHERE TO_CHAR(o.created_at,'YYYY-MM')=$1 AND o.status NOT IN ('cancelled')
       ORDER BY o.created_at ASC`,
      [month],
    );
    res.json({ success: true, month, orders: r.rows });
  } catch (e) { next(e); }
});

export default router;
