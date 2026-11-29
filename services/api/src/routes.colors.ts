import { Router } from 'express';
import { z } from 'zod';
import { pool } from './db';
import { requireAuth, requireAdmin } from './auth';

const router = Router();
const hex = z.string().regex(/^#[0-9A-Fa-f]{6}$/);

router.get('/colors', async (_req, res, next) => {
  try {
    const r = await pool.query('SELECT id,name_ar AS "nameAr",name_en AS "nameEn",hex FROM colors ORDER BY sort_order,name_ar');
    return res.json({ success: true, colors: r.rows });
  } catch (error) { return next(error); }
});

router.post('/admin/colors', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    const p = z.object({ nameAr: z.string().trim().min(2).max(80), nameEn: z.string().trim().min(2).max(80).regex(/^[a-z0-9-]+$/), hex, sortOrder: z.number().int().min(0).max(1000).optional() }).safeParse(req.body);
    if (!p.success) return res.status(400).json({ success: false, message: 'بيانات اللون غير صحيحة.' });
    const r = await pool.query('INSERT INTO colors(name_ar,name_en,hex,sort_order) VALUES($1,$2,$3,$4) RETURNING id', [p.data.nameAr, p.data.nameEn, p.data.hex, p.data.sortOrder ?? 100]);
    return res.status(201).json({ success: true, id: r.rows[0].id });
  } catch (error: any) {
    if (error?.code === '23505') return res.status(409).json({ success: false, message: 'اللون موجود.' });
    return next(error);
  }
});

router.put('/admin/colors/:id', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    const p = z.object({ nameAr: z.string().trim().min(2).max(80).optional(), hex: hex.optional(), sortOrder: z.number().int().min(0).max(1000).optional() }).safeParse(req.body);
    if (!p.success) return res.status(400).json({ success: false, message: 'بيانات اللون غير صحيحة.' });
    const r = await pool.query('UPDATE colors SET name_ar=COALESCE($2,name_ar),hex=COALESCE($3,hex),sort_order=COALESCE($4,sort_order) WHERE id=$1 RETURNING id', [req.params.id, p.data.nameAr ?? null, p.data.hex ?? null, p.data.sortOrder ?? null]);
    if (!r.rowCount) return res.status(404).json({ success: false, message: 'اللون غير موجود.' });
    return res.json({ success: true });
  } catch (error) { return next(error); }
});

export default router;
