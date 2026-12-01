import { Router } from 'express';
import { z } from 'zod';
import { pool } from './db';
import { requireAuth, requireAdmin } from './auth';
import { scanLowStock } from './batch3';
import { notifyUser } from './order-notifications';
import { parseDeliveryZones, priceDelivery, applyCustomerRule } from './delivery-pricing';

const router = Router();
router.use(requireAuth);

const addressSchema = z.object({
  label: z.string().trim().max(80).optional().nullable(),
  addressText: z.string().trim().min(5).max(1000),
  latitude: z.number().min(-90).max(90).optional().nullable(),
  longitude: z.number().min(-180).max(180).optional().nullable(),
  buildingDetails: z.string().trim().max(500).optional().nullable(),
  isDefault: z.boolean().optional().default(false)
}).refine(v => (v.latitude == null) === (v.longitude == null), {
  message: 'يجب إرسال خط العرض وخط الطول معاً.'
});

const cartItemSchema = z.object({
  productId: z.string().uuid(),
  variantId: z.string().uuid().optional().nullable(),
  quantity: z.number().finite().positive().max(99)
});

function customerOnly(req: any, res: any): boolean {
  if (!req.authUser || req.authUser.userType !== 'customer') {
    res.status(403).json({ success: false, message: 'هذه الخدمة متاحة لحسابات العملاء فقط.' });
    return false;
  }
  return true;
}

router.get('/addresses', async (req, res, next) => {
  if (!customerOnly(req, res)) return;
  try {
    const result = await pool.query(
      `SELECT id,label,address_text,latitude,longitude,building_details,is_default
       FROM addresses WHERE user_id=$1 ORDER BY is_default DESC,id DESC`, [req.authUser!.id]
    );
    res.json({ success:true, addresses:result.rows.map(r => ({
      id:r.id,label:r.label,addressText:r.address_text,
      latitude:r.latitude == null ? null : Number(r.latitude),
      longitude:r.longitude == null ? null : Number(r.longitude),
      buildingDetails:r.building_details,isDefault:r.is_default
    })) });
  } catch (error) { next(error); }
});

router.post('/addresses', async (req, res, next) => {
  if (!customerOnly(req, res)) return;
  const parsed = addressSchema.safeParse(req.body);
  if (!parsed.success) return res.status(400).json({success:false,message:'بيانات العنوان غير صحيحة.',errors:parsed.error.flatten()});
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    const a = parsed.data;
    if (a.isDefault) await client.query('UPDATE addresses SET is_default=FALSE WHERE user_id=$1',[req.authUser!.id]);
    const result = await client.query(
      `INSERT INTO addresses(user_id,label,address_text,latitude,longitude,building_details,is_default)
       VALUES($1,$2,$3,$4,$5,$6,$7) RETURNING id`,
      [req.authUser!.id,a.label || null,a.addressText,a.latitude ?? null,a.longitude ?? null,a.buildingDetails || null,a.isDefault]
    );
    await client.query('COMMIT');
    res.status(201).json({success:true,id:result.rows[0].id});
  } catch(error) { await client.query('ROLLBACK'); next(error); }
  finally { client.release(); }
});

router.put('/addresses/:id', async (req, res, next) => {
  if (!customerOnly(req, res)) return;
  const id = z.string().uuid().safeParse(req.params.id);
  const parsed = addressSchema.safeParse(req.body);
  if (!id.success || !parsed.success) return res.status(400).json({success:false,message:'بيانات العنوان غير صحيحة.'});
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    const a = parsed.data;
    if (a.isDefault) await client.query('UPDATE addresses SET is_default=FALSE WHERE user_id=$1',[req.authUser!.id]);
    const result = await client.query(
      `UPDATE addresses SET label=$3,address_text=$4,latitude=$5,longitude=$6,building_details=$7,is_default=$8
       WHERE id=$1 AND user_id=$2 RETURNING id`,
      [id.data,req.authUser!.id,a.label || null,a.addressText,a.latitude ?? null,a.longitude ?? null,a.buildingDetails || null,a.isDefault]
    );
    if (!result.rowCount) { await client.query('ROLLBACK'); return res.status(404).json({success:false,message:'العنوان غير موجود.'}); }
    await client.query('COMMIT'); res.json({success:true});
  } catch(error) { await client.query('ROLLBACK'); next(error); }
  finally { client.release(); }
});

router.delete('/addresses/:id', async (req, res, next) => {
  if (!customerOnly(req, res)) return;
  try {
    const id = z.string().uuid().safeParse(req.params.id);
    if (!id.success) return res.status(400).json({success:false,message:'معرف العنوان غير صحيح.'});
    const result = await pool.query('DELETE FROM addresses WHERE id=$1 AND user_id=$2 RETURNING id',[id.data,req.authUser!.id]);
    if (!result.rowCount) return res.status(404).json({success:false,message:'العنوان غير موجود.'});
    res.json({success:true});
  } catch(error) { next(error); }
});

