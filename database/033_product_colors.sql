-- V1.1: ready-made color palette for product variants.
CREATE TABLE IF NOT EXISTS colors (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name_ar VARCHAR(80) NOT NULL,
  name_en VARCHAR(80) NOT NULL,
  hex VARCHAR(9) NOT NULL CHECK (hex ~ '^#[0-9A-Fa-f]{6}$'),
  sort_order INTEGER NOT NULL DEFAULT 0,
  UNIQUE (name_en)
);

INSERT INTO colors(name_ar,name_en,hex,sort_order) VALUES
 ('أحمر','red','#E53935',1),('أسود','black','#212121',2),('أبيض','white','#FFFFFF',3),
 ('كحلي','navy','#1E3A5F',4),('أخضر','green','#2E7D32',5),('ذهبي','gold','#D4AF37',6),
 ('وردي','pink','#F06292',7),('بني','brown','#6D4C41',8),('أزرق','blue','#1E88E5',9),
 ('بنفسجي','purple','#8E24AA',10),('بيج','beige','#D7CCC8',11),('رمادي','gray','#9E9E9E',12)
ON CONFLICT(name_en) DO NOTHING;

ALTER TABLE product_variants ADD COLUMN IF NOT EXISTS color_id UUID REFERENCES colors(id);
ALTER TABLE categories ADD COLUMN IF NOT EXISTS image_url TEXT;

UPDATE product_variants pv SET color_id = c.id
FROM colors c WHERE pv.color_id IS NULL AND lower(coalesce(pv.color_name,'')) = lower(c.name_en);
