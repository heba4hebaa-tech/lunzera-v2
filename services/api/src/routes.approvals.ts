import { Router } from 'express';
import { z } from 'zod';
import { pool } from './db';
import { requireAuth, requireAdmin } from './auth';

const router = Router();
router.use(requireAuth, requireAdmin);
const uuid = z.string().uuid();

// W6: approval workflow ------------------------------------------------------

router.get('/admin/approvals', async (req, res, next) => {
  try {
    const status = typeof req.query.status === 'string' ? req.query.status : null;
    const r = await pool.query(
      `SELECT ar.*,u.full_name AS "requestedByName",d.full_name AS "decidedByName"
       FROM approval_requests ar LEFT JOIN users u ON u.id=ar.requested_by LEFT JOIN users d ON d.id=ar.decided_by
       WHERE ($1::text IS NULL OR ar.status=$1::text) ORDER BY ar.created_at DESC LIMIT 200`,
      [status],
    );
    res.json({ success: true, approvals: r.rows });
  } catch (e) { next(e); }
});

router.post('/admin/approvals', async (req, res, next) => {
  const p = z.object({
    kind: z.enum(['discount', 'price']),
    entityType: z.string().trim().min(1).max(40),
    entityId: uuid.optional().nullable(),
    reason: z.string().trim().min(3).max(600),
  }).safeParse(req.body);
  if (!p.success) return res.status(400).json({ success: false, message: 'بيانات الطلب غير صحيحة.' });
  try {
    const r = await pool.query(
      `INSERT INTO approval_requests(kind,entity_type,entity_id,requested_by,reason) VALUES($1,$2,$3,$4,$5) RETURNING *`,
      [p.data.kind, p.data.entityType, p.data.entityId ?? null, req.authUser!.id, p.data.reason],
    );
    res.status(201).json({ success: true, approval: r.rows[0] });
  } catch (e) { next(e); }
});

router.patch('/admin/approvals/:id', async (req, res, next) => {
  const id = uuid.safeParse(req.params.id);
  const p = z.object({ decision: z.enum(['approved', 'rejected']) }).safeParse(req.body);
  if (!id.success || !p.success) return res.status(400).json({ success: false, message: 'بيانات القرار غير صحيحة.' });
  try {
    const r = await pool.query(
      `UPDATE approval_requests SET status=$2,decided_by=$3,decided_at=NOW() WHERE id=$1 AND status='pending' RETURNING *`,
      [id.data, p.data.decision, req.authUser!.id],
    );
    if (!r.rowCount) return res.status(404).json({ success: false, message: 'الطلب غير موجود أو تمت معالجته.' });
    await pool.query(
      `INSERT INTO audit_logs(actor_user_id,action,entity_type,entity_id,details) VALUES($1,$2,'approval_request',$3,$4)`,
      [req.authUser!.id, `approval.${p.data.decision}`, id.data, JSON.stringify({})],
    ).catch(() => undefined);
    res.json({ success: true, approval: r.rows[0] });
  } catch (e) { next(e); }
});

export default router;
