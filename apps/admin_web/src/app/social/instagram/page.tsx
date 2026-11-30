'use client';

import { useEffect } from 'react';

/** تم توحيد جميع صناديق الرسائل في /social/inbox. */
export default function InstagramRedirect() {
  useEffect(() => {
    window.location.replace('/social/inbox');
  }, []);
  return (
    <main dir="rtl" style={{ minHeight: '100vh', display: 'grid', placeItems: 'center', padding: 24 }}>
      <div className="contentCard" style={{ textAlign: 'center', maxWidth: 420 }}>
        <h2>جارٍ فتح الصندوق الموحد...</h2>
        <p style={{ margin: '10px 0 18px', color: '#987e8e', fontSize: 13 }}>تم توحيد Messenger و WhatsApp و Instagram في مكان واحد.</p>
        <a className="primaryButton" href="/social/inbox" style={{ display: 'inline-block', width: 'auto', textDecoration: 'none' }}>افتح الصندوق الموحد</a>
      </div>
    </main>
  );
}
