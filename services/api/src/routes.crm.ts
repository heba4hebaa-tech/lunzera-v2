import { Router } from 'express';
import { createHash } from 'node:crypto';
import type { PoolClient } from 'pg';
import { z } from 'zod';
import { pool } from './db';
import { requireAuth, requireAdmin } from './auth';

const router=Router();
router.use(requireAuth,requireAdmin);
const uuid=z.string().uuid();

router.get('/admin/crm/customers',async(req,res,next)=>{
 try{
  const q=z.object({q:z.string().trim().max(100).optional(),tagId:uuid.optional(),segment:z.string().optional(),page:z.coerce.number().int().min(1).default(1),limit:z.coerce.number().int().min(1).max(100).default(25)}).safeParse(req.query);
  if(!q.success)return res.status(400).json({success:false,message:'معايير البحث غير صحيحة.'});
  const v:any[]=[];const w=["u.user_type='customer'"];
  const seg=buildSegmentFilter(q.data.segment);if(seg)w.push(seg.clause);
  if(q.data.q){v.push(`%${q.data.q}%`);w.push(`(u.full_name ILIKE $${v.length} OR u.phone ILIKE $${v.length} OR u.email ILIKE $${v.length})`)}
  if(q.data.tagId){v.push(q.data.tagId);w.push(`EXISTS(SELECT 1 FROM customer_tag_assignments cta WHERE cta.customer_id=u.id AND cta.tag_id=$${v.length})`)}
  const where=w.join(' AND ');
  const count=await pool.query(`SELECT COUNT(*)::int total FROM users u WHERE ${where}`,v);
  v.push(q.data.limit,q.data.page);
  const rows=await pool.query(`SELECT u.id,u.full_name AS "fullName",u.phone,u.email,u.is_active AS "isActive",u.created_at AS "createdAt",
   COUNT(DISTINCT o.id)::int AS "orderCount",COALESCE(SUM(o.total_lyd) FILTER(WHERE o.status='delivered'),0)::numeric AS "totalSpentLyd",
   COALESCE((SELECT json_agg(json_build_object('id',t.id,'name',t.name,'color',t.color) ORDER BY t.name) FROM customer_tag_assignments a JOIN customer_tags t ON t.id=a.tag_id WHERE a.customer_id=u.id),'[]'::json) tags
   FROM users u LEFT JOIN orders o ON o.customer_id=u.id WHERE ${where}
   GROUP BY u.id ORDER BY u.created_at DESC LIMIT $${v.length-1} OFFSET (($${v.length}-1)*$${v.length-1})`,v);
  res.json({success:true,customers:rows.rows.map(r=>({...r,totalSpentLyd:Number(r.totalSpentLyd)})),pagination:{page:q.data.page,limit:q.data.limit,total:count.rows[0].total}});
 }catch(e){next(e)}
});

