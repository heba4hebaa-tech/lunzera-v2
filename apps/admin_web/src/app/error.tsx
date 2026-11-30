'use client';

import { useEffect } from 'react';

export default function GlobalError({ error, reset }: { error: Error & { digest?: string }; reset: () => void }) {
  useEffect(() => {
    // eslint-disable-next-line no-console
    console.error(error);
  }, [error]);
  return (
    <main dir="rtl" style={{ minHeight: '100vh', display: 'grid', placeItems: 'center', padding: 24 }}>
      <div className="contentCard" style={{ maxWidth: 460, textAlign: 'center' }}>
        <div style={{ fontSize: 44 }}>⚠️</div>
        <h1 style={{ margin: '10px 0 6px', fontSize: 20 }}>حدث خطأ غير متوقع</h1>
        <p style={{ color: '#987e8e', fontSize: 13, marginBottom: 18 }}>يمكنك إعادة تحميل الصفحة أو العودة إلى لوحة التحكم.</p>
        <div style={{ display: 'flex', gap: 10, justifyContent: 'center' }}>
          <button className="primaryButton" style={{ width: 'auto' }} onClick={reset}>إعادة المحاولة</button>
          <a href="/" className="softButton" style={{ textDecoration: 'none' }}>الرئيسية</a>
        </div>
      </div>
    </main>
  );
}
