'use client';

// المفضلة: الخادم عند تسجيل الدخول (GET /api/favorites) +
// نسخة محلية (مفتاح lunzera_favorites مثل shop_mobile) للزوار.

import Link from 'next/link';
import { useCallback, useEffect, useState } from 'react';
import { api, FAVORITES_KEY } from '../../lib/api';
import { useCart } from '../../lib/cart';
import { useSession } from '../../lib/session';
import { formatLyd, imgUrl } from '../../lib/format';
import type { Favorite, Product } from '../../lib/types';
import { Empty, ErrorState, Loading } from '../../components/states';

type Row = { productId: string; nameAr: string; priceLyd: number; image: string | null };

function readLocalIds(): string[] {
  try {
    const raw = window.localStorage.getItem(FAVORITES_KEY);
    const parsed = raw ? JSON.parse(raw) : [];
    return Array.isArray(parsed) ? parsed.map(String) : [];
  } catch {
    return [];
  }
}

function writeLocalIds(ids: string[]) {
  try {
    window.localStorage.setItem(FAVORITES_KEY, JSON.stringify(ids));
  } catch {
    /* ignore */
  }
}

export default function WishlistView() {
  const { add } = useCart();
  const { isLoggedIn, ready } = useSession();
  const [rows, setRows] = useState<Row[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');

  const load = useCallback(async () => {
    setLoading(true);
    setError('');
    try {
      if (isLoggedIn) {
        const d = await api<{ favorites: Favorite[] }>('/favorites');
        setRows(
          (d.favorites || []).map((f) => ({
            productId: f.productId,
            nameAr: f.nameAr,
            priceLyd: f.priceLyd,
            image: imgUrl(f.images?.[0]),
          }))
        );
      } else {
        const ids = readLocalIds();
        const results = await Promise.allSettled(
          ids.map((id) => api<{ product: Product }>(`/products/${id}`))
        );
        setRows(
          results
            .filter((r): r is PromiseFulfilledResult<{ product: Product }> => r.status === 'fulfilled')
            .map((r) => ({
              productId: r.value.product.id,
              nameAr: r.value.product.nameAr,
              priceLyd: r.value.product.priceLyd,
              image: imgUrl(r.value.product.images?.[0]),
            }))
        );
      }
    } catch (e) {
      setError(e instanceof Error ? e.message : 'تعذر تحميل المفضلة.');
    } finally {
      setLoading(false);
    }
  }, [isLoggedIn]);

  useEffect(() => {
    if (!ready) return;
    void load();
  }, [ready, load]);

  async function remove(productId: string) {
    setRows((prev) => prev.filter((r) => r.productId !== productId));
    if (isLoggedIn) {
      try {
        await api(`/favorites/${productId}`, { method: 'DELETE' });
      } catch {
        void load();
      }
    } else {
      writeLocalIds(readLocalIds().filter((id) => id !== productId));
    }
  }

  async function moveToCart(row: Row) {
    try {
      const d = await api<{ product: Product }>(`/products/${row.productId}`);
      const ok = add(d.product, 1, null);
      if (ok) await remove(row.productId);
    } catch {
      setError('تعذر نقل المنتج إلى السلة.');
    }
  }

  if (!ready || loading) return <Loading label="جارٍ تحميل المفضلة…" />;

  return (
    <div style={{ paddingBlock: 24 }}>
      <h2 style={{ marginTop: 0 }}>المفضلة</h2>
      {error && <ErrorState message={error} onRetry={() => void load()} />}
      {!error && rows.length === 0 && (
        <Empty
          message="لم تُضف أي منتجات إلى المفضلة بعد."
          action={
            <Link href="/products" className="btn btnPrimary btnSm">
              تصفّح المنتجات
            </Link>
          }
        />
      )}
      <div className="grid">
        {rows.map((row) => (
          <article className="productCard" key={row.productId}>
            <Link href={`/products/${row.productId}`} className="media">
              {row.image ? (
                // eslint-disable-next-line @next/next/no-img-element
                <img src={row.image} alt={row.nameAr} loading="lazy" />
              ) : (
                <span className="placeholder">🛍️</span>
              )}
            </Link>
            <div className="body">
              <Link href={`/products/${row.productId}`}>
                <h3>{row.nameAr}</h3>
              </Link>
              <div className="priceRow">
                <span className="price">{formatLyd(row.priceLyd)}</span>
              </div>
              <div className="cardActions">
                <button className="btn btnPrimary btnSm" onClick={() => void moveToCart(row)}>
                  نقل للسلة
                </button>
                <button className="btn btnSm btnDanger" onClick={() => void remove(row.productId)}>
                  إزالة
                </button>
              </div>
            </div>
          </article>
        ))}
      </div>
    </div>
  );
}