router.get('/cart', async (req, res, next) => {
  if (!customerOnly(req, res)) return;
  try {
    const result = await pool.query(
      `SELECT ci.id,ci.product_id,ci.variant_id,ci.quantity,p.name_ar,p.price_lyd,p.is_active,
              pv.color_name,pv.size_name,pv.stock_quantity,pv.is_active AS variant_active,
              pv.product_id AS variant_product_id,pv.price_lyd AS variant_price_lyd
       FROM cart_items ci JOIN products p ON p.id=ci.product_id
       LEFT JOIN product_variants pv ON pv.id=ci.variant_id
       WHERE ci.user_id=$1 ORDER BY ci.created_at DESC`, [req.authUser!.id]
    );
    const items = result.rows.map(r => {
      const hasVariant = r.variant_id !== null;
      const validVariant = !hasVariant || (r.variant_id && r.variant_product_id === r.product_id && r.variant_active === true);
      const unitPrice = hasVariant && r.variant_price_lyd !== null ? Number(r.variant_price_lyd) : Number(r.price_lyd);
      const stock = hasVariant && r.stock_quantity !== null ? Number(r.stock_quantity) : null;
      const available = Boolean(r.is_active && validVariant && (!hasVariant || stock !== null && stock > 0));
      const stockConflict = Boolean(hasVariant && stock !== null && Number(r.quantity) > stock);
      return {
        id:r.id,productId:r.product_id,variantId:r.variant_id,productName:r.name_ar,
        quantity:Number(r.quantity),unitPriceLyd:unitPrice,
        lineTotalLyd:Number((unitPrice*Number(r.quantity)).toFixed(3)),
        isAvailable:available,stockConflict,
        variant:hasVariant ? {colorName:r.color_name,sizeName:r.size_name,stockQuantity:stock,unitPriceLyd:unitPrice,available} : null
      };
    });
    res.json({success:true,items,subtotalLyd:Number(items.reduce((sum,i)=>sum+i.lineTotalLyd,0).toFixed(3))});
  } catch(error) { next(error); }
});

router.post('/cart/items', async (req, res, next) => {
  if (!customerOnly(req, res)) return;
  const parsed = cartItemSchema.safeParse(req.body);
  if (!parsed.success) return res.status(400).json({success:false,message:'بيانات المنتج أو الكمية غير صحيحة.'});
  const item = parsed.data;
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    const product = await client.query('SELECT id,is_active FROM products WHERE id=$1 FOR UPDATE',[item.productId]);
    if (!product.rowCount || !product.rows[0].is_active) { await client.query('ROLLBACK'); return res.status(404).json({success:false,message:'المنتج غير متاح.'}); }
    if (item.variantId) {
      const variant = await client.query('SELECT id,product_id,is_active,stock_quantity FROM product_variants WHERE id=$1 FOR UPDATE',[item.variantId]);
      if (!variant.rowCount || variant.rows[0].product_id !== item.productId || !variant.rows[0].is_active) { await client.query('ROLLBACK'); return res.status(400).json({success:false,message:'خيار المنتج غير صالح.'}); }
      if (Number(variant.rows[0].stock_quantity) < item.quantity) { await client.query('ROLLBACK'); return res.status(409).json({success:false,message:'الكمية المطلوبة تتجاوز المخزون المتاح.'}); }
    }
    const existing = await client.query(
      `SELECT id FROM cart_items WHERE user_id=$1 AND product_id=$2
       AND variant_id IS NOT DISTINCT FROM $3::uuid FOR UPDATE`,
      [req.authUser!.id,item.productId,item.variantId || null]
    );
    let cartItemId: string;
    if (existing.rowCount) {
      const updated = await client.query(
        'UPDATE cart_items SET quantity=$2,updated_at=NOW() WHERE id=$1 RETURNING id',
        [existing.rows[0].id,item.quantity]
      );
      cartItemId = updated.rows[0].id;
    } else {
      const inserted = await client.query(
        `INSERT INTO cart_items(user_id,product_id,variant_id,quantity)
         VALUES($1,$2,$3,$4) RETURNING id`,
        [req.authUser!.id,item.productId,item.variantId || null,item.quantity]
      );
      cartItemId = inserted.rows[0].id;
    }
    await client.query('COMMIT'); res.status(201).json({success:true,id:cartItemId});
  } catch(error) { await client.query('ROLLBACK'); next(error); }
  finally { client.release(); }
});

router.patch('/cart/items/:id', async (req, res, next) => {
  if (!customerOnly(req, res)) return;
  const id=z.string().uuid().safeParse(req.params.id);
  const quantity=z.number().finite().positive().max(99).safeParse(req.body?.quantity);
  if(!id.success || !quantity.success) return res.status(400).json({success:false,message:'الكمية غير صحيحة.'});
  const client=await pool.connect();
  try {
    await client.query('BEGIN');
    const itemResult=await client.query(
      `SELECT ci.id,ci.product_id,ci.variant_id,p.is_active AS product_active
       FROM cart_items ci JOIN products p ON p.id=ci.product_id
       WHERE ci.id=$1 AND ci.user_id=$2 FOR UPDATE OF ci,p`,
      [id.data,req.authUser!.id]
    );
    if(!itemResult.rowCount){await client.query('ROLLBACK');return res.status(404).json({success:false,message:'عنصر السلة غير موجود.'});}
    const item=itemResult.rows[0];
    if(!item.product_active){await client.query('ROLLBACK');return res.status(409).json({success:false,message:'المنتج غير متاح حالياً.'});}
    if(item.variant_id){
      const variant=await client.query('SELECT product_id,is_active,stock_quantity FROM product_variants WHERE id=$1 FOR UPDATE',[item.variant_id]);
      if(!variant.rowCount || variant.rows[0].product_id!==item.product_id || !variant.rows[0].is_active){await client.query('ROLLBACK');return res.status(409).json({success:false,message:'خيار المنتج لم يعد متاحاً.'});}
      if(Number(variant.rows[0].stock_quantity)<quantity.data){await client.query('ROLLBACK');return res.status(409).json({success:false,message:`المخزون المتاح ${Number(variant.rows[0].stock_quantity)} فقط.`});}
    }
    await client.query('UPDATE cart_items SET quantity=$2,updated_at=NOW() WHERE id=$1',[id.data,quantity.data]);
    await client.query('COMMIT');
    res.json({success:true});
  } catch(error){await client.query('ROLLBACK');next(error);}
  finally{client.release();}
});

