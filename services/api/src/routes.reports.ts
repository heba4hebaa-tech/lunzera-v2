import { Router } from 'express';
import { z } from 'zod';
import { pool } from './db';
import { requireAuth, requireAdmin } from './auth';

const router = Router();
router.use(requireAuth, requireAdmin);
const uuid = z.string().uuid();

// W2 + P1: scheduled reports -------------------------------------------------

router.get('/admin/report-schedules', async (_req, res, next) => {
  try {
    const r = await pool.query('SELECT * FROM report_schedules ORDER BY created_at DESC');
    const outbox = await pool.query('SELECT id,schedule_id,subject,status,created_at FROM report_outbox ORDER BY created_at DESC LIMIT 50').catch(() => ({ rows: [] }));
    res.json({ success: true, schedules: r.rows, outbox: (outbox as { rows: unknown[] }).rows });
  } catch (e) { next(e); }
});

router.post('/admin/report-schedules', async (req, res, next) => {
  const p = z.object({
    name: z.string().trim().min(2).max(160),
    frequency: z.enum(['daily', 'weekly', 'monthly']).default('daily'),
    recipients: z.array(z.string().trim().email()).default([]),
  }).safeParse(req.body);
  if (!p.success) return res.status(400).json({ success: false, message: 'بيانات الجدولة غير صحيحة.' });
  try {
    const r = await pool.query(
      `INSERT INTO report_schedules(name,frequency,recipients,created_by) VALUES($1,$2,$3,$4) RETURNING *`,
      [p.data.name, p.data.frequency, p.data.recipients, req.authUser!.id],
    );
    res.status(201).json({ success: true, schedule: r.rows[0] });
  } catch (e) { next(e); }
});

router.delete('/admin/report-schedules/:id', async (req, res, next) => {
  const id = uuid.safeParse(req.params.id);
  if (!id.success) return res.status(400).json({ success: false, message: 'معرف غير صحيح.' });
  try { await pool.query('UPDATE report_schedules SET is_active=FALSE WHERE id=$1', [id.data]); res.json({ success: true }); }
  catch (e) { next(e); }
});

/** Existing daily push stays; keep alias. */
export default router;
