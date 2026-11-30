import { Router } from 'express';
import rateLimit from 'express-rate-limit';
import bcrypt from 'bcryptjs';
import { z } from 'zod';
import { pool } from './db';
import { randomInt, createHash, randomBytes } from 'node:crypto';
import { requireAuth, signAccessToken } from './auth';
import { sendPushToUser } from './push';

const router = Router();
const createAuthLimiter = (limit: number) => rateLimit({
  windowMs: 15 * 60 * 1000,
  limit,
  standardHeaders: 'draft-7',
  legacyHeaders: false,
  message: { success: false, message: 'محاولات كثيرة. حاول بعد قليل.' }
});

// Keep registration traffic separate so it cannot consume the login allowance (and vice versa).
const registerLimiter = createAuthLimiter(5);
const loginLimiter = createAuthLimiter(12);

const registerSchema = z.object({
  fullName: z.string().trim().min(2).max(160),
  phone: z.string().trim().min(7).max(32).optional(),
  email: z.string().trim().email().max(254).optional(),
  password: z.string().min(10).max(72),
  referralCode: z.string().trim().min(3).max(24).optional()
}).refine((v) => Boolean(v.phone || v.email), {
  message: 'أدخل رقم الهاتف أو البريد الإلكتروني.'
});

const loginSchema = z.object({
  identifier: z.string().trim().min(3).max(254),
  password: z.string().min(1).max(72)
});

router.post('/register', registerLimiter, async (req, res, next) => {
  try {
    const parsed = registerSchema.safeParse(req.body);
    if (!parsed.success) return res.status(400).json({ success: false, message: 'بيانات التسجيل غير صحيحة.', errors: parsed.error.flatten() });

    const { fullName, phone, email, password, referralCode } = parsed.data;
    const passwordHash = await bcrypt.hash(password, 12);
    const result = await pool.query(
      `INSERT INTO users (full_name, phone, email, password_hash, user_type)
       VALUES ($1, $2, $3, $4, 'customer')
       RETURNING id, full_name, phone, email, user_type, token_version`,
      [fullName, phone || null, email?.toLowerCase() || null, passwordHash]
    );
    const row = result.rows[0];
    // Every customer gets an invite code so referrals work even before opening the loyalty page.
    const ownCode = 'LN-' + randomBytes(4).toString('hex').toUpperCase();
    await pool.query(
      `INSERT INTO referral_codes(user_id,code) VALUES($1,$2) ON CONFLICT(user_id) DO NOTHING`,
      [row.id, ownCode],
    );
    if (referralCode) {
      const owner = await pool.query('SELECT user_id FROM referral_codes WHERE UPPER(code)=UPPER($1)', [referralCode.trim()]);
      if (owner.rowCount && owner.rows[0].user_id !== row.id) {
        await pool.query(
          `INSERT INTO referrals(referrer_id,referred_id) VALUES($1,$2) ON CONFLICT(referred_id) DO NOTHING`,
          [owner.rows[0].user_id, row.id],
        );
      }
    }
    const token = signAccessToken({ id: row.id, userType: row.user_type, version: row.token_version });
    return res.status(201).json({ success: true, token, user: {
      id: row.id, fullName: row.full_name, phone: row.phone, email: row.email, userType: row.user_type
    }});
  } catch (error: any) {
    if (error?.code === '23505') return res.status(409).json({ success: false, message: 'رقم الهاتف أو البريد مستخدم بالفعل.' });
    return next(error);
  }
});

