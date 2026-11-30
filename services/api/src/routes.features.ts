import { Router } from 'express';
import jwt from 'jsonwebtoken';
import { z } from 'zod';
import { pool } from './db';
import { requireAuth, requireAdmin } from './auth';
import { sendPushToRoles, pushConfigured } from './push';
import { config } from './config';
import { generateAiReply, professionalFallback } from './ai-reply';

const router = Router();

const allowedTypes = new Set(['image/jpeg', 'image/png', 'image/webp', 'image/avif']);
const maxBytes = 4 * 1024 * 1024;
const publicSettingKeys = new Set(['general', 'auto_reply', 'notifications']);

/** Best-effort role of the caller when a token is present (banners are public). */
function optionalRole(req: Parameters<typeof requireAuth>[0]): string | null {
  const header = req.header('authorization');
  if (!header?.startsWith('Bearer ')) return null;
  try {
    const payload = jwt.verify(header.slice(7), config.jwtSecret) as { userType?: unknown };
    return typeof payload.userType === 'string' ? payload.userType : null;
  } catch { return null; }
}

// Public: serve an uploaded image straight from the database.
router.get('/media/:id', async (req, res, next) => {
  try {
    const useThumb = String(req.query.thumb || '') === '1';
    const result = await pool.query(`SELECT content_type, ${useThumb ? 'COALESCE(thumb_data, data)' : 'data'} AS data FROM app_media WHERE id=$1`, [req.params.id]);
    const row = result.rows[0];
    if (!row) return res.status(404).json({ success: false, message: 'الصورة غير موجودة.' });
    res.setHeader('Content-Type', useThumb ? 'image/webp' : row.content_type);
    res.setHeader('Cache-Control', 'public, max-age=86400');
    return res.send(row.data);
  } catch (error) { return next(error); }
});

// Admin: upload a phone image as base64, stored in Neon (no external service).
router.post('/admin/media/upload', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    const parsed = z.object({
      fileName: z.string().trim().max(180).optional(),
      contentType: z.string().trim().max(100),
      dataBase64: z.string().min(1),
      thumbBase64: z.string().optional()
    }).safeParse(req.body);
    if (!parsed.success) return res.status(400).json({ success: false, message: 'بيانات الصورة غير صحيحة.' });
    const { fileName, contentType, dataBase64, thumbBase64 } = parsed.data;
    if (!allowedTypes.has(contentType)) return res.status(400).json({ success: false, message: 'الصور المدعومة: JPG و PNG و WebP و AVIF.' });
    const bytes = Buffer.from(dataBase64, 'base64');
    if (!bytes.length || bytes.length > maxBytes) return res.status(400).json({ success: false, message: 'حجم الصورة يجب أن يكون أقل من 4 ميجابايت.' });
    const thumb = thumbBase64 ? Buffer.from(thumbBase64, 'base64') : null;
    const result = await pool.query(
      'INSERT INTO app_media(content_type,data,thumb_data,file_name,created_by) VALUES($1,$2,$3,$4,$5) RETURNING id',
      [contentType, bytes, thumb && thumb.length ? thumb : null, fileName || null, req.authUser!.id],
    );
    const id = result.rows[0].id;
    return res.json({ success: true, id, url: `/api/media/${id}`, thumbUrl: thumb && thumb.length ? `/api/media/${id}?thumb=1` : undefined });
  } catch (error) { return next(error); }
});

