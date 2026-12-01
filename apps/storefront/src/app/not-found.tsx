import Link from 'next/link';

export default function NotFound() {
  return (
    <div style={{ textAlign: 'center', paddingBlock: 70 }}>
      <div style={{ fontSize: 60 }}>🔍</div>
      <h1 style={{ margin: '10px 0 4px' }}>الصفحة غير موجودة</h1>
      <p style={{ color: 'var(--ln-muted)' }}>
        ربما تم نقل الرابط أو حذفه — تصفّح منتجاتنا بدل ذلك.
      </p>
      <Link href="/" className="btn btnPrimary">
        العودة للرئيسية
      </Link>
    </div>
  );
}
