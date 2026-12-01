import { Router } from 'express';
import { z } from 'zod';
import { pool } from './db';
import { requireAuth, requireAdmin } from './auth';
import { cacheGet, cacheSet, cacheInvalidate } from './cache';

const router = Router();

const productSchema = z.object({
  sku: z.string().trim().max(80).optional().nullable(),
  nameAr: z.string().trim().min(2).max(220),
  nameEn: z.string().trim().max(220).optional().nullable(),
  descriptionAr: z.string().max(10000).optional().nullable(),
  descriptionEn: z.string().max(10000).optional().nullable(),
  categoryId: z.string().uuid().optional().nullable(),
  priceLyd: z.number().finite().min(0),
  compareAtPriceLyd: z.number().finite().min(0).optional().nullable(),
  isActive: z.boolean().optional().default(true),
  images: z.array(z.string().url().max(2048)).max(12).optional().default([])
});

const mediaUrl = z.string().trim().max(2048).refine((v) => v.startsWith('/api/media/') || /^https?:\/\//.test(v), { message: 'رابط الصورة غير مقبول.' });
const categorySchema = z.object({
  nameAr: z.string().trim().min(2).max(160),
  nameEn: z.string().trim().max(160).optional().nullable(),
  slug: z.string().trim().min(2).max(180).regex(/^[a-z0-9]+(?:-[a-z0-9]+)*$/),
  parentId: z.string().uuid().optional().nullable(),
  sortOrder: z.number().int().min(0).max(100000).optional().default(0),
  isActive: z.boolean().optional().default(true),
  imageUrl: mediaUrl.optional().nullable()
});

const productSelect = `
  SELECT p.id, p.sku, p.name_ar, p.name_en, p.description_ar, p.description_en,
         p.category_id, p.price_lyd, p.compare_at_price_lyd, p.is_active,
         p.created_at, p.updated_at,
         COALESCE(json_agg(json_build_object('id', pm.id, 'url', pm.media_url, 'type', pm.media_type, 'sortOrder', pm.sort_order)
           ORDER BY pm.sort_order) FILTER (WHERE pm.id IS NOT NULL), '[]') AS images
  FROM products p
  LEFT JOIN product_media pm ON pm.product_id = p.id
`;

function mapProduct(row: any) {
  return {
    id: row.id, sku: row.sku, nameAr: row.name_ar, nameEn: row.name_en,
    descriptionAr: row.description_ar, descriptionEn: row.description_en,
    categoryId: row.category_id, priceLyd: Number(row.price_lyd),
    compareAtPriceLyd: row.compare_at_price_lyd == null ? null : Number(row.compare_at_price_lyd),
    isActive: row.is_active, images: row.images || [],
    createdAt: row.created_at, updatedAt: row.updated_at
  };
}

router.get('/categories', async (_req, res, next) => {
  try {
    const result = await pool.query(
      `SELECT id, name_ar, name_en, slug, parent_id, sort_order, image_url
       FROM categories WHERE is_active = TRUE ORDER BY sort_order, name_ar`
    );
    res.json({ success: true, categories: result.rows.map((r) => ({
      id: r.id, nameAr: r.name_ar, nameEn: r.name_en, slug: r.slug,
      parentId: r.parent_id, sortOrder: r.sort_order, imageUrl: r.image_url
    })) });
  } catch (error) { next(error); }
});

router.get('/products', async (req, res, next) => {
  try {
    const parsed = z.object({
      q: z.string().trim().max(120).optional(),
      categoryId: z.string().uuid().optional(),
      minPrice: z.coerce.number().min(0).optional(),
      maxPrice: z.coerce.number().min(0).optional(),
      minRating: z.coerce.number().min(0).max(5).optional(),
      inStock: z.enum(['true','false']).optional(),
      sort: z.enum(['newest','price_asc','price_desc','rating']).optional(),
      page: z.coerce.number().int().min(1).default(1),
      limit: z.coerce.number().int().min(1).max(60).default(20),
      includeInactive: z.enum(['true','false']).optional(),
      storeId: z.string().uuid().optional()
    }).safeParse(req.query);
    if (!parsed.success) return res.status(400).json({ success: false, message: 'معايير البحث غير صحيحة.' });

    const { q, categoryId, minPrice, maxPrice, minRating, inStock, sort, page, limit, includeInactive, storeId } = parsed.data;
    const adminView = includeInactive === 'true' && req.header('authorization');
    if (adminView) {
      // Admin-only view is re-authorized below by checking the bearer token.
      const { requireAuth: auth, requireAdmin: admin } = await import('./auth');
      return auth(req, res, () => admin(req, res, () => runProductQuery(true)));
    }
    return await runProductQuery(false);

    async function runProductQuery(showInactive: boolean) {
      // P3: cache the plain first page (no filters, no admin view); short TTL + bust on admin writes.
      const cacheable = !showInactive && !q && !categoryId && !storeId && minPrice === undefined && maxPrice === undefined
        && minRating === undefined && inStock === undefined && page === 1;
      const cacheKey = `products:list:${limit}:${sort || 'newest'}`;
      if (cacheable) {
        const cached = await cacheGet<unknown>(cacheKey);
        if (cached) return res.json(cached);
      }
      const values: any[] = [];
      const where: string[] = [];
      if (!showInactive) where.push('p.is_active = TRUE');
      if (q) {
        // P2 + S10: full-text search (simple config, FTS) with ILIKE fallback.
        const fts = values.length + 1;
        values.push(q);
        values.push(`%${q}%`);
        where.push(`(p.search_vector @@ websearch_to_tsquery('simple', $${fts}) OR p.name_ar ILIKE $${fts + 1} OR p.name_en ILIKE $${fts + 1} OR p.sku ILIKE $${fts + 1})`);
      }
      if (minRating !== undefined) { where.push(`COALESCE((SELECT AVG(pr.rating)::numeric FROM product_reviews pr WHERE pr.product_id=p.id AND pr.is_approved=TRUE),0) >= ${Number(minRating)}`); }
      if (inStock === 'true') { where.push(`(NOT EXISTS (SELECT 1 FROM product_variants pv2 WHERE pv2.product_id=p.id) OR EXISTS (SELECT 1 FROM product_variants pv3 WHERE pv3.product_id=p.id AND pv3.is_active=TRUE AND pv3.stock_quantity>0))`); }
      if (categoryId) { values.push(categoryId); where.push(`p.category_id = ${values.length}`); }
      if (storeId) { values.push(storeId); where.push(`(p.store_id = $${values.length} OR p.store_id IS NULL)`); }
      if (minPrice !== undefined) { values.push(minPrice); where.push(`p.price_lyd >= $${values.length}`); }
      if (maxPrice !== undefined) { values.push(maxPrice); where.push(`p.price_lyd <= $${values.length}`); }
      const clause = where.length ? `WHERE ${where.join(' AND ')}` : '';
      const count = await pool.query(`SELECT COUNT(*)::int AS total FROM products p ${clause}`, values);
      const total = count.rows[0].total as number;
      const offset = (page - 1) * limit;
      const pageValues = [...values, limit, offset];
      const orderBy = sort === 'price_asc' ? 'p.price_lyd ASC'
        : sort === 'price_desc' ? 'p.price_lyd DESC'
        : sort === 'rating' ? 'COALESCE((SELECT AVG(pr.rating)::numeric FROM product_reviews pr WHERE pr.product_id=p.id AND pr.is_approved=TRUE),0) DESC'
        : 'p.created_at DESC';
      const result = await pool.query(
        `${productSelect} ${clause}
         GROUP BY p.id ORDER BY ${orderBy}
         LIMIT $${values.length + 1} OFFSET $${values.length + 2}`,
        pageValues
      );
      const ids: string[] = result.rows.map((r: any) => r.id);
      let colorMap = new Map<string, Array<{ nameAr: string; nameEn: string; hex: string; imageUrl?: string | null }>>();
      if (ids.length) {
        const cr = await pool.query(
          `SELECT pv.product_id, c.name_ar, c.name_en, c.hex, pv.image_url FROM product_variants pv
           JOIN colors c ON c.id=pv.color_id WHERE pv.product_id = ANY($1::uuid[]) AND pv.is_active=TRUE
           ORDER BY c.sort_order`, [ids]
        );
        for (const row of cr.rows) {
          const list = colorMap.get(row.product_id) || [];
          if (!list.some((x) => x.hex === row.hex)) list.push({ nameAr: row.name_ar, nameEn: row.name_en, hex: row.hex, imageUrl: row.image_url });
          colorMap.set(row.product_id, list);
        }
      }
      const products = result.rows.map((r: any) => ({ ...mapProduct(r), colors: colorMap.get(r.id) || [] }));
      const payload = { success: true, products, pagination: { page, limit, total, pages: Math.ceil(total / limit) } };
      if (cacheable) await cacheSet(cacheKey, payload, 30_000);
      return res.json(payload);
    }
  } catch (error) { next(error); }
});

// Public discovery — declared before /products/:id so the id validator does not swallow it.
router.get('/products/bestsellers', async (req,res,next)=>{
  try {
    const limit=z.coerce.number().int().min(1).max(40).default(12).safeParse(req.query.limit);
    if(!limit.success) return res.status(400).json({success:false,message:'قيمة limit غير صحيحة.'});
    const result=await pool.query(
      `SELECT p.id,p.name_ar,p.price_lyd,p.compare_at_price_lyd,
        COALESCE((SELECT json_agg(json_build_object('url',pm.media_url,'type',pm.media_type,'sortOrder',pm.sort_order) ORDER BY pm.sort_order)
          FROM product_media pm WHERE pm.product_id=p.id),'[]') images,
        COALESCE(SUM(CASE WHEN o.status IN ('completed','delivered') THEN oi.quantity ELSE 0 END),0)::numeric sold_quantity
       FROM products p LEFT JOIN order_items oi ON oi.product_id=p.id
       LEFT JOIN orders o ON o.id=oi.order_id AND o.status IN ('completed','delivered')
       WHERE p.is_active=TRUE GROUP BY p.id ORDER BY sold_quantity DESC,p.created_at DESC LIMIT $1`,[limit.data]
    );
    res.json({success:true,products:result.rows.map(r=>({id:r.id,nameAr:r.name_ar,priceLyd:Number(r.price_lyd),compareAtPriceLyd:r.compare_at_price_lyd==null?null:Number(r.compare_at_price_lyd),images:r.images,soldQuantity:Number(r.sold_quantity)}))});
  } catch(error){next(error);}
});
router.get('/products/:id', async (req, res, next) => {
  try {
    const parsed = z.string().uuid().safeParse(req.params.id);
    if (!parsed.success) return res.status(400).json({ success: false, message: 'معرف المنتج غير صحيح.' });
    const result = await pool.query(
      `${productSelect} WHERE p.id = $1 AND p.is_active = TRUE GROUP BY p.id`, [parsed.data]
    );
    if (!result.rowCount) return res.status(404).json({ success: false, message: 'المنتج غير موجود.' });
    return res.json({ success: true, product: mapProduct(result.rows[0]) });
  } catch (error) { next(error); }
});

// Public, customer-safe variant list: exposes only active options and stock availability.
router.get('/products/:id/available-variants', async (req, res, next) => {
  try {
    const id = z.string().uuid().safeParse(req.params.id);
    if (!id.success) return res.status(400).json({ success:false, message:'معرف المنتج غير صحيح.' });
    const product = await pool.query('SELECT id FROM products WHERE id=$1 AND is_active=TRUE', [id.data]);
    if (!product.rowCount) return res.status(404).json({ success:false, message:'المنتج غير موجود.' });
    const result = await pool.query(
      `SELECT pv.id,pv.color_name,pv.size_name,pv.price_lyd,pv.stock_quantity,pv.image_url,c.hex AS color_hex
       FROM product_variants pv LEFT JOIN colors c ON c.id=pv.color_id WHERE pv.product_id=$1 AND pv.is_active=TRUE
       ORDER BY color_name NULLS LAST,size_name NULLS LAST`, [id.data]
    );
    return res.json({ success:true, variants:result.rows.map(v=>({
      id:v.id,colorName:v.color_name,sizeName:v.size_name,
      priceLyd:v.price_lyd===null?null:Number(v.price_lyd),
      stockQuantity:Number(v.stock_quantity),imageUrl:v.image_url,colorHex:v.color_hex,isActive:true
    })) });
  } catch (error) { next(error); }
});

router.post('/products', requireAuth, requireAdmin, async (req, res, next) => {
  void cacheInvalidate('products:');
  const parsed = productSchema.safeParse(req.body);
  if (!parsed.success) return res.status(400).json({ success: false, message: 'بيانات المنتج غير صحيحة.', errors: parsed.error.flatten() });
  const client = await pool.connect();
  try {
    const p = parsed.data;
    await client.query('BEGIN');
    const inserted = await client.query(
      `INSERT INTO products (sku,name_ar,name_en,description_ar,description_en,category_id,price_lyd,compare_at_price_lyd,is_active)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9) RETURNING id`,
      [p.sku || null,p.nameAr,p.nameEn || null,p.descriptionAr || null,p.descriptionEn || null,
       p.categoryId || null,p.priceLyd,p.compareAtPriceLyd ?? null,p.isActive]
    );
    for (let i = 0; i < p.images.length; i++) {
      await client.query(
        `INSERT INTO product_media(product_id,media_url,media_type,sort_order) VALUES($1,$2,'image',$3)`,
        [inserted.rows[0].id,p.images[i],i]
      );
    }
    await client.query('COMMIT');
    return res.status(201).json({ success: true, id: inserted.rows[0].id });
  } catch (error: any) {
    await client.query('ROLLBACK');
    if (error?.code === '23505') return res.status(409).json({ success: false, message: 'رمز SKU مستخدم بالفعل.' });
    return next(error);
  } finally { client.release(); }
});

router.put('/products/:id', requireAuth, requireAdmin, async (req, res, next) => {
  void cacheInvalidate('products:');
  const id = z.string().uuid().safeParse(req.params.id);
  const parsed = productSchema.safeParse(req.body);
  if (!id.success || !parsed.success) return res.status(400).json({ success: false, message: 'بيانات المنتج غير صحيحة.' });
  const client = await pool.connect();
  try {
    const p = parsed.data;
    await client.query('BEGIN');
    const updated = await client.query(
      `UPDATE products SET sku=$2,name_ar=$3,name_en=$4,description_ar=$5,description_en=$6,
       category_id=$7,price_lyd=$8,compare_at_price_lyd=$9,is_active=$10,updated_at=NOW()
       WHERE id=$1 RETURNING id`,
      [id.data,p.sku || null,p.nameAr,p.nameEn || null,p.descriptionAr || null,p.descriptionEn || null,
       p.categoryId || null,p.priceLyd,p.compareAtPriceLyd ?? null,p.isActive]
    );
    if (!updated.rowCount) { await client.query('ROLLBACK'); return res.status(404).json({ success:false,message:'المنتج غير موجود.' }); }
    await client.query('DELETE FROM product_media WHERE product_id=$1', [id.data]);
    for (let i = 0; i < p.images.length; i++) {
      await client.query(
        `INSERT INTO product_media(product_id,media_url,media_type,sort_order) VALUES($1,$2,'image',$3)`,
        [id.data,p.images[i],i]
      );
    }
    await client.query('COMMIT');
    return res.json({ success: true });
  } catch (error: any) {
    await client.query('ROLLBACK');
    if (error?.code === '23505') return res.status(409).json({ success: false, message: 'رمز SKU مستخدم بالفعل.' });
    return next(error);
  } finally { client.release(); }
});

router.delete('/products/:id', requireAuth, requireAdmin, async (req, res, next) => {
  void cacheInvalidate('products:');
  try {
    const id = z.string().uuid().safeParse(req.params.id);
    if (!id.success) return res.status(400).json({ success: false, message: 'معرف المنتج غير صحيح.' });
    const result = await pool.query('UPDATE products SET is_active=FALSE,updated_at=NOW() WHERE id=$1 RETURNING id', [id.data]);
    if (!result.rowCount) return res.status(404).json({ success: false, message: 'المنتج غير موجود.' });
    return res.json({ success: true, message: 'تم إخفاء المنتج.' });
  } catch (error) { next(error); }
});

router.get('/admin/categories', requireAuth, requireAdmin, async (_req, res, next) => {
  try {
    const result = await pool.query(`SELECT id,name_ar,name_en,slug,parent_id,sort_order,is_active,image_url FROM categories ORDER BY sort_order,name_ar`);
    res.json({success:true,categories:result.rows.map(c=>({id:c.id,nameAr:c.name_ar,nameEn:c.name_en,slug:c.slug,parentId:c.parent_id,sortOrder:c.sort_order,isActive:c.is_active}))});
  } catch(error){next(error);}
});


router.post('/categories', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    const parsed = categorySchema.safeParse(req.body);
    if (!parsed.success) return res.status(400).json({ success:false,message:'بيانات التصنيف غير صحيحة.' });
    const c = parsed.data;
    const result = await pool.query(
      `INSERT INTO categories(name_ar,name_en,slug,parent_id,sort_order,is_active,image_url)
       VALUES($1,$2,$3,$4,$5,$6,$7) RETURNING id`,
      [c.nameAr,c.nameEn || null,c.slug,c.parentId || null,c.sortOrder,c.isActive,c.imageUrl || null]
    );
    return res.status(201).json({ success:true,id:result.rows[0].id });
  } catch (error: any) {
    if (error?.code === '23505') return res.status(409).json({ success:false,message:'رابط التصنيف مستخدم بالفعل.' });
    return next(error);
  }
});