// Any signed-in user (a customer attaching photos to a review, a courier sharing proof).
router.post('/media/upload', requireAuth, async (req, res, next) => {
  try {
    const parsed = z.object({
      fileName: z.string().trim().max(180).optional(),
      contentType: z.string().trim().max(100),
      dataBase64: z.string().min(1),
      thumbBase64: z.string().optional()
    }).safeParse(req.body);
    if (!parsed.success) return res.status(400).json({ success: false, message: 'بيانات الصورة غير صحيحة.' });
    const { fileName, contentType, dataBase64, thumbBase64 } = parsed.data;
    if (!allowedTypes.has(contentType)) return res.status(400).json({ success: false, message: 'الصور المدعومة: JPG و PNG و WebP و AVIF.' });
    const bytes = Buffer.from(dataBase64, 'base64');
    if (!bytes.length || bytes.length > 2 * 1024 * 1024) return res.status(400).json({ success: false, message: 'حجم الصورة يجب أن يكون أقل من 2 ميجابايت.' });
    const used = await pool.query('SELECT COUNT(*)::int AS c FROM app_media WHERE created_by=$1', [req.authUser!.id]);
    if (Number(used.rows[0].c) >= 60) return res.status(429).json({ success: false, message: 'وصلت الحد الأقصى للصور المسموح بها.' });
    const thumb = thumbBase64 ? Buffer.from(thumbBase64, 'base64') : null;
    const result = await pool.query(
      'INSERT INTO app_media(content_type,data,thumb_data,file_name,created_by) VALUES($1,$2,$3,$4,$5) RETURNING id',
      [contentType, bytes, thumb && thumb.length ? thumb : null, fileName || null, req.authUser!.id],
    );
    const id = result.rows[0].id;
    return res.json({ success: true, id, url: `/api/media/${id}`, thumbUrl: thumb && thumb.length ? `/api/media/${id}?thumb=1` : undefined });
  } catch (error) { return next(error); }
});

// Public banners for the mobile apps.
router.get('/banners', async (req, res, next) => {
  try {
    const placement = String(req.query.placement || 'all').slice(0, 40);
    const role = optionalRole(req);
    const result = await pool.query(
      `SELECT id,title_ar,subtitle_ar,image_url,target_url,placement,sort_order,audience,ab_group
       FROM app_banners WHERE is_active AND (placement=$1 OR placement='all')
         AND (audience='all' OR audience=$2)
         AND (starts_at IS NULL OR starts_at <= NOW())
         AND (ends_at IS NULL OR ends_at >= NOW())
       ORDER BY sort_order, created_at DESC LIMIT 40`,
      [placement, role || ''],
    );
    const rows = result.rows as Array<Record<string, unknown>>;
    // A/B testing: banners sharing an ab_group compete; serve exactly one variant (randomly) per group.
    const byGroup = new Map<string, Array<Record<string, unknown>>>();
    const output: Array<Record<string, unknown>> = [];
    for (const row of rows) {
      const group = typeof row.ab_group === 'string' && row.ab_group.trim() ? row.ab_group.trim() : null;
      if (!group) { output.push(row); continue; }
      const list = byGroup.get(group) || [];
      list.push(row);
      byGroup.set(group, list);
    }
    for (const list of byGroup.values()) {
      const pick = list[Math.floor(Math.random() * list.length)];
      output.push(pick);
    }
    output.sort((a, b) => Number(a.sort_order ?? 0) - Number(b.sort_order ?? 0));
    const served = output.slice(0, 20);
    // count an impression for each served banner
    if (served.length) {
      const ids = served.map((r) => r.id);
      await pool.query('UPDATE app_banners SET impressions=impressions+1 WHERE id = ANY($1::uuid[])', [ids]);
    }
    return res.json({ success: true, banners: served });
  } catch (error) { return next(error); }
});

router.post('/banners/:id/click', async (req, res, next) => {
  try { await pool.query('UPDATE app_banners SET click_count=click_count+1 WHERE id=$1', [req.params.id]); return res.json({ success: true }); }
  catch (error) { return next(error); }
});

router.get('/admin/banners', requireAuth, requireAdmin, async (_req, res, next) => {
  try {
    const result = await pool.query('SELECT * FROM app_banners ORDER BY sort_order, created_at DESC');
    return res.json({ success: true, banners: result.rows });
  } catch (error) { return next(error); }
});

const bannerSchema = z.object({
  titleAr: z.string().trim().min(2).max(160),
  subtitleAr: z.string().trim().max(240).optional().nullable(),
  imageUrl: z.string().trim().min(1).max(2048),
  targetUrl: z.string().trim().max(2048).optional().nullable(),
  placement: z.enum(['all', 'shop', 'admin', 'delivery']).default('all'),
  audience: z.enum(['all', 'customer', 'admin', 'courier', 'staff']).default('all'),
  isActive: z.boolean().default(true),
  sortOrder: z.number().int().min(0).max(10000).default(0),
  startsAt: z.string().datetime().optional().nullable(),
  endsAt: z.string().datetime().optional().nullable(),
  abGroup: z.string().trim().max(60).optional().nullable(),
});

