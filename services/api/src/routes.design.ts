import { Router } from 'express';
import { z } from 'zod';
import { pool } from './db';
import { designConfigSchema } from './design.policy';
import { requireAuth } from './auth';
import { cacheGet, cacheSet, cacheInvalidate } from './cache';

const router = Router();
const ownerOnly = (req:any,res:any,next:any) => req.authUser?.userType === 'admin' ? next() : res.status(403).json({success:false,message:'إدارة ونشر التصميم متاحان لمدير النظام فقط.'});
const scopes = ['global','customer','admin','courier','web'] as const;

// Public clients can only read the published theme; drafts are never exposed here.
router.get('/design-settings', async (_req,res,next) => {
  try {
    const cached=await cacheGet<unknown[]>('design-settings:published');
    if(cached) return res.json({success:true,settings:cached});
    const result = await pool.query(`SELECT scope,published_config,updated_at,published_at FROM design_settings ORDER BY scope`);
    const settings=result.rows.map(r=>({scope:r.scope,config:r.published_config,updatedAt:r.updated_at,publishedAt:r.published_at}));
    await cacheSet('design-settings:published',settings,60_000);
    return res.json({success:true,settings});
  } catch(error) { return next(error); }
});

// W11 + U6: export full design settings (all scopes, drafts + published + custom templates).
router.get('/admin/design-settings/export', requireAuth, ownerOnly, async (_req,res,next) => {
  try {
    const result = await pool.query(`SELECT scope,draft_config,published_config,updated_at,published_at FROM design_settings ORDER BY scope`);
    const payload={version:'0.94.0',kind:'lunzera-design-export',exportedAt:new Date().toISOString(),scopes:result.rows.map(r=>({scope:r.scope,draft:r.draft_config,published:r.published_config}))};
    return res.json({success:true,...payload});
  } catch(error) { return next(error); }
});

// W11: import design settings (validated per scope; cap custom templates matches design.policy).
router.post('/admin/design-settings/import', requireAuth, ownerOnly, async (req,res,next) => {
  const body = z.object({scopes:z.array(z.object({scope:z.enum(scopes),draft:designConfigSchema.optional(),published:designConfigSchema.optional()})).min(1).max(scopes.length)}).safeParse(req.body);
  if (!body.success) return res.status(400).json({success:false,message:'ملف الاستيراد غير صحيح.',errors:body.error.flatten()});
  try {
    for(const s of body.data.scopes){
      const draft=s.draft?JSON.stringify(s.draft):null;const published=s.published?JSON.stringify(s.published):null;
      await pool.query(`INSERT INTO design_settings(scope,draft_config,published_config,updated_by,updated_at)
        VALUES($1,COALESCE($2::jsonb,(SELECT draft_config FROM design_settings WHERE scope=$1),'{}'::jsonb),COALESCE($3::jsonb,(SELECT published_config FROM design_settings WHERE scope=$1),'{}'::jsonb),$4,NOW())
        ON CONFLICT(scope) DO UPDATE SET draft_config=COALESCE($2::jsonb,design_settings.draft_config),published_config=COALESCE($3::jsonb,design_settings.published_config),updated_by=$4,updated_at=NOW()`,
        [s.scope,draft,published,req.authUser!.id]);
    }
    await pool.query(`INSERT INTO audit_logs(actor_user_id,action,entity_type,entity_id,details) VALUES($1,'design.imported','design_settings',NULL,$2)`,[req.authUser!.id,JSON.stringify({scopes:body.data.scopes.map(s=>s.scope)})]);
    await cacheInvalidate('design-settings:');
    return res.json({success:true,imported:body.data.scopes.length});
  } catch(error) { return next(error); }
});

// U6: Figma/W3C design-tokens export of the published theme for designers.
router.get('/design-settings/tokens', async (_req,res,next) => {
  try {
    const result = await pool.query(`SELECT scope,published_config FROM design_settings ORDER BY scope`);
    const tokens:Record<string,unknown>={$schema:'https://design-tokens.github.io/community-group/format/',name:'LUNZERA',version:'0.94.0',scopes:{}};
    const scopesOut=tokens.scopes as Record<string,unknown>;
    for(const r of result.rows){
      const c=(r.published_config||{}) as Record<string,unknown>;
      scopesOut[r.scope]={
        color:Object.fromEntries(['primary','accent','surface','muted','success','warning','danger','background','text'].filter(k=>c[k]!==undefined).map(k=>[k,{type:'color',value:String(c[k])}])),
        radius:{card:{type:'dimension',value:String(c.radius??c.radiusCard??'16px')}},
      };
    }
    return res.json({success:true,tokens});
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