router.put('/categories/:id', requireAuth, requireAdmin, async (req,res,next)=>{
  const id=z.string().uuid().safeParse(req.params.id), parsed=categorySchema.safeParse(req.body);
  if(!id.success||!parsed.success) return res.status(400).json({success:false,message:'بيانات التصنيف غير صحيحة.'});
  const c=parsed.data;
  try{
    if(c.parentId===id.data) return res.status(400).json({success:false,message:'لا يمكن جعل التصنيف تابعاً لنفسه.'});
    const result=await pool.query(`UPDATE categories SET name_ar=$2,name_en=$3,slug=$4,parent_id=$5,sort_order=$6,is_active=$7,image_url=$8 WHERE id=$1 RETURNING id`,[id.data,c.nameAr,c.nameEn||null,c.slug,c.parentId||null,c.sortOrder,c.isActive,c.imageUrl||null]);
    if(!result.rowCount) return res.status(404).json({success:false,message:'التصنيف غير موجود.'});
    return res.json({success:true});
  }catch(error:any){if(error?.code==='23505')return res.status(409).json({success:false,message:'رابط التصنيف مستخدم بالفعل.'});next(error);}
});
router.delete('/categories/:id', requireAuth, requireAdmin, async (req,res,next)=>{
  try{const id=z.string().uuid().safeParse(req.params.id);if(!id.success)return res.status(400).json({success:false,message:'معرف التصنيف غير صحيح.'});
    const result=await pool.query('UPDATE categories SET is_active=FALSE WHERE id=$1 RETURNING id',[id.data]);
    if(!result.rowCount)return res.status(404).json({success:false,message:'التصنيف غير موجود.'});
    res.json({success:true,message:'تم إيقاف التصنيف دون حذف المنتجات المرتبطة.'});
  }catch(error){next(error);}
});