router.post('/admin/banners', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    const parsed = bannerSchema.safeParse(req.body);
    if (!parsed.success) return res.status(400).json({ success: false, message: 'بيانات الإعلان غير صحيحة.' });
    const b = parsed.data;
    const result = await pool.query(
      `INSERT INTO app_banners(title_ar,subtitle_ar,image_url,target_url,placement,is_active,sort_order,starts_at,ends_at,audience,ab_group)
       VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11) RETURNING id`,
      [b.titleAr, b.subtitleAr || null, b.imageUrl, b.targetUrl || null, b.placement, b.isActive, b.sortOrder, b.startsAt || null, b.endsAt || null, b.audience, b.abGroup || null],
    );
    return res.json({ success: true, id: result.rows[0].id });
  } catch (error) { return next(error); }
});

router.put('/admin/banners/:id', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    const parsed = bannerSchema.safeParse(req.body);
    if (!parsed.success) return res.status(400).json({ success: false, message: 'بيانات الإعلان غير صحيحة.' });
    const b = parsed.data;
    await pool.query(
      `UPDATE app_banners SET title_ar=$1,subtitle_ar=$2,image_url=$3,target_url=$4,placement=$5,is_active=$6,sort_order=$7,starts_at=$8,ends_at=$9,audience=$10,ab_group=$11 WHERE id=$12`,
      [b.titleAr, b.subtitleAr || null, b.imageUrl, b.targetUrl || null, b.placement, b.isActive, b.sortOrder, b.startsAt || null, b.endsAt || null, b.audience, b.abGroup || null, req.params.id],
    );
    return res.json({ success: true });
  } catch (error) { return next(error); }
});

router.get('/admin/banners/ab-stats', requireAuth, requireAdmin, async (_req, res, next) => {
  try {
    const r = await pool.query(
      `SELECT id,title_ar,ab_group,impressions,click_count,
              CASE WHEN impressions>0 THEN ROUND(click_count::numeric/impressions,4) ELSE 0 END AS ctr
       FROM app_banners WHERE ab_group IS NOT NULL ORDER BY ab_group, created_at`,
    );
    const groups = new Map<string, Array<Record<string, unknown>>>();
    for (const row of r.rows as Array<Record<string, unknown>>) {
      const g = String(row.ab_group);
      const list = groups.get(g) || [];
      list.push(row);
      groups.set(g, list);
    }
    const out = [...groups.entries()].map(([group, variants]) => {
      const sorted = [...variants].sort((a, b) => Number(b.ctr ?? 0) - Number(a.ctr ?? 0));
      return { group, variants: sorted, leader: sorted[0]?.id ?? null };
    });
    return res.json({ success: true, groups: out });
  } catch (error) { return next(error); }
});

router.delete('/admin/banners/:id', requireAuth, requireAdmin, async (req, res, next) => {
  try { await pool.query('DELETE FROM app_banners WHERE id=$1', [req.params.id]); return res.json({ success: true }); }
  catch (error) { return next(error); }
});

// Notifications for signed-in app users.
router.get('/notifications', requireAuth, async (req, res, next) => {
  try {
    const role = req.authUser!.userType;
    const result = await pool.query(
      `SELECT n.id,n.title_ar,n.body_ar,n.image_url,n.created_at,
              EXISTS(SELECT 1 FROM app_notification_reads r WHERE r.notification_id=n.id AND r.user_id=$2) AS is_read
       FROM app_notifications n
       WHERE n.target_role=$1 OR n.user_id=$2 OR ($1='customer' AND n.target_role='all')
       ORDER BY n.created_at DESC LIMIT 50`,
      [role, req.authUser!.id],
    );
    const unread = result.rows.filter((r) => !r.is_read).length;
    return res.json({ success: true, notifications: result.rows, unread });
  } catch (error) { return next(error); }
});

router.post('/notifications/:id/read', requireAuth, async (req, res, next) => {
  try {
    await pool.query(
      'INSERT INTO app_notification_reads(notification_id,user_id) VALUES($1,$2) ON CONFLICT DO NOTHING',
      [req.params.id, req.authUser!.id],
    );
    return res.json({ success: true });
  } catch (error) { return next(error); }
});

