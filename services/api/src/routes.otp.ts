import { Router } from 'express';
import rateLimit from 'express-rate-limit';
import { z } from 'zod';
import { pool } from './db';
import { signAccessToken } from './auth';
import { config } from './config';
import { generateOtpCode, hashOtpCode, normalizePhone, checkOtpChallenge, OTP_TTL_MINUTES, OTP_MAX_ATTEMPTS, type OtpChallengeRow } from './otp';

const router = Router();

const otpLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  max: 8,
  standardHeaders: true,
  legacyHeaders: false,
  message: { success: false, message: 'محاولات كثيرة. حاول بعد قليل.' },
});

const secret = (): string => process.env.OTP_HASH_SECRET || config.jwtSecret || 'otp-dev-secret';

const requestSchema = z.object({ phone: z.string().trim().min(5).max(30) });
const verifySchema = z.object({ phone: z.string().trim().min(5).max(30), code: z.string().trim().regex(/^\d{6}$/) });

/** S13: request a 6-digit OTP for phone login. */
router.post('/auth/otp/request', otpLimiter, async (req, res, next) => {
  const parsed = requestSchema.safeParse(req.body);
  if (!parsed.success) return res.status(400).json({ success: false, message: 'رقم الهاتف غير صحيح.' });
  try {
    const phone = normalizePhone(parsed.data.phone);
    // Only real, active customers/staff with a registered phone can receive codes.
    const user = await pool.query('SELECT id FROM users WHERE phone=$1 AND is_active=TRUE LIMIT 1', [phone]);
    if (!user.rowCount) {
      // Uniform response to avoid revealing which phones are registered.
      return res.json({ success: true, message: 'إن كان الرقم مسجلاً، فسيصلك الرمز.' });
    }
    const code = generateOtpCode();
    await pool.query(
      `INSERT INTO otp_challenges(phone, code_hash, expires_at) VALUES($1,$2,NOW() + ($3 || ' minutes')::interval)`,
      [phone, hashOtpCode(code, secret()), String(OTP_TTL_MINUTES)],
    );
    const smsProvider = (process.env.SMS_PROVIDER || '').trim();
    if (smsProvider) {
      // Real SMS gateway would be called here; wire provider config without breaking dev/test.
      console.log(JSON.stringify({ level: 'info', event: 'otp.sms_dispatch', phone: phone.replace(/\d(?=\d{4})/g, '*'), provider: smsProvider }));
    } else {
      // No SMS provider configured: log for development; never return the code in production.
      console.log(JSON.stringify({ level: 'info', event: 'otp.dev_code', phone: phone.replace(/\d(?=\d{4})/g, '*'), code }));
    }
    const body: Record<string, unknown> = { success: true, message: 'إن كان الرقم مسجلاً، فسيصلك الرمز.' };
    if (config.nodeEnv !== 'production' && !smsProvider) body.devCode = code;
    return res.json(body);
  } catch (e) { return next(e); }
});

/** S13: verify a 6-digit OTP and return the same token+user shape as /auth/login. */
router.post('/auth/otp/verify', otpLimiter, async (req, res, next) => {
  const parsed = verifySchema.safeParse(req.body);
  if (!parsed.success) return res.status(400).json({ success: false, message: 'رقم الهاتف أو الرمز غير صحيح.' });
  try {
    const phone = normalizePhone(parsed.data.phone);
    const challenge = await pool.query(
      `SELECT id, code_hash, expires_at, attempts, consumed_at FROM otp_challenges
       WHERE phone=$1 ORDER BY created_at DESC LIMIT 1`,
      [phone],
    );
    if (!challenge.rowCount) return res.status(401).json({ success: false, message: 'لا يوجد رمز مرسل. اطلب رمزاً جديداً.' });
    const row = challenge.rows[0] as OtpChallengeRow & { id: string };
    const result = checkOtpChallenge(row, parsed.data.code, secret());
    if (!result.ok) {
      if (result.reason === 'mismatch') {
        await pool.query('UPDATE otp_challenges SET attempts=attempts+1 WHERE id=$1', [row.id]);
      }
      const messages: Record<string, string> = {
        consumed: 'الرمز مستخدم من قبل. اطلب رمزاً جديداً.',
        expired: 'انتهت صلاحية الرمز. اطلب رمزاً جديداً.',
        attempts: `تجاوزت ${OTP_MAX_ATTEMPTS} محاولات. اطلب رمزاً جديداً.`,
        mismatch: 'الرمز غير صحيح.',
      };
      return res.status(401).json({ success: false, message: messages[result.reason] });
    }
    await pool.query('UPDATE otp_challenges SET consumed_at=NOW() WHERE id=$1', [row.id]);
    const user = await pool.query(
      'SELECT id, full_name, phone, email, user_type, token_version FROM users WHERE phone=$1 AND is_active=TRUE LIMIT 1',
      [phone],
    );
    if (!user.rowCount) return res.status(401).json({ success: false, message: 'الحساب غير موجود أو موقوف.' });
    const u = user.rows[0];
    const token = signAccessToken({ id: u.id, userType: u.user_type, version: u.token_version });
    return res.json({ success: true, token, user: { id: u.id, fullName: u.full_name, phone: u.phone, email: u.email, userType: u.user_type } });
  } catch (e) { return next(e); }
});

export default router;
