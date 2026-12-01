-- عكس V0.94 (revert) — **احتفظ بنسخة احتياطية كاملة واختبر على بيئة اختبار أولاً!**
-- لا يُطبَّق تلقائياً. شغّله يدوياً على القاعدة الحية بعد استرجاع backup.
-- عكس الإضافات (additive → drop) بالترتيب الصحيح. البيانات التي أُدخلت في جداولي تُحذف معها.

BEGIN;

-- الجداول المُنشأة (046..060) — احذف الابن قبل الأب.
DROP TABLE IF EXISTS purchase_order_items CASCADE;
DROP TABLE IF EXISTS purchase_orders CASCADE;
DROP TABLE IF EXISTS report_outbox CASCADE;
DROP TABLE IF EXISTS report_schedules CASCADE;
DROP TABLE IF EXISTS approval_requests CASCADE;
DROP TABLE IF EXISTS courier_ratings CASCADE;
DROP TABLE IF EXISTS courier_shifts CASCADE;
DROP TABLE IF EXISTS payment_intents CASCADE;
DROP TABLE IF EXISTS notification_prefs CASCADE;
DROP TABLE IF EXISTS otp_challenges CASCADE;
DROP TABLE IF EXISTS analytics_events CASCADE;
DROP TABLE IF EXISTS landing_pages CASCADE;
DROP TABLE IF EXISTS restock_alerts CASCADE;

-- 048: أعمدة الهدية على orders.
ALTER TABLE orders DROP COLUMN IF EXISTS gift_message;
ALTER TABLE orders DROP COLUMN IF EXISTS gift_wrap;
ALTER TABLE orders DROP COLUMN IF EXISTS gift_wrap_fee_lyd;

-- 047: عمود notified_at على cart_items.
ALTER TABLE cart_items DROP COLUMN IF EXISTS notified_at;

-- 055: رد الإدارة على التقييمات.
ALTER TABLE product_reviews DROP COLUMN IF EXISTS reply_text;
ALTER TABLE product_reviews DROP COLUMN IF EXISTS replied_at;

-- 059: البحث الكامل (FTS).
DROP INDEX IF EXISTS idx_products_search_vector;
ALTER TABLE products DROP COLUMN IF EXISTS search_vector;

-- تنظيف سجل الترحيلات (إن وُجد) لمعرفات V0.94.
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_name='schema_migrations') THEN
    DELETE FROM schema_migrations WHERE name ~ '^(04[6-9]|05[0-9]|060)_';
  END IF;
END $$;

COMMIT;