const couponSchema=z.object({
  code:z.string().trim().min(3).max(48).regex(/^[A-Za-z0-9_-]+$/),description:z.string().trim().max(240).optional().nullable(),
  discountType:z.enum(['percent','fixed']),discountValue:z.number().finite().positive(),minSubtotalLyd:z.number().finite().min(0).optional().default(0),
  maxDiscountLyd:z.number().finite().min(0).optional().nullable(),usageLimit:z.number().int().positive().optional().nullable(),perUserLimit:z.number().int().positive().max(1000).optional().default(1),
  startsAt:z.string().datetime().optional().nullable(),expiresAt:z.string().datetime().optional().nullable(),isActive:z.boolean().optional().default(true)
}).refine(v=>v.discountType!=='percent'||v.discountValue<=100,{message:'نسبة الخصم يجب ألا تتجاوز 100%'}).refine(v=>!v.startsAt||!v.expiresAt||new Date(v.expiresAt)>new Date(v.startsAt),{message:'تاريخ الانتهاء يجب أن يكون بعد تاريخ البداية'});
function mapCoupon(c:any){return {id:c.id,code:c.code,description:c.description,discountType:c.discount_type,discountValue:Number(c.discount_value),minSubtotalLyd:Number(c.min_subtotal_lyd),maxDiscountLyd:c.max_discount_lyd==null?null:Number(c.max_discount_lyd),usageLimit:c.usage_limit,perUserLimit:c.per_user_limit,startsAt:c.starts_at,expiresAt:c.expires_at,isActive:c.is_active,redeemedCount:Number(c.redeemed_count||0)};}
router.get('/admin/coupons',requireAuth,requireAdmin,async(_req,res,next)=>{try{const r=await pool.query(`SELECT c.*,COUNT(cr.id)::int redeemed_count FROM coupons c LEFT JOIN coupon_redemptions cr ON cr.coupon_id=c.id GROUP BY c.id ORDER BY c.created_at DESC`);res.json({success:true,coupons:r.rows.map(mapCoupon)});}catch(error){next(error);}});
router.post('/admin/coupons',requireAuth,requireAdmin,async(req,res,next)=>{const parsed=couponSchema.safeParse(req.body);if(!parsed.success)return res.status(400).json({success:false,message:'بيانات الكوبون غير صحيحة.',errors:parsed.error.flatten()});const c=parsed.data;try{const r=await pool.query(`INSERT INTO coupons(code,description,discount_type,discount_value,min_subtotal_lyd,max_discount_lyd,usage_limit,per_user_limit,starts_at,expires_at,is_active,created_by) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12) RETURNING id`,[c.code.toUpperCase(),c.description||null,c.discountType,c.discountValue,c.minSubtotalLyd,c.maxDiscountLyd??null,c.usageLimit??null,c.perUserLimit,c.startsAt||null,c.expiresAt||null,c.isActive,req.authUser?.id]);res.status(201).json({success:true,id:r.rows[0].id});}catch(error:any){if(error?.code==='23505')return res.status(409).json({success:false,message:'رمز الكوبون موجود مسبقاً.'});next(error);}});
router.put('/admin/coupons/:id',requireAuth,requireAdmin,async(req,res,next)=>{const id=z.string().uuid().safeParse(req.params.id),parsed=couponSchema.safeParse(req.body);if(!id.success||!parsed.success)return res.status(400).json({success:false,message:'بيانات الكوبون غير صحيحة.'});const c=parsed.data;try{const r=await pool.query(`UPDATE coupons SET code=$2,description=$3,discount_type=$4,discount_value=$5,min_subtotal_lyd=$6,max_discount_lyd=$7,usage_limit=$8,per_user_limit=$9,starts_at=$10,expires_at=$11,is_active=$12 WHERE id=$1 RETURNING id`,[id.data,c.code.toUpperCase(),c.description||null,c.discountType,c.discountValue,c.minSubtotalLyd,c.maxDiscountLyd??null,c.usageLimit??null,c.perUserLimit,c.startsAt||null,c.expiresAt||null,c.isActive]);if(!r.rowCount)return res.status(404).json({success:false,message:'الكوبون غير موجود.'});res.json({success:true});}catch(error:any){if(error?.code==='23505')return res.status(409).json({success:false,message:'رمز الكوبون مستخدم بالفعل.'});next(error);}});
router.delete('/admin/coupons/:id',requireAuth,requireAdmin,async(req,res,next)=>{try{const id=z.string().uuid().safeParse(req.params.id);if(!id.success)return res.status(400).json({success:false,message:'معرف الكوبون غير صحيح.'});const r=await pool.query('UPDATE coupons SET is_active=FALSE WHERE id=$1 RETURNING id',[id.data]);if(!r.rowCount)return res.status(404).json({success:false,message:'الكوبون غير موجود.'});res.json({success:true,message:'تم تعطيل الكوبون.'});}catch(error){next(error);}});