router.post('/login', loginLimiter, async (req, res, next) => {
  try {
    const parsed = loginSchema.safeParse(req.body);
    if (!parsed.success) return res.status(400).json({ success: false, message: 'أدخل بيانات دخول صحيحة.' });

    const identifier = parsed.data.identifier.toLowerCase();
    const result = await pool.query(
      `SELECT id, full_name, phone, email, password_hash, user_type, is_active, mfa_enabled, token_version
       FROM users WHERE lower(email) = $1 OR phone = $2 LIMIT 1`,
      [identifier, parsed.data.identifier]
    );
    const row = result.rows[0];
    if (!row || !row.is_active || !row.password_hash ||
        !(await bcrypt.compare(parsed.data.password, row.password_hash))) {
      return res.status(401).json({ success: false, message: 'بيانات الدخول غير صحيحة.' });
    }

    // Two-step verification: issue a one-time challenge instead of a token.
    if (row.mfa_enabled) {
      const code = String(randomInt(100000, 999999));
      const challenge = await pool.query(
        `INSERT INTO mfa_challenges(user_id, code_hash, attempts, used, expires_at)
         VALUES($1,$2,0,FALSE,NOW()+interval '10 minutes') RETURNING id`,
        [row.id, sha256(code)],
      );
      const challengeId = challenge.rows[0].id;
      await sendPushToUser(row.id, 'رمز التحقق', `رمز الدخول الخاص بك هو ${code} — صالح لمدة 10 دقائق.`);
      await pool.query(
        `INSERT INTO app_notifications(title_ar,body_ar,target_role,created_by) VALUES($1,$2,$3,$4)`,
        ['رمز التحقق', `رمز الدخول الخاص بك هو ${code} — صالح لمدة 10 دقائق.`, row.user_type === 'customer' ? 'customer' : row.user_type, row.id],
      );
      return res.json({ success: true, mfaRequired: true, challengeId, message: 'أرسلنا رمز التحقق، أدخله للمتابعة.' });
    }

    const token = signAccessToken({ id: row.id, userType: row.user_type, version: row.token_version });
    return res.json({ success: true, token, user: {
      id: row.id, fullName: row.full_name, phone: row.phone, email: row.email, userType: row.user_type
    }});
  } catch (error) { return next(error); }
});

function sha256(value: string): string {
  return createHash('sha256').update(value).digest('hex');
}

// Second step of two-factor login.
router.post('/mfa/verify', async (req, res, next) => {
  try {
    const parsed = z.object({ challengeId: z.string().uuid(), code: z.string().trim().regex(/^\d{6}$/) }).safeParse(req.body);
    if (!parsed.success) return res.status(400).json({ success: false, message: 'رمز التحقق غير صحيح.' });

    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      const found = await client.query('SELECT * FROM mfa_challenges WHERE id=$1 FOR UPDATE', [parsed.data.challengeId]);
      const challenge = found.rows[0];
      if (!challenge || challenge.used || new Date(challenge.expires_at).getTime() < Date.now() || Number(challenge.attempts) >= 5) {
        await client.query('ROLLBACK');
        return res.status(401).json({ success: false, message: 'انتهت صلاحية رمز التحقق. سجّل الدخول من جديد.' });
      }
      if (sha256(parsed.data.code) !== challenge.code_hash) {
        await client.query('UPDATE mfa_challenges SET attempts=attempts+1 WHERE id=$1', [challenge.id]);
        await client.query('COMMIT');
        return res.status(401).json({ success: false, message: 'رمز التحقق غير صحيح.' });
      }
      await client.query('UPDATE mfa_challenges SET used=TRUE WHERE id=$1', [challenge.id]);

      const user = await client.query(
        `SELECT id, full_name, phone, email, user_type, is_active, token_version FROM users WHERE id=$1 LIMIT 1`,
        [challenge.user_id],
      );
      const row = user.rows[0];
      if (!row || !row.is_active) {
        await client.query('ROLLBACK');
        return res.status(401).json({ success: false, message: 'الحساب غير متاح.' });
      }
      await client.query('COMMIT');

      const token = signAccessToken({ id: row.id, userType: row.user_type, version: row.token_version });
      return res.json({ success: true, token, user: {
        id: row.id, fullName: row.full_name, phone: row.phone, email: row.email, userType: row.user_type
      }});
    } catch (error) {
      await client.query('ROLLBACK').catch(() => undefined);
      throw error;
    } finally { client.release(); }
  } catch (error) { return next(error); }
});

router.get('/mfa/status', requireAuth, async (req, res, next) => {
  try {
    const r = await pool.query('SELECT mfa_enabled FROM users WHERE id=$1 LIMIT 1', [req.authUser!.id]);
    return res.json({ success: true, mfaEnabled: Boolean(r.rows[0]?.mfa_enabled) });
  } catch (error) { return next(error); }
});

