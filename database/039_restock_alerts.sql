-- Reuse price alerts as a product watchlist for restock notifications.
ALTER TABLE price_alerts ADD COLUMN IF NOT EXISTS notify_on_restock BOOLEAN NOT NULL DEFAULT TRUE;
ALTER TABLE price_alerts ADD COLUMN IF NOT EXISTS last_stock_notified_at TIMESTAMPTZ;