router.delete('/cart',async(req,res,next)=>{
  if(!customerOnly(req,res))return;
  try{await pool.query('DELETE FROM cart_items WHERE user_id=$1',[req.authUser!.id]);res.json({success:true,cleared:true});}
  catch(error){next(error);}
});


router.delete('/cart/items/:id', async (req,res,next)=>{
  if(!customerOnly(req,res)) return;
  try{
    const id=z.string().uuid().safeParse(req.params.id);
    if(!id.success) return res.status(400).json({success:false,message:'معرف العنصر غير صحيح.'});
    const result=await pool.query('DELETE FROM cart_items WHERE id=$1 AND user_id=$2 RETURNING id',[id.data,req.authUser!.id]);
    if(!result.rowCount) return res.status(404).json({success:false,message:'عنصر السلة غير موجود.'});
    res.json({success:true});
  }catch(error){next(error);}
});


// V0.29: server-authoritative pre-checkout review for prices and stock.
const cartReviewSchema = z.object({
  items: z.array(z.object({
    productId: z.string().uuid(),
    variantId: z.string().uuid().optional().nullable(),
    quantity: z.number().finite().positive().max(99),
    expectedUnitPriceLyd: z.number().finite().nonnegative()
  })).min(1).max(100)
});


router.post('/cart/validate', async (req, res, next) => {
  if (!customerOnly(req, res)) return;
  const parsed = cartReviewSchema.safeParse(req.body);
  if (!parsed.success) return res.status(400).json({success:false,message:'بيانات مراجعة السلة غير صحيحة.'});
  try {
    const reviewItems:any[] = [];
    for (const requested of parsed.data.items) {
      const result = await pool.query(
        `SELECT p.id,p.name_ar,p.price_lyd,p.is_active,
                pv.id AS variant_id,pv.product_id AS variant_product_id,pv.is_active AS variant_active,
                pv.stock_quantity,pv.price_lyd AS variant_price_lyd
         FROM products p LEFT JOIN product_variants pv ON pv.id=$2
         WHERE p.id=$1`, [requested.productId,requested.variantId || null]
      );
      if (!result.rowCount) {
        reviewItems.push({productId:requested.productId,variantId:requested.variantId || null,quantity:requested.quantity,
          available:false,stockConflict:false,expectedUnitPriceLyd:requested.expectedUnitPriceLyd,currentUnitPriceLyd:null,priceChanged:false,
          message:'المنتج غير موجود'});
        continue;
      }
      const r=result.rows[0];
      const hasVariant=Boolean(requested.variantId);
      const variantValid=!hasVariant || (r.variant_id && r.variant_product_id===r.id && r.variant_active===true);
      const unitPrice=hasVariant && r.variant_price_lyd!==null ? Number(r.variant_price_lyd) : Number(r.price_lyd);
      const stock=hasVariant && r.stock_quantity!==null ? Number(r.stock_quantity) : null;
      const available=Boolean(r.is_active && variantValid && (!hasVariant || stock!==null && stock>0));
      const stockConflict=Boolean(hasVariant && stock!==null && requested.quantity>stock);
      const priceChanged=Math.abs(unitPrice-requested.expectedUnitPriceLyd)>0.0005;
      reviewItems.push({productId:r.id,variantId:requested.variantId || null,productName:r.name_ar,quantity:requested.quantity,
        available,stockConflict,stockQuantity:stock,expectedUnitPriceLyd:requested.expectedUnitPriceLyd,
        currentUnitPriceLyd:unitPrice,priceChanged,lineTotalLyd:Number((unitPrice*requested.quantity).toFixed(3))});
    }
    const subtotal=Number(reviewItems.reduce((sum,i)=>sum+(i.currentUnitPriceLyd===null?0:i.lineTotalLyd),0).toFixed(3));
    const unavailable=reviewItems.filter(i=>!i.available || i.stockConflict);
    const priceChanges=reviewItems.filter(i=>i.priceChanged);
    res.json({success:true,review:{items:reviewItems,subtotalLyd:subtotal,hasUnavailable:unavailable.length>0,
      hasPriceChanges:priceChanges.length>0,unavailableCount:unavailable.length,priceChangeCount:priceChanges.length,
      canCheckout:unavailable.length===0}});
  } catch(error) { next(error); }
});


const checkoutSchema=z.object({
  addressId:z.string().uuid(),
  paymentMethod:z.enum(['cash_on_delivery','card_on_delivery','online']).default('cash_on_delivery'),
  notes:z.string().trim().max(1000).optional().nullable(),
  couponCode:z.string().trim().max(48).optional().nullable(),
  deliveryWindow:z.enum(['asap','within_2h','tomorrow_morning','tomorrow_evening']).optional().default('asap'),
  idempotencyKey:z.string().uuid().optional(),
  // V0.94 S12: gift options
  giftMessage:z.string().trim().max(500).optional().nullable(),
  giftWrap:z.boolean().optional().default(false)
});

