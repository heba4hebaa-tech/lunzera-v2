'use client';

// المصادقة: دخول / تسجيل / رمز OTP — الجلسة بنفس مفاتاح shop_mobile.

import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useEffect, useState, type FormEvent } from 'react';
import { api, type SessionUser } from '../../lib/api';
import { useSession } from '../../lib/session';

type Tab = 'login' | 'register' | 'otp';

function nextPath(): string {
  if (typeof window === 'undefined') return '/';
  const p = new URLSearchParams(window.location.search).get('next');
  return p && p.startsWith('/') ? p : '/';
}

export default function AuthView() {
  const router = useRouter();
  const { login, isLoggedIn, ready } = useSession();
  const [tab, setTab] = useState<Tab>('login');
  const [error, setError] = useState('');
  const [message, setMessage] = useState('');
  const [busy, setBusy] = useState(false);

  // login
  const [identifier, setIdentifier] = useState('');
  const [password, setPassword] = useState('');

  // register
  const [fullName, setFullName] = useState('');
  const [phone, setPhone] = useState('');
  const [email, setEmail] = useState('');
  const [regPassword, setRegPassword] = useState('');
  const [referralCode, setReferralCode] = useState('');

  // otp
  const [otpPhone, setOtpPhone] = useState('');
  const [otpCode, setOtpCode] = useState('');
  const [otpSent, setOtpSent] = useState(false);
  const [devCode, setDevCode] = useState('');

  useEffect(() => {
    if (!ready) return;
    if (isLoggedIn) router.replace(nextPath());
  }, [ready, isLoggedIn, router]);

  useEffect(() => {
    if (typeof window === 'undefined') return;
    const p = new URLSearchParams(window.location.search).get('tab');
    if (p === 'register' || p === 'otp' || p === 'login') setTab(p);
  }, []);

  function finish(token: string, user: SessionUser) {
    login(token, user);
    router.replace(nextPath());
  }

  async function onLogin(e: FormEvent) {
    e.preventDefault();
    setError('');
    setMessage('');
    setBusy(true);
    try {
      const d = await api<{ token?: string; user?: SessionUser; mfaRequired?: boolean; message?: string }>(
        '/auth/login',
        { method: 'POST', body: { identifier: identifier.trim(), password }, auth: false }
      );
      if (d.mfaRequired || !d.token) {
        setMessage(d.message || 'أرسلنا رمز تحقق، تحقق من إشعاراتك.');
      } else {
        finish(d.token, d.user || { id: '' });
      }
    } catch (err) {
      setError(err instanceof Error ? err.message : 'تعذر تسجيل الدخول.');
    } finally {
      setBusy(false);
    }
  }

  async function onRegister(e: FormEvent) {
    e.preventDefault();
    setError('');
    setMessage('');
    setBusy(true);
    try {
      const d = await api<{ token: string; user: SessionUser }>('/auth/register', {
        method: 'POST',
        body: {
          fullName: fullName.trim(),
          phone: phone.trim() || undefined,
          email: email.trim() || undefined,
          password: regPassword,
          referralCode: referralCode.trim() || undefined,
        },
        auth: false,
      });
      finish(d.token, d.user);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'تعذر إنشاء الحساب.');
    } finally {
      setBusy(false);
    }
  }

  async function requestOtp(e: FormEvent) {
    e.preventDefault();
    setError('');
    setMessage('');
    setDevCode('');
    setBusy(true);
    try {
      const d = await api<{ message?: string; devCode?: string }>('/auth/otp/request', {
        method: 'POST',
        body: { phone: otpPhone.trim() },
        auth: false,
      });
      setOtpSent(true);
      setMessage(d.message || 'تم إرسال رمز التحقق إلى هاتفك.');
      if (d.devCode) setDevCode(d.devCode);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'تعذر إرسال الرمز.');
    } finally {
      setBusy(false);
    }
  }

  async function verifyOtp(e: FormEvent) {
    e.preventDefault();
    setError('');
    setBusy(true);
    try {
      const d = await api<{ token: string; user: SessionUser }>('/auth/otp/verify', {
        method: 'POST',
        body: { phone: otpPhone.trim(), code: otpCode.trim() },
        auth: false,
      });
      finish(d.token, d.user);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'الرمز غير صحيح.');
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="authCard">
      <h1>أهلاً بك في LUNZERA</h1>
      <div className="sub">سجّل دخولك لمتابعة طلباتك ومفضلتك</div>

      <div className="tabs" role="tablist">
        <button
          className={tab === 'login' ? 'active' : ''}
          onClick={() => setTab('login')}
          role="tab"
          aria-selected={tab === 'login'}
        >
          دخول
        </button>
        <button
          className={tab === 'register' ? 'active' : ''}
          onClick={() => setTab('register')}
          role="tab"
          aria-selected={tab === 'register'}
        >
          حساب جديد
        </button>
        <button
          className={tab === 'otp' ? 'active' : ''}
          onClick={() => setTab('otp')}
          role="tab"
          aria-selected={tab === 'otp'}
        >
          رمز OTP
        </button>
      </div>

      {error && <div className="alert error">{error}</div>}
      {message && <div className="alert success">{message}</div>}

      {tab === 'login' && (
        <form onSubmit={(e) => void onLogin(e)}>
          <div className="field">
            <label htmlFor="lid">البريد الإلكتروني أو رقم الهاتف</label>
            <input
              id="lid"
              value={identifier}
              onChange={(e) => setIdentifier(e.target.value)}
              required
              autoComplete="username"
            />
          </div>
          <div className="field">
            <label htmlFor="lpwd">كلمة المرور</label>
            <input
              id="lpwd"
              type="password"
              value={password}
              onChange={(e) => setPassword(e.target.value)}
              required
              autoComplete="current-password"
            />
          </div>
          <button className="btn btnPrimary btnBlock" disabled={busy}>
            {busy ? 'جارٍ الدخول…' : 'تسجيل الدخول'}
          </button>
          <p style={{ fontSize: 13, textAlign: 'center', marginTop: 12 }}>
            <Link href="/auth?tab=otp" style={{ color: 'var(--ln-primary)' }}>
              دخول برمز OTP؟
            </Link>
          </p>
        </form>
      )}

      {tab === 'register' && (
        <form onSubmit={(e) => void onRegister(e)}>
          <div className="field">
            <label htmlFor="rname">الاسم الكامل *</label>
            <input
              id="rname"
              value={fullName}
              onChange={(e) => setFullName(e.target.value)}
              required
              minLength={2}
              autoComplete="name"
            />
          </div>
          <div className="field">
            <label htmlFor="rphone">رقم الهاتف</label>
            <input
              id="rphone"
              value={phone}
              onChange={(e) => setPhone(e.target.value)}
              placeholder="09xxxxxxxx"
              autoComplete="tel"
            />
          </div>
          <div className="field">
            <label htmlFor="remail">البريد الإلكتروني</label>
            <input
              id="remail"
              type="email"
              value={email}
              onChange={(e) => setEmail(e.target.value)}
              autoComplete="email"
            />
          </div>
          <div className="field">
            <label htmlFor="rpwd">كلمة المرور *</label>
            <input
              id="rpwd"
              type="password"
              value={regPassword}
              onChange={(e) => setRegPassword(e.target.value)}
              required
              minLength={6}
              autoComplete="new-password"
            />
          </div>
          <div className="field">
            <label htmlFor="rref">رمز الإحالة (اختياري)</label>
            <input
              id="rref"
              value={referralCode}
              onChange={(e) => setReferralCode(e.target.value)}
              placeholder="LN-XXXXXXXX"
            />
          </div>
          <button className="btn btnPrimary btnBlock" disabled={busy}>
            {busy ? 'جارٍ الإنشاء…' : 'إنشاء الحساب'}
          </button>
        </form>
      )}

      {tab === 'otp' && (
        <div>
          <form onSubmit={(e) => void requestOtp(e)}>
            <div className="field">
              <label htmlFor="ophone">رقم الهاتف</label>
              <input
                id="ophone"
                value={otpPhone}
                onChange={(e) => setOtpPhone(e.target.value)}
                required
                placeholder="09xxxxxxxx"
                autoComplete="tel"
              />
            </div>
            <button className="btn btnBlock" disabled={busy || !otpPhone.trim()}>
              {busy ? 'جارٍ الإرسال…' : otpSent ? 'إعادة إرسال الرمز' : 'إرسال رمز التحقق'}
            </button>
          </form>

          {devCode && (
            <div className="alert info" style={{ marginTop: 12 }}>
              رمزك التجريبي: <b>{devCode}</b> (وضع التطوير فقط)
            </div>
          )}

          {otpSent && (
            <form onSubmit={(e) => void verifyOtp(e)} style={{ marginTop: 14 }}>
              <div className="field">
                <label htmlFor="ocode">رمز التحقق (6 أرقام)</label>
                <input
                  id="ocode"
                  value={otpCode}
                  onChange={(e) => setOtpCode(e.target.value.replace(/\D/g, '').slice(0, 6))}
                  required
                  inputMode="numeric"
                  pattern="\d{6}"
                  placeholder="123456"
                  style={{ letterSpacing: 6, textAlign: 'center' }}
                />
              </div>
              <button className="btn btnPrimary btnBlock" disabled={busy || otpCode.length !== 6}>
                {busy ? 'جارٍ التحقق…' : 'تأكيد ودخول'}
              </button>
            </form>
          )}
        </div>
      )}
    </div>
  );
}
