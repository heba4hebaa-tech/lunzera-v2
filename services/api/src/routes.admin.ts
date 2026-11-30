import { Router } from 'express';
import { z } from 'zod';
import bcrypt from 'bcryptjs';
import { pool } from './db';
import { requireAuth, requireAdmin } from './auth';
import { canTransitionOrderStatus } from './access.policy';
import { awardLoyaltyForOrder } from './batch3';
import { notifyRoles, notifyUser } from './order-notifications';

const router = Router();
router.use(requireAuth, requireAdmin);

router.get('/admin/dashboard', async (req, res, next) => {
  try {
    const [orders, sales, customers, products, lowStock, recent, series, statuses] = await Promise.all([
      pool.query(`SELECT COUNT(*)::int AS total,
        COUNT(*) FILTER (WHERE status='pending')::int AS pending,
        COUNT(*) FILTER (WHERE status IN ('confirmed','preparing','ready_for_delivery','out_for_delivery'))::int AS processing,
        COUNT(*) FILTER (WHERE status='delivered')::int AS delivered,
        COUNT(*) FILTER (WHERE status='cancelled')::int AS cancelled
        FROM orders`),
      pool.query(`SELECT COALESCE(SUM(total_lyd) FILTER (WHERE status='delivered'),0) AS revenue,
        COALESCE(SUM(total_lyd) FILTER (WHERE created_at >= date_trunc('month',NOW()) AND status <> 'cancelled'),0) AS month_value,
        COUNT(*) FILTER (WHERE created_at >= date_trunc('day',NOW()))::int AS today_orders
        FROM orders`),
      pool.query(`SELECT COUNT(*)::int AS total FROM users WHERE user_type='customer' AND is_active=TRUE`),
      pool.query(`SELECT COUNT(*)::int AS total FROM products WHERE is_active=TRUE`),
      pool.query(`SELECT COUNT(*)::int AS total FROM product_variants WHERE is_active=TRUE AND stock_quantity <= 5`),
      pool.query(`SELECT o.id,o.order_number,o.status,o.total_lyd,o.created_at,u.full_name AS customer_name
        FROM orders o JOIN users u ON u.id=o.customer_id ORDER BY o.created_at DESC LIMIT 8`),
      pool.query(`SELECT to_char(d,'YYYY-MM-DD') AS day,
        COALESCE(SUM(o.total_lyd) FILTER (WHERE o.status<>'cancelled'),0) AS revenue,
        COUNT(o.id)::int AS orders
        FROM generate_series(date_trunc('day',NOW()) - interval '6 days', date_trunc('day',NOW()), interval '1 day') d
        LEFT JOIN orders o ON o.created_at >= d AND o.created_at < d + interval '1 day'
        GROUP BY d ORDER BY d`),
      pool.query(`SELECT status, COUNT(*)::int AS n FROM orders GROUP BY status`)
    ]);
    return res.json({ success: true, dashboard: {
      orders: orders.rows[0], sales: {
        deliveredRevenueLyd: Number(sales.rows[0].revenue),
        monthOrderValueLyd: Number(sales.rows[0].month_value),
        todayOrders: sales.rows[0].today_orders
      }, customers: customers.rows[0].total, activeProducts: products.rows[0].total,
      lowStockVariants: lowStock.rows[0].total,
      salesSeries: series.rows.map(r => ({ day: r.day, revenue: Number(r.revenue), orders: r.orders })),
      orderStatuses: statuses.rows.reduce((acc:any, r:any) => { acc[r.status] = r.n; return acc; }, {}),
      recentOrders: recent.rows.map(r => ({ id:r.id, orderNumber:r.order_number,
        status:r.status, totalLyd:Number(r.total_lyd), createdAt:r.created_at, customerName:r.customer_name }))
    }});
  } catch (error) { return next(error); }
});

