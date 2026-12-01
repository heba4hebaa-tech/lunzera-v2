import { Router } from 'express';
import { z } from 'zod';
import { pool } from './db';
import { requireAuth, requireAdmin } from './auth';
import { parseAnalyticsEvent } from './analytics.policy';

const router = Router();

// M1: public, tiny, no auth — storefront/app analytics beacon.
router.post('/analytics/events', async (req, res, next) => {
  try {
    const event = parseAnalyticsEvent(req.body);
    if (!event) return res.status(400).json({ success: false, message: 'حدث التحليلات غير صالح.' });
    await pool.query(
      `INSERT INTO analytics_events(session_id,event_type,path,product_id,order_id,meta)
       VALUES($1,$2,$3,$4,$5,$6)`,
      [event.sessionId, event.eventType, event.path || null, event.productId || null, event.orderId || null, JSON.stringify(event.meta || {})],
    );
    return res.status(201).json({ success: true });
  } catch (error) { return next(error); }
});

const daysSchema = z.object({ days: z.coerce.number().int().min(1).max(365).default(30) });
const period = (days: number) => `NOW() - ($1::int * interval '1 day')`;

// W3/A5: deep overview — daily revenue/orders, AOV, repeat rate, top products, hour×day map, vs previous period.
router.get('/admin/analytics/overview', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    const parsed = daysSchema.safeParse(req.query);
    if (!parsed.success) return res.status(400).json({ success: false, message: 'عدد الأيام غير صحيح.' });
    const days = parsed.data.days;
    const [series, current, previous, top, heat] = await Promise.all([
      pool.query(
        `SELECT to_char(d,'YYYY-MM-DD') AS day,
                COALESCE(SUM(o.total_lyd) FILTER (WHERE o.status<>'cancelled'),0) AS revenue,
                COUNT(o.id)::int AS orders
         FROM generate_series(date_trunc('day',NOW() - (($1::int - 1) * interval '1 day')), date_trunc('day',NOW()), interval '1 day') d
         LEFT JOIN orders o ON o.created_at >= d AND o.created_at < d + interval '1 day'
         GROUP BY d ORDER BY d`, [days]),
      pool.query(
        `SELECT COUNT(*)::int AS orders,
                COALESCE(SUM(total_lyd) FILTER (WHERE status<>'cancelled'),0) AS revenue,
                COUNT(DISTINCT customer_id)::int AS customers,
                COUNT(DISTINCT customer_id) FILTER (WHERE cnt > 1)::int AS repeat_customers
         FROM (SELECT id,customer_id,total_lyd,status,COUNT(*) OVER (PARTITION BY customer_id) AS cnt
               FROM orders WHERE created_at >= ${period(days)}) t`, [days]),
      pool.query(
        `SELECT COUNT(*)::int AS orders,
                COALESCE(SUM(total_lyd) FILTER (WHERE status<>'cancelled'),0) AS revenue
         FROM orders WHERE created_at >= ${period(days)} AND created_at < NOW() - ($1::int * interval '1 day')`, [days]),
      pool.query(
        `SELECT p.id,p.name_ar,SUM(oi.quantity)::int AS units,SUM(oi.line_total_lyd) AS revenue
         FROM order_items oi JOIN orders o ON o.id=oi.order_id JOIN products p ON p.id=oi.product_id
         WHERE o.created_at >= ${period(days)} AND o.status<>'cancelled'
         GROUP BY p.id ORDER BY revenue DESC LIMIT 10`, [days]),
      pool.query(
        `SELECT EXTRACT(DOW FROM created_at)::int AS dow, EXTRACT(HOUR FROM created_at)::int AS hour, COUNT(*)::int AS n
         FROM orders WHERE created_at >= ${period(days)} GROUP BY 1,2`, [days]),
    ]);
    const cur = current.rows[0];
    const prev = previous.rows[0];
    const aov = Number(cur.orders) > 0 ? Number(cur.revenue) / Number(cur.orders) : 0;
    const prevAov = Number(prev.orders) > 0 ? Number(prev.revenue) / Number(prev.orders) : 0;
    const delta = (a: number, b: number) => (b > 0 ? Number(((a - b) / b * 100).toFixed(2)) : null);
    return res.json({
      success: true,
      days,
      series: series.rows.map((r) => ({ day: r.day, revenue: Number(r.revenue), orders: r.orders })),
      summary: {
        orders: cur.orders,
        revenueLyd: Number(cur.revenue),
        averageOrderValueLyd: Number(aov.toFixed(3)),
        customers: cur.customers,
        repeatRate: Number(cur.customers) > 0 ? Number((Number(cur.repeat_customers) / Number(cur.customers)).toFixed(3)) : 0,
      },
      previous: {
        orders: prev.orders,
        revenueLyd: Number(prev.revenue),
        averageOrderValueLyd: Number(prevAov.toFixed(3)),
      },
      comparison: {
        ordersPct: delta(Number(cur.orders), Number(prev.orders)),
        revenuePct: delta(Number(cur.revenue), Number(prev.revenue)),
        aovPct: delta(aov, prevAov),
      },
      topProducts: top.rows.map((r) => ({ id: r.id, nameAr: r.name_ar, units: r.units, revenueLyd: Number(r.revenue) })),
      heatmap: heat.rows.map((r) => ({ dow: r.dow, hour: r.hour, orders: r.n })),
    });
  } catch (error) { return next(error); }
});

// W3: funnel counts of tracked events.
router.get('/admin/analytics/funnel', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    const parsed = daysSchema.safeParse(req.query);
    if (!parsed.success) return res.status(400).json({ success: false, message: 'عدد الأيام غير صحيح.' });
    const r = await pool.query(
      `SELECT event_type, COUNT(*)::int AS n FROM analytics_events
       WHERE created_at >= NOW() - ($1::int * interval '1 day') GROUP BY event_type`, [parsed.data.days]);
    const counts: Record<string, number> = { view: 0, product_add: 0, cart_start: 0, checkout_start: 0, order_complete: 0 };
    for (const row of r.rows) counts[row.event_type] = row.n;
    return res.json({ success: true, days: parsed.data.days, funnel: counts });
  } catch (error) { return next(error); }
});

export default router;