// V0.12: product variants with per-variant pricing, attributes, images and stock ledger.
const variantSchema = z.object({
  sku: z.string().trim().max(80).optional().nullable(),
  colorName: z.string().trim().max(80).optional().nullable(),
  colorId: z.string().uuid().optional().nullable(),
  colorHex: z.string().regex(/^#[0-9A-Fa-f]{6}$/).optional(),
  sizeName: z.string().trim().max(80).optional().nullable(),
  priceLyd: z.number().finite().min(0).optional().nullable(),
  attributes: z.record(z.string(), z.unknown()).optional().default({}),
  stockQuantity: z.number().finite().min(0).max(100000000).optional().default(0),
  imageUrl: mediaUrl.optional().nullable(),
  isActive: z.boolean().optional().default(true)
});

router.get('/products/:id/variants', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    const id = z.string().uuid().safeParse(req.params.id);
    if (!id.success) return res.status(400).json({ success:false,message:'معرف المنتج غير صحيح.' });
    const product = await pool.query('SELECT id,name_ar FROM products WHERE id=$1', [id.data]);
    if (!product.rowCount) return res.status(404).json({ success:false,message:'المنتج غير موجود.' });
    const result = await pool.query(
      `SELECT pv.id,pv.product_id,pv.sku,pv.color_name,pv.color_id,pv.size_name,pv.price_lyd,pv.attributes,pv.stock_quantity,pv.image_url,pv.is_active,c.hex AS color_hex
       FROM product_variants pv LEFT JOIN colors c ON c.id=pv.color_id WHERE pv.product_id=$1 ORDER BY pv.color_name NULLS LAST,pv.size_name NULLS LAST,pv.sku NULLS LAST`,
      [id.data]
    );
    return res.json({ success:true, product:product.rows[0], variants:result.rows.map(v=>({
      id:v.id, productId:v.product_id, sku:v.sku, colorName:v.color_name, colorId:v.color_id, colorHex:v.color_hex, sizeName:v.size_name,
      priceLyd:v.price_lyd===null?null:Number(v.price_lyd), attributes:v.attributes||{},
      stockQuantity:Number(v.stock_quantity), imageUrl:v.image_url, isActive:v.is_active
    }))});
  } catch (error) { next(error); }
});