router.get('/admin/orders', async (req, res, next) => {
  try {
    const query = z.object({ status:z.string().max(30).optional(), q:z.string().trim().max(100).optional(), page:z.coerce.number().int().min(1).default(1), limit:z.coerce.number().int().min(1).max(100).default(25) }).safeParse(req.query);
    if (!query.success) return res.status(400).json({success:false,message:'معايير البحث غير صحيحة.'});
    const {status,q,page,limit}=query.data; const values:any[]=[]; const where:string[]=[];
    if(status){values.push(status);where.push(`o.status=$${values.length}`);}
    if(q){values.push(`%${q}%`);where.push(`(u.full_name ILIKE $${values.length} OR o.order_number::text ILIKE $${values.length} OR u.phone ILIKE $${values.length})`);}
    const clause=where.length?`WHERE ${where.join(' AND ')}`:'';
    const count=await pool.query(`SELECT COUNT(*)::int AS total FROM orders o JOIN users u ON u.id=o.customer_id ${clause}`,values);
    const rows=await pool.query(`SELECT o.id,o.order_number,o.status,o.payment_status,o.payment_method,o.total_lyd,o.created_at,o.delivery_window,u.full_name AS customer_name,u.phone
      FROM orders o JOIN users u ON u.id=o.customer_id ${clause} ORDER BY o.created_at DESC LIMIT $${values.length+1} OFFSET $${values.length+2}`,[...values,limit,(page-1)*limit]);
    return res.json({success:true,orders:rows.rows.map(r=>({...r,totalLyd:Number(r.total_lyd),orderNumber:String(r.order_number),createdAt:r.created_at,customerName:r.customer_name})),pagination:{page,limit,total:count.rows[0].total,pages:Math.ceil(count.rows[0].total/limit)}});
  } catch(error){return next(error);}
});

router.get('/admin/orders/:id', async(req,res,next)=>{
  try{
    const id=z.string().uuid().safeParse(req.params.id); if(!id.success)return res.status(400).json({success:false,message:'معرف الطلب غير صحيح.'});
    const order=await pool.query(`SELECT o.*,u.full_name AS customer_name,u.phone,u.email FROM orders o JOIN users u ON u.id=o.customer_id WHERE o.id=$1`,[id.data]);
    if(!order.rowCount)return res.status(404).json({success:false,message:'الطلب غير موجود.'});
    const items=await pool.query(`SELECT product_name_snapshot,quantity,unit_price_lyd,line_total_lyd FROM order_items WHERE order_id=$1`,[id.data]);
    const r=order.rows[0];
    return res.json({success:true,order:{id:r.id,orderNumber:String(r.order_number),status:r.status,paymentStatus:r.payment_status,paymentMethod:r.payment_method,subtotalLyd:Number(r.subtotal_lyd),deliveryFeeLyd:Number(r.delivery_fee_lyd),discountLyd:Number(r.discount_lyd),totalLyd:Number(r.total_lyd),createdAt:r.created_at,customer:{name:r.customer_name,phone:r.phone,email:r.email},address:r.address_snapshot,notes:r.notes,adminNotes:r.admin_notes,items:items.rows.map(i=>({name:i.product_name_snapshot,quantity:Number(i.quantity),unitPriceLyd:Number(i.unit_price_lyd),lineTotalLyd:Number(i.line_total_lyd)}))}});
  }catch(error){return next(error);}
});

