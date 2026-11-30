'use client';

export default function NotFound() {
  return (
    <main dir="rtl" style={{ minHeight: '100vh', display: 'grid', placeItems: 'center', padding: 24, background: 'var(--ln-bg,#fff9fc)', color: 'var(--ln-text,#382333)' }}>
      <div className="contentCard" style={{ maxWidth: 460, textAlign: 'center' }}>
        <div style={{ fontSize: 54, color: 'var(--ln-secondary,#d9a35e)' }}>✧</div>
        <h1 style={{ margin: '10px 0 6px', fontSize: 22 }}>الصفحة غير موجودة</h1>
        <p style={{ color: '#987e8e', fontSize: 13, marginBottom: 20 }}>ربما تم نقل الصفحة أو حذفها.</p>
        <a href="/" className="primaryButton" style={{ display: 'inline-block', width: 'auto', textDecoration: 'none' }}>العودة إلى لوحة التحكم</a>
      </div>
    </main>
  );
}
