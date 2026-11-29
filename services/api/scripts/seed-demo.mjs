const API = 'https://lunzera-api-v2.onrender.com/api';

const login = await fetch(`${API}/auth/login`, {
  method: 'POST', headers: { 'Content-Type': 'application/json' },
  body: JSON.stringify({ identifier: 'admin@lunzera.app', password: 'Admin@2026' }),
}).then((r) => r.json());
if (!login.token) throw new Error('login failed');
const headers = { 'Content-Type': 'application/json', Authorization: `Bearer ${login.token}` };

const post = async (path, body) => {
  const r = await fetch(`${API}${path}`, { method: 'POST', headers, body: JSON.stringify(body) });
  const d = await r.json();
  if (!r.ok) throw new Error(`${path}: ${d.message || r.status}`);
  return d;
};

let cats = await fetch(`${API}/categories`).then((r) => r.json());
const ids = {};
for (const c of cats.categories || []) ids[c.slug] = c.id;
const categoryDefs = [
  { nameAr: 'العطور', nameEn: 'Perfumes', slug: 'perfumes', sortOrder: 1 },
  { nameAr: 'الهدايا', nameEn: 'Gifts', slug: 'gifts', sortOrder: 2 },
  { nameAr: 'الإكسسوارات', nameEn: 'Accessories', slug: 'accessories', sortOrder: 3 },
];
for (const c of categoryDefs) {
  if (!ids[c.slug]) ids[c.slug] = (await post('/categories', c)).id;
}

const defs = [
  ['عطر الأمل', 'Hope Perfume', 'V2-P-001', ids.perfumes, 185, 230, 'عطر فاخر برائحة دافئة تدوم طويلاً.', 'p1'],
  ['عطر الليل', 'Night Perfume', 'V2-P-002', ids.perfumes, 240, null, 'نفحات شرقية غنية للمناسبات الخاصة.', 'p2'],
  ['عطر الصباح', 'Morning Perfume', 'V2-P-003', ids.perfumes, 160, null, 'انتعاش خفيف لكل يوم.', 'p3'],
  ['هدية الذهب', 'Gold Gift', 'V2-G-001', ids.gifts, 320, 390, 'طقم هدايا أنيق بتغليف فاخر.', 'g1'],
  ['صندوق الورود', 'Rose Box', 'V2-G-002', ids.gifts, 275, null, 'هدية مميزة للأشخاص الأعزاء.', 'g2'],
  ['قلادة لونزة', 'Lunzera Necklace', 'V2-A-001', ids.accessories, 145, null, 'إكسسوار أنيق بتصميم بسيط.', 'a1'],
];
for (const [nameAr, nameEn, sku, categoryId, priceLyd, compareAtPriceLyd, descriptionAr, seed] of defs) {
  try {
    await post('/products', { nameAr, nameEn, sku, categoryId, priceLyd, compareAtPriceLyd, descriptionAr, images: [`https://picsum.photos/seed/lzv2-${seed}/600/800`] });
    console.log('OK', sku);
  } catch (e) { console.log('SKIP', sku, e.message.slice(0, 80)); }
}
const list = await fetch(`${API}/products?limit=20`).then((r) => r.json());
console.log('PRODUCTS:', list.products.length);
console.log('SAMPLE:', list.products[0].nameAr, list.products[0].sku);