router.patch('/admin/orders/:id/status',async(req,res,next)=>{
  const id=z.string().uuid().safeParse(req.params.id);
  const body=z.object({status:z.enum(['confirmed','preparing','ready_for_delivery','out_for_delivery','delivered','cancelled','failed_delivery']),adminNotes:z.string().max(2000).optional()}).safeParse(req.body);
  if(!id.success||!body.success)return res.status(400).json({success:false,message:'بيانات تحديث الطلب غير صحيحة.'});
  const client=await pool.connect();
  try{
    await client.query('BEGIN');
    const current=await client.query('SELECT status FROM orders WHERE id=$1 FOR UPDATE',[id.data]);
    if(!current.rowCount){await client.query('ROLLBACK');return res.status(404).json({success:false,message:'الطلب غير موجود.'});}
    const oldStatus=current.rows[0].status; const newStatus=body.data.status;
    if(!canTransitionOrderStatus(oldStatus,newStatus)){await client.query('ROLLBACK');return res.status(409).json({success:false,message:`لا يمكن تغيير حالة الطلب من ${oldStatus} إلى ${newStatus}.`});}
    if (newStatus === 'cancelled') {
      const lines = await client.query(`SELECT product_id,variant_id,quantity FROM order_items WHERE order_id=$1 AND variant_id IS NOT NULL`,[id.data]);
      for (const line of lines.rows) {
        const stock = await client.query(`SELECT stock_quantity FROM product_variants WHERE id=$1 FOR UPDATE`,[line.variant_id]);
        if (stock.rowCount) {
          const before = Number(stock.rows[0].stock_quantity);
          const after = before + Number(line.quantity);
          await client.query(`UPDATE product_variants SET stock_quantity=$2 WHERE id=$1`,[line.variant_id,after]);
          await client.query(`INSERT INTO stock_movements(product_id,variant_id,movement_type,quantity,before_quantity,after_quantity,reason,reference_type,reference_id,actor_user_id)
            VALUES($1,$2,'return',$3,$4,$5,'إرجاع مخزون بسبب إلغاء الطلب','order',$6,$7)`,
            [line.product_id,line.variant_id,Number(line.quantity),before,after,id.data,req.authUser!.id]);
        }
      }
    }
    await client.query(`UPDATE orders SET status=$2::text,admin_notes=COALESCE($3,admin_notes),updated_at=NOW(),cancelled_at=CASE WHEN $2::text='cancelled' THEN NOW() ELSE cancelled_at END WHERE id=$1`,[id.data,newStatus,body.data.adminNotes||null]);
    await client.query(`INSERT INTO order_status_events(order_id,from_status,to_status,actor_user_id,note) VALUES($1,$2,$3,$4,$5)`,[id.data,oldStatus,newStatus,req.authUser!.id,body.data.adminNotes||null]);
    await client.query(`INSERT INTO audit_logs(actor_user_id,action,entity_type,entity_id,details) VALUES($1,'order.status_changed','order',$2,$3)`,[req.authUser!.id,id.data,JSON.stringify({from:oldStatus,to:newStatus})]);
    await client.query('COMMIT');
    if(newStatus==='ready_for_delivery'){
      // Auto-assign the least busy available courier so the job appears in their app immediately.
      try{
        const loads=await pool.query(`SELECT ca.courier_id, COUNT(*)::int AS n FROM courier_assignments ca
          WHERE ca.status IN ('assigned','accepted','picked_up','out_for_delivery','arrived') GROUP BY ca.courier_id`);
        const busy=new Map<string,number>(); for(const r of loads.rows) busy.set(r.courier_id,Number(r.n)||0);
        const cs=await pool.query("SELECT id FROM users WHERE user_type='courier' AND is_active=TRUE");
        const pick=cs.rows.map((r:any)=>({id:r.id as string,n:busy.get(r.id)||0})).sort((a,b)=>a.n-b.n)[0];
        if(pick){
          const ins=await pool.query(`INSERT INTO courier_assignments(order_id,courier_id,status)
            SELECT $1,$2,'assigned' WHERE NOT EXISTS (SELECT 1 FROM courier_assignments WHERE order_id=$1 AND status IN ('assigned','accepted','picked_up','out_for_delivery','arrived')) RETURNING id`,[id.data,pick.id]);
          if(ins.rowCount){
            await pool.query("INSERT INTO delivery_events(order_id,courier_id,event_type) VALUES($1,$2,'assigned')",[id.data,pick.id]);
            void notifyUser(pick.id,'طلب جاهز للتوصيل',`الطلب #${id.data} جاهز — افتح التطبيق لقبول المهمة.`);
          }
        }else{
          void notifyRoles(['admin','staff'],'لا يوجد مندوب متاح',`الطلب #${id.data} جاهز لكن لا يوجد مندوب نشط لقبوله.`);
        }
      }catch(e){ console.error('auto-assign failed', e instanceof Error?e.message:e); }
    }
    if(newStatus==='delivered'){ void awardLoyaltyForOrder(id.data); }
    return res.json({success:true,status:newStatus});
  }catch(error){await client.query('ROLLBACK');return next(error);}finally{client.release();}
});

