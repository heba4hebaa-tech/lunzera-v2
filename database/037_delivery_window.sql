-- Optional customer-selected delivery time window on orders.
ALTER TABLE orders ADD COLUMN IF NOT EXISTS delivery_window TEXT;
CREATE INDEX IF NOT EXISTS idx_orders_delivery_window ON orders(delivery_window) WHERE delivery_window IS NOT NULL;
