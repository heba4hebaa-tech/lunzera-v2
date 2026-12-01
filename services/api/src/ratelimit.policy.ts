/** Exempt paths for the global /api rate limit (P7): probes and provider webhooks. */
const EXEMPT_EXACT = ['/api/live', '/api/ready', '/api/health'];
const EXEMPT_PREFIXES = [
  '/api/meta/webhook',
  '/api/whatsapp/webhook',
  '/api/instagram/webhook',
  '/api/payments/webhook',
];

/** `originalUrl` may include a query string; only the path portion is considered. */
export function isRateLimitExempt(originalUrl: string): boolean {
  const path = originalUrl.split('?')[0];
  if (EXEMPT_EXACT.includes(path)) return true;
  return EXEMPT_PREFIXES.some((prefix) => path === prefix || path.startsWith(`${prefix}/`));
}

import rateLimit from 'express-rate-limit';
import type { Request, Response } from 'express';

/** P7: global /api limiter (600 req/15 min per IP); probes + provider webhooks exempt. */
export function globalRateLimit() {
  const limiter = rateLimit({
    windowMs: 15 * 60 * 1000,
    max: 600,
    standardHeaders: true,
    legacyHeaders: false,
    message: { success: false, message: 'طلبات كثيرة. حاول بعد قليل.' },
  });
  return (req: Request, res: Response, next: (err?: unknown) => void): void => {
    if (isRateLimitExempt(req.originalUrl || req.url)) { next(); return; }
    limiter(req, res, next);
  };
}