router.patch('/admin/orders/:id/payment',async(req,res,next)=>{
  try{
    const id=z.string().uuid().safeParse(req.params.id);const body=z.object({paymentStatus:z.enum(['unpaid','paid','refunded','failed'])}).safeParse(req.body);
    if(!id.success||!body.success)return res.status(400).json({success:false,message:'بيانات الدفع غير صحيحة.'});
    const result=await pool.query(`UPDATE orders SET payment_status=$2,updated_at=NOW() WHERE id=$1 RETURNING id`,[id.data,body.data.paymentStatus]);
    if(!result.rowCount)return res.status(404).json({success:false,message:'الطلب غير موجود.'});
    await pool.query(`INSERT INTO audit_logs(actor_user_id,action,entity_type,entity_id,details) VALUES($1,'order.payment_changed','order',$2,$3)`,[req.authUser!.id,id.data,JSON.stringify({paymentStatus:body.data.paymentStatus})]);
    return res.json({success:true});
  }catch(error){return next(error);}
});

router.get('/admin/customers',async(req,res,next)=>{
  try{
    const q=z.object({q:z.string().trim().max(100).optional(),page:z.coerce.number().int().min(1).default(1),limit:z.coerce.number().int().min(1).max(100).default(25)}).safeParse(req.query);
    if(!q.success)return res.status(400).json({success:false,message:'معايير البحث غير صحيحة.'});
    const values:any[]=[];let clause="WHERE u.user_type='customer'";
    if(q.data.q){values.push(`%${q.data.q}%`);clause+=` AND (u.full_name ILIKE $1 OR u.phone ILIKE $1 OR u.email ILIKE $1)`;}
    const count=await pool.query(`SELECT COUNT(*)::int AS total FROM users u ${clause}`,values);
    const rows=await pool.query(`SELECT u.id,u.full_name,u.phone,u.email,u.is_active,u.created_at,COUNT(o.id)::int AS order_count,COALESCE(SUM(o.total_lyd) FILTER(WHERE o.status='delivered'),0) AS spent
      FROM users u LEFT JOIN orders o ON o.customer_id=u.id ${clause} GROUP BY u.id ORDER BY u.created_at DESC LIMIT $${values.length+1} OFFSET $${values.length+2}`,[...values,q.data.limit,(q.data.page-1)*q.data.limit]);
    return res.json({success:true,customers:rows.rows.map(r=>({id:r.id,fullName:r.full_name,phone:r.phone,email:r.email,isActive:r.is_active,createdAt:r.created_at,orderCount:r.order_count,totalSpentLyd:Number(r.spent)})),pagination:{page:q.data.page,limit:q.data.limit,total:count.rows[0].total}});
  }catch(error){return next(error);}
});

