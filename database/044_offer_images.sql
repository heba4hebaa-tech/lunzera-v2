-- Optional image-only offer creatives + persisted offer discount on orders.
ALTER TABLE product_offers ADD COLUMN IF NOT EXISTS image_url TEXT;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS offer_discount_lyd NUMERIC(12,3) NOT NULL DEFAULT 0;
