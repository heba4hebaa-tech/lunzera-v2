# ترحيلات قاعدة بيانات LUNZERA

تُطبق ملفات SQL بترتيب أرقامها على قاعدة بيانات جديدة أو قائمة، مع نسخة احتياطية قبل أي ترحيل إنتاجي.

- V0.88: `017_social_care_team.sql`
- V0.89: `018_marketing_calendar.sql`
- V0.90: `019_customer_crm_loyalty.sql`
- V0.91: `020_loyalty_idempotency.sql`
- V0.94: `046_payments.sql` — نيّات الدفع الإلكتروني.
- V0.94: `047_notifications_prefs.sql` — تفضيلات الإشعارات + `cart_items.notified_at`.
- V0.94: `048_gift_options.sql` — خيارات الهدية على الطلبات.
- V0.94: `049_otp_login.sql` — تحديات تسجيل الدخول برمز.
- V0.94: `050_courier_ratings.sql` — تقييمات المندوبين.
- V0.94: `051_courier_shifts.sql` — ورديات المندوبين.
- V0.94: `052_purchase_orders.sql` — مراجعات الشراء وبنودها.
- V0.94: `053_approval_requests.sql` — سير الموافقات الداخلية.
- V0.94: `054_report_schedules.sql` — التقارير المجدولة وصندوق الصادر.
- V0.94: `055_reviews_reply.sql` — رد الإدارة على التقييمات.
- V0.94: `056_landing_pages.sql` — صفحات الهبوط.
- V0.94: `057_analytics_events.sql` — أحداث التحليلات.
- V0.94: `058_customer_segments.sql` — ملاحظات الشرائح (تُحسب ديناميكياً بلا جدول).
- V0.94: `059_search_fts.sql` — فهرس البحث الكامل على المنتجات.

لا تُعدّل ملفات الترحيل التي طُبقت مسبقاً على بيئة حية؛ تُنشأ ترحيلات تصحيحية جديدة عند الحاجة.