router.post('/products/:id/variants', requireAuth, requireAdmin, async (req, res, next) => {
  void cacheInvalidate('products:');
  const id=z.string().uuid().safeParse(req.params.id), parsed=variantSchema.safeParse(req.body);
  if(!id.success || !parsed.success) return res.status(400).json({success:false,message:'بيانات المتغير غير صحيحة.'});
  try {
    const exists=await pool.query('SELECT id FROM products WHERE id=$1',[id.data]);
    if(!exists.rowCount) return res.status(404).json({success:false,message:'المنتج غير موجود.'});
    const v=parsed.data;
    const client=await pool.connect();
    if (v.colorId) { const c=await client.query('SELECT name_en,hex FROM colors WHERE id=$1',[v.colorId]); if (c.rowCount) { v.colorName=c.rows[0].name_en; v.colorHex=c.rows[0].hex; } }
    try {
      await client.query('BEGIN');
      const result=await client.query(
        `INSERT INTO product_variants(product_id,sku,color_name,color_id,size_name,price_lyd,attributes,stock_quantity,image_url,is_active)
         VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10) RETURNING id`,
        [id.data,v.sku||null,v.colorName||null,v.colorId||null,v.sizeName||null,v.priceLyd??null,{...v.attributes,...(v.colorHex?{colorHex:v.colorHex}:{})},v.stockQuantity,v.imageUrl||null,v.isActive]
      );
      if(v.stockQuantity>0) await client.query(
        `INSERT INTO stock_movements(product_id,variant_id,movement_type,quantity,before_quantity,after_quantity,reason,reference_type,actor_user_id)
         VALUES($1,$2,'in',$3,0,$3,'رصيد افتتاحي للمتغير','variant_initial',$4)`,
        [id.data,result.rows[0].id,v.stockQuantity,req.authUser?.id||null]
      );
      await client.query('COMMIT');
      return res.status(201).json({success:true,id:result.rows[0].id});
    } catch(error) { await client.query('ROLLBACK'); throw error; } finally { client.release(); }
  } catch(error:any) {
    if(error?.code==='23505') return res.status(409).json({success:false,message:'رمز SKU للمتغير مستخدم بالفعل.'});
    return next(error);
  }
});