router.post('/orders/checkout', async(req,res,next)=>{
  if(!customerOnly(req,res)) return;
  const parsed=checkoutSchema.safeParse(req.body);
  if(!parsed.success) return res.status(400).json({success:false,message:'بيانات إتمام الطلب غير صحيحة.'});
  const client=await pool.connect();
  try{
    await client.query('BEGIN');
    // V0.30: serialize retries for this customer + checkout key, then replay an already-created order.
    if(parsed.data.idempotencyKey){
      await client.query('SELECT pg_advisory_xact_lock(hashtext($1),hashtext($2))',[req.authUser!.id,parsed.data.idempotencyKey]);
      const replay=await client.query(
        `SELECT id,order_number,subtotal_lyd,delivery_fee_lyd,discount_lyd,total_lyd,status,payment_status FROM orders WHERE customer_id=$1 AND checkout_idempotency_key=$2`,
        [req.authUser!.id,parsed.data.idempotencyKey]
      );
      if(replay.rowCount){
        await client.query('COMMIT');
        const r=replay.rows[0];
        return res.status(200).json({success:true,replayed:true,order:{id:r.id,orderNumber:r.order_number,subtotalLyd:Number(r.subtotal_lyd),deliveryFeeLyd:Number(r.delivery_fee_lyd),discountLyd:Number(r.discount_lyd),totalLyd:Number(r.total_lyd),status:r.status,paymentStatus:r.payment_status}});
      }
    }
    const addressResult=await client.query(
      `SELECT id,label,address_text,latitude,longitude,building_details FROM addresses WHERE id=$1 AND user_id=$2 FOR SHARE`,
      [parsed.data.addressId,req.authUser!.id]
    );
    if(!addressResult.rowCount){await client.query('ROLLBACK');return res.status(400).json({success:false,message:'اختر عنواناً محفوظاً وصحيحاً.'});}
    const cart=await client.query(
      `SELECT ci.id,ci.product_id,ci.variant_id,ci.quantity,p.name_ar,p.price_lyd,p.is_active,
              pv.is_active AS variant_active,pv.stock_quantity,pv.product_id AS variant_product_id,pv.price_lyd AS variant_price_lyd
       FROM cart_items ci JOIN products p ON p.id=ci.product_id
       LEFT JOIN product_variants pv ON pv.id=ci.variant_id AND pv.product_id=ci.product_id
       WHERE ci.user_id=$1 FOR UPDATE OF ci,p`,[req.authUser!.id]
    );
    if(!cart.rowCount){await client.query('ROLLBACK');return res.status(400).json({success:false,message:'سلة التسوق فارغة.'});}
    let subtotal=0;
    for(const item of cart.rows){
      if(!item.is_active || (item.variant_id && (!item.variant_active || item.variant_product_id!==item.product_id || Number(item.stock_quantity)<Number(item.quantity)))){
        await client.query('ROLLBACK');return res.status(409).json({success:false,message:`المنتج ${item.name_ar} أو الخيار المحدد لم يعد متاحاً بالكمية المطلوبة.`});
      }
      const checkoutUnitPrice=item.variant_id && item.variant_price_lyd!==null ? Number(item.variant_price_lyd) : Number(item.price_lyd);
      subtotal+=checkoutUnitPrice*Number(item.quantity);
    }
    const feeResult=await client.query("SELECT setting_key,setting_value FROM store_settings WHERE setting_key IN ('delivery_fee_lyd','courier_fee_lyd')");
    const readFee=(key:string)=>{const row=feeResult.rows.find((r:any)=>r.setting_key===key);return Math.max(0,Number(row?.setting_value)||0);};
    const deliveryFee=readFee('delivery_fee_lyd');
    const generalRow=await client.query("SELECT value FROM app_settings WHERE key='general'");
    const generalValue=generalRow.rows[0]?.value || {};
    const zones=parseDeliveryZones(generalValue.deliveryZones);
    const lat=Number(addressResult.rows[0].latitude);
    const lng=Number(addressResult.rows[0].longitude);
    const point=Number.isFinite(lat)&&Number.isFinite(lng)?{lat,lng}:null;
    const priced=priceDelivery(zones,String(addressResult.rows[0].address_text||''),deliveryFee,point,generalValue.deliveryGeoEnabled===true);
    const zoneFee=priced.fee;
    const deliveryZone=priced.zone;
    const override=await client.query('SELECT mode,value FROM customer_delivery_overrides WHERE user_id=$1',[req.authUser!.id]);
    const rule=override.rowCount?{mode:override.rows[0].mode,value:Number(override.rows[0].value)}:null;
    const fees=applyCustomerRule(zoneFee,rule);
    const chargeableFee=fees.customerFee;
    const courierFee=fees.courierFee;
    let discount=0, couponCode:string|null=null, couponRow:any=null;
    // Active product offers are applied automatically, before any coupon.
    let offerDiscount=0;
    const offerRows=await client.query(`SELECT product_id,discount_type,discount_value FROM product_offers
      WHERE is_active=TRUE AND (starts_at IS NULL OR starts_at<=NOW()) AND (ends_at IS NULL OR ends_at>=NOW())`);
    for(const item of cart.rows){
      const off=offerRows.rows.find((o:any)=>o.product_id===item.product_id);
      if(!off) continue;
      const unit=item.variant_id&&item.variant_price_lyd!==null?Number(item.variant_price_lyd):Number(item.price_lyd);
      const line=unit*Number(item.quantity);
      offerDiscount+=off.discount_type==='percent'?line*Number(off.discount_value)/100:Math.min(line,Number(off.discount_value));
    }
    offerDiscount=Number(Math.min(subtotal,Math.max(0,offerDiscount)).toFixed(3));
    if(parsed.data.couponCode?.trim()){
      couponCode=parsed.data.couponCode.trim().toUpperCase();
      const couponResult=await client.query(`SELECT * FROM coupons WHERE code=$1 AND is_active=TRUE FOR UPDATE`,[couponCode]);
      if(!couponResult.rowCount){await client.query('ROLLBACK');return res.status(400).json({success:false,message:'الكوبون غير صالح أو غير فعال.'});}
      couponRow=couponResult.rows[0]; const now=new Date();
      if((couponRow.starts_at&&now<new Date(couponRow.starts_at))||(couponRow.expires_at&&now>new Date(couponRow.expires_at))){await client.query('ROLLBACK');return res.status(400).json({success:false,message:'الكوبون خارج فترة الصلاحية.'});}
      if(subtotal<Number(couponRow.min_subtotal_lyd)){await client.query('ROLLBACK');return res.status(400).json({success:false,message:`الحد الأدنى للطلب لاستخدام الكوبون ${Number(couponRow.min_subtotal_lyd).toFixed(3)} د.ل.`});}
      const usage=await client.query(`SELECT COUNT(*)::int total FROM coupon_redemptions WHERE coupon_id=$1`,[couponRow.id]);
      const userUsage=await client.query(`SELECT COUNT(*)::int total FROM coupon_redemptions WHERE coupon_id=$1 AND user_id=$2`,[couponRow.id,req.authUser!.id]);
      if(couponRow.usage_limit!==null&&usage.rows[0].total>=Number(couponRow.usage_limit)){await client.query('ROLLBACK');return res.status(400).json({success:false,message:'تم استنفاد عدد استخدامات الكوبون.'});}
      if(userUsage.rows[0].total>=Number(couponRow.per_user_limit)){await client.query('ROLLBACK');return res.status(400).json({success:false,message:'لقد استخدمت هذا الكوبون الحد المسموح لك.'});}
      discount=couponRow.discount_type==='percent'?subtotal*Number(couponRow.discount_value)/100:Number(couponRow.discount_value);
      if(couponRow.max_discount_lyd!==null)discount=Math.min(discount,Number(couponRow.max_discount_lyd));
      discount=Math.min(subtotal,Math.max(0,Number(discount.toFixed(3))));
    }
    // V0.94 S12: optional gift wrapping fee (app_settings key `gift_wrap_fee_lyd`, default 0).
    let giftWrapFee=0;
    if(parsed.data.giftWrap){
      const gw=await client.query("SELECT value FROM app_settings WHERE key='gift_wrap_fee_lyd' LIMIT 1");
      const raw=gw.rows[0]?.value;
      const parsedFee=Number(typeof raw==='object'&&raw!==null?(raw as Record<string,unknown>).value??0:raw??0);
      giftWrapFee=Number.isFinite(parsedFee)&&parsedFee>0?Number(parsedFee.toFixed(3)):0;
    }
    const total=Number((subtotal-discount-offerDiscount+chargeableFee+giftWrapFee).toFixed(3));
    const addr=addressResult.rows[0];
    const snapshot={label:addr.label,addressText:addr.address_text,latitude:addr.latitude==null?null:Number(addr.latitude),longitude:addr.longitude==null?null:Number(addr.longitude),buildingDetails:addr.building_details};
    const storeSel=await client.query(`SELECT DISTINCT p.store_id FROM cart_items ci JOIN products p ON p.id=ci.product_id WHERE ci.user_id=$1`,[req.authUser!.id]);
    const orderStoreId=(storeSel.rows.find((r:{store_id:string|null})=>r.store_id)?.store_id)||null;
    const order=await client.query(
      `INSERT INTO orders(customer_id,address_id,address_snapshot,status,subtotal_lyd,delivery_fee_lyd,discount_lyd,total_lyd,payment_method,payment_status,notes,coupon_code,checkout_idempotency_key,store_id,delivery_window,courier_fee_lyd,delivery_zone,offer_discount_lyd,gift_message,gift_wrap,gift_wrap_fee_lyd)
       VALUES($1,$2,$3,'pending',$4,$5,$6,$7,$8,'unpaid',$9,$10,$11,$12,$13,$14,$15,$16,$17,$18,$19) RETURNING id,order_number`,
      [req.authUser!.id,addr.id,JSON.stringify(snapshot),subtotal,chargeableFee,discount,total,parsed.data.paymentMethod,parsed.data.notes||null,couponCode,parsed.data.idempotencyKey||null,orderStoreId,parsed.data.deliveryWindow||'asap',chargeableFee,deliveryZone,offerDiscount,parsed.data.giftMessage||null,parsed.data.giftWrap===true,giftWrapFee]
    );
    if(couponRow) await client.query(`INSERT INTO coupon_redemptions(coupon_id,user_id,order_id,discount_lyd) VALUES($1,$2,$3,$4)`,[couponRow.id,req.authUser!.id,order.rows[0].id,discount]);
    await client.query(`INSERT INTO order_status_events(order_id,from_status,to_status,actor_user_id,note) VALUES($1,NULL,'pending',$2,'تم إنشاء الطلب')`,[order.rows[0].id,req.authUser!.id]);
    for(const item of cart.rows){
      const checkoutUnitPrice=item.variant_id && item.variant_price_lyd!==null ? Number(item.variant_price_lyd) : Number(item.price_lyd);
      const lineTotal=checkoutUnitPrice*Number(item.quantity);
      await client.query(
        `INSERT INTO order_items(order_id,product_id,variant_id,product_name_snapshot,quantity,unit_price_lyd,line_total_lyd)
         VALUES($1,$2,$3,$4,$5,$6,$7)`,
        [order.rows[0].id,item.product_id,item.variant_id,item.name_ar,item.quantity,checkoutUnitPrice,lineTotal]
      );
      if(item.variant_id){
        const stock=await client.query(
          `UPDATE product_variants SET stock_quantity=stock_quantity-$2 WHERE id=$1 AND stock_quantity >= $2 RETURNING id`,
          [item.variant_id,item.quantity]
        );
        if(!stock.rowCount) throw new Error('STOCK_CONFLICT');
        await client.query(
          `INSERT INTO stock_movements(product_id,variant_id,movement_type,quantity,before_quantity,after_quantity,reason,reference_type,reference_id,actor_user_id)
           VALUES($1,$2,'sale',$3,$4,$5,'خصم مخزون عند إتمام الطلب','order',$6,$7)`,
          [item.product_id,item.variant_id,-Number(item.quantity),Number(item.stock_quantity),Number(item.stock_quantity)-Number(item.quantity),order.rows[0].id,req.authUser!.id]
        );
      }
    }
    await client.query('DELETE FROM cart_items WHERE user_id=$1',[req.authUser!.id]);
    await client.query('COMMIT');
    res.status(201).json({success:true,replayed:false,order:{id:order.rows[0].id,orderNumber:order.rows[0].order_number,subtotalLyd:subtotal,deliveryFeeLyd:deliveryFee,discountLyd:discount,couponCode,totalLyd:total,status:'pending',paymentStatus:'unpaid',giftWrapFeeLyd:giftWrapFee}});
    void scanLowStock().catch(()=>undefined);
  }catch(error:any){
    await client.query('ROLLBACK');
    if(error?.message==='STOCK_CONFLICT') return res.status(409).json({success:false,message:'تغير المخزون أثناء إتمام الطلب. حدّث السلة وحاول مجدداً.'});
    next(error);
  }finally{client.release();}
});

