'use client';

// الصفحة الرئيسية: بانر + تصنيفات + الأكثر مبيعاً + وصل حديثاً.

import Link from 'next/link';
import { useCallback, useEffect, useState } from 'react';
import { api } from '../lib/api';
import type { Banner, Category, Product } from '../lib/types';
import ProductCard from '../components/product-card';
import { Empty, ErrorState, Loading } from '../components/states';

export default function HomeView() {
  const [banners, setBanners] = useState<Banner[]>([]);
  const [categories, setCategories] = useState<Category[]>([]);
  const [bestsellers, setBestsellers] = useState<Product[]>([]);
  const [newest, setNewest] = useState<Product[]>([]);
  const [error, setError] = useState('');
  const [loading, setLoading] = useState(true);

  const load = useCallback(async () => {
    setLoading(true);
    setError('');
    try {
      const [b, c, bs, nw] = await Promise.all([
        api<{ banners: Banner[] }>('/banners?placement=all'),
        api<{ categories: Category[] }>('/categories'),
        api<{ products: Product[] }>('/products/bestsellers?limit=8'),
        api<{ products: Product[] }>('/products?sort=newest&limit=12'),
      ]);
      setBanners((b.banners || []).slice(0, 5));
      setCategories(c.categories || []);
      setBestsellers(bs.products || []);
      setNewest(nw.products || []);
    } catch (e) {
      setError(e instanceof Error ? e.message : 'تعذر تحميل الصفحة.');
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  const hero = banners[0];

  return (
    <div>
      {loading && !banners.length ? <Loading label="جارٍ تحميل المتجر…" /> : null}
      {error && !loading ? <ErrorState message={error} onRetry={() => void load()} /> : null}

      {hero && (
        <section className="hero" aria-label="عرض مميز">
          {hero.image_url && (
            // eslint-disable-next-line @next/next/no-img-element
            <img src={hero.image_url} alt={hero.title_ar || 'عرض مميز'} />
          )}
          <div className="heroBody container">
            <h1>{hero.title_ar || 'مرحباً بك في LUNZERA'}</h1>
            {hero.subtitle_ar && <p>{hero.subtitle_ar}</p>}
            <Link href={hero.target_url || '/products'} className="btn btnPrimary">
              تسوّق الآن
            </Link>
          </div>
        </section>
      )}

      {!loading && !hero && !error && (
        <section className="hero" aria-label="مرحباً بك">
          <div className="heroBody container">
            <h1>مرحباً بك في LUNZERA</h1>
            <p>منتجات أصلية، دفع عند الاستلام، وتوصيل سريع إلى بابك.</p>
            <Link href="/products" className="btn btnPrimary">
              اكتشف المنتجات
            </Link>
          </div>
        </section>
      )}

      {categories.length > 0 && (
        <section className="section" aria-label="التصنيفات">
          <div className="sectionHead">
            <h2>تسوّق حسب التصنيف</h2>
            <Link href="/products">عرض الكل</Link>
          </div>
          <div className="categoryRow">
            {categories.map((cat) => (
              <Link
                key={cat.id}
                href={`/products?categoryId=${cat.id}`}
                className="categoryCard"
              >
                <div className="thumb">
                  {cat.imageUrl ? (
                    // eslint-disable-next-line @next/next/no-img-element
                    <img src={cat.imageUrl} alt={cat.nameAr} loading="lazy" />
                  ) : (
                    <span>🛍️</span>
                  )}
                </div>
                <span>{cat.nameAr}</span>
              </Link>
            ))}
          </div>
        </section>
      )}

      <section className="section" aria-label="الأكثر مبيعاً">
        <div className="sectionHead">
          <h2>الأكثر مبيعاً</h2>
          <Link href="/products?sort=rating">عرض الكل</Link>
        </div>
        {loading && !bestsellers.length ? (
          <Loading />
        ) : bestsellers.length ? (
          <div className="grid">
            {bestsellers.map((p) => (
              <ProductCard key={p.id} product={p} />
            ))}
          </div>
        ) : (
          !error && <Empty message="لا توجد منتجات مبيعاً بعد." />
        )}
      </section>

      <section className="section" aria-label="وصل حديثاً">
        <div className="sectionHead">
          <h2>وصل حديثاً</h2>
          <Link href="/products?sort=newest">عرض الكل</Link>
        </div>
        {loading && !newest.length ? (
          <Loading />
        ) : newest.length ? (
          <div className="grid">
            {newest.slice(0, 12).map((p) => (
              <ProductCard key={p.id} product={p} />
            ))}
          </div>
        ) : (
          !error && <Empty message="لم تُضف منتجات جديدة بعد." />
        )}
      </section>
    </div>
  );
}
