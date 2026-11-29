import './globals.css';
import type { ReactNode } from 'react';
import AuthGuard from './auth-guard';
export const metadata = { title: 'LUNZERA Admin', description: 'لوحة إدارة LUNZERA' };
export default function RootLayout({ children }: { children: ReactNode }) {
  return <html lang="ar" dir="rtl"><body><AuthGuard />{children}</body></html>;
}