router.get('/admin/customers/:id',async(req,res,next)=>{
  try{
    const id=z.string().uuid().safeParse(req.params.id);
    if(!id.success)return res.status(400).json({success:false,message:'معرف العميل غير صحيح.'});
    const customer=await pool.query(`SELECT u.id,u.full_name,u.phone,u.email,u.is_active,u.created_at,
      COUNT(o.id)::int AS order_count,
      COUNT(o.id) FILTER(WHERE o.status='delivered')::int AS delivered_orders,
      COALESCE(SUM(o.total_lyd) FILTER(WHERE o.status='delivered'),0) AS spent
      FROM users u LEFT JOIN orders o ON o.customer_id=u.id
      WHERE u.id=$1 AND u.user_type='customer' GROUP BY u.id`,[id.data]);
    if(!customer.rowCount)return res.status(404).json({success:false,message:'العميل غير موجود.'});
    const orders=await pool.query(`SELECT id,order_number,status,payment_status,total_lyd,created_at
      FROM orders WHERE customer_id=$1 ORDER BY created_at DESC LIMIT 30`,[id.data]);
    const c=customer.rows[0];
    return res.json({success:true,customer:{id:c.id,fullName:c.full_name,phone:c.phone,email:c.email,isActive:c.is_active,createdAt:c.created_at,orderCount:c.order_count,deliveredOrders:c.delivered_orders,totalSpentLyd:Number(c.spent)},orders:orders.rows.map(o=>({id:o.id,orderNumber:String(o.order_number),status:o.status,paymentStatus:o.payment_status,totalLyd:Number(o.total_lyd),createdAt:o.created_at}))});
  }catch(error){return next(error);}
});

router.get('/admin/inventory',async(_req,res,next)=>{
  try{
    const rows=await pool.query(`SELECT pv.id AS variant_id,pv.sku,pv.color_name,pv.size_name,pv.stock_quantity,pv.is_active,p.id AS product_id,p.name_ar,p.price_lyd
      FROM product_variants pv JOIN products p ON p.id=pv.product_id ORDER BY p.name_ar,pv.color_name,pv.size_name`);
    return res.json({success:true,items:rows.rows.map(r=>({variantId:r.variant_id,productId:r.product_id,productName:r.name_ar,sku:r.sku,color:r.color_name,size:r.size_name,stock:Number(r.stock_quantity),priceLyd:r.price_lyd==null?null:Number(r.price_lyd),isActive:r.is_active}))});
  }catch(error){return next(error);}
});

router.post('/admin/inventory/:variantId/adjust',async(req,res,next)=>{
  const id=z.string().uuid().safeParse(req.params.variantId);
  const body=z.object({quantity:z.number().finite().min(0).max(1000000),reason:z.string().trim().min(3).max(240)}).safeParse(req.body);
  if(!id.success||!body.success)return res.status(400).json({success:false,message:'بيانات تعديل المخزون غير صحيحة.'});
  const client=await pool.connect();
  try{
    await client.query('BEGIN');
    const row=await client.query(`SELECT pv.product_id,pv.stock_quantity FROM product_variants pv WHERE pv.id=$1 FOR UPDATE`,[id.data]);
    if(!row.rowCount){await client.query('ROLLBACK');return res.status(404).json({success:false,message:'متغير المنتج غير موجود.'});}
    const before=Number(row.rows[0].stock_quantity),after=body.data.quantity,delta=after-before;
    await client.query('UPDATE product_variants SET stock_quantity=$2 WHERE id=$1',[id.data,after]);
    await client.query(`INSERT INTO stock_movements(product_id,variant_id,movement_type,quantity,before_quantity,after_quantity,reason,actor_user_id)
      VALUES($1,$2,'adjustment',$3,$4,$5,$6,$7)`,[row.rows[0].product_id,id.data,delta,before,after,body.data.reason,req.authUser!.id]);
    await client.query(`INSERT INTO audit_logs(actor_user_id,action,entity_type,entity_id,details) VALUES($1,'inventory.adjusted','product_variant',$2,$3)`,[req.authUser!.id,id.data,JSON.stringify({before,after,reason:body.data.reason})]);
    await client.query('COMMIT');return res.json({success:true,before,after});
  }catch(error){await client.query('ROLLBACK');return next(error);}finally{client.release();}
});

router.get('/admin/staff',async(_req,res,next)=>{
  try{
    const rows=await pool.query(`SELECT id,full_name,phone,email,user_type,is_active,created_at FROM users WHERE user_type IN ('admin','staff','courier') ORDER BY created_at DESC`);
    return res.json({success:true,staff:rows.rows.map(r=>({id:r.id,fullName:r.full_name,phone:r.phone,email:r.email,userType:r.user_type,isActive:r.is_active,createdAt:r.created_at}))});
  }catch(error){return next(error);}
});