router.post('/mfa/enable', requireAuth, async (req, res, next) => {
  try {
    await pool.query('UPDATE users SET mfa_enabled=TRUE WHERE id=$1', [req.authUser!.id]);
    return res.json({ success: true, message: 'تم تفعيل التحقق بخطوتين.' });
  } catch (error) { return next(error); }
});

router.post('/mfa/disable', requireAuth, async (req, res, next) => {
  try {
    await pool.query('UPDATE users SET mfa_enabled=FALSE WHERE id=$1', [req.authUser!.id]);
    await pool.query('UPDATE mfa_challenges SET used=TRUE WHERE user_id=$1 AND used=FALSE', [req.authUser!.id]);
    return res.json({ success: true, message: 'تم إيقاف التحقق بخطوتين.' });
  } catch (error) { return next(error); }
});

const changePasswordSchema = z.object({
  currentPassword: z.string().min(1).max(72),
  newPassword: z.string().min(10).max(72)
});

router.post('/change-password', requireAuth, async (req, res, next) => {
  try {
    const parsed = changePasswordSchema.safeParse(req.body);
    if (!parsed.success) return res.status(400).json({ success: false, message: 'كلمة المرور الجديدة يجب ألا تقل عن 10 أحرف.' });
    const { currentPassword, newPassword } = parsed.data;
    const result = await pool.query('SELECT password_hash FROM users WHERE id=$1 LIMIT 1', [req.authUser!.id]);
    const row = result.rows[0];
    if (!row?.password_hash || !(await bcrypt.compare(currentPassword, row.password_hash))) {
      return res.status(401).json({ success: false, message: 'كلمة المرور الحالية غير صحيحة.' });
    }
    await pool.query('UPDATE users SET password_hash=$1, token_version=token_version+1 WHERE id=$2', [await bcrypt.hash(newPassword, 12), req.authUser!.id]);
    return res.json({ success: true, message: 'تم تغيير كلمة المرور بنجاح.' });
  } catch (error) { return next(error); }
});

// Lets a passwordless (e.g. social) account create a password, and any user change it.
router.post('/set-password', requireAuth, async (req, res, next) => {
  try {
    const b = z.object({ newPassword: z.string().min(10).max(72), currentPassword: z.string().min(1).max(72).optional() }).safeParse(req.body);
    if (!b.success) return res.status(400).json({ success: false, message: 'كلمة المرور يجب أن تكون 10 أحرف على الأقل.' });
    const r = await pool.query('SELECT password_hash FROM users WHERE id=$1 LIMIT 1', [req.authUser!.id]);
    const hash = r.rows[0]?.password_hash;
    if (hash && !(b.data.currentPassword && await bcrypt.compare(b.data.currentPassword, hash))) {
      return res.status(401).json({ success: false, message: 'كلمة المرور الحالية غير صحيحة.' });
    }
    await pool.query('UPDATE users SET password_hash=$1, token_version=token_version+1 WHERE id=$2', [await bcrypt.hash(b.data.newPassword, 12), req.authUser!.id]);
    return res.json({ success: true, message: 'تم حفظ كلمة المرور.' });
  } catch (error) { return next(error); }
});

router.get('/me', requireAuth, async (req, res, next) => {
  try {
    const result = await pool.query(
      `SELECT id, full_name, phone, email, user_type, is_active, token_version
       FROM users WHERE id = $1 LIMIT 1`, [req.authUser!.id]
    );
    const row = result.rows[0];
    if (!row || !row.is_active) return res.status(401).json({ success: false, message: 'الحساب غير متاح.' });
    if (Number(row.token_version||0) !== Number(req.authVersion||0)) return res.status(401).json({ success:false, message:'تم تغيير كلمة المرور — سجّل الدخول من جديد.' });
    return res.json({ success: true, user: {
      id: row.id, fullName: row.full_name, phone: row.phone, email: row.email, userType: row.user_type
    }});
  } catch (error) { return next(error); }
});

export default router;
