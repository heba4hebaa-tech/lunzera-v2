import { createHash, randomInt } from 'node:crypto';

export const OTP_TTL_MINUTES = 5;
export const OTP_MAX_ATTEMPTS = 5;
export const OTP_LENGTH = 6;

/** Phone normalization shared by OTP request/verify (matches login: trim, digits kept as stored). */
export function normalizePhone(raw: string): string {
  return String(raw || '').trim();
}

export function generateOtpCode(): string {
  return String(randomInt(0, 1_000_000)).padStart(OTP_LENGTH, '0');
}

/** SHA-256(code + secret pepper) — the secret comes from OTP_HASH_SECRET (JWT_SECRET fallback). */
export function hashOtpCode(code: string, secret: string): string {
  return createHash('sha256').update(`${secret}:${code}`).digest('hex');
}

export type OtpChallengeRow = {
  code_hash: string;
  expires_at: Date | string;
  attempts: number | string;
  consumed_at: Date | string | null;
};

export type OtpVerifyResult =
  | { ok: true }
  | { ok: false; reason: 'consumed' | 'expired' | 'attempts' | 'mismatch' };

/** Pure verification used by /auth/otp/verify; the caller persists attempt increments. */
export function checkOtpChallenge(row: OtpChallengeRow, code: string, secret: string, now: Date = new Date()): OtpVerifyResult {
  if (row.consumed_at) return { ok: false, reason: 'consumed' };
  if (new Date(row.expires_at).getTime() <= now.getTime()) return { ok: false, reason: 'expired' };
  if (Number(row.attempts) >= OTP_MAX_ATTEMPTS) return { ok: false, reason: 'attempts' };
  const expected = row.code_hash;
  const actual = hashOtpCode(code, secret);
  if (expected.length !== actual.length || !timingSafeStringEqual(expected, actual)) return { ok: false, reason: 'mismatch' };
  return { ok: true };
}

function timingSafeStringEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}
