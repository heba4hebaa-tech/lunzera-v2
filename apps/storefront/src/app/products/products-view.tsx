'use client';

// قائمة المنتجات: فلاتر (بحث/سعر/تصنيف/ترتيب/متوفر) + ترقيم الصفحات.

import { useCallback, useEffect, useState } from 'react';
import { api } from '../../lib/api';
import type { Category, Product } from '../../lib/types';
import ProductCard from '../../components/product-card';
import { Empty, ErrorState, Loading } from '../../components/states';

type Filters = {
  q: string;
  minPrice: string;
  maxPrice: string;
  categoryId: string;
  sort: string;
  inStock: boolean;
  page: number;
};

const DEFAULTS: Filters = {
  q: '',
  minPrice: '',
  maxPrice: '',
  categoryId: '',
  sort: '',
  inStock: false,
  page: 1,
};

function buildQuery(f: Filters): string {
  const params = new URLSearchParams();
  if (f.q) params.set('q', f.q);
  if (f.minPrice) params.set('minPrice', f.minPrice);
  if (f.maxPrice) params.set('maxPrice', f.maxPrice);
  if (f.categoryId) params.set('categoryId', f.categoryId);
  if (f.sort) params.set('sort', f.sort);
  if (f.inStock) params.set('inStock', 'true');
  if (f.page > 1) params.set('page', String(f.page));
  params.set('limit', '24');
  return params.toString();
}

export default function ProductsView() {
  const [filters, setFilters] = useState<Filters>(DEFAULTS);
  const [categories, setCategories] = useState<Category[]>([]);
  const [products, setProducts] = useState<Product[]>([]);
  const [pages, setPages] = useState(1);
  const [total, setTotal] = useState(0);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');

  // قراءة معاملات الرابط أول مرة (q, categoryId, sort, minPrice, maxPrice).
  useEffect(() => {
    const params = new URLSearchParams(window.location.search);
    setFilters((f) => ({
      ...f,
      q: params.get('q') || '',
      categoryId: params.get('categoryId') || '',
      sort: params.get('sort') || '',
      minPrice: params.get('minPrice') || '',
      maxPrice: params.get('maxPrice') || '',
    }));
    api<{ categories: Category[] }>('/categories')
      .then((d) => setCategories(d.categories || []))
      .catch(() => undefined);
  }, []);

  const load = useCallback(async (f: Filters) => {
    setLoading(true);
    setError('');
    try {
      const data = await api<{ products: Product[]; pagination?: { pages: number; total: number } }>(
        `/products?${buildQuery(f)}`
      );
      setProducts(data.products || []);
      setPages(data.pagination?.pages || 1);
      setTotal(data.pagination?.total ?? (data.products || []).length);
    } catch (e) {
      setError(e instanceof Error ? e.message : 'تعذر تحميل المنتجات.');
    } finally {
      setLoading(false);
    }
  }, []);

  // إعادة التحميل عند تغيير الفلاتر + تحديث الرابط.
  useEffect(() => {
    const timer = window.setTimeout(() => {
      void load(filters);
      const qs = buildQuery(filters);
      window.history.replaceState(null, '', `/products${qs ? `?${qs}` : ''}`);
    }, 250);
    return () => window.clearTimeout(timer);
  }, [filters, load]);

  function update(patch: Partial<Filters>) {
    setFilters((f) => ({ ...f, ...patch, page: patch.page ?? 1 }));
  }

  return (
    <div style={{ paddingBlock: 22 }}>
      <div className="sectionHead">
        <h2>كل المنتجات {total ? <span className="pill">({total})</span> : null}</h2>
      </div>

      <div className="block" aria-label="فلاتر البحث">
        <div className="fieldRow">
          <div className="field">
            <label htmlFor="fq">البحث</label>
            <input
              id="fq"
              type="search"
              placeholder="اسم المنتج أو الرمز…"
              value={filters.q}
              onChange={(e) => update({ q: e.target.value })}
            />
          </div>
          <div className="field">
            <label htmlFor="fcat">التصنيف</label>
            <select
              id="fcat"
              value={filters.categoryId}
              onChange={(e) => update({ categoryId: e.target.value })}
            >
              <option value="">كل التصنيفات</option>
              {categories.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.nameAr}
                </option>
              ))}
            </select>
          </div>
        </div>
        <div className="fieldRow">
          <div className="field">
            <label htmlFor="fmin">السعر الأدنى (د.ل)</label>
            <input
              id="fmin"
              type="number"
              min={0}
              inputMode="decimal"
              value={filters.minPrice}
              onChange={(e) => update({ minPrice: e.target.value })}
            />
          </div>
          <div className="field">
            <label htmlFor="fmax">السعر الأعلى (د.ل)</label>
            <input
              id="fmax"
              type="number"
              min={0}
              inputMode="decimal"
              value={filters.maxPrice}
              onChange={(e) => update({ maxPrice: e.target.value })}
            />
          </div>
        </div>
        <div className="fieldRow">
          <div className="field">
            <label htmlFor="fsort">الترتيب</label>
            <select id="fsort" value={filters.sort} onChange={(e) => update({ sort: e.target.value })}>
              <option value="">الأحدث أولاً</option>
              <option value="newest">الأحدث</option>
              <option value="price_asc">السعر: من الأقل</option>
              <option value="price_desc">السعر: من الأعلى</option>
              <option value="rating">الأعلى تقييماً</option>
            </select>
          </div>
          <div className="field" style={{ justifyContent: 'end' }}>
            <label htmlFor="fstock" style={{ display: 'flex', gap: 8, alignItems: 'center' }}>
              <input
                id="fstock"
                type="checkbox"
                style={{ width: 'auto' }}
                checked={filters.inStock}
                onChange={(e) => update({ inStock: e.target.checked })}
              />
              المتوفر فقط
            </label>
          </div>
        </div>
      </div>

      {loading ? (
        <Loading label="جارٍ تحميل المنتجات…" />
      ) : error ? (
        <ErrorState message={error} onRetry={() => void load(filters)} />
      ) : products.length === 0 ? (
        <Empty
          message="لا توجد منتجات مطابقة للفلاتر."
          action={
            <button className="btn btnSm" onClick={() => setFilters(DEFAULTS)}>
              مسح الفلاتر
            </button>
          }
        />
      ) : (
        <div className="grid">
          {products.map((p) => (
            <ProductCard key={p.id} product={p} />
          ))}
        </div>
      )}

      {pages > 1 && (
        <nav
          style={{ display: 'flex', gap: 10, justifyContent: 'center', marginTop: 24 }}
          aria-label="الصفحات"
        >
          <button
            className="btn btnSm"
            disabled={filters.page <= 1}
            onClick={() => update({ page: filters.page - 1 })}
          >
            السابق
          </button>
          <span className="pill">
            صفحة {filters.page} من {pages}
          </span>
          <button
            className="btn btnSm"
            disabled={filters.page >= pages}
            onClick={() => update({ page: filters.page + 1 })}
          >
            التالي
          </button>
        </nav>
      )}
    </div>
  );
}
