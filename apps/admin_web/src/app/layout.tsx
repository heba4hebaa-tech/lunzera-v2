import './globals.css';
import './design-system.css';
import './pulse.css';
import './a11y.css';
import type { ReactNode } from 'react';
import AuthGuard from './auth-guard';
import { DialogHost } from '../components/dialogs';
import WebThemeSync from '../components/web-theme-sync';
import SidebarShell from '../components/sidebar-shell';
import CommandPalette from '../components/command-palette';
import PwaRegister from '../components/pwa-register';
import AnalyticsScripts from '../components/analytics-scripts';
import { I18nProvider } from '../lib/i18n';

export const metadata = {
  title: 'LUNZERA Admin',
  description: 'لوحة إدارة LUNZERA',
  manifest: '/manifest.json',
  icons: { icon: '/icon.svg' },
  appleWebApp: { capable: true, statusBarStyle: 'default', title: 'LUNZERA' },
};

export const viewport = {
  themeColor: '#b51d61',
  width: 'device-width',
  initialScale: 1,
};

export default function RootLayout({ children }: { children: ReactNode }) {
  return (
    <html lang="ar" dir="rtl">
      <body>
        <WebThemeSync />
        <AuthGuard />
        <I18nProvider>
          <SidebarShell>{children}</SidebarShell>
          <DialogHost />
          <CommandPalette />
        </I18nProvider>
        <AnalyticsScripts />
        <PwaRegister />
      </body>
    </html>
  );
}
