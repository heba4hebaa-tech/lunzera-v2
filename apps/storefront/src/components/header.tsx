'use client';

import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useEffect, useRef, useState, type FormEvent } from 'react';
import { useCart } from '../lib/cart';
import { useSession } from '../lib/session';

export default function Header() {
  const router = useRouter();
  const { count } = useCart();
  const { user, isLoggedIn, logout } = useSession();
  const [q, setQ] = useState('');
  const [menuOpen, setMenuOpen] = useState(false);
  const menuRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    function onDocClick(e: MouseEvent) {
      if (menuRef.current && !menuRef.current.contains(e.target as Node)) setMenuOpen(false);
    }
    document.addEventListener('mousedown', onDocClick);
    return () => document.removeEventListener('mousedown', onDocClick);
  }, []);

  function onSearch(e: FormEvent) {
    e.preventDefault();
    const term = q.trim();
    router.push(term ? `/products?q=${encodeURIComponent(term)}` : '/products');
  }

  return (
    <header className="siteHeader">
      <div className="container inner">
        <Link href="/" className="brand" aria-label="LUNZERA — الصفحة الرئيسية">
          LUNZ<span>ERA</span>
        </Link>

        <form className="searchForm" onSubmit={onSearch} role="search">
          <input
            type="search"
            value={q}
            onChange={(e) => setQ(e.target.value)}
            placeholder="ابحث عن منتجات…"
            aria-label="بحث عن منتجات"
          />
          <button className="btn btnPrimary btnSm" type="submit">
            بحث
          </button>
        </form>

        <nav className="headerActions" aria-label="القائمة الرئيسية">
          <Link href="/wishlist" className="iconBtn" aria-label="المفضلة">
            ♡ <span className="hideSm">المفضلة</span>
          </Link>
          <Link href="/orders" className="iconBtn" aria-label="طلباتي">
            📦 <span className="hideSm">طلباتي</span>
          </Link>
          <Link href="/cart" className="iconBtn" aria-label={`السلة (${count})`}>
            🛒
            <span className="badge">{count > 99 ? '99+' : count}</span>
          </Link>

          <div className="accountMenu" ref={menuRef}>
            <button
              className="iconBtn"
              onClick={() => setMenuOpen((v) => !v)}
              aria-haspopup="menu"
              aria-expanded={menuOpen}
              aria-label="حسابي"
            >
              👤 {isLoggedIn ? user?.fullName || 'حسابي' : 'دخول'}
            </button>
            {menuOpen && (
              <div className="accountPop" role="menu">
                {isLoggedIn ? (
                  <>
                    <div className="who">مرحباً، {user?.fullName || 'عميلنا'}</div>
                    <Link href="/orders" role="menuitem" onClick={() => setMenuOpen(false)}>
                      طلباتي
                    </Link>
                    <Link href="/wishlist" role="menuitem" onClick={() => setMenuOpen(false)}>
                      المفضلة
                    </Link>
                    <Link href="/checkout" role="menuitem" onClick={() => setMenuOpen(false)}>
                      إتمام الشراء
                    </Link>
                    <button
                      role="menuitem"
                      onClick={() => {
                        logout();
                        setMenuOpen(false);
                        router.push('/');
                      }}
                    >
                      تسجيل الخروج
                    </button>
                  </>
                ) : (
                  <>
                    <div className="who">مرحباً بك في LUNZERA</div>
                    <Link href="/auth" role="menuitem" onClick={() => setMenuOpen(false)}>
                      تسجيل الدخول
                    </Link>
                    <Link href="/auth?tab=register" role="menuitem" onClick={() => setMenuOpen(false)}>
                      إنشاء حساب جديد
                    </Link>
                  </>
                )}
              </div>
            )}
          </div>
        </nav>
      </div>
    </header>
  );
}
