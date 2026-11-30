-- Store which pricing zone was used for an order's delivery fee.
ALTER TABLE orders ADD COLUMN IF NOT EXISTS delivery_zone TEXT;