router.get('/orders/my',async(req,res,next)=>{
  if(!customerOnly(req,res)) return;
  try{
    const result=await pool.query(
      `SELECT id,order_number,status,subtotal_lyd,delivery_fee_lyd,discount_lyd,total_lyd,payment_method,payment_status,created_at
       FROM orders WHERE customer_id=$1 ORDER BY created_at DESC LIMIT 100`,[req.authUser!.id]
    );
    res.json({success:true,orders:result.rows.map(r=>({id:r.id,orderNumber:r.order_number,status:r.status,subtotalLyd:Number(r.subtotal_lyd),deliveryFeeLyd:Number(r.delivery_fee_lyd),discountLyd:Number(r.discount_lyd),totalLyd:Number(r.total_lyd),paymentMethod:r.payment_method,paymentStatus:r.payment_status,createdAt:r.created_at}))});
  }catch(error){next(error);}
});


// V0.22: Customer-scoped order details, including snapshots and line items.
router.get('/orders/my/:id',async(req,res,next)=>{
  if(!customerOnly(req,res)) return;
  const id=z.string().uuid().safeParse(req.params.id);
  if(!id.success) return res.status(400).json({success:false,message:'معرف الطلب غير صحيح.'});
  try{
    const orderResult=await pool.query(
      `SELECT id,order_number,status,subtotal_lyd,delivery_fee_lyd,discount_lyd,total_lyd,
              payment_method,payment_status,notes,coupon_code,address_snapshot,created_at
       FROM orders WHERE id=$1 AND customer_id=$2`,[id.data,req.authUser!.id]
    );
    if(!orderResult.rowCount) return res.status(404).json({success:false,message:'الطلب غير موجود.'});
    const itemResult=await pool.query(
      `SELECT product_name_snapshot,quantity,unit_price_lyd,line_total_lyd
       FROM order_items WHERE order_id=$1 ORDER BY id`,[id.data]
    );
    const courierResult=await pool.query(
      `SELECT ca.status,u.full_name,u.phone FROM courier_assignments ca JOIN users u ON u.id=ca.courier_id
       WHERE ca.order_id=$1 ORDER BY ca.assigned_at DESC LIMIT 1`,[id.data]
    );
    const courierRow=courierResult.rows[0];
    const courierAccepted=Boolean(courierRow && ['accepted','picked_up','out_for_delivery','arrived','delivered'].includes(courierRow.status));
    const r=orderResult.rows[0];
    res.json({success:true,order:{id:r.id,orderNumber:r.order_number,status:r.status,subtotalLyd:Number(r.subtotal_lyd),
      deliveryFeeLyd:Number(r.delivery_fee_lyd),discountLyd:Number(r.discount_lyd),totalLyd:Number(r.total_lyd),
      paymentMethod:r.payment_method,paymentStatus:r.payment_status,notes:r.notes,couponCode:r.coupon_code,
      addressSnapshot:r.address_snapshot,createdAt:r.created_at,
      courierAccepted,
      courier: courierRow ? {name:courierRow.full_name,phone:courierRow.phone} : null,
      items:itemResult.rows.map(i=>({productName:i.product_name_snapshot,quantity:Number(i.quantity),unitPriceLyd:Number(i.unit_price_lyd),lineTotalLyd:Number(i.line_total_lyd)}))}});
  }catch(error){next(error);}
});

