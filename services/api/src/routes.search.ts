import { Router } from 'express';
import { z } from 'zod';
import { pool } from './db';

const router = Router();

// S10/P2: lightweight search suggestions — products then categories (limit 10 total).
router.get('/search/suggest', async (req, res, next) => {
  try {
    const q = z.object({ q: z.string().trim().min(1).max(120) }).safeParse(req.query);
    if (!q.success) return res.json({ success: true, products: [], categories: [] });
    const term = q.data.q;
    const like = `%${term}%`;
    let productRows: any[] = [];
    try {
      const r = await pool.query(
        `SELECT p.id,p.name_ar,p.name_en,p.price_lyd,
                COALESCE((SELECT json_agg(json_build_object('url',pm.media_url,'type',pm.media_type,'sortOrder',pm.sort_order) ORDER BY pm.sort_order)
                  FROM product_media pm WHERE pm.product_id=p.id),'[]') images
         FROM products p
         WHERE p.is_active=TRUE AND (p.search_vector @@ plainto_tsquery('simple',$1) OR p.name_ar ILIKE $2 OR p.name_en ILIKE $2)
         ORDER BY LENGTH(p.name_ar), p.created_at DESC LIMIT 6`,
        [term, like],
      );
      productRows = r.rows;
    } catch {
      // migration 059 not applied yet — fall back to ILIKE only.
      const r = await pool.query(
        `SELECT p.id,p.name_ar,p.name_en,p.price_lyd,
                COALESCE((SELECT json_agg(json_build_object('url',pm.media_url,'type',pm.media_type,'sortOrder',pm.sort_order) ORDER BY pm.sort_order)
                  FROM product_media pm WHERE pm.product_id=p.id),'[]') images
         FROM products p WHERE p.is_active=TRUE AND (p.name_ar ILIKE $1 OR p.name_en ILIKE $1)
         ORDER BY p.created_at DESC LIMIT 6`,
        [like],
      );
      productRows = r.rows;
    }
    const cat = await pool.query(
      `SELECT id,name_ar,slug FROM categories WHERE is_active=TRUE AND (name_ar ILIKE $1 OR slug ILIKE $2) ORDER BY sort_order LIMIT 4`,
      [like, `${term.toLowerCase()}%`],
    );
    return res.json({
      success: true,
      products: productRows.map((r) => ({ id: r.id, nameAr: r.name_ar, nameEn: r.name_en, priceLyd: Number(r.price_lyd), images: r.images })),
      categories: cat.rows.map((r) => ({ id: r.id, nameAr: r.name_ar, slug: r.slug })),
      total: productRows.length + cat.rows.length,
    });
  } catch (error) { return next(error); }
});

export default router;
