-- Per-customer delivery fee overrides.
CREATE TABLE IF NOT EXISTS customer_delivery_overrides (
  user_id UUID PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  mode TEXT NOT NULL CHECK (mode IN ('full', 'percent', 'fixed')),
  value NUMERIC(7,2) NOT NULL DEFAULT 100,
  note TEXT,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_by UUID REFERENCES users(id) ON DELETE SET NULL
);
