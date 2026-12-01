'use client';

// سلة التسوق: localStorage-first بنفس مفتاح وصيغة shop_mobile (lunzera_cart_items)
// وتُزامَن مع الخادم (POST /cart/items) عند إتمام الطلب فقط — نفس سلوك shop_mobile.

import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useMemo,
  useRef,
  useState,
  type ReactNode,
} from 'react';
import { CART_KEY, api, getToken } from './api';
import type { CartItem, Product, Variant } from './types';
import { trackEvent } from './analytics';

type CartContextValue = {
  items: CartItem[];
  ready: boolean;
  count: number;
  subtotal: number;
  add: (product: Product, quantity?: number, variant?: Variant | null) => boolean;
  setQuantity: (cartKey: string, quantity: number) => void;
  remove: (cartKey: string) => void;
  clear: () => void;
  syncToServer: () => Promise<void>;
};

const CartContext = createContext<CartContextValue | null>(null);

function readStored(): CartItem[] {
  try {
    const raw = window.localStorage.getItem(CART_KEY);
    if (!raw) return [];
    const decoded = JSON.parse(raw);
    if (!Array.isArray(decoded)) return [];
    return decoded
      .filter((row) => row && typeof row === 'object')
      .map((row: Partial<CartItem>, index: number) => ({
        id: String(row.id ?? ''),
        cartKey: String(row.cartKey ?? row.variantId ?? row.id ?? `local-${index}`),
        variantId: row.variantId ?? null,
        name: String(row.name ?? 'منتج'),
        price: Number(row.price ?? 0),
        image: row.image ?? null,
        quantity: Math.min(99, Math.max(1, Number(row.quantity ?? 1))),
      }))
      .filter((row) => row.id);
  } catch {
    return [];
  }
}

function writeStored(items: CartItem[]): void {
  try {
    window.localStorage.setItem(CART_KEY, JSON.stringify(items));
  } catch {
    /* ignore */
  }
}

export function CartProvider({ children }: { children: ReactNode }) {
  const [items, setItems] = useState<CartItem[]>([]);
  const [ready, setReady] = useState(false);
  const loaded = useRef(false);

  useEffect(() => {
    if (loaded.current) return;
    loaded.current = true;
    setItems(readStored());
    setReady(true);
  }, []);

  const persist = useCallback((next: CartItem[]) => {
    setItems(next);
    writeStored(next);
  }, []);

  const add: CartContextValue['add'] = useCallback(
    (product, quantity = 1, variant = null) => {
      const variantId = variant?.id ?? null;
      const cartKey = variantId || product.id;
      const existing = items.find((row) => row.cartKey === cartKey);
      if ((existing?.quantity ?? 0) + quantity > 99) return false;

      const variantLabel = [variant?.colorName, variant?.sizeName]
        .filter((v) => v && String(v).trim())
        .join(' / ');
      const displayName = variantLabel ? `${product.nameAr} — ${variantLabel}` : product.nameAr;
      const unitPrice = variant?.priceLyd ?? product.priceLyd;
      const image =
        variant?.imageUrl ||
        (typeof product.images?.[0] === 'string'
          ? product.images[0]
          : product.images?.[0] && typeof product.images[0] === 'object'
            ? (product.images[0].url ?? product.images[0].media_url ?? null)
            : null);

      const next = existing
        ? items.map((row) =>
            row.cartKey === cartKey ? { ...row, quantity: row.quantity + quantity } : row
          )
        : [
            ...items,
            {
              id: product.id,
              cartKey,
              variantId,
              name: displayName,
              price: unitPrice,
              image,
              quantity,
            },
          ];
      persist(next);
      trackEvent('product_add', { productId: product.id, quantity });
      return true;
    },
    [items, persist]
  );

  const setQuantity = useCallback((cartKey: string, quantity: number) => {
    setItems((prev) => {
      const next =
        quantity <= 0
          ? prev.filter((row) => row.cartKey !== cartKey)
          : prev.map((row) =>
              row.cartKey === cartKey
                ? { ...row, quantity: Math.min(99, Math.max(1, quantity)) }
                : row
            );
      writeStored(next);
      return next;
    });
  }, []);

  const remove = useCallback((cartKey: string) => {
    setItems((prev) => {
      const next = prev.filter((row) => row.cartKey !== cartKey);
      writeStored(next);
      return next;
    });
  }, []);

  const clear = useCallback(() => {
    setItems([]);
    writeStored([]);
  }, []);

  // مزامنة السلة المحلية مع خادم السلة قبل إتمام الطلب (عند تسجيل الدخول).
  const syncToServer = useCallback(async () => {
    if (!getToken()) return;
    for (const item of items) {
      try {
        await api('/cart/items', {
          method: 'POST',
          body: {
            productId: item.id,
            variantId: item.variantId || null,
            quantity: item.quantity,
          },
        });
      } catch {
        // نتابع بقية العناصر — الخادم سيرفض الطلب نفسه عند وجود مشكلة.
      }
    }
  }, [items]);

  const count = useMemo(() => items.reduce((sum, row) => sum + row.quantity, 0), [items]);
  const subtotal = useMemo(
    () => items.reduce((sum, row) => sum + row.price * row.quantity, 0),
    [items]
  );

  const value: CartContextValue = {
    items,
    ready,
    count,
    subtotal,
    add,
    setQuantity,
    remove,
    clear,
    syncToServer,
  };

  return <CartContext.Provider value={value}>{children}</CartContext.Provider>;
}

export function useCart(): CartContextValue {
  const ctx = useContext(CartContext);
  if (!ctx) throw new Error('useCart must be used inside CartProvider');
  return ctx;
}