router.get('/admin/crm/customers/:id',async(req,res,next)=>{
 const id=uuid.safeParse(req.params.id);if(!id.success)return res.status(400).json({success:false,message:'معرف العميل غير صحيح.'});
 try{
  const c=await pool.query(`SELECT u.id,u.full_name AS "fullName",u.phone,u.email,u.is_active AS "isActive",u.created_at AS "createdAt",
   COUNT(DISTINCT o.id)::int AS "orderCount",COUNT(DISTINCT o.id) FILTER(WHERE o.status='delivered')::int AS "deliveredOrders",
   COALESCE(SUM(o.total_lyd) FILTER(WHERE o.status='delivered'),0)::numeric AS "totalSpentLyd"
   FROM users u LEFT JOIN orders o ON o.customer_id=u.id WHERE u.id=$1 AND u.user_type='customer' GROUP BY u.id`,[id.data]);
  if(!c.rowCount)return res.status(404).json({success:false,message:'العميل غير موجود.'});
  const [orders,tags,notes,tasks,loyalty]=await Promise.all([
   pool.query(`SELECT id,order_number AS "orderNumber",status,total_lyd AS "totalLyd",created_at AS "createdAt" FROM orders WHERE customer_id=$1 ORDER BY created_at DESC LIMIT 30`,[id.data]),
   pool.query(`SELECT t.id,t.name,t.color FROM customer_tags t JOIN customer_tag_assignments a ON a.tag_id=t.id WHERE a.customer_id=$1 ORDER BY t.name`,[id.data]),
   pool.query(`SELECT n.id,n.note_text AS "noteText",u.full_name AS "authorName",n.created_at AS "createdAt" FROM customer_notes n LEFT JOIN users u ON u.id=n.author_user_id WHERE n.customer_id=$1 ORDER BY n.created_at DESC LIMIT 100`,[id.data]),
   pool.query(`SELECT id,title,description,due_at AS "dueAt",status,created_at AS "createdAt" FROM customer_tasks WHERE customer_id=$1 ORDER BY (status='open') DESC,due_at NULLS LAST,created_at DESC LIMIT 100`,[id.data]),
   pool.query(`SELECT balance_points AS "balancePoints",updated_at AS "updatedAt" FROM customer_loyalty_accounts WHERE customer_id=$1`,[id.data])
  ]);
  res.json({success:true,customer:{...c.rows[0],totalSpentLyd:Number(c.rows[0].totalSpentLyd)},orders:orders.rows.map(r=>({...r,totalLyd:Number(r.totalLyd)})),tags:tags.rows,notes:notes.rows,tasks:tasks.rows,loyalty:loyalty.rows[0]||{balancePoints:0}});
 }catch(e){next(e)}
});