router.put('/products/:id/variants/:variantId', requireAuth, requireAdmin, async (req, res, next) => {
  void cacheInvalidate('products:');
  const id=z.string().uuid().safeParse(req.params.id), variantId=z.string().uuid().safeParse(req.params.variantId), parsed=variantSchema.safeParse(req.body);
  if(!id.success || !variantId.success || !parsed.success) return res.status(400).json({success:false,message:'بيانات المتغير غير صحيحة.'});
  const v=parsed.data;
  try {
    const result=await pool.query(
      `UPDATE product_variants SET sku=$3,color_name=$4,size_name=$5,price_lyd=$6,attributes=$7,
       image_url=$8,is_active=$9 WHERE id=$1 AND product_id=$2 RETURNING id`,
      [variantId.data,id.data,v.sku||null,v.colorName||null,v.sizeName||null,v.priceLyd??null,v.attributes,v.imageUrl||null,v.isActive]
    );
    if(!result.rowCount) return res.status(404).json({success:false,message:'المتغير غير موجود.'});
    return res.json({success:true});
  } catch(error:any) {
    if(error?.code==='23505') return res.status(409).json({success:false,message:'رمز SKU للمتغير مستخدم بالفعل.'});
    return next(error);
  }
});

router.delete('/products/:id/variants/:variantId', requireAuth, requireAdmin, async (req, res, next) => {
  void cacheInvalidate('products:');
  const id=z.string().uuid().safeParse(req.params.id), variantId=z.string().uuid().safeParse(req.params.variantId);
  if(!id.success || !variantId.success) return res.status(400).json({success:false,message:'معرف المتغير غير صحيح.'});
  try {
    const result=await pool.query('UPDATE product_variants SET is_active=FALSE WHERE id=$1 AND product_id=$2 RETURNING id',[variantId.data,id.data]);
    if(!result.rowCount) return res.status(404).json({success:false,message:'المتغير غير موجود.'});
    return res.json({success:true,message:'تم تعطيل المتغير.'});
  } catch(error) { next(error); }
});

