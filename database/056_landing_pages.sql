-- V0.94: صفحات الهبوط التسويقية (slug فريد + منتجات + كوبون + SEO).
CREATE TABLE IF NOT EXISTS landing_pages (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  slug VARCHAR(60) NOT NULL UNIQUE CHECK (slug ~ '^[a-z0-9-]{3,60}$'),
  title VARCHAR(180) NOT NULL,
  subtitle VARCHAR(300),
  hero_image_url VARCHAR(2048),
  product_ids UUID[] NOT NULL DEFAULT '{}',
  coupon_code VARCHAR(48),
  is_published BOOLEAN NOT NULL DEFAULT FALSE,
  seo JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_by UUID REFERENCES users(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_landing_pages_published ON landing_pages(is_published, created_at DESC);
