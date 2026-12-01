import './globals.css';
import './design-system.css';
import './pulse.css';
import type { ReactNode } from 'react';
import AuthGuard from './auth-guard';
import { DialogHost } from '../components/dialogs';
import WebThemeSync from '../components/web-theme-sync';
import SidebarShell from '../components/sidebar-shell';
export const metadata = { title: 'LUNZERA Admin', description: 'لوحة إدارة LUNZERA' };
export default function RootLayout({ children }: { children: ReactNode }) {
  return <html lang="ar" dir="rtl"><body><WebThemeSync /><AuthGuard /><SidebarShell>{children}</SidebarShell><DialogHost /></body></html>;
}
