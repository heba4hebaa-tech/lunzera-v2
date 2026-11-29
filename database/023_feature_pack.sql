-- V0.94: thumbnails, scheduled banners, reviews, delivery proof and OTP.
ALTER TABLE app_media ADD COLUMN IF NOT EXISTS thumb_data BYTEA;
ALTER TABLE app_banners ADD COLUMN IF NOT EXISTS starts_at TIMESTAMPTZ;
ALTER TABLE app_banners ADD COLUMN IF NOT EXISTS ends_at TIMESTAMPTZ;
ALTER TABLE app_banners ADD COLUMN IF NOT EXISTS click_count INTEGER NOT NULL DEFAULT 0;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS delivery_otp VARCHAR(6);
ALTER TABLE orders ADD COLUMN IF NOT EXISTS proof_image_url TEXT;

CREATE TABLE IF NOT EXISTS product_reviews (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  product_id UUID NOT NULL REFERENCES products(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  rating INTEGER NOT NULL CHECK (rating BETWEEN 1 AND 5),
  body_ar TEXT NOT NULL,
  is_approved BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (product_id, user_id)
);

CREATE INDEX IF NOT EXISTS idx_reviews_product_approved ON product_reviews(product_id, is_approved, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_banners_schedule ON app_banners(is_active, starts_at, ends_at);
