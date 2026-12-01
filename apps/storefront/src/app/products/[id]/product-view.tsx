'use client';

// تفاصيل المنتج: معرض صور، خيارات (لون/مقاس)، إضافة للسلة، مفضلة، مراجعات.

import Link from 'next/link';
import { useCallback, useEffect, useMemo, useState } from 'react';
import { api, FAVORITES_KEY, getToken } from '../../../lib/api';
import { useCart } from '../../../lib/cart';
import { useSession } from '../../../lib/session';
import { formatDate, formatLyd, imgUrl } from '../../../lib/format';
import { trackEvent } from '../../../lib/analytics';
import type { Product, Review, Variant } from '../../../lib/types';
import { ErrorState, Loading } from '../../../components/states';
import { isFavorite, toggleLocalFavorite } from '../../../components/product-card';

type Props = { productId: string };

export default function ProductView({ productId }: Props) {
  const { add } = useCart();
  const { isLoggedIn } = useSession();

  const [product, setProduct] = useState<Product | null>(null);
  const [variants, setVariants] = useState<Variant[]>([]);
  const [reviews, setReviews] = useState<Review[]>([]);
  const [error, setError] = useState('');
  const [loading, setLoading] = useState(true);

  const [activeImage, setActiveImage] = useState(0);
  const [color, setColor] = useState<string | null>(null);
  const [size, setSize] = useState<string | null>(null);
  const [qty, setQty] = useState(1);
  const [fav, setFav] = useState(false);
  const [added, setAdded] = useState(false);

  const [revRating, setRevRating] = useState(5);
  const [revBody, setRevBody] = useState('');
  const [revMsg, setRevMsg] = useState('');
  const [revErr, setRevErr] = useState('');

  const load = useCallback(async () => {
    setLoading(true);
    setError('');
    try {
      const [p, v, r] = await Promise.all([
        api<{ product: Product }>(`/products/${productId}`),
        api<{ variants: Variant[] }>(`/products/${productId}/available-variants`).catch(() => ({
          variants: [] as Variant[],
        })),
        api<{ reviews: Review[] }>(`/products/${productId}/reviews`).catch(() => ({
          reviews: [] as Review[],
        })),
      ]);
      setProduct(p.product);
      setVariants(v.variants || []);
      setReviews(r.reviews || []);
      trackEvent('view', { productId, value: p.product.priceLyd });
    } catch (e) {
      setError(e instanceof Error ? e.message : 'تعذر تحميل المنتج.');
    } finally {
      setLoading(false);
    }
  }, [productId]);

  useEffect(() => {
    void load();
  }, [load]);

  useEffect(() => {
    setFav(isFavorite(productId));
  }, [productId]);

  const colors = useMemo(() => {
    const map = new Map<string, Variant>();
    for (const v of variants) {
      if (v.colorName && !map.has(v.colorName)) map.set(v.colorName, v);
    }
    return [...map.entries()];
  }, [variants]);

  const sizes = useMemo(() => {
    const map = new Map<string, Variant>();
    for (const v of variants) {
      if (v.sizeName && !map.has(v.sizeName)) map.set(v.sizeName, v);
    }
    return [...map.entries()];
  }, [variants]);

  // المتجر المطابق لاختياري اللون/المقاس الحاليين.
  const selectedVariant = useMemo(() => {
    if (!variants.length) return null;
    return (
      variants.find(
        (v) =>
          (!color || v.colorName === color) &&
          (!size || v.sizeName === size) &&
          v.stockQuantity > 0 &&
          v.isActive
      ) ||
      variants.find(
        (v) => (!color || v.colorName === color) && (!size || v.sizeName === size)
      ) ||
      null
    );
  }, [variants, color, size]);

  const images = useMemo(() => {
    const list = (product?.images || []).map(imgUrl).filter(Boolean) as string[];
    if (selectedVariant?.imageUrl && !list.includes(selectedVariant.imageUrl)) {
      return [selectedVariant.imageUrl, ...list];
    }
    return list;
  }, [product, selectedVariant]);

  const price = selectedVariant?.priceLyd ?? product?.priceLyd ?? 0;
  const inStock = variants.length === 0 || (selectedVariant?.stockQuantity ?? 1) > 0;

  async function onFavorite() {
    const next = !fav;
    setFav(next);
    if (getToken()) {
      try {
        await api(`/favorites/${productId}`, { method: next ? 'POST' : 'DELETE' });
      } catch {
        setFav(!next);
      }
    } else {
      toggleLocalFavorite(productId);
    }
  }

  function onAdd() {
    if (!product) return;
    const ok = add(product, qty, selectedVariant);
    if (ok) {
      setAdded(true);
      window.setTimeout(() => setAdded(false), 1500);
    } else {
      setError('الحد الأقصى 99 قطعة للمنتج الواحد.');
    }
  }

  async function submitReview(e: React.FormEvent) {
    e.preventDefault();
    setRevErr('');
    setRevMsg('');
    try {
      await api(`/products/${productId}/reviews`, {
        method: 'POST',
        body: { rating: revRating, bodyAr: revBody.trim() },
      });
      setRevMsg('تم إرسال مراجعتك، وستظهر بعد موافقة الإدارة.');
      setRevBody('');
    } catch (err) {
      setRevErr(err instanceof Error ? err.message : 'تعذر إرسال المراجعة.');
    }
  }

  if (loading) return <Loading label="جارٍ تحميل المنتج…" />;
  if (error && !product) return <ErrorState message={error} onRetry={() => void load()} />;
  if (!product) return <ErrorState message="المنتج غير موجود." />;

  return (
    <div>
      <div className="productLayout">
        <div className="gallery">
          <div className="main">
            {images[activeImage] ? (
              // eslint-disable-next-line @next/next/no-img-element
              <img src={images[activeImage]} alt={product.nameAr} />
            ) : (
              <span style={{ fontSize: 70, opacity: 0.5 }}>🛍️</span>
            )}
          </div>
          {images.length > 1 && (
            <div className="thumbs" role="tablist" aria-label="صور المنتج">
              {images.map((src, i) => (
                <button
                  key={src + i}
                  className={i === activeImage ? 'active' : ''}
                  onClick={() => setActiveImage(i)}
                  aria-label={`صورة ${i + 1}`}
                >
                  {/* eslint-disable-next-line @next/next/no-img-element */}
                  <img src={src} alt="" />
                </button>
              ))}
            </div>
          )}
        </div>

        <div>
          <h1 style={{ margin: '0 0 6px', fontSize: 26 }}>{product.nameAr}</h1>
          <div className="priceRow" style={{ marginBottom: 10 }}>
            <span className="price" style={{ fontSize: 24 }}>
              {formatLyd(price)}
            </span>
            {product.compareAtPriceLyd != null && product.compareAtPriceLyd > price && (
              <span className="compare" style={{ fontSize: 16 }}>
                {formatLyd(product.compareAtPriceLyd)}
              </span>
            )}
            <span className={`pill ${inStock ? 'good' : 'bad'}`}>
              {inStock ? 'متوفر' : 'نفد المخزون'}
            </span>
          </div>

          {product.sku && (
            <div style={{ fontSize: 13, color: 'var(--ln-muted)', marginBottom: 8 }}>
              الرمز: {product.sku}
            </div>
          )}

          {colors.length > 0 && (
            <div className="variantGroup">
              <h4>اللون</h4>
              <div className="swatches">
                {colors.map(([name, v]) => (
                  <button
                    key={name}
                    className={`swatch${color === name ? ' active' : ''}`}
                    onClick={() => setColor(color === name ? null : name)}
                    aria-pressed={color === name}
                  >
                    {v.colorHex && <span className="dot" style={{ background: v.colorHex }} />}
                    {name}
                  </button>
                ))}
              </div>
            </div>
          )}

          {sizes.length > 0 && (
            <div className="variantGroup">
              <h4>المقاس</h4>
              <div className="swatches">
                {sizes.map(([name]) => (
                  <button
                    key={name}
                    className={`swatch${size === name ? ' active' : ''}`}
                    onClick={() => setSize(size === name ? null : name)}
                    aria-pressed={size === name}
                  >
                    {name}
                  </button>
                ))}
              </div>
            </div>
          )}

          {selectedVariant && (
            <div style={{ fontSize: 13, color: 'var(--ln-muted)', marginBottom: 8 }}>
              المتوفر: {selectedVariant.stockQuantity} قطعة
            </div>
          )}

          <div style={{ display: 'flex', gap: 12, alignItems: 'center', marginBlock: 14, flexWrap: 'wrap' }}>
            <div className="qtyBox" aria-label="الكمية">
              <button onClick={() => setQty((q) => Math.max(1, q - 1))} aria-label="إنقاص الكمية">
                −
              </button>
              <span>{qty}</span>
              <button
                onClick={() => setQty((q) => Math.min(99, q + 1))}
                aria-label="زيادة الكمية"
              >
                +
              </button>
            </div>
            <button className="btn btnPrimary" onClick={onAdd} disabled={!inStock}>
              {added ? '✓ أُضيف إلى السلة' : 'أضف إلى السلة'}
            </button>
            <button
              className={`btn${fav ? ' btnPrimary' : ''}`}
              onClick={() => void onFavorite()}
              aria-pressed={fav}
              aria-label="المفضلة"
            >
              {fav ? '♥ في المفضلة' : '♡ أضف للمفضلة'}
            </button>
          </div>

          {error && <div className="alert error">{error}</div>}

          {product.descriptionAr && (
            <div className="block" style={{ marginBottom: 0 }}>
              <h3>الوصف</h3>
              <p style={{ margin: 0, whiteSpace: 'pre-line' }}>{product.descriptionAr}</p>
            </div>
          )}
        </div>
      </div>

      <section className="section" aria-label="المراجعات">
        <div className="sectionHead">
          <h2>المراجعات ({reviews.length})</h2>
        </div>

        {isLoggedIn ? (
          <form className="block" onSubmit={submitReview}>
            <h3>اكتب مراجعتك</h3>
            {revMsg && <div className="alert success">{revMsg}</div>}
            {revErr && <div className="alert error">{revErr}</div>}
            <div className="field">
              <label htmlFor="rrating">التقييم</label>
              <select
                id="rrating"
                value={revRating}
                onChange={(e) => setRevRating(Number(e.target.value))}
              >
                {[5, 4, 3, 2, 1].map((n) => (
                  <option key={n} value={n}>
                    {'★'.repeat(n)} ({n})
                  </option>
                ))}
              </select>
            </div>
            <div className="field">
              <label htmlFor="rbody">مراجعتك</label>
              <textarea
                id="rbody"
                required
                minLength={3}
                maxLength={2000}
                rows={4}
                value={revBody}
                onChange={(e) => setRevBody(e.target.value)}
                placeholder="شاركنا رأيك في المنتج…"
              />
            </div>
            <button className="btn btnPrimary" type="submit">
              إرسال المراجعة
            </button>
          </form>
        ) : (
          <div className="alert info">
            <Link href="/auth" style={{ color: 'var(--ln-primary)', fontWeight: 700 }}>
              سجّل دخولك
            </Link>{' '}
            لكتابة مراجعة.
          </div>
        )}

        {reviews.length === 0 ? (
          <div className="emptyState">لا توجد مراجعات بعد — كن أول من يراجع هذا المنتج.</div>
        ) : (
          reviews.map((r) => (
            <article className="review" key={r.id}>
              <div className="head">
                <span>{r.full_name || 'عميل'}</span>
                <span>{formatDate(r.created_at)}</span>
              </div>
              <div className="stars" aria-label={`تقييم ${r.rating} من 5`}>
                {'★'.repeat(Math.max(1, Math.min(5, r.rating)))}
                {'☆'.repeat(Math.max(0, 5 - r.rating))}
              </div>
              <p style={{ margin: '6px 0 0' }}>{r.body_ar}</p>
              {r.imageUrls && r.imageUrls.length > 0 && (
                <div className="thumbs">
                  {r.imageUrls.map((src) => (
                    <button key={src} type="button" tabIndex={-1} aria-hidden="true">
                      {/* eslint-disable-next-line @next/next/no-img-element */}
                      <img src={src} alt="" />
                    </button>
                  ))}
                </div>
              )}
            </article>
          ))
        )}
      </section>
    </div>
  );
}
