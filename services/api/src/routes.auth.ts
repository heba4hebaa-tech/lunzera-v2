import { Router } from 'express';
import rateLimit from 'express-rate-limit';
import bcrypt from 'bcryptjs';
import { z } from 'zod';
import { pool } from './db';
import { requireAuth, signAccessToken } from './auth';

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
  password: z.string().min(10).max(72)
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

    const { fullName, phone, email, password } = parsed.data;
    const passwordHash = await bcrypt.hash(password, 12);
    const result = await pool.query(
      `INSERT INTO users (full_name, phone, email, password_hash, user_type)
       VALUES ($1, $2, $3, $4, 'customer')
       RETURNING id, full_name, phone, email, user_type`,
      [fullName, phone || null, email?.toLowerCase() || null, passwordHash]
    );
    const row = result.rows[0];
    const token = signAccessToken({ id: row.id, userType: row.user_type });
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
      `SELECT id, full_name, phone, email, password_hash, user_type, is_active
       FROM users WHERE lower(email) = $1 OR phone = $2 LIMIT 1`,
      [identifier, parsed.data.identifier]
    );
    const row = result.rows[0];
    if (!row || !row.is_active || !row.password_hash ||
        !(await bcrypt.compare(parsed.data.password, row.password_hash))) {
      return res.status(401).json({ success: false, message: 'بيانات الدخول غير صحيحة.' });
    }

    const token = signAccessToken({ id: row.id, userType: row.user_type });
    return res.json({ success: true, token, user: {
      id: row.id, fullName: row.full_name, phone: row.phone, email: row.email, userType: row.user_type
    }});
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
    await pool.query('UPDATE users SET password_hash=$1 WHERE id=$2', [await bcrypt.hash(newPassword, 12), req.authUser!.id]);
    return res.json({ success: true, message: 'تم تغيير كلمة المرور بنجاح.' });
  } catch (error) { return next(error); }
});

router.get('/me', requireAuth, async (req, res, next) => {
  try {
    const result = await pool.query(
      `SELECT id, full_name, phone, email, user_type, is_active
       FROM users WHERE id = $1 LIMIT 1`, [req.authUser!.id]
    );
    const row = result.rows[0];
    if (!row || !row.is_active) return res.status(401).json({ success: false, message: 'الحساب غير متاح.' });
    return res.json({ success: true, user: {
      id: row.id, fullName: row.full_name, phone: row.phone, email: row.email, userType: row.user_type
    }});
  } catch (error) { return next(error); }
});

export default router;