router.post('/products/:id/variants/:variantId/stock', requireAuth, requireAdmin, async (req, res, next) => {
  void cacheInvalidate('products:');
  const id=z.string().uuid().safeParse(req.params.id), variantId=z.string().uuid().safeParse(req.params.variantId);
  const parsed=z.object({quantity:z.number().finite().min(0).max(100000000),reason:z.string().trim().min(2).max(240)}).safeParse(req.body);
  if(!id.success || !variantId.success || !parsed.success) return res.status(400).json({success:false,message:'بيانات تعديل المخزون غير صحيحة.'});
  const client=await pool.connect();
  try {
    await client.query('BEGIN');
    const current=await client.query('SELECT stock_quantity FROM product_variants WHERE id=$1 AND product_id=$2 FOR UPDATE',[variantId.data,id.data]);
    if(!current.rowCount){await client.query('ROLLBACK');return res.status(404).json({success:false,message:'المتغير غير موجود.'});}
    const before=Number(current.rows[0].stock_quantity), after=parsed.data.quantity, delta=after-before;
    await client.query('UPDATE product_variants SET stock_quantity=$1 WHERE id=$2',[after,variantId.data]);
    if(delta!==0) await client.query(
      `INSERT INTO stock_movements(product_id,variant_id,movement_type,quantity,before_quantity,after_quantity,reason,reference_type,actor_user_id)
       VALUES($1,$2,'adjustment',$3,$4,$5,$6,'variant_adjustment',$7)`,
      [id.data,variantId.data,delta,before,after,parsed.data.reason,req.authUser?.id||null]
    );
    await client.query('COMMIT');
    return res.json({success:true,beforeQuantity:before,afterQuantity:after,delta});
  } catch(error) { await client.query('ROLLBACK'); next(error); } finally { client.release(); }
});

