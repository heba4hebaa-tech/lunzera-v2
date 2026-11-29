-- V1.2: delivery notification events and arrived status.
ALTER TABLE app_notifications ADD COLUMN IF NOT EXISTS user_id UUID REFERENCES users(id) ON DELETE SET NULL;
CREATE INDEX IF NOT EXISTS idx_app_notifications_user ON app_notifications(user_id, created_at DESC);

ALTER TABLE delivery_events DROP CONSTRAINT IF EXISTS delivery_events_event_type_check;
ALTER TABLE delivery_events ADD CONSTRAINT delivery_events_event_type_check
  CHECK(event_type IN ('assigned','accepted','picked_up','out_for_delivery','arrived','delivered','failed_delivery','location_shared'));
