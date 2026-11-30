'use client';

import type { ReactNode } from 'react';

const paths: Record<string, ReactNode> = {
  '⌂': <><path d="M3 11l9-8 9 8"/><path d="M5 10v10h14V10"/></>,
  '▤': <><rect x="3" y="4" width="18" height="16" rx="2"/><path d="M3 9h18M9 9v11"/></>,
  '♙': <><circle cx="12" cy="8" r="4"/><path d="M4 21c0-4 3.6-7 8-7s8 3 8 7"/></>,
  '▦': <><rect x="3" y="3" width="7" height="7" rx="1"/><rect x="14" y="3" width="7" height="7" rx="1"/><rect x="3" y="14" width="7" height="7" rx="1"/><rect x="14" y="14" width="7" height="7" rx="1"/></>,
  '♧': <><rect x="4" y="7" width="16" height="13" rx="2"/><circle cx="12" cy="12" r="2.5"/><path d="M9 7V5h6v2"/></>,
  '✦': <><path d="M12 2l2.2 6.8H21l-5.5 4 2.1 6.8L12 15.6 6.4 19.6 8.5 12.8 3 8.8h6.8z"/></>,
  '◇': <><path d="M12 3l8 9-8 9-8-9z"/></>,
  '✧': <><path d="M12 3l2 7 7 2-7 2-2 7-2-7-7-2 7-2z"/></>,
  '▧': <><rect x="3" y="4" width="18" height="16" rx="2"/><path d="M3 10h18M8 4v16"/></>,
  '◎': <><circle cx="12" cy="12" r="8"/><circle cx="12" cy="12" r="3"/></>,
  '✉': <><rect x="3" y="5" width="18" height="14" rx="2"/><path d="M3 7l9 6 9-6"/></>,
  '◉': <><circle cx="12" cy="12" r="8"/><circle cx="12" cy="12" r="2"/></>,
  '⚙': <><circle cx="12" cy="12" r="3"/><path d="M12 2v3m0 14v3M2 12h3m14 0h3M5 5l2 2m10 10l2 2M19 5l-2 2M7 17l-2 2"/></>,
  '▣': <><rect x="3" y="6" width="18" height="12" rx="2"/><path d="M7 10h6v4H7z"/></>,
  '♬': <><path d="M9 18V6l10-2v12"/><circle cx="6" cy="18" r="3"/><circle cx="16" cy="16" r="3"/></>,
  '◷': <><circle cx="12" cy="12" r="9"/><path d="M12 7v5l4 2"/></>,
  '★': <><path d="M12 2l2.9 6.2 6.8.9-5 4.8 1.3 6.8L12 17.3 6 20.7l1.3-6.8-5-4.8 6.8-.9z"/></>,
  '▤(': <><path d="M4 6h16M4 12h16M4 18h10"/></>,
  '☎': <><path d="M6 3h4l2 5-3 2c1.5 3 4 5.5 7 7l2-3 5 2v4c0 2-2 3-4 2C11 19 5 13 4 7c-1-2 0-4 2-4z"/></>,
  '🔒': <><rect x="5" y="10" width="14" height="11" rx="2"/><path d="M8 10V7a4 4 0 018 0v3"/></>,
  '♥': <><path d="M12 20S3 14 3 8a5 5 0 019-3 5 5 0 019 3c0 6-9 12-9 12z"/></>,
  '↩': <><path d="M9 14L4 9l5-5"/><path d="M4 9h10a6 6 0 010 12h-3"/></>,
  '☰': <><path d="M4 7h16M4 12h16M4 17h16"/></>,
};

export default function NavIcon({ glyph }: { glyph: string }) {
  const key = glyph.replace(/[\u200e\u200f]/g, '').trim();
  return <svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
    {paths[key] || <circle cx="12" cy="12" r="7" />}
  </svg>;
}
