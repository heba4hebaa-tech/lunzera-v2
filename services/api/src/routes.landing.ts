import { Router } from 'express';
import { z } from 'zod';
import { pool } from './db';
import { requireAuth, requireAdmin } from './auth';

const router = Router();
const uuid = z.string().uuid();
const slugRe = /^[a-z0-9-]{3,60}$/;

const landingSchema = z.object({
  slug: z.string().trim().toLowerCase().regex(slugRe, 'صيغة slug غير صحيحة.'),
  title: z.string().trim().min(2).max(200),
  subtitle: z.string().trim().max(500).optional().nullable(),
  heroImageUrl: z.string().trim().max(1000).optional().nullable(),
  productIds: z.array(uuid).max(48).default([]),
  couponCode: z.string().trim().max(60).optional().nullable(),
  isPublished: z.boolean().default(false),
  seo: z.record(z.unknown()).optional(),
});

// M2: public landing pages ---------------------------------------------------

router.get('/landing-pages', async (_req, res, next) => {
  try {
    const r = await pool.query('SELECT id,slug,title,subtitle FROM landing_pages WHERE is_published=TRUE ORDER BY updated_at DESC LIMIT 100');
    res.json({ success: true, landingPages: r.rows });
  } catch (e) { next(e); }
});

router.get('/landing-pages/:slug', async (req, res, next) => {
  try {
    const page = await pool.query('SELECT * FROM landing_pages WHERE slug=$1 AND is_published=TRUE LIMIT 1', [req.params.slug.toLowerCase()]);
    if (!page.rowCount) return res.status(404).json({ success: false, message: 'الصفحة غير موجودة.' });
    const p = page.rows[0];
    const ids: string[] = Array.isArray(p.product_ids) ? p.product_ids : [];
    const products = ids.length
      ? await pool.query(
          `SELECT id,name_ar,price_lyd,image_url,compare_at_price_lyd FROM products WHERE id=ANY($1::uuid[]) AND is_active=TRUE`, [ids])
      : { rows: [] as unknown[] };
    res.json({ success: true, landingPage: p, products: products.rows });
  } catch (e) { next(e); }
});

// Admin CRUD -----------------------------------------------------------------

const admin = [requireAuth, requireAdmin];

router.get('/admin/landing-pages', ...admin, async (_req, res, next) => {
  try { const r = await pool.query('SELECT * FROM landing_pages ORDER BY created_at DESC'); res.json({ success: true, landingPages: r.rows }); }
  catch (e) { next(e); }
});

router.post('/admin/landing-pages', ...admin, async (req, res, next) => {
  const p = landingSchema.safeParse(req.body);
  if (!p.success) return res.status(400).json({ success: false, message: 'بيانات الصفحة غير صحيحة.', errors: p.error.flatten() });
  try {
    const d = p.data;
    const r = await pool.query(
      `INSERT INTO landing_pages(slug,title,subtitle,hero_image_url,product_ids,coupon_code,is_published,seo)
       VALUES($1,$2,$3,$4,$5,$6,$7,$8) RETURNING *`,
      [d.slug, d.title, d.subtitle ?? null, d.heroImageUrl ?? null, JSON.stringify(d.productIds), d.couponCode ?? null, d.isPublished, JSON.stringify(d.seo ?? {})],
    );
    res.status(201).json({ success: true, landingPage: r.rows[0] });
  } catch (e: any) { if (e.code === '23505') return res.status(409).json({ success: false, message: 'slug مستخدم.' }); next(e); }
});

router.put('/admin/landing-pages/:id', ...admin, async (req, res, next) => {
  const id = uuid.safeParse(req.params.id);
  const p = landingSchema.safeParse(req.body);
  if (!id.success || !p.success) return res.status(400).json({ success: false, message: 'بيانات الصفحة غير صحيحة.' });
  try {
    const d = p.data;
    const r = await pool.query(
      `UPDATE landing_pages SET slug=$2,title=$3,subtitle=$4,hero_image_url=$5,product_ids=$6,coupon_code=$7,is_published=$8,seo=$9,updated_at=NOW()
       WHERE id=$1 RETURNING *`,
      [id.data, d.slug, d.title, d.subtitle ?? null, d.heroImageUrl ?? null, JSON.stringify(d.productIds), d.couponCode ?? null, d.isPublished, JSON.stringify(d.seo ?? {})],
    );
    if (!r.rowCount) return res.status(404).json({ success: false, message: 'الصفحة غير موجودة.' });
    res.json({ success: true, landingPage: r.rows[0] });
  } catch (e: any) { if (e.code === '23505') return res.status(409).json({ success: false, message: 'slug مستخدم.' }); next(e); }
});

router.delete('/admin/landing-pages/:id', ...admin, async (req, res, next) => {
  const id = uuid.safeParse(req.params.id);
  if (!id.success) return res.status(400).json({ success: false, message: 'معرف غير صحيح.' });
  try { await pool.query('DELETE FROM landing_pages WHERE id=$1', [id.data]); res.json({ success: true }); }
  catch (e) { next(e); }
});

export default router;
