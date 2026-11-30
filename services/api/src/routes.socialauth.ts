import { Router } from 'express';
import { z } from 'zod';
import { pool } from './db';
import { signAccessToken } from './auth';

const router = Router();

type SocialProvider = 'google' | 'apple' | 'facebook';

function providerConfigured(provider: SocialProvider): boolean {
  switch (provider) {
    case 'google': return Boolean(process.env.SOCIAL_GOOGLE_CLIENT_ID);
    case 'apple': return Boolean(process.env.SOCIAL_APPLE_CLIENT_ID);
    case 'facebook': return Boolean(process.env.SOCIAL_FACEBOOK_APP_ID);
    default: return false;
  }
}

/** Normalized identity extracted from a verified provider token. */
type SocialIdentity = { providerUserId: string; email?: string; emailVerified?: boolean; fullName?: string };

async function verifySocialToken(provider: SocialProvider, idToken: string): Promise<SocialIdentity | null> {
  if (provider === 'google') {
    // Google id_token verification via the public tokeninfo endpoint; no client secret required.
    const r = await fetch('https://oauth2.googleapis.com/tokeninfo?id_token=' + encodeURIComponent(idToken));
    if (!r.ok) return null;
    const info = await r.json() as { sub?: string; email?: string; email_verified?: string | boolean; name?: string; aud?: string };
    if (!info.sub) return null;
    if (info.aud && process.env.SOCIAL_GOOGLE_CLIENT_ID && info.aud !== process.env.SOCIAL_GOOGLE_CLIENT_ID) return null;
    return {
      providerUserId: info.sub,
      email: info.email?.toLowerCase(),
      emailVerified: info.email_verified === true || info.email_verified === 'true',
      fullName: info.name,
    };
  }
  // Apple / Facebook verification requires provider keys + full OAuth wiring; not enabled here.
  return null;
}

// Social login (Google / Apple / Facebook). Creates/links an account and returns a session token.
router.post('/auth/social', async (req, res, next) => {
  try {
    const parsed = z.object({
      provider: z.enum(['google', 'apple', 'facebook']),
      idToken: z.string().trim().min(1).max(8192),
    }).safeParse(req.body);
    if (!parsed.success) return res.status(400).json({ success: false, message: 'بيانات تسجيل الدخول الاجتماعي غير صحيحة.' });

    const { provider, idToken } = parsed.data;
    if (!providerConfigured(provider)) {
      return res.status(503).json({ success: false, code: 'SOCIAL_DISABLED', message: `تسجيل الدخول عبر ${provider} غير مفعّل. أضف مفاتيح المزوّد إلى بيئة الخادم.` });
    }

    const identity = await verifySocialToken(provider, idToken);
    if (!identity) return res.status(401).json({ success: false, message: 'تعذر التحقق من حساب المزوّد.' });

    // existing linked account?
    const linked = await pool.query('SELECT user_id FROM user_social_accounts WHERE provider=$1 AND provider_user_id=$2 LIMIT 1', [provider, identity.providerUserId]);
    let userId: string;

    if (linked.rowCount) {
      userId = linked.rows[0].user_id;
    } else {
      // match an existing user by verified email, else create a new customer
      let existing: { rows: Array<{ id: string }>; rowCount: number | null };
      if (identity.email && identity.emailVerified) {
        existing = await pool.query('SELECT id FROM users WHERE lower(email)=$1 AND is_active=TRUE LIMIT 1', [identity.email]);
      } else {
        existing = { rows: [], rowCount: 0 };
      }

      if (existing.rowCount) {
        userId = existing.rows[0].id;
      } else {
        const created = await pool.query(
          `INSERT INTO users(full_name, email, user_type, is_active, password_hash)
           VALUES($1,$2,'customer',TRUE,NULL) RETURNING id`,
          [identity.fullName || identity.email?.split('@')[0] || 'User', identity.emailVerified ? (identity.email || null) : null],
        );
        userId = created.rows[0].id;
      }

      await pool.query(
        'INSERT INTO user_social_accounts(user_id,provider,provider_user_id,email) VALUES($1,$2,$3,$4) ON CONFLICT(provider,provider_user_id) DO NOTHING',
        [userId, provider, identity.providerUserId, identity.email || null],
      );
    }

    const user = await pool.query('SELECT id, full_name, phone, email, user_type, token_version FROM users WHERE id=$1 LIMIT 1', [userId]);
    const row = user.rows[0];
    const token = signAccessToken({ id: row.id, userType: row.user_type, version: row.token_version });
    return res.json({ success: true, token, user: { id: row.id, fullName: row.full_name, phone: row.phone, email: row.email, userType: row.user_type } });
  } catch (error) { return next(error); }
});

// Which social providers are configured (for showing login buttons).
router.get('/auth/social/providers', async (_req, res) => {
  res.json({
    success: true,
    providers: {
      google: providerConfigured('google'),
      apple: providerConfigured('apple'),
      facebook: providerConfigured('facebook'),
    },
  });
});

export default router;
