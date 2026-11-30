-- Courier fee per delivered order, separate from the customer delivery fee.
INSERT INTO store_settings(setting_key, setting_value, updated_at)
VALUES ('courier_fee_lyd', '0'::jsonb, NOW())
ON CONFLICT (setting_key) DO NOTHING;

ALTER TABLE orders ADD COLUMN IF NOT EXISTS courier_fee_lyd NUMERIC(12,3) NOT NULL DEFAULT 0;
