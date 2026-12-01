import type { Metadata, Viewport } from 'next';
import type { ReactNode } from 'react';
import './globals.css';
import Header from '../components/header';
import Footer from '../components/footer';
import AnalyticsScripts from '../components/analytics-scripts';
import { CartProvider } from '../lib/cart';
import { SessionProvider } from '../lib/session';

export const metadata: Metadata = {
  metadataBase: new URL('https://lunzera.example'),
  title: {
    default: 'LUNZERA — متجر LUNZERA الإلكتروني',
    template: '%s | LUNZERA',
  },
  description:
    'تسوّق منتجات LUNZERA الأصلية — أزياء ولوازم مع الدفع عند الاستلام وتوصيل سريع في جميع المدن الليبية.',
  openGraph: {
    type: 'website',
    siteName: 'LUNZERA',
    locale: 'ar_LY',
    title: 'LUNZERA — متجر LUNZERA الإلكتروني',
    description:
      'تسوّق منتجات LUNZERA الأصلية — الدفع عند الاستلام وتوصيل سريع.',
  },
  icons: { icon: '/favicon.svg' },
  manifest: '/manifest.json',
};

export const viewport: Viewport = {
  themeColor: '#b51d61',
  width: 'device-width',
  initialScale: 1,
};

export default function RootLayout({ children }: { children: ReactNode }) {
  return (
    <html lang="ar" dir="rtl">
      <body>
        <SessionProvider>
          <CartProvider>
            <AnalyticsScripts />
            <Header />
            <main className="container" style={{ minHeight: '60vh' }}>
              {children}
            </main>
            <Footer />
          </CartProvider>
        </SessionProvider>
      </body>
    </html>
  );
}
