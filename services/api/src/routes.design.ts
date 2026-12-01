import { Router } from 'express';
import { z } from 'zod';
import { pool } from './db';
import { designConfigSchema } from './design.policy';
import { requireAuth } from './auth';

const router = Router();
const ownerOnly = (req:any,res:any,next:any) => req.authUser?.userType === 'admin' ? next() : res.status(403).json({success:false,message:'إدارة ونشر التصميم متاحان لمدير النظام فقط.'});
const scopes = ['global','customer','admin','courier','web'] as const;

// Public clients can only read the published theme; drafts are never exposed here.
router.get('/design-settings', async (_req,res,next) => {
  try {
    const result = await pool.query(`SELECT scope,published_config,updated_at,published_at FROM design_settings ORDER BY scope`);
    return res.json({success:true,settings:result.rows.map(r=>({scope:r.scope,config:r.published_config,updatedAt:r.updated_at,publishedAt:r.published_at}))});
  } catch(error) { return next(error); }
});

router.get('/admin/design-settings', requireAuth, ownerOnly, async (_req,res,next) => {
  try {
    const result = await pool.query(`SELECT scope,draft_config,published_config,updated_at,published_at FROM design_settings ORDER BY scope`);
    return res.json({success:true,settings:result.rows.map(r=>({scope:r.scope,draft:r.draft_config,published:r.published_config,updatedAt:r.updated_at,publishedAt:r.published_at}))});
  } catch(error) { return next(error); }
});

router.put('/admin/design-settings/:scope/draft', requireAuth, ownerOnly, async (req,res,next) => {
  const scope = z.enum(scopes).safeParse(req.params.scope);
  const body = designConfigSchema.safeParse(req.body);
  if (!scope.success || !body.success) return res.status(400).json({success:false,message:'إعدادات التصميم غير صحيحة.'});
  try {
    const result = await pool.query(`INSERT INTO design_settings(scope,draft_config,updated_by,updated_at)
      VALUES($1,$2,$3,NOW()) ON CONFLICT(scope) DO UPDATE SET draft_config=EXCLUDED.draft_config,updated_by=EXCLUDED.updated_by,updated_at=NOW()
      RETURNING scope,draft_config,updated_at`,[scope.data,JSON.stringify(body.data),req.authUser!.id]);
    return res.json({success:true,scope:result.rows[0].scope,draft:result.rows[0].draft_config,updatedAt:result.rows[0].updated_at});
  } catch(error) { return next(error); }
});

router.post('/admin/design-settings/:scope/publish', requireAuth, ownerOnly, async (req,res,next) => {
  const scope = z.enum(scopes).safeParse(req.params.scope);
  if (!scope.success) return res.status(400).json({success:false,message:'نطاق التصميم غير صحيح.'});
  try {
    const result = await pool.query(`UPDATE design_settings SET published_config=draft_config,published_by=$2,published_at=NOW()
      WHERE scope=$1 RETURNING scope,published_config,published_at`,[scope.data,req.authUser!.id]);
    if (!result.rowCount) return res.status(404).json({success:false,message:'لا توجد مسودة لهذا التطبيق.'});
    await pool.query(`INSERT INTO audit_logs(actor_user_id,action,entity_type,entity_id,details) VALUES($1,'design.published','design_settings',NULL,$2)`,[req.authUser!.id,JSON.stringify({scope:scope.data})]);
    return res.json({success:true,scope:result.rows[0].scope,published:result.rows[0].published_config,publishedAt:result.rows[0].published_at});
  } catch(error) { return next(error); }
});

export default router;