router.get('/admin/notifications', requireAuth, requireAdmin, async (_req, res, next) => {
  try {
    const result = await pool.query('SELECT * FROM app_notifications ORDER BY created_at DESC LIMIT 100');
    return res.json({ success: true, notifications: result.rows });
  } catch (error) { return next(error); }
});

const notificationSchema = z.object({
  titleAr: z.string().trim().min(2).max(160),
  bodyAr: z.string().trim().min(2).max(1000),
  targetRole: z.enum(['all', 'customer', 'admin', 'courier', 'staff']).default('all'),
  imageUrl: z.string().trim().max(2048).optional().nullable(),
});

router.post('/admin/notifications', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    const parsed = notificationSchema.safeParse(req.body);
    if (!parsed.success) return res.status(400).json({ success: false, message: 'بيانات التنبيه غير صحيحة.' });
    const n = parsed.data;
    const result = await pool.query(
      'INSERT INTO app_notifications(title_ar,body_ar,target_role,image_url,created_by) VALUES($1,$2,$3,$4,$5) RETURNING id',
      [n.titleAr, n.bodyAr, n.targetRole, n.imageUrl || null, req.authUser!.id],
    );
    const push = await sendPushToRoles([n.targetRole], n.titleAr, n.bodyAr, n.imageUrl);
    return res.json({ success: true, id: result.rows[0].id, push });
  } catch (error) { return next(error); }
});

router.delete('/admin/notifications/:id', requireAuth, requireAdmin, async (req, res, next) => {
  try { await pool.query('DELETE FROM app_notifications WHERE id=$1', [req.params.id]); return res.json({ success: true }); }
  catch (error) { return next(error); }
});

// Push token registration (real Firebase delivery is enabled once server credentials are added).
router.post('/push-tokens', requireAuth, async (req, res, next) => {
  try {
    const parsed = z.object({ token: z.string().trim().min(10).max(512), platform: z.string().trim().max(20).default('android') }).safeParse(req.body);
    if (!parsed.success) return res.status(400).json({ success: false, message: 'رمز الإشعارات غير صالح.' });
    await pool.query(
      `INSERT INTO app_push_tokens(user_id,token,platform) VALUES($1,$2,$3)
       ON CONFLICT (token) DO UPDATE SET user_id=EXCLUDED.user_id, platform=EXCLUDED.platform, created_at=NOW()`,
      [req.authUser!.id, parsed.data.token, parsed.data.platform],
    );
    return res.json({ success: true });
  } catch (error) { return next(error); }
});

router.get('/admin/push-tokens', requireAuth, requireAdmin, async (_req, res, next) => {
  try {
    const result = await pool.query('SELECT platform, COUNT(*)::int AS count FROM app_push_tokens GROUP BY platform');
    return res.json({ success: true, configured: pushConfigured(), tokens: result.rows });
  } catch (error) { return next(error); }
});

// Settings: social integrations, auto-reply and preferences.
router.get('/admin/settings', requireAuth, requireAdmin, async (_req, res, next) => {
  try {
    const result = await pool.query('SELECT key, value, updated_at FROM app_settings ORDER BY key');
    const settings: Record<string, unknown> = {};
    for (const row of result.rows) settings[row.key] = row.value;
    const extra = await pool.query("SELECT setting_key,setting_value FROM store_settings WHERE setting_key IN ('delivery_fee_lyd','courier_fee_lyd','store_name','brand_primary','brand_secondary')");
    const general: Record<string, unknown> = (settings.general as Record<string, unknown>) || {};
    for (const row of extra.rows) {
      const key = row.setting_key === 'delivery_fee_lyd' ? 'deliveryFeeLyd'
        : row.setting_key === 'courier_fee_lyd' ? 'courierFeeLyd'
        : row.setting_key === 'store_name' ? 'storeName'
        : row.setting_key === 'brand_primary' ? 'brandPrimary' : 'brandSecondary';
      if (general[key] == null) general[key] = row.setting_value;
    }
    settings.general = general;
    return res.json({ success: true, settings });
  } catch (error) { return next(error); }
});