router.get('/admin/crm/tags',async(_req,res,next)=>{try{const r=await pool.query(`SELECT t.id,t.name,t.color,COUNT(a.customer_id)::int AS "customerCount" FROM customer_tags t LEFT JOIN customer_tag_assignments a ON a.tag_id=t.id GROUP BY t.id ORDER BY t.name`);res.json({success:true,tags:r.rows})}catch(e){next(e)}});
router.post('/admin/crm/tags',async(req,res,next)=>{
 const p=z.object({name:z.string().trim().min(2).max(60),color:z.string().regex(/^#[0-9A-Fa-f]{6}$/).default('#D5AD63')}).safeParse(req.body);
 if(!p.success)return res.status(400).json({success:false,message:'اسم أو لون التصنيف غير صحيح.'});
 try{const r=await pool.query(`INSERT INTO customer_tags(name,color,created_by) VALUES($1,$2,$3) RETURNING id,name,color`,[p.data.name,p.data.color,req.authUser!.id]);res.status(201).json({success:true,tag:r.rows[0]})}catch(e:any){if(e.code==='23505')return res.status(409).json({success:false,message:'اسم التصنيف مستخدم.'});next(e)}
});
router.post('/admin/crm/customers/:id/tags',async(req,res,next)=>{
 const id=uuid.safeParse(req.params.id),p=z.object({tagId:uuid}).safeParse(req.body);if(!id.success||!p.success)return res.status(400).json({success:false,message:'بيانات التصنيف غير صحيحة.'});
 try{const c=await pool.query(`SELECT id FROM users WHERE id=$1 AND user_type='customer'`,[id.data]);if(!c.rowCount)return res.status(404).json({success:false,message:'العميل غير موجود.'});await pool.query(`INSERT INTO customer_tag_assignments(customer_id,tag_id,assigned_by) VALUES($1,$2,$3) ON CONFLICT DO NOTHING`,[id.data,p.data.tagId,req.authUser!.id]);res.status(201).json({success:true})}catch(e){next(e)}
});
router.delete('/admin/crm/customers/:id/tags/:tagId',async(req,res,next)=>{
 const id=uuid.safeParse(req.params.id),tag=uuid.safeParse(req.params.tagId);if(!id.success||!tag.success)return res.status(400).json({success:false,message:'المعرف غير صحيح.'});
 try{await pool.query(`DELETE FROM customer_tag_assignments WHERE customer_id=$1 AND tag_id=$2`,[id.data,tag.data]);res.json({success:true})}catch(e){next(e)}
});
router.post('/admin/crm/customers/:id/notes',async(req,res,next)=>{
 const id=uuid.safeParse(req.params.id),p=z.object({noteText:z.string().trim().min(1).max(3000)}).safeParse(req.body);if(!id.success||!p.success)return res.status(400).json({success:false,message:'الملاحظة غير صحيحة.'});
 try{const r=await pool.query(`INSERT INTO customer_notes(customer_id,author_user_id,note_text) SELECT $1,$2,$3 WHERE EXISTS(SELECT 1 FROM users WHERE id=$1 AND user_type='customer') RETURNING id,note_text AS "noteText",created_at AS "createdAt"`,[id.data,req.authUser!.id,p.data.noteText]);if(!r.rowCount)return res.status(404).json({success:false,message:'العميل غير موجود.'});res.status(201).json({success:true,note:r.rows[0]})}catch(e){next(e)}
});
router.post('/admin/crm/customers/:id/tasks',async(req,res,next)=>{
 const id=uuid.safeParse(req.params.id),p=z.object({title:z.string().trim().min(2).max(180),description:z.string().max(2000).optional(),dueAt:z.string().datetime().optional().nullable()}).safeParse(req.body);if(!id.success||!p.success)return res.status(400).json({success:false,message:'بيانات المهمة غير صحيحة.'});
 try{const r=await pool.query(`INSERT INTO customer_tasks(customer_id,title,description,due_at,created_by) SELECT $1,$2,$3,$4,$5 WHERE EXISTS(SELECT 1 FROM users WHERE id=$1 AND user_type='customer') RETURNING id,title,description,due_at AS "dueAt",status`,[id.data,p.data.title,p.data.description||null,p.data.dueAt||null,req.authUser!.id]);if(!r.rowCount)return res.status(404).json({success:false,message:'العميل غير موجود.'});res.status(201).json({success:true,task:r.rows[0]})}catch(e){next(e)}
});
router.patch('/admin/crm/tasks/:id',async(req,res,next)=>{
 const id=uuid.safeParse(req.params.id),p=z.object({status:z.enum(['open','done','cancelled'])}).safeParse(req.body);if(!id.success||!p.success)return res.status(400).json({success:false,message:'بيانات المهمة غير صحيحة.'});
 try{const r=await pool.query(`UPDATE customer_tasks SET status=$2,updated_at=NOW(),completed_at=CASE WHEN $2='done' THEN NOW() ELSE NULL END WHERE id=$1 RETURNING id,status`,[id.data,p.data.status]);if(!r.rowCount)return res.status(404).json({success:false,message:'المهمة غير موجودة.'});res.json({success:true,task:r.rows[0]})}catch(e){next(e)}
});
router.post('/admin/crm/customers/:id/loyalty/adjust',async(req,res,next)=>{
 const id=uuid.safeParse(req.params.id),p=z.object({points:z.number().int().min(-100000).max(100000).refine(v=>v!==0),reason:z.string().trim().min(3).max(240)}).safeParse(req.body);
 const idempotencyKey=req.header('x-idempotency-key')?.trim();
 if(!id.success||!p.success)return res.status(400).json({success:false,message:'بيانات النقاط غير صحيحة.'});
 if(!idempotencyKey||idempotencyKey.length<8||idempotencyKey.length>128||!/^[A-Za-z0-9._:-]+$/.test(idempotencyKey)){
  return res.status(400).json({success:false,message:'أرسل مفتاح تكرار صالحاً في ترويسة X-Idempotency-Key.'});
 }
 const fingerprint=createHash('sha256').update(JSON.stringify({points:p.data.points,reason:p.data.reason})).digest('hex');
 let client: PoolClient | undefined;
 try{
  client=await pool.connect();
  await client.query('BEGIN');
  const c=await client.query(`SELECT id FROM users WHERE id=$1 AND user_type='customer' FOR UPDATE`,[id.data]);
  if(!c.rowCount){await client.query('ROLLBACK');return res.status(404).json({success:false,message:'العميل غير موجود.'})}
  const previous=await client.query(`SELECT points,reason,balance_after,request_fingerprint FROM customer_loyalty_transactions WHERE customer_id=$1 AND idempotency_key=$2 LIMIT 1`,[id.data,idempotencyKey]);
  if(previous.rowCount){
   await client.query('COMMIT');
   if(previous.rows[0].request_fingerprint!==fingerprint){
    return res.status(409).json({success:false,message:'مفتاح التكرار مستخدم لعملية مختلفة.'});
   }
   return res.json({success:true,duplicate:true,balancePoints:Number(previous.rows[0].balance_after)});
  }
  await client.query(`INSERT INTO customer_loyalty_accounts(customer_id,balance_points) VALUES($1,0) ON CONFLICT(customer_id) DO NOTHING`,[id.data]);
  const a=await client.query(`SELECT balance_points FROM customer_loyalty_accounts WHERE customer_id=$1 FOR UPDATE`,[id.data]);
  const before=Number(a.rows[0].balance_points),after=before+p.data.points;
  if(after<0){await client.query('ROLLBACK');return res.status(409).json({success:false,message:'لا يمكن أن يصبح رصيد النقاط سالباً.'})}
  await client.query(`UPDATE customer_loyalty_accounts SET balance_points=$2,updated_at=NOW() WHERE customer_id=$1`,[id.data,after]);
  await client.query(`INSERT INTO customer_loyalty_transactions(customer_id,actor_user_id,points,reason,balance_after,idempotency_key,request_fingerprint) VALUES($1,$2,$3,$4,$5,$6,$7)`,[id.data,req.authUser!.id,p.data.points,p.data.reason,after,idempotencyKey,fingerprint]);
  await client.query(`INSERT INTO audit_logs(actor_user_id,action,entity_type,entity_id,details) VALUES($1,'crm.loyalty_adjusted','customer',$2,$3)`,[req.authUser!.id,id.data,JSON.stringify({points:p.data.points,reason:p.data.reason,balanceBefore:before,balanceAfter:after,idempotencyKey})]);
  await client.query('COMMIT');
  res.json({success:true,duplicate:false,balancePoints:after});
 }catch(e){if(client){try{await client.query('ROLLBACK')}catch{/* preserve the original error */}}next(e)}finally{client?.release()}
});
// M5: dynamic customer segments -------------------------------------------
import { SEGMENT_KEYS, buildSegmentFilter, isSegmentKey } from './segments.policy';

router.get('/admin/crm/segments',async(_req,res,next)=>{
 try{
  const counts=await Promise.all(SEGMENT_KEYS.map(async(key)=>{
   const filter=buildSegmentFilter(key)!;
   const r=await pool.query(`SELECT COUNT(*)::int AS count FROM users u WHERE u.user_type='customer' AND ${filter.clause}`,filter.params);
   return {segment:key,count:r.rows[0].count};
  }));
  res.json({success:true,segments:counts});
 }catch(e){next(e)}
});

router.get('/admin/crm/customers/by-segment',async(req,res,next)=>{
 const key=req.query.segment;if(!isSegmentKey(key))return res.status(400).json({success:false,message:'شريحة غير صحيحة.'});
 try{
  const filter=buildSegmentFilter(key)!;
  const q=z.object({page:z.coerce.number().int().min(1).default(1),limit:z.coerce.number().int().min(1).max(100).default(25)}).parse(req.query);
  const v=[...filter.params];
  const total=(await pool.query(`SELECT COUNT(*)::int total FROM users u WHERE u.user_type='customer' AND ${filter.clause}`,v)).rows[0].total;
  v.push(q.limit,q.page);
  const rows=await pool.query(`SELECT u.id,u.full_name AS "fullName",u.phone,u.email,u.created_at AS "createdAt" FROM users u WHERE u.user_type='customer' AND ${filter.clause} ORDER BY u.created_at DESC LIMIT $${v.length-1} OFFSET (($${v.length}-1)*$${v.length-1})`,v);
  res.json({success:true,customers:rows.rows,pagination:{page:q.page,limit:q.limit,total}});
 }catch(e){next(e)}
});

export default router;
