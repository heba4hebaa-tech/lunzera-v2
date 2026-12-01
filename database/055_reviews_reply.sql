-- V0.94: رد الإدارة على تقييمات المنتجات.
ALTER TABLE product_reviews ADD COLUMN IF NOT EXISTS reply_text TEXT;
ALTER TABLE product_reviews ADD COLUMN IF NOT EXISTS replied_at TIMESTAMPTZ;
