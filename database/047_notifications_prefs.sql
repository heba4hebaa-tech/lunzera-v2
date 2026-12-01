-- V0.94: تفضيلات الإشعارات لكل مستخدم (فئات: orders, delivery, payment, promotions).
CREATE TABLE IF NOT EXISTS notification_prefs (
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  category VARCHAR(20) NOT NULL CHECK (category IN ('orders','delivery','payment','promotions')),
  enabled BOOLEAN NOT NULL DEFAULT TRUE,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (user_id, category)
);
CREATE INDEX IF NOT EXISTS idx_notification_prefs_user ON notification_prefs(user_id);

-- V0.94: عامل استعادة السلة المتروكة يرسل التذكير مرة واحدة فقط لكل سلة.
ALTER TABLE cart_items ADD COLUMN IF NOT EXISTS notified_at TIMESTAMPTZ;
