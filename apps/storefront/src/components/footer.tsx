import Link from 'next/link';

export default function Footer() {
  return (
    <footer className="siteFooter">
      <div className="container">
        <div className="cols">
          <div>
            <h4>LUNZERA</h4>
            <p>متجر إلكتروني ليبي — أزياء ولوازم أصلية بتوصيل سريع لجميع المدن.</p>
          </div>
          <div>
            <h4>تسوّق</h4>
            <Link href="/products">كل المنتجات</Link>
            <Link href="/products?sort=newest">وصل حديثاً</Link>
            <Link href="/products?sort=rating">الأعلى تقييماً</Link>
          </div>
          <div>
            <h4>حسابك</h4>
            <Link href="/orders">طلباتي</Link>
            <Link href="/wishlist">المفضلة</Link>
            <Link href="/cart">سلة التسوق</Link>
            <Link href="/auth">تسجيل الدخول</Link>
          </div>
          <div>
            <h4>خدمة العملاء</h4>
            <p>الدفع عند الاستلام</p>
            <p>إرجاع خلال 3 أيام</p>
            <p>دعم عبر واتساب</p>
          </div>
        </div>
        <div className="copy">© {new Date().getFullYear()} LUNZERA — جميع الحقوق محفوظة.</div>
      </div>
    </footer>
  );
}
