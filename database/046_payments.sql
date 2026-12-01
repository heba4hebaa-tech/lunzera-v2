-- V0.94: نيّات الدفع الإلكتروني (provider-agnostic) مع مرجع المزوّد الفريد.
CREATE TABLE IF NOT EXISTS payment_intents (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id UUID NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
  customer_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  amount_lyd NUMERIC(14,3) NOT NULL DEFAULT 0 CHECK (amount_lyd >= 0),
  provider VARCHAR(40) NOT NULL DEFAULT 'manual_gateway',
  status VARCHAR(20) NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','processing','paid','failed','cancelled')),
  provider_ref VARCHAR(160),
  raw JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- مرجع المزوّد فريد (قيمة NULL متعددة مسموحة افتراضياً في Postgres).
CREATE UNIQUE INDEX IF NOT EXISTS idx_payment_intents_provider_ref ON payment_intents(provider_ref);
CREATE INDEX IF NOT EXISTS idx_payment_intents_order ON payment_intents(order_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_payment_intents_customer ON payment_intents(customer_id, created_at DESC);
