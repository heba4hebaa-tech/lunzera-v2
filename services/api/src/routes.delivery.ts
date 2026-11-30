import { Router } from 'express';
import { randomInt } from 'node:crypto';
import { z } from 'zod';
import { pool } from './db';
import { requireAuth, requireAdmin } from './auth';
import { canViewOrderTracking } from './access.policy';
import { awardLoyaltyForOrder } from './batch3';
import { notifyCustomerAndAdmin, notifyUser, notifyRoles } from './order-notifications';

const router = Router();
router.use(requireAuth);
const courierOnly = (req: any, res: any, next: any) => {
  if (req.authUser?.userType !== 'courier') return res.status(403).json({ success:false, message:'هذه الخدمة مخصصة لحسابات المندوبين.' });
  next();
};
const statusMap: Record<string,string> = { accepted:'accepted', picked_up:'picked_up', out_for_delivery:'out_for_delivery', delivered:'delivered', failed_delivery:'failed_delivery' };

router.get('/admin/couriers', requireAdmin, async (_req,res,next)=>{
  try{
    const rows=await pool.query(`SELECT u.id,u.full_name,u.phone,u.is_active,COUNT(ca.id) FILTER(WHERE ca.status IN ('assigned','accepted','picked_up','out_for_delivery'))::int AS active_jobs
      FROM users u LEFT JOIN courier_assignments ca ON ca.courier_id=u.id
      WHERE u.user_type='courier' GROUP BY u.id ORDER BY u.full_name`);
    return res.json({success:true,couriers:rows.rows.map(r=>({id:r.id,fullName:r.full_name,phone:r.phone,isActive:r.is_active,activeJobs:r.active_jobs}))});
  }catch(error){next(error);}
});

// Admin assigns an order to a courier. Only an authenticated administrator/staff may do this.
router.post('/admin/orders/:id/assign-courier', requireAdmin, async (req,res,next) => {
  const orderId=z.string().uuid().safeParse(req.params.id);
  const body=z.object({courierId:z.string().uuid()}).safeParse(req.body);
  if(!orderId.success || !body.success) return res.status(400).json({success:false,message:'بيانات التعيين غير صحيحة.'});
  const client=await pool.connect();
  try {
    await client.query('BEGIN');
    const order=await client.query(`SELECT id,status FROM orders WHERE id=$1 FOR UPDATE`,[orderId.data]);
    if(!order.rowCount){await client.query('ROLLBACK');return res.status(404).json({success:false,message:'الطلب غير موجود.'});}
    if(!['ready_for_delivery','out_for_delivery'].includes(order.rows[0].status)){
      await client.query('ROLLBACK');return res.status(409).json({success:false,message:'يجب تجهيز الطلب قبل تعيين المندوب.'});
    }
    const courier=await client.query(`SELECT id FROM users WHERE id=$1 AND user_type='courier' AND is_active=TRUE`,[body.data.courierId]);
    if(!courier.rowCount){await client.query('ROLLBACK');return res.status(404).json({success:false,message:'حساب المندوب غير موجود أو غير نشط.'});}
    const active=await client.query(`SELECT id FROM courier_assignments WHERE order_id=$1 AND status IN ('assigned','accepted','picked_up','out_for_delivery') FOR UPDATE`,[orderId.data]);
    if(active.rowCount){await client.query('ROLLBACK');return res.status(409).json({success:false,message:'الطلب مرتبط بمندوب بالفعل. ألغِ التعيين السابق أولاً.'});}
    const assignment=await client.query(`INSERT INTO courier_assignments(order_id,courier_id,status) VALUES($1,$2,'assigned') RETURNING id`,[orderId.data,body.data.courierId]);
    await client.query(`INSERT INTO delivery_events(order_id,courier_id,event_type) VALUES($1,$2,'assigned')`,[orderId.data,body.data.courierId]);
    await client.query(`INSERT INTO audit_logs(actor_user_id,action,entity_type,entity_id,details) VALUES($1,'delivery.courier_assigned','order',$2,$3)`,[req.authUser!.id,orderId.data,JSON.stringify({courierId:body.data.courierId,assignmentId:assignment.rows[0].id})]);
    await client.query('COMMIT');
    void notifyUser(body.data.courierId,'لديك مهمة توصيل جديدة',`تم إسناد طلب جديد إليك (#${orderId.data}). افتح تطبيق المندوب لقبوله.`);
    return res.status(201).json({success:true,assignmentId:assignment.rows[0].id});
  } catch(error:any){await client.query('ROLLBACK');if(error?.code==='23505')return res.status(409).json({success:false,message:'يوجد تعيين نشط لهذا الطلب.'});return next(error);} finally{client.release();}
});

