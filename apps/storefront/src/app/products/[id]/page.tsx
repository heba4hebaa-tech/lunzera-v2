import type { Metadata } from 'next';
import ProductView from './product-view';

type Params = { params: Promise<{ id: string }> };

async function fetchProductName(id: string): Promise<string | null> {
  try {
    const base =
      process.env.NEXT_PUBLIC_API_URL ||
      (process.env.NODE_ENV === 'production'
        ? 'https://lunzera-api-v2.onrender.com/api'
        : 'http://localhost:4000/api');
    const res = await fetch(`${base}/products/${id}`, {
      headers: { Accept: 'application/json' },
      signal: AbortSignal.timeout(3000),
      cache: 'no-store',
    });
    const data = await res.json();
    return data?.product?.nameAr || null;
  } catch {
    return null;
  }
}

export async function generateMetadata({ params }: Params): Promise<Metadata> {
  const { id } = await params;
  const name = await fetchProductName(id);
  const title = name ? `${name} | LUNZERA` : 'تفاصيل المنتج | LUNZERA';
  return {
    title,
    description: name
      ? `اشترِ ${name} من LUNZERA — دفع عند الاستلام وتوصيل سريع.`
      : 'تفاصيل المنتج في متجر LUNZERA.',
    openGraph: { title, description: name ? `اشترِ ${name} من LUNZERA.` : 'تفاصيل المنتج.' },
  };
}

export default async function ProductPage({ params }: Params) {
  const { id } = await params;
  return <ProductView productId={id} />;
}
