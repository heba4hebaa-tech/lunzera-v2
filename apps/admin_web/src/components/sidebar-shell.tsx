'use client';

import type { ReactNode } from 'react';
import { usePathname } from 'next/navigation';
import AppSidebar from './app-sidebar';

/**
 * Renders the shared sidebar on every page except the dashboard (`/`),
 * which ships its own tabbed sidebar.
 */
export default function SidebarShell({ children }: { children: ReactNode }) {
  const pathname = usePathname() || '/';
  const isRoot = pathname === '/' || pathname === '';
  if (isRoot) return <>{children}</>;
  return (
    <>
      <AppSidebar />
      <div className="hasSidebar">{children}</div>
    </>
  );
}