export default router;

// V0.14 public discovery endpoints


router.get('/offers',async(_req,res,next)=>{
  try{
    const result=await pool.query(
      `SELECT o.id,o.product_id,o.title_ar,o.discount_type,o.discount_value,o.starts_at,o.ends_at,o.image_url,p.name_ar,p.price_lyd,p.compare_at_price_lyd,
       COALESCE((SELECT json_agg(json_build_object('url',pm.media_url,'type',pm.media_type,'sortOrder',pm.sort_order) ORDER BY pm.sort_order) FROM product_media pm WHERE pm.product_id=p.id),'[]') images
       FROM product_offers o JOIN products p ON p.id=o.product_id WHERE o.is_active=TRUE AND p.is_active=TRUE
       AND (o.starts_at IS NULL OR o.starts_at<=NOW()) AND (o.ends_at IS NULL OR o.ends_at>NOW()) ORDER BY o.ends_at NULLS LAST`);
    res.json({success:true,offers:result.rows.map(r=>({id:r.id,productId:r.product_id,titleAr:r.title_ar,discountType:r.discount_type,discountValue:Number(r.discount_value),imageUrl:r.image_url||null,startsAt:r.starts_at,endsAt:r.ends_at,product:{id:r.product_id,nameAr:r.name_ar,priceLyd:Number(r.price_lyd),compareAtPriceLyd:r.compare_at_price_lyd==null?null:Number(r.compare_at_price_lyd),images:r.images}}))});
  }catch(error){next(error);}
});
router.get('/admin/offers',requireAuth,requireAdmin,async(_req,res,next)=>{
  try{const r=await pool.query(`SELECT id,product_id,title_ar,discount_type,discount_value,starts_at,ends_at,is_active,image_url FROM product_offers ORDER BY created_at DESC`);res.json({success:true,offers:r.rows});}catch(error){next(error);}
});
const offerSchema=z.object({productId:z.string().uuid(),titleAr:z.string().trim().min(2).max(180),discountType:z.enum(['percent','fixed']),discountValue:z.number().positive().finite().max(1000000),startsAt:z.string().datetime().optional().nullable(),endsAt:z.string().datetime().optional().nullable(),imageUrl:z.string().trim().max(2000).optional().nullable(),isActive:z.boolean().default(true)}).refine(v=>v.discountType!=='percent'||v.discountValue<=100).refine(v=>!v.startsAt||!v.endsAt||new Date(v.endsAt)>new Date(v.startsAt));
router.post('/admin/offers',requireAuth,requireAdmin,async(req,res,next)=>{
  const p=offerSchema.safeParse(req.body);if(!p.success)return res.status(400).json({success:false,message:'بيانات العرض غير صحيحة.'});
  try{const v=p.data;const r=await pool.query(`INSERT INTO product_offers(product_id,title_ar,discount_type,discount_value,starts_at,ends_at,is_active,created_by,image_url) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9) RETURNING id`,[v.productId,v.titleAr,v.discountType,v.discountValue,v.startsAt||null,v.endsAt||null,v.isActive,req.authUser?.id||null,v.imageUrl||null]);res.status(201).json({success:true,id:r.rows[0].id});}catch(error){next(error);}
});
router.patch('/admin/offers/:id',requireAuth,requireAdmin,async(req,res,next)=>{
  const id=z.string().uuid().safeParse(req.params.id),active=z.boolean().safeParse(req.body?.isActive);if(!id.success||!active.success)return res.status(400).json({success:false,message:'البيانات غير صحيحة.'});
  try{const r=await pool.query('UPDATE product_offers SET is_active=$2 WHERE id=$1 RETURNING id',[id.data,active.data]);if(!r.rowCount)return res.status(404).json({success:false,message:'العرض غير موجود.'});res.json({success:true});}catch(error){next(error);}
});