router.get('/courier/jobs', courierOnly, async(req,res,next)=>{
  try{
    const scope=z.enum(['active','completed']).default('active').safeParse(req.query.scope);
    const s=scope.success?scope.data:'active';
    const rows=await pool.query(`SELECT ca.id AS assignment_id,ca.status AS assignment_status,ca.assigned_at,
      o.id AS order_id,o.order_number,o.status AS order_status,o.total_lyd,o.address_snapshot,o.notes,
      u.full_name AS customer_name,u.phone AS customer_phone
      FROM courier_assignments ca JOIN orders o ON o.id=ca.order_id JOIN users u ON u.id=o.customer_id
      WHERE ca.courier_id=$1 AND ca.status IN (${s==='completed'?"'delivered','failed_delivery'":"'assigned','accepted','picked_up','out_for_delivery','arrived'"})
      ORDER BY ca.assigned_at DESC LIMIT 80`,[req.authUser!.id]);
    return res.json({success:true,jobs:rows.rows.map(r=>({assignmentId:r.assignment_id,assignmentStatus:r.assignment_status,assignedAt:r.assigned_at,
      orderId:r.order_id,orderNumber:String(r.order_number),orderStatus:r.order_status,totalLyd:Number(r.total_lyd),
      address:r.address_snapshot,notes:r.notes,customer:{name:r.customer_name,phone:r.customer_phone}}))});
  }catch(error){next(error);}
});

router.get('/courier/stats', courierOnly, async (req, res, next) => {
  try {
    const id = req.authUser!.id;
    const [totals, series] = await Promise.all([
      pool.query(`SELECT
        COUNT(*) FILTER (WHERE ca.status='delivered')::int AS delivered,
        COUNT(*) FILTER (WHERE ca.status IN ('assigned','accepted','picked_up','out_for_delivery','arrived'))::int AS active,
        COUNT(*) FILTER (WHERE ca.status='delivered' AND ca.updated_at >= date_trunc('day',NOW()))::int AS delivered_today,
        COALESCE(SUM(o.courier_fee_lyd) FILTER (WHERE ca.status='delivered'),0) AS handled_value,
        COALESCE(SUM(o.courier_fee_lyd) FILTER (WHERE ca.status='delivered' AND ca.updated_at >= date_trunc('day',NOW())),0) AS today_value
        FROM courier_assignments ca JOIN orders o ON o.id=ca.order_id WHERE ca.courier_id=$1`, [id]),
      pool.query(`SELECT to_char(d,'YYYY-MM-DD') AS day, COUNT(ca.id)::int AS delivered
        FROM generate_series(date_trunc('day',NOW()) - interval '6 days', date_trunc('day',NOW()), interval '1 day') d
        LEFT JOIN courier_assignments ca ON ca.courier_id=$1 AND ca.status='delivered'
          AND ca.updated_at >= d AND ca.updated_at < d + interval '1 day'
        GROUP BY d ORDER BY d`, [id]),
    ]);
    const t = totals.rows[0];
    return res.json({ success: true, stats: {
      delivered: t.delivered, active: t.active, deliveredToday: t.delivered_today,
      handledValueLyd: Number(t.handled_value), todayValueLyd: Number(t.today_value),
      series: series.rows.map(r => ({ day: r.day, delivered: r.delivered })),
    }});
  } catch (error) { next(error); }
});

router.patch('/courier/jobs/:orderId/accept',courierOnly,async(req,res,next)=>{
  try{
    const id=z.string().uuid().safeParse(req.params.orderId);if(!id.success)return res.status(400).json({success:false,message:'معرف الطلب غير صحيح.'});
    const result=await pool.query(`UPDATE courier_assignments SET status='accepted',accepted_at=NOW(),updated_at=NOW()
      WHERE order_id=$1 AND courier_id=$2 AND status='assigned' RETURNING id`,[id.data,req.authUser!.id]);
    if(!result.rowCount)return res.status(409).json({success:false,message:'الطلب غير متاح للقبول.'});
    await pool.query(`INSERT INTO delivery_events(order_id,courier_id,event_type) VALUES($1,$2,'accepted')`,[id.data,req.authUser!.id]);
    void notifyCustomerAndAdmin(id.data,'استلم المندوب طلبك','قام المندوب باستلام طلبك وهو جاهز للخروج للتوصيل.',req.authUser!.id);
    return res.json({success:true,status:'accepted'});
  }catch(error){next(error);}
});

