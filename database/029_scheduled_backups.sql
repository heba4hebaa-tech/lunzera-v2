-- V0.99: scheduled backups stored inside the database.
CREATE TABLE IF NOT EXISTS app_backups (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  kind VARCHAR(20) NOT NULL DEFAULT 'manual',
  size_bytes INTEGER NOT NULL DEFAULT 0,
  table_count INTEGER NOT NULL DEFAULT 0,
  data JSONB NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_app_backups_created ON app_backups(created_at DESC);