// V0.14 customer favorites
router.get('/favorites', async(req,res,next)=>{
  if(!customerOnly(req,res))return;
  try{const r=await pool.query(`SELECT cf.product_id,p.name_ar,p.price_lyd,p.compare_at_price_lyd,COALESCE((SELECT json_agg(json_build_object('url',pm.media_url,'type',pm.media_type,'sortOrder',pm.sort_order) ORDER BY pm.sort_order) FROM product_media pm WHERE pm.product_id=p.id),'[]') images FROM customer_favorites cf JOIN products p ON p.id=cf.product_id WHERE cf.user_id=$1 AND p.is_active=TRUE ORDER BY cf.created_at DESC`,[req.authUser!.id]);res.json({success:true,favorites:r.rows.map(x=>({productId:x.product_id,nameAr:x.name_ar,priceLyd:Number(x.price_lyd),compareAtPriceLyd:x.compare_at_price_lyd==null?null:Number(x.compare_at_price_lyd),images:x.images}))});}catch(error){next(error);}
});
router.post('/favorites/:productId',async(req,res,next)=>{
  if(!customerOnly(req,res))return;
  const id=z.string().uuid().safeParse(req.params.productId);if(!id.success)return res.status(400).json({success:false,message:'معرف المنتج غير صحيح.'});
  try{const p=await pool.query('SELECT id FROM products WHERE id=$1 AND is_active=TRUE',[id.data]);if(!p.rowCount)return res.status(404).json({success:false,message:'المنتج غير متوفر.'});await pool.query('INSERT INTO customer_favorites(user_id,product_id) VALUES($1,$2) ON CONFLICT DO NOTHING',[req.authUser!.id,id.data]);res.status(201).json({success:true,favorited:true});}catch(error){next(error);}
});
router.delete('/favorites/:productId',async(req,res,next)=>{
  if(!customerOnly(req,res))return;
  const id=z.string().uuid().safeParse(req.params.productId);if(!id.success)return res.status(400).json({success:false,message:'معرف المنتج غير صحيح.'});
  try{await pool.query('DELETE FROM customer_favorites WHERE user_id=$1 AND product_id=$2',[req.authUser!.id,id.data]);res.json({success:true,favorited:false});}catch(error){next(error);}
});