router.patch('/courier/jobs/:orderId/status',courierOnly,async(req,res,next)=>{
  const id=z.string().uuid().safeParse(req.params.orderId);
  const body=z.object({status:z.enum(['picked_up','out_for_delivery','arrived','delivered','failed_delivery']),note:z.string().trim().max(500).optional()}).safeParse(req.body);
  if(!id.success||!body.success)return res.status(400).json({success:false,message:'بيانات الحالة غير صحيحة.'});
  const client=await pool.connect();
  try{
    await client.query('BEGIN');
    const assignment=await client.query(`SELECT id,status FROM courier_assignments WHERE order_id=$1 AND courier_id=$2 AND status IN ('accepted','picked_up','out_for_delivery') FOR UPDATE`,[id.data,req.authUser!.id]);
    if(!assignment.rowCount){await client.query('ROLLBACK');return res.status(404).json({success:false,message:'لا يوجد تكليف نشط لهذا الطلب.'});}
    const order=await client.query(`SELECT status FROM orders WHERE id=$1 FOR UPDATE`,[id.data]);
    const nextStatus=body.data.status;
    const allowed:Record<string,string[]>={accepted:['picked_up'],picked_up:['out_for_delivery'],out_for_delivery:['arrived','delivered','failed_delivery'],arrived:['delivered','failed_delivery']};
    if(!allowed[assignment.rows[0].status]?.includes(nextStatus)) {await client.query('ROLLBACK');return res.status(409).json({success:false,message:'تسلسل حالة التوصيل غير صالح.'});}
    await client.query(`UPDATE courier_assignments SET status=$2,updated_at=NOW() WHERE id=$1`,[assignment.rows[0].id,nextStatus]);
    if (nextStatus==='delivered' || nextStatus==='failed_delivery') await client.query(`UPDATE courier_assignments SET completed_at=NOW() WHERE id=$1`,[assignment.rows[0].id]);
    const orderStatus=(nextStatus==='picked_up'||nextStatus==='arrived')?'out_for_delivery':nextStatus;
    await client.query(`UPDATE orders SET status=$2,updated_at=NOW() WHERE id=$1`,[id.data,orderStatus]);
    if(nextStatus==='picked_up') await client.query(`UPDATE orders SET delivery_otp=$2 WHERE id=$1`,[id.data,String(randomInt(100000,999999))]);
    if(orderStatus!==order.rows[0].status) await client.query(`INSERT INTO order_status_events(order_id,from_status,to_status,actor_user_id,note) VALUES($1,$2,$3,$4,$5)`,[id.data,order.rows[0].status,orderStatus,req.authUser!.id,body.data.note||null]);
    await client.query(`INSERT INTO delivery_events(order_id,courier_id,event_type,note) VALUES($1,$2,$3,$4)`,[id.data,req.authUser!.id,nextStatus,body.data.note||null]);
    await client.query(`INSERT INTO audit_logs(actor_user_id,action,entity_type,entity_id,details) VALUES($1,'delivery.status_changed','order',$2,$3)`,[req.authUser!.id,id.data,JSON.stringify({status:nextStatus,note:body.data.note||null})]);
    if(nextStatus==='delivered' || nextStatus==='failed_delivery') {
      const remaining=await client.query(`SELECT 1 FROM courier_assignments WHERE courier_id=$1 AND status IN ('assigned','accepted','picked_up','out_for_delivery') LIMIT 1`,[req.authUser!.id]);
      if(!remaining.rowCount) await client.query(`DELETE FROM courier_location_updates WHERE courier_id=$1`,[req.authUser!.id]);
    }
    await client.query('COMMIT');
    if(nextStatus==='picked_up') void notifyCustomerAndAdmin(id.data,'الطلب خرج للتوصيل','تم خروج طلبك من المتجر وهو في طريقه إليك — يمكنك تتبع المندوب مباشرة.',req.authUser!.id);
    if(nextStatus==='arrived'){
      void notifyCustomerAndAdmin(id.data,'وصل المندوب لموقعك','وصل مندوب التوصيل إلى موقعك، استعد لاستلام طلبك.',req.authUser!.id);
      void notifyUser(req.authUser!.id,'تم تسجيل وصولك','تم إعلام العميل بوصولك إلى موقع التوصيل.');
    }
    if(nextStatus==='delivered') void notifyRoles(['admin','staff'],'تم تسليم الطلب',`تم تأكيد تسليم الطلب #${id.data} بنجاح.`,req.authUser!.id);
    if(orderStatus==='delivered'){ void awardLoyaltyForOrder(id.data); }
    return res.json({success:true,status:nextStatus,orderStatus});
  }catch(error){await client.query('ROLLBACK');next(error);}finally{client.release();}
});

