'use client';

import Link from 'next/link';
import { useEffect, useState } from 'react';
import { api, FAVORITES_KEY, getToken } from '../lib/api';
import { useCart } from '../lib/cart';
import { formatLyd, imgUrl } from '../lib/format';
import { trackEvent } from '../lib/analytics';
import type { Product } from '../lib/types';

function readLocalFavorites(): string[] {
  try {
    const raw = window.localStorage.getItem(FAVORITES_KEY);
    if (!raw) return [];
    const parsed = JSON.parse(raw);
    return Array.isArray(parsed) ? parsed.map(String) : [];
  } catch {
    return [];
  }
}

function writeLocalFavorites(ids: string[]): void {
  try {
    window.localStorage.setItem(FAVORITES_KEY, JSON.stringify(ids));
  } catch {
    /* ignore */
  }
}

export function isFavorite(id: string): boolean {
  return readLocalFavorites().includes(id);
}

export function toggleLocalFavorite(id: string): boolean {
  const ids = readLocalFavorites();
  const next = ids.includes(id) ? ids.filter((x) => x !== id) : [...ids, id];
  writeLocalFavorites(next);
  return next.includes(id);
}

export default function ProductCard({ product }: { product: Product }) {
  const { add } = useCart();
  const [fav, setFav] = useState(false);
  const [added, setAdded] = useState(false);

  // مزامنة حالة المفضلة بعد التحميل (localStorage فقط في المتصفح).
  useEffect(() => {
    setFav(isFavorite(product.id));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [product.id]);

  const image = imgUrl(product.images?.[0]);

  async function onFavorite() {
    const next = !fav;
    setFav(next);
    if (getToken()) {
      try {
        await api(next ? `/favorites/${product.id}` : `/favorites/${product.id}`, {
          method: next ? 'POST' : 'DELETE',
        });
      } catch {
        setFav(!next);
      }
    } else {
      toggleLocalFavorite(product.id);
    }
  }

  function onAdd() {
    const ok = add(product, 1, null);
    if (ok) {
      setAdded(true);
      window.setTimeout(() => setAdded(false), 1400);
    }
  }

  return (
    <article className="productCard">
      <button
        className={`favBtn${fav ? ' active' : ''}`}
        onClick={onFavorite}
        aria-label={fav ? 'إزالة من المفضلة' : 'إضافة إلى المفضلة'}
        aria-pressed={fav}
      >
        {fav ? '♥' : '♡'}
      </button>
      <Link href={`/products/${product.id}`} className="media" aria-label={product.nameAr}>
        {image ? (
          // eslint-disable-next-line @next/next/no-img-element
          <img src={image} alt={product.nameAr} loading="lazy" />
        ) : (
          <span className="placeholder">🛍️</span>
        )}
      </Link>
      <div className="body">
        <Link href={`/products/${product.id}`}>
          <h3>{product.nameAr}</h3>
        </Link>
        <div className="priceRow">
          <span className="price">{formatLyd(product.priceLyd)}</span>
          {product.compareAtPriceLyd != null && product.compareAtPriceLyd > product.priceLyd && (
            <span className="compare">{formatLyd(product.compareAtPriceLyd)}</span>
          )}
        </div>
        <div className="cardActions">
          <button className="btn btnPrimary btnSm" onClick={onAdd}>
            {added ? '✓ أُضيف' : 'أضف للسلة'}
          </button>
          <Link href={`/products/${product.id}`} className="btn btnSm">
            التفاصيل
          </Link>
        </div>
      </div>
    </article>
  );
}

/** تتبّع مشاهدة منتج (تحليلات M1) — يُستدعى من صفحة تفاصيل المنتج. */
export function trackProductView(product: Product): void {
  trackEvent('view', { productId: product.id, value: product.priceLyd });
}