// Admin: customers who left items in their cart without completing an order.
const abandonedQuery = (hours: number) => `
  WITH abandoned AS (
    SELECT ci.user_id,
           COUNT(*)::int AS items,
           SUM(ci.quantity * p.price_lyd) AS value_lyd,
           MAX(ci.updated_at) AS last_active
    FROM cart_items ci JOIN products p ON p.id=ci.product_id
    WHERE p.is_active=TRUE
    GROUP BY ci.user_id
    HAVING MAX(ci.updated_at) < NOW() - ($${1} * interval '1 hour')
  )
  SELECT a.user_id,a.items,a.value_lyd,a.last_active,u.full_name,u.email,u.phone
  FROM abandoned a JOIN users u ON u.id=a.user_id
  WHERE NOT EXISTS (SELECT 1 FROM orders o WHERE o.customer_id=a.user_id AND o.created_at >= a.last_active)
  ORDER BY a.last_active ASC LIMIT 100`;

router.get('/admin/abandoned-carts', requireAdmin, async (req, res, next) => {
  try {
    const hours = z.coerce.number().min(1).max(720).default(1).safeParse(req.query.hours);
    const h = hours.success ? hours.data : 1;
    const r = await pool.query(abandonedQuery(h), [h]);
    return res.json({
      success: true,
      carts: r.rows.map(x => ({
        userId: x.user_id, customer: x.full_name, email: x.email, phone: x.phone,
        items: x.items, valueLyd: Number(x.value_lyd), lastActive: x.last_active,
      })),
    });
  } catch (error) { return next(error); }
});

router.post('/admin/abandoned-carts/notify', requireAdmin, async (req, res, next) => {
  try {
    const hours = z.coerce.number().min(1).max(720).default(1).safeParse(req.body?.hours);
    const h = hours.success ? hours.data : 1;
    const r = await pool.query(abandonedQuery(h), [h]);
    let sent = 0;
    for (const row of r.rows) {
      void notifyUser(row.user_id, 'سلتك تنتظرك 🛒', `لديك ${row.items} منتجات في سلتك لم تكتمل. عد لإتمام طلبك.`);
      sent++;
    }
    return res.json({ success: true, sent, message: `تم إرسال ${sent} تذكير.` });
  } catch (error) { return next(error); }
});

// ---- Price drop alerts ----
router.get('/price-alerts', async (req, res, next) => {
  if (!customerOnly(req, res)) return;
  try {
    const r = await pool.query(
      `SELECT pa.product_id,p.name_ar,pa.target_price_lyd,p.price_lyd,pa.created_at
       FROM price_alerts pa JOIN products p ON p.id=pa.product_id
       WHERE pa.user_id=$1 ORDER BY pa.created_at DESC`, [req.authUser!.id],
    );
    return res.json({ success: true, alerts: r.rows.map(x => ({
      productId: x.product_id, nameAr: x.name_ar, targetPriceLyd: Number(x.target_price_lyd),
      currentPriceLyd: Number(x.price_lyd), createdAt: x.created_at,
    })) });
  } catch (error) { return next(error); }
});

router.post('/price-alerts', async (req, res, next) => {
  if (!customerOnly(req, res)) return;
  const parsed = z.object({
    productId: z.string().uuid(),
    targetPriceLyd: z.coerce.number().positive().max(10_000_000),
    notifyOnRestock: z.boolean().default(true),
  }).safeParse(req.body);
  if (!parsed.success) return res.status(400).json({ success: false, message: 'بيانات التنبيه غير صحيحة.' });
  try {
    const p = await pool.query('SELECT id FROM products WHERE id=$1 AND is_active=TRUE', [parsed.data.productId]);
    if (!p.rowCount) return res.status(404).json({ success: false, message: 'المنتج غير موجود.' });
    await pool.query(
      `INSERT INTO price_alerts(user_id,product_id,target_price_lyd,notify_on_restock) VALUES($1,$2,$3,$4)
       ON CONFLICT(user_id,product_id) DO UPDATE SET target_price_lyd=EXCLUDED.target_price_lyd,
         notify_on_restock=EXCLUDED.notify_on_restock, created_at=NOW(),
         last_notified_at=NULL, last_stock_notified_at=NULL`,
      [req.authUser!.id, parsed.data.productId, parsed.data.targetPriceLyd, parsed.data.notifyOnRestock],
    );
    return res.status(201).json({ success: true, message: 'سيصلك تنبيه عند وصول السعر إلى المطلوب.' });
  } catch (error) { return next(error); }
});