router.post('/courier/location',courierOnly,async(req,res,next)=>{
  const body=z.object({latitude:z.number().min(-90).max(90),longitude:z.number().min(-180).max(180),heading:z.number().min(0).max(360).optional(),speedMps:z.number().min(0).max(150).optional(),accuracyM:z.number().min(0).max(10000).optional()}).safeParse(req.body);
  if(!body.success)return res.status(400).json({success:false,message:'إحداثيات الموقع غير صحيحة.'});
  try{
    const active=await pool.query(`SELECT 1 FROM courier_assignments WHERE courier_id=$1 AND status IN ('accepted','picked_up','out_for_delivery') LIMIT 1`,[req.authUser!.id]);
    if(!active.rowCount)return res.status(409).json({success:false,message:'لا تتم مشاركة الموقع إلا أثناء وجود مهمة توصيل نشطة.'});
    const p=body.data;
    await pool.query(`INSERT INTO courier_location_updates(courier_id,latitude,longitude,heading,speed_mps,accuracy_m,recorded_at)
      VALUES($1,$2,$3,$4,$5,$6,NOW()) ON CONFLICT(courier_id) DO UPDATE SET latitude=EXCLUDED.latitude,longitude=EXCLUDED.longitude,
      heading=EXCLUDED.heading,speed_mps=EXCLUDED.speed_mps,accuracy_m=EXCLUDED.accuracy_m,recorded_at=NOW()`,
      [req.authUser!.id,p.latitude,p.longitude,p.heading??null,p.speedMps??null,p.accuracyM??null]);
    return res.json({success:true,recordedAt:new Date().toISOString()});
  }catch(error){next(error);}
});

// Customers can only track their own orders; the assigned courier can view the same task.
router.get('/orders/:orderId/tracking',async(req,res,next)=>{
  try{
    const id=z.string().uuid().safeParse(req.params.orderId);if(!id.success)return res.status(400).json({success:false,message:'معرف الطلب غير صحيح.'});
    const order=await pool.query(`SELECT o.id,o.order_number,o.status,o.address_snapshot,o.customer_id,o.created_at,ca.courier_id
      FROM orders o LEFT JOIN courier_assignments ca ON ca.order_id=o.id AND ca.status IN ('assigned','accepted','picked_up','out_for_delivery')
      WHERE o.id=$1 ORDER BY ca.assigned_at DESC LIMIT 1`,[id.data]);
    if(!order.rowCount)return res.status(404).json({success:false,message:'الطلب غير موجود.'});
    const o=order.rows[0];
    if(req.authUser!.userType==='customer' && o.customer_id!==req.authUser!.id)return res.status(403).json({success:false,message:'لا يمكنك متابعة طلب يخص عميلاً آخر.'});
    if(req.authUser!.userType==='courier' && o.courier_id!==req.authUser!.id)return res.status(403).json({success:false,message:'هذا الطلب غير مسند إليك.'});
    if(!canViewOrderTracking(req.authUser!.userType))return res.status(403).json({success:false,message:'غير مصرح.'});
    let location=null;
    if(o.courier_id){const loc=await pool.query(`SELECT latitude,longitude,heading,speed_mps,accuracy_m,recorded_at FROM courier_location_updates WHERE courier_id=$1`,[o.courier_id]);if(loc.rowCount){const l=loc.rows[0];const recordedAt=new Date(l.recorded_at);const ageSeconds=Math.max(0,Math.floor((Date.now()-recordedAt.getTime())/1000));location={latitude:Number(l.latitude),longitude:Number(l.longitude),heading:l.heading==null?null:Number(l.heading),speedMps:l.speed_mps==null?null:Number(l.speed_mps),accuracyM:l.accuracy_m==null?null:Number(l.accuracy_m),recordedAt:l.recorded_at,ageSeconds,isFresh:ageSeconds<=60,availability:ageSeconds<=60?'live':'stale'};}}
    const events=await pool.query(`SELECT event_type,note,created_at FROM delivery_events WHERE order_id=$1 ORDER BY created_at`,[id.data]);
    const statusEvents=await pool.query(`SELECT from_status,to_status,note,created_at FROM order_status_events WHERE order_id=$1 ORDER BY created_at ASC`,[id.data]);
    type TimelineEvent = { type: string; fromStatus?: unknown; toStatus?: unknown; note: unknown; createdAt: unknown };
    const timeline: TimelineEvent[] = [
      ...statusEvents.rows.map(e=>({type:'status',fromStatus:e.from_status,toStatus:e.to_status,note:e.note,createdAt:e.created_at})),
      ...events.rows.filter(e=>['assigned','accepted'].includes(e.event_type)).map(e=>({type:e.event_type,note:e.note,createdAt:e.created_at}))
    ].sort((a,b)=>new Date(a.createdAt as any).getTime()-new Date(b.createdAt as any).getTime());
    if(!timeline.length) timeline.push({type:'status',fromStatus:null,toStatus:o.status,note:'الحالة الحالية (قبل سجل التتبع)',createdAt:o.created_at});
    return res.json({success:true,tracking:{orderId:o.id,orderNumber:String(o.order_number),status:o.status,destination:o.address_snapshot,courierLocation:location,locationStatus:location?location.availability:'unavailable',timeline,events:events.rows.map(e=>({type:e.event_type,note:e.note,createdAt:e.created_at})),pollAfterSeconds:10}});
  }catch(error){next(error);}
});

export default router;
