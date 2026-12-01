-- V0.94: تقييم المندوب بعد تسليم الطلب (تقييم فريد لكل طلب).
CREATE TABLE IF NOT EXISTS courier_ratings (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id UUID NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
  courier_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  customer_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  rating INTEGER NOT NULL CHECK (rating BETWEEN 1 AND 5),
  comment VARCHAR(500),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (order_id)
);

CREATE INDEX IF NOT EXISTS idx_courier_ratings_courier ON courier_ratings(courier_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_courier_ratings_order ON courier_ratings(order_id);