router.delete('/price-alerts/:productId', async (req, res, next) => {
  if (!customerOnly(req, res)) return;
  const id = z.string().uuid().safeParse(req.params.productId);
  if (!id.success) return res.status(400).json({ success: false, message: 'معرف المنتج غير صحيح.' });
  try {
    await pool.query('DELETE FROM price_alerts WHERE user_id=$1 AND product_id=$2', [req.authUser!.id, id.data]);
    return res.json({ success: true });
  } catch (error) { return next(error); }
});

router.get('/admin/price-alerts', requireAdmin, async (_req, res, next) => {
  try {
    const r = await pool.query(
      `SELECT pa.id,pa.product_id,pa.target_price_lyd,p.name_ar,p.price_lyd,
              u.full_name AS customer_name,u.email,u.phone
       FROM price_alerts pa JOIN products p ON p.id=pa.product_id JOIN users u ON u.id=pa.user_id
       ORDER BY pa.created_at DESC LIMIT 200`,
    );
    return res.json({ success: true, alerts: r.rows.map(x => ({
      id: x.id, productId: x.product_id, nameAr: x.name_ar,
      targetPriceLyd: Number(x.target_price_lyd), currentPriceLyd: Number(x.price_lyd),
      customerName: x.customer_name, email: x.email, phone: x.phone,
    })) });
  } catch (error) { return next(error); }
});

// Admin: notify customers whose target price has been reached.
router.post('/admin/price-alerts/check', requireAdmin, async (_req, res, next) => {
  try {
    const r = await pool.query(
      `SELECT pa.id,pa.user_id,p.name_ar,p.price_lyd,pa.target_price_lyd
       FROM price_alerts pa JOIN products p ON p.id=pa.product_id
       WHERE p.is_active=TRUE AND p.price_lyd <= pa.target_price_lyd
         AND (pa.last_notified_at IS NULL OR pa.last_notified_at < NOW() - interval '24 hours')`,
    );
    let sent = 0;
    for (const row of r.rows) {
      void notifyUser(row.user_id, 'انخفض سعر منتج تتابعه 🔻', `أصبح سعر ${row.name_ar} ${Number(row.price_lyd).toFixed(3)} د.ل بدلاً من ${Number(row.target_price_lyd).toFixed(3)} د.ل.`);
      await pool.query('UPDATE price_alerts SET last_notified_at=NOW() WHERE id=$1', [row.id]);
      sent++;
    }
    const restock = await pool.query(
      `SELECT pa.id,pa.user_id,p.name_ar FROM price_alerts pa JOIN products p ON p.id=pa.product_id
       WHERE pa.notify_on_restock=TRUE AND p.is_active=TRUE
         AND EXISTS (SELECT 1 FROM product_variants v WHERE v.product_id=p.id AND v.is_active=TRUE AND v.stock_quantity>0)
         AND (pa.last_stock_notified_at IS NULL OR pa.last_stock_notified_at < NOW() - interval '7 days')`,
    );
    for (const row of restock.rows) {
      void notifyUser(row.user_id, 'المنتج متوفر الآن ✅', `عاد ${row.name_ar} إلى المخزون. طلبه الآن من متجر LUNZERA.`);
      await pool.query('UPDATE price_alerts SET last_stock_notified_at=NOW() WHERE id=$1', [row.id]);
      sent++;
    }
    return res.json({ success: true, sent, message: `تم إرسال ${sent} تنبيه.` });
  } catch (error) { return next(error); }
});

// Admin: per-customer delivery fee rules.
router.get('/admin/customers/:id/delivery-fee', requireAdmin, async (req, res, next) => {
  try {
    const id = z.string().uuid().safeParse(req.params.id);
    if (!id.success) return res.status(400).json({ success: false, message: 'معرف العميل غير صحيح.' });
    const r = await pool.query('SELECT mode,value,note,updated_at FROM customer_delivery_overrides WHERE user_id=$1', [id.data]);
    const row = r.rows[0];
    return res.json({ success: true, override: row ? { mode: row.mode, value: Number(row.value), note: row.note, updatedAt: row.updated_at } : null });
  } catch (error) { return next(error); }
});

router.put('/admin/customers/:id/delivery-fee', requireAdmin, async (req, res, next) => {
  try {
    const id = z.string().uuid().safeParse(req.params.id);
    const body = z.object({
      mode: z.enum(['full', 'percent', 'fixed']),
      value: z.coerce.number().min(0).max(1_000_000).default(100),
      note: z.string().trim().max(300).optional().nullable(),
    }).safeParse(req.body);
    if (!id.success || !body.success) return res.status(400).json({ success: false, message: 'بيانات تسعير التوصيل غير صحيحة.' });
    await pool.query(
      `INSERT INTO customer_delivery_overrides(user_id,mode,value,note,updated_at,updated_by)
       VALUES($1,$2,$3,$4,NOW(),$5)
       ON CONFLICT(user_id) DO UPDATE SET mode=EXCLUDED.mode,value=EXCLUDED.value,note=EXCLUDED.note,updated_at=NOW(),updated_by=EXCLUDED.updated_by`,
      [id.data, body.data.mode, body.data.value, body.data.note || null, req.authUser!.id],
    );
    return res.json({ success: true, message: 'تم حفظ تسعير التوصيل للعميل.' });
  } catch (error) { return next(error); }
});

router.delete('/admin/customers/:id/delivery-fee', requireAdmin, async (req, res, next) => {
  try {
    const id = z.string().uuid().safeParse(req.params.id);
    if (!id.success) return res.status(400).json({ success: false, message: 'معرف العميل غير صحيح.' });
    await pool.query('DELETE FROM customer_delivery_overrides WHERE user_id=$1', [id.data]);
    return res.json({ success: true, message: 'تمت إعادة العميل للتسعير الافتراضي.' });
  } catch (error) { return next(error); }
});

export default router;