router.post('/admin/staff',async(req,res,next)=>{
  try{
    if(req.authUser?.userType!=='admin')return res.status(403).json({success:false,message:'إنشاء حسابات الموظفين متاح لمالك النظام فقط.'});
    const body=z.object({fullName:z.string().trim().min(2).max(160),phone:z.string().trim().min(7).max(32).optional(),email:z.string().email().optional(),password:z.string().min(10).max(72),userType:z.enum(['staff','courier'])}).refine(v=>!!v.phone||!!v.email).safeParse(req.body);
    if(!body.success)return res.status(400).json({success:false,message:'بيانات الموظف غير صحيحة.'});
    const hash=await bcrypt.hash(body.data.password,12);
    const result=await pool.query(`INSERT INTO users(full_name,phone,email,password_hash,user_type) VALUES($1,$2,$3,$4,$5) RETURNING id`,[body.data.fullName,body.data.phone||null,body.data.email?.toLowerCase()||null,hash,body.data.userType]);
    return res.status(201).json({success:true,id:result.rows[0].id});
  }catch(error:any){if(error?.code==='23505')return res.status(409).json({success:false,message:'رقم الهاتف أو البريد مستخدم بالفعل.'});return next(error);}
});

router.put('/admin/staff/:id',async(req,res,next)=>{
  try{
    if(req.authUser?.userType!=='admin')return res.status(403).json({success:false,message:'تعديل الموظفين متاح لمدير النظام فقط.'});
    const id=z.string().uuid().safeParse(req.params.id);
    const b=z.object({fullName:z.string().trim().min(2).max(160).optional(),phone:z.string().trim().min(7).max(32).optional().nullable(),email:z.string().email().optional().nullable(),userType:z.enum(['admin','staff','courier']).optional(),isActive:z.boolean().optional(),storeId:z.string().uuid().optional().nullable()}).safeParse(req.body);
    if(!id.success||!b.success)return res.status(400).json({success:false,message:'بيانات الموظف غير صحيحة.'});
    const d=b.data;
    const r=await pool.query(`UPDATE users SET full_name=COALESCE($2,full_name),phone=COALESCE($3,phone),email=COALESCE($4,email),user_type=COALESCE($5,user_type),is_active=COALESCE($6,is_active),store_id=COALESCE($7,store_id) WHERE id=$1 AND user_type IN ('admin','staff','courier') RETURNING id`,
      [id.data,d.fullName??null,d.phone??null,d.email??null,d.userType??null,d.isActive??null,d.storeId??null]);
    if(!r.rowCount)return res.status(404).json({success:false,message:'الموظف غير موجود.'});
    return res.json({success:true});
  }catch(error:any){if(error?.code==='23505')return res.status(409).json({success:false,message:'الهاتف أو البريد مستخدم.'});return next(error);}
});
router.put('/admin/staff/:id/password',async(req,res,next)=>{
  try{
    if(req.authUser?.userType!=='admin')return res.status(403).json({success:false,message:'تغيير كلمة مرور الموظفين متاح لمدير النظام فقط.'});
    const id=z.string().uuid().safeParse(req.params.id);
    const b=z.object({newPassword:z.string().min(10).max(72)}).safeParse(req.body);
    if(!id.success||!b.success)return res.status(400).json({success:false,message:'كلمة المرور يجب أن تكون 10 أحرف على الأقل.'});
    const hash=await bcrypt.hash(b.data.newPassword,12);
    const r=await pool.query("UPDATE users SET password_hash=$2, token_version=token_version+1 WHERE id=$1 AND user_type IN ('admin','staff','courier') RETURNING id",[id.data,hash]);
    if(!r.rowCount)return res.status(404).json({success:false,message:'الموظف غير موجود.'});
    return res.json({success:true,message:'تم تغيير كلمة المرور.'});
  }catch(error){return next(error);}
});

export default router;