router.put('/admin/settings/:key', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    const key = String(req.params.key);
    if (!['general', 'social', 'auto_reply', 'notifications', 'loyalty', 'canned_replies'].includes(key)) {
      return res.status(400).json({ success: false, message: 'مفتاح الإعدادات غير معروف.' });
    }
    const parsed = z.object({ value: z.record(z.unknown()) }).safeParse(req.body);
    if (!parsed.success) return res.status(400).json({ success: false, message: 'صيغة الإعدادات غير صحيحة.' });
    await pool.query(
      `INSERT INTO app_settings(key,value,updated_by) VALUES($1,$2,$3)
       ON CONFLICT (key) DO UPDATE SET value=EXCLUDED.value, updated_by=EXCLUDED.updated_by, updated_at=NOW()`,
      [key, parsed.data.value, req.authUser!.id],
    );
    if (key === 'general') {
      const fee = Math.max(0, Number(parsed.data.value.deliveryFeeLyd ?? 0) || 0);
      const courier = Math.max(0, Number(parsed.data.value.courierFeeLyd ?? 0) || 0);
      for (const [k, v] of [['delivery_fee_lyd', fee], ['courier_fee_lyd', courier]] as const) {
        await pool.query(
          `INSERT INTO store_settings(setting_key,setting_value,updated_at) VALUES($1,$2,NOW())
           ON CONFLICT (setting_key) DO UPDATE SET setting_value=EXCLUDED.setting_value, updated_at=NOW()`,
          [k, JSON.stringify(v)],
        );
      }
    }
    return res.json({ success: true });
  } catch (error) { return next(error); }
});

// Helper used by webhooks to resolve the configured auto-reply text.
export async function resolveAutoReply(incomingText?: string): Promise<string | null> {
  try {
    const result = await pool.query("SELECT value FROM app_settings WHERE key='auto_reply'");
    const value = result.rows[0]?.value as { enabled?: boolean; message?: string; mode?: 'canned'|'ai' } | undefined;
    if (!value?.enabled) return null;
    if (value.mode === 'ai') {
      const ai = await generateAiReply(incomingText || '');
      if (ai) return ai;
    }
    return (value.message?.trim() || professionalFallback());
  } catch { return null; }
}

router.get('/settings/:key', async (req, res, next) => {
  try {
    if (!publicSettingKeys.has(req.params.key)) return res.status(404).json({ success: false, message: 'غير موجود.' });
    const result = await pool.query('SELECT value FROM app_settings WHERE key=$1', [req.params.key]);
    const value: Record<string, unknown> = { ...((result.rows[0]?.value as Record<string, unknown>) || {}) };
    if (req.params.key === 'general') {
      const extra = await pool.query("SELECT setting_key,setting_value FROM store_settings WHERE setting_key IN ('delivery_fee_lyd','courier_fee_lyd','store_name','brand_primary','brand_secondary')");
      for (const row of extra.rows) {
        const k = row.setting_key === 'delivery_fee_lyd' ? 'deliveryFeeLyd'
          : row.setting_key === 'courier_fee_lyd' ? 'courierFeeLyd'
          : row.setting_key === 'store_name' ? 'storeName'
          : row.setting_key === 'brand_primary' ? 'brandPrimary' : 'brandSecondary';
        if (value[k] == null) value[k] = row.setting_value;
      }
    }
    return res.json({ success: true, value });
  } catch (error) { return next(error); }
});

router.get('/admin/settings/export', requireAuth, requireAdmin, async (_req, res, next) => {
  try {
    const r = await pool.query('SELECT key,value FROM app_settings ORDER BY key');
    const out: Record<string, unknown> = {};
    for (const row of r.rows) out[row.key] = row.value;
    return res.json({ success: true, settings: out });
  } catch (e) { return next(e); }
});

router.put('/admin/settings/import', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    const b = z.object({ settings: z.record(z.record(z.unknown())) }).safeParse(req.body);
    if (!b.success) return res.status(400).json({ success: false, message: 'صيغة الإعدادات غير صحيحة.' });
    for (const [key, value] of Object.entries(b.data.settings)) {
      await pool.query(
        `INSERT INTO app_settings(key,value,updated_by) VALUES($1,$2,$3)
         ON CONFLICT(key) DO UPDATE SET value=EXCLUDED.value,updated_by=EXCLUDED.updated_by,updated_at=NOW()`,
        [key, value, req.authUser!.id],
      );
    }
    return res.json({ success: true });
  } catch (e) { return next(e); }
});

export default router;
