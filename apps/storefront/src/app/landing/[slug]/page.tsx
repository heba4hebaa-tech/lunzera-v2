import type { Metadata } from 'next';
import LandingView from './landing-view';

type Params = { params: Promise<{ slug: string }> };

async function fetchPage(slug: string): Promise<{ title?: string; subtitle?: string; seo?: { title?: string; description?: string } } | null> {
  try {
    const base =
      process.env.NEXT_PUBLIC_API_URL ||
      (process.env.NODE_ENV === 'production'
        ? 'https://lunzera-api-v2.onrender.com/api'
        : 'http://localhost:4000/api');
    const res = await fetch(`${base}/landing-pages/${encodeURIComponent(slug)}`, {
      headers: { Accept: 'application/json' },
      signal: AbortSignal.timeout(3000),
      cache: 'no-store',
    });
    const data = await res.json();
    return data?.page || data?.landingPage || data?.value || null;
  } catch {
    return null;
  }
}

export async function generateMetadata({ params }: Params): Promise<Metadata> {
  const { slug } = await params;
  const page = await fetchPage(slug);
  const title = page?.seo?.title || page?.title || 'عرض خاص | LUNZERA';
  const description =
    page?.seo?.description ||
    page?.subtitle ||
    'عرض خاص من LUNZERA — منتجات مختارة بأسعار مميزة.';
  return {
    title,
    description,
    openGraph: { title, description },
  };
}

export default async function LandingPage({ params }: Params) {
  const { slug } = await params;
  return <LandingView slug={slug} />;
}
