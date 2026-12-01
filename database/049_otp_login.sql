-- V0.94: تسجيل الدخول برمز OTP لمرة واحدة (صلاحية 5 دقائق، 5 محاولات).
CREATE TABLE IF NOT EXISTS otp_challenges (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  phone VARCHAR(32) NOT NULL,
  code_hash VARCHAR(160) NOT NULL,
  expires_at TIMESTAMPTZ NOT NULL,
  attempts INTEGER NOT NULL DEFAULT 0,
  consumed_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_otp_challenges_phone ON otp_challenges(phone, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_otp_challenges_expiry ON otp_challenges(expires_at);
