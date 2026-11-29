-- V0.100: A/B ad testing for banners.
ALTER TABLE app_banners ADD COLUMN IF NOT EXISTS ab_group VARCHAR(60);
ALTER TABLE app_banners ADD COLUMN IF NOT EXISTS impressions INTEGER NOT NULL DEFAULT 0;

CREATE INDEX IF NOT EXISTS idx_banners_ab_group ON app_banners(ab_group) WHERE ab_group IS NOT NULL;
