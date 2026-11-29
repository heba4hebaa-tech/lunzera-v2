import { Router } from 'express';
import { z } from 'zod';
import { pool } from './db';
import { requireAuth, requireAdmin } from './auth';
import { runBackup, getBackupSchedule, setBackupSchedule } from './backups';

const router = Router();

router.get('/admin/backups', requireAuth, requireAdmin, async (_req, res, next) => {
  try {
    const r = await pool.query(
      'SELECT id,kind,size_bytes AS "sizeBytes",table_count AS "tableCount",created_at AS "createdAt" FROM app_backups ORDER BY created_at DESC LIMIT 50',
    );
    return res.json({ success: true, backups: r.rows, schedule: await getBackupSchedule() });
  } catch (error) { return next(error); }
});

router.post('/admin/backups/run', requireAuth, requireAdmin, async (_req, res, next) => {
  try {
    const result = await runBackup('manual');
    return res.status(201).json({ success: true, message: 'تم إنشاء نسخة احتياطية.', ...result });
  } catch (error) { return next(error); }
});

router.put('/admin/backups/schedule', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    const parsed = z.object({ enabled: z.boolean(), dailyHour: z.number().int().min(0).max(23) }).safeParse(req.body);
    if (!parsed.success) return res.status(400).json({ success: false, message: 'جدول النسخ الاحتياطي غير صحيح.' });
    const current = await getBackupSchedule();
    await setBackupSchedule({ ...current, ...parsed.data });
    return res.json({ success: true, message: 'تم حفظ جدول النسخ الاحتياطي.', schedule: await getBackupSchedule() });
  } catch (error) { return next(error); }
});

router.get('/admin/backups/:id', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    const r = await pool.query('SELECT data FROM app_backups WHERE id=$1 LIMIT 1', [req.params.id]);
    if (!r.rowCount) return res.status(404).json({ success: false, message: 'النسخة غير موجودة.' });
    res.setHeader('Content-Type', 'application/json; charset=utf-8');
    res.setHeader('Content-Disposition', `attachment; filename="lunzera-backup-${req.params.id}.json"`);
    return res.send(JSON.stringify(r.rows[0].data));
  } catch (error) { return next(error); }
});

router.delete('/admin/backups/:id', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    await pool.query('DELETE FROM app_backups WHERE id=$1', [req.params.id]);
    return res.json({ success: true });
  } catch (error) { return next(error); }
});

export default router;
