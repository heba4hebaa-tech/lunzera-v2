-- V0.94: بحث كامل النص (FTS) على المنتجات بمعيار simple.
ALTER TABLE products ADD COLUMN IF NOT EXISTS search_vector tsvector
  GENERATED ALWAYS AS (
    setweight(to_tsvector('simple', coalesce(name_ar, '')), 'A') ||
    setweight(to_tsvector('simple', coalesce(name_en, '')), 'B') ||
    setweight(to_tsvector('simple', coalesce(coalesce(description_ar, description_en, '')), 'C'))
  ) STORED;

CREATE INDEX IF NOT EXISTS idx_products_search_vector ON products USING GIN (search_vector);

-- عند الكتابة: العمود مولّد تلقائياً ويعاد بناؤه مع كل تحديث (GENERATED ALWAYS AS ... STORED).
