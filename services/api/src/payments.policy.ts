import { createHmac, timingSafeEqual } from 'node:crypto';

/** Payment intent lifecycle — single source of truth for webhook/checkout state changes. */
export const PAYMENT_INTENT_TRANSITIONS: Readonly<Record<string, readonly string[]>> = {
  pending: ['processing', 'paid', 'failed', 'cancelled'],
  processing: ['paid', 'failed'],
  paid: [],
  failed: [],
  cancelled: [],
};

export function canTransitionPaymentIntent(from: string, to: string): boolean {
  if (from === to) return false;
  return PAYMENT_INTENT_TRANSITIONS[from]?.includes(to) ?? false;
}

export type WebhookCheck = { ok: true } | { ok: false; reason: 'missing_signature' | 'mismatch' | 'unsigned_forbidden' };

/**
 * Verifies the `x-signature` HMAC-SHA256 header of POST /api/payments/webhook.
 * - Secret configured: the signature must match (timing safe) or the call is rejected.
 * - No secret: unsigned calls are tolerated outside production only.
 */
export function verifyPaymentWebhookSignature(
  rawBody: Buffer | string | undefined,
  header: string | undefined,
  secret: string | undefined,
  nodeEnv: string,
): WebhookCheck {
  const trimmed = header?.trim() || '';
  if (secret) {
    if (!trimmed || !rawBody) return { ok: false, reason: 'missing_signature' };
    const expected = createHmac('sha256', secret).update(rawBody).digest();
    const suppliedHex = trimmed.startsWith('sha256=') ? trimmed.slice(7) : trimmed;
    let supplied: Buffer;
    try { supplied = Buffer.from(suppliedHex, 'hex'); } catch { return { ok: false, reason: 'mismatch' }; }
    if (supplied.length !== expected.length || !timingSafeEqual(supplied, expected)) return { ok: false, reason: 'mismatch' };
    return { ok: true };
  }
  if (nodeEnv === 'production') return { ok: false, reason: 'unsigned_forbidden' };
  return { ok: true };
}

/** Statuses the webhook may report for an intent. */
export const WEBHOOK_STATUSES = ['paid', 'failed'] as const;
export type WebhookStatus = (typeof WEBHOOK_STATUSES)[number];
