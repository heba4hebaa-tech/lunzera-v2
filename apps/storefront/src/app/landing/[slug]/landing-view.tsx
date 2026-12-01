'use client';

// صفحة هبوط (M2): بانر + شبكة منتجات + عرض الكوبون.

import Link from 'next/link';
import { useCallback, useEffect, useState } from 'react';
import { api } from '../../../lib/api';
import type { LandingPage, Product } from '../../../lib/types';
import ProductCard from '../../../components/product-card';
import { Empty, ErrorState, Loading } from '../../../components/states';

export default function LandingView({ slug }: { slug: string }) {
  const [page, setPage] = useState<LandingPage | null>(null);
  const [products, setProducts] = useState<Product[]>([]);
  const [error, setError] = useState('');
  const [loading, setLoading] = useState(true);
  const [copied, setCopied] = useState(false);

  const load = useCallback(async () => {
    setLoading(true);
    setError('');
    try {
      const d = await api<{ page?: LandingPage; landingPage?: LandingPage; value?: LandingPage }>(
        `/landing-pages/${encodeURIComponent(slug)}`
      );
      const lp = d.page || d.landingPage || d.value || (d as unknown as LandingPage);
      setPage(lp);
      const ids = (lp.productIds || []).slice(0, 24);
      const results = await Promise.allSettled(
        ids.map((id) => api<{ product: Product }>(`/products/${id}`))
      );
      setProducts(
        results
          .filter(
            (r): r is PromiseFulfilledResult<{ product: Product }> => r.status === 'fulfilled'
          )
          .map((r) => r.value.product)
      );
    } catch (e) {
      setError(e instanceof Error ? e.message : 'تعذر تحميل الصفحة.');
    } finally {
      setLoading(false);
    }
  }, [slug]);

  useEffect(() => {
    void load();
  }, [load]);

  if (loading) return <Loading label="جارٍ تحميل العرض…" />;
  if (error && !page) return <ErrorState message={error} onRetry={() => void load()} />;
  if (!page) return <ErrorState message="هذه الصفحة غير متوفرة." />;

  return (
    <div>
      <section className="landingHero">
        {page.heroImageUrl && (
          // eslint-disable-next-line @next/next/no-img-element
          <img src={page.heroImageUrl} alt={page.title} />
        )}
        <div className="in">
          <h1>{page.title}</h1>
          {page.subtitle && <p>{page.subtitle}</p>}
          {page.couponCode && (
            <div>
              <div className="couponBox">
                كود الخصم: {page.couponCode}
                <button
                  className="btn btnSm"
                  type="button"
                  onClick={() => {
                    void navigator.clipboard
                      ?.writeText(page.couponCode || '')
                      .then(() => {
                        setCopied(true);
                        window.setTimeout(() => setCopied(false), 1600);
                      })
                      .catch(() => undefined);
                  }}
                >
                  {copied ? '✓ نُسخ' : 'نسخ'}
                </button>
              </div>
              <div style={{ fontSize: 13, opacity: 0.9, marginTop: 8 }}>
                استخدم الكود عند إتمام الطلب.
              </div>
            </div>
          )}
        </div>
      </section>

      <section className="section">
        <div className="sectionHead">
          <h2>منتجات العرض</h2>
          <Link href="/products">كل المنتجات</Link>
        </div>
        {products.length === 0 ? (
          <Empty message="لا توجد منتجات مرتبطة بهذا العرض حالياً." />
        ) : (
          <div className="grid">
            {products.map((p) => (
              <ProductCard key={p.id} product={p} />
            ))}
          </div>
        )}
      </section>
    </div>
  );
}
