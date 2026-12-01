-- V0.94: خيارات الهدية على الطلب (رسالة + تغليف برسوم).
ALTER TABLE orders ADD COLUMN IF NOT EXISTS gift_message TEXT;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS gift_wrap BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS gift_wrap_fee_lyd NUMERIC(14,3) NOT NULL DEFAULT 0;
