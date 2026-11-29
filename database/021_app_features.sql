-- V0.93: media uploads stored in the database, ads, notifications and settings.
CREATE TABLE IF NOT EXISTS app_media (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  content_type TEXT NOT NULL,
  data BYTEA NOT NULL,
  file_name TEXT,
  created_by UUID REFERENCES users(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS app_banners (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  title_ar TEXT NOT NULL,
  subtitle_ar TEXT,
  image_url TEXT NOT NULL,
  target_url TEXT,
  placement TEXT NOT NULL DEFAULT 'all',
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS app_notifications (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  title_ar TEXT NOT NULL,
  body_ar TEXT NOT NULL,
  target_role TEXT NOT NULL DEFAULT 'all',
  image_url TEXT,
  created_by UUID REFERENCES users(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS app_notification_reads (
  notification_id UUID NOT NULL REFERENCES app_notifications(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  read_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (notification_id, user_id)
);

CREATE TABLE IF NOT EXISTS app_push_tokens (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  token TEXT NOT NULL UNIQUE,
  platform TEXT NOT NULL DEFAULT 'android',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS app_settings (
  key TEXT PRIMARY KEY,
  value JSONB NOT NULL DEFAULT '{}'::jsonb,
  updated_by UUID REFERENCES users(id) ON DELETE SET NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

INSERT INTO app_settings(key, value) VALUES
  ('general', '{"storeName":"LUNZERA","supportPhone":"","whatsappNumber":""}'::jsonb),
  ('social', '{"metaPageId":"","metaAccessToken":"","metaVerifyToken":"","whatsappPhoneNumberId":"","whatsappAccessToken":"","whatsappVerifyToken":"","instagramAccountId":"","instagramAccessToken":""}'::jsonb),
  ('auto_reply', '{"enabled":false,"message":"مرحباً بك في LUNZERA، سنرد عليك في أقرب وقت.","keywords":[]}'::jsonb),
  ('notifications', '{"newOrder":true,"offers":true,"deliveryUpdates":true}'::jsonb)
ON CONFLICT (key) DO NOTHING;

CREATE INDEX IF NOT EXISTS idx_banners_active_placement ON app_banners(placement, sort_order) WHERE is_active;
CREATE INDEX IF NOT EXISTS idx_notifications_role_created ON app_notifications(target_role, created_at DESC);
