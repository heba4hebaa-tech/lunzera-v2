'use client';

import { lnmPrompt } from '../components/dialogs';
import { useCallback, useEffect, useState } from 'react';
import { useAdminToken } from './admin-token';
import NavIcon from '../components/nav-icon';
import AppSidebar from '../components/app-sidebar';

type Tab = 'dashboard' | 'orders' | 'customers' | 'inventory' | 'staff';
const API = process.env.NEXT_PUBLIC_LUNZERA_API_URL || (process.env.NODE_ENV === 'production' ? 'https://lunzera-api-v2.onrender.com/api' : 'http://localhost:4000/api');

const labels: Record<string, string> = {
  pending: 'قيد الانتظار', confirmed: 'تم التأكيد', preparing: 'قيد التجهيز', ready_for_delivery: 'جاهز للتوصيل',
  out_for_delivery: 'خرج للتوصيل', delivered: 'تم التسليم', cancelled: 'ملغي', failed_delivery: 'تعذر التسليم',
};
const nextStatuses: Record<string, string[]> = {
  pending: ['confirmed', 'cancelled'], confirmed: ['preparing', 'cancelled'], preparing: ['ready_for_delivery', 'cancelled'],
  ready_for_delivery: ['out_for_delivery', 'cancelled'], out_for_delivery: ['delivered', 'failed_delivery'],
  failed_delivery: ['ready_for_delivery', 'cancelled'], delivered: [], cancelled: [],
};

const tabs: { id: Tab; label: string; glyph: string }[] = [
  { id: 'dashboard', label: 'نظرة عامة', glyph: '⌂' },
  { id: 'orders', label: 'الطلبات', glyph: '▤' },
  { id: 'customers', label: 'العملاء', glyph: '♙' },
  { id: 'inventory', label: 'المخزون', glyph: '▦' },
  { id: 'staff', label: 'الفريق', glyph: '♧' },
];

const quickLinks = [
  { href: '/orders', label: 'إدارة الطلبات', hint: 'تحديث الحالة', glyph: '▤' },
  { href: '/products', label: 'المنتجات', hint: 'المخزون والمتغيرات', glyph: '◇' },
  { href: '/appearance', label: 'استوديو المظهر', hint: 'القوالب والألوان', glyph: '✦' },
  { href: '/social/inbox', label: 'الصندوق الموحد', hint: 'محادثات العملاء', glyph: '✉' },
  { href: '/reports', label: 'التقارير', hint: 'تصدير CSV', glyph: '◷' },
  { href: '/colors', label: 'الألوان الجاهزة', hint: 'كتالوج المنتجات', glyph: '♥' },
  { href: '/banners', label: 'البانرات', hint: 'واجهة المتجر', glyph: '▣' },
  { href: '/support', label: 'الدعم', hint: 'تذاكر مفتوحة', glyph: '☎' },
];

export default function Home() {
  const [token, setToken] = useAdminToken();
  const [identifier, setIdentifier] = useState('');
  const [password, setPassword] = useState('');
  const [pendingChallenge, setPendingChallenge] = useState('');
  const [mfaCode, setMfaCode] = useState('');
  const [connected, setConnected] = useState(false);
  const [tab, setTab] = useState<Tab>('dashboard');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [notice, setNotice] = useState('');
  const [dashboard, setDashboard] = useState<any>(null);
  const [orders, setOrders] = useState<any[]>([]);
  const [customers, setCustomers] = useState<any[]>([]);
  const [inventory, setInventory] = useState<any[]>([]);
  const [staff, setStaff] = useState<any[]>([]);
  const [query, setQuery] = useState('');
  const [showFilter, setShowFilter] = useState(false);

  const request = useCallback(async (path: string, init: RequestInit = {}) => {
    const response = await fetch(`${API}${path}`, {
      ...init,
      headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}`, ...init.headers },
    });
    const data = await response.json();
    if (!response.ok) throw new Error(data.message || 'تعذر تنفيذ الطلب');
    return data;
  }, [token]);

  const load = useCallback(async () => {
    if (!token.trim()) return;
    setBusy(true);
    setError('');
    try {
      if (tab === 'dashboard') {
        const d = await request('/admin/dashboard');
        setDashboard(d.dashboard);
      } else if (tab === 'orders') {
        const d = await request(`/admin/orders?q=${encodeURIComponent(query)}`);
        setOrders(d.orders || []);
      } else if (tab === 'customers') {
        const d = await request(`/admin/customers?q=${encodeURIComponent(query)}`);
        setCustomers(d.customers || []);
      } else if (tab === 'inventory') {
        const d = await request('/admin/inventory');
        setInventory(d.items || []);
      } else {
        const d = await request('/admin/staff');
        setStaff(d.staff || []);
      }
      setConnected(true);
    } catch (e) {
      setConnected(false);
      setError(e instanceof Error ? e.message : 'خطأ غير معروف');
    } finally {
      setBusy(false);
    }
  }, [token, tab, query, request]);

  useEffect(() => { if (token) setConnected(true); }, [token]);
  useEffect(() => { if (connected) load(); }, [tab, connected, load]);

  async function login() {
    setBusy(true);
    setError('');
    try {
      const response = await fetch(`${API}/auth/login`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ identifier: identifier.trim(), password }),
      });
      const data = await response.json();
      if (!response.ok) throw new Error(data.message || 'تعذر تسجيل الدخول');
      if (data.mfaRequired === true && data.challengeId) { setPendingChallenge(data.challengeId); return; }
      if (!['admin', 'staff'].includes(data.user?.userType)) throw new Error('هذا الحساب لا يملك صلاحية دخول لوحة الإدارة.');
      if (typeof data.token !== 'string' || !data.token) throw new Error('لم يُرجع الخادم رمز دخول صالحاً.');
      setToken(data.token);
      setConnected(true);
      setPassword('');
    } catch (e) {
      setError(e instanceof Error ? e.message : 'تعذر تسجيل الدخول');
    } finally {
      setBusy(false);
    }
  }

  async function verifyMfa() {
    setBusy(true);
    setError('');
    try {
      const response = await fetch(`${API}/auth/mfa/verify`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ challengeId: pendingChallenge, code: mfaCode.trim() }),
      });
      const data = await response.json();
      if (!response.ok) throw new Error(data.message || 'رمز التحقق غير صحيح');
      if (!['admin', 'staff'].includes(data.user?.userType)) throw new Error('هذا الحساب لا يملك صلاحية دخول لوحة الإدارة.');
      setToken(data.token);
      setConnected(true);
      setPendingChallenge('');
      setMfaCode('');
      setPassword('');
    } catch (e) {
      setError(e instanceof Error ? e.message : 'رمز التحقق غير صحيح');
    } finally {
      setBusy(false);
    }
  }

  async function changeStatus(id: string, status: string) {
    try {
      await request(`/admin/orders/${id}/status`, { method: 'PATCH', body: JSON.stringify({ status }) });
      setNotice('تم تحديث حالة الطلب بنجاح');
      await load();
    } catch (e) {
      setError(e instanceof Error ? e.message : 'تعذر تحديث الطلب');
    }
  }

  async function adjustStock(id: string, current: number) {
    const raw = await lnmPrompt('أدخل الكمية الجديدة المتاحة:', String(current));
    if (raw === null) return;
    const quantity = Number(raw);
    if (!Number.isFinite(quantity) || quantity < 0) { setError('أدخل كمية صحيحة غير سالبة'); return; }
    const reason = await lnmPrompt('سبب تعديل المخزون:', 'جرد المخزون');
    if (!reason) return;
    try {
      await request(`/admin/inventory/${id}/adjust`, { method: 'POST', body: JSON.stringify({ quantity, reason }) });
      setNotice('تم تحديث المخزون وتسجيل الحركة');
      await load();
    } catch (e) {
      setError(e instanceof Error ? e.message : 'تعذر تعديل المخزون');
    }
  }

  const money = (v: number) => `${Number(v || 0).toFixed(0)} د.ل`;
  const currentTab = tabs.find((t) => t.id === tab) || tabs[0];

  if (!connected) {
    return (
      <main className="loginRoot" dir="rtl">
        <section className="loginBrand">
          <div className="loginGrid" />
          <div className="loginOrb orbA" />
          <div className="loginOrb orbB" />
          <div className="loginBrandTop">
            <div className="loginMark">L</div>
            <div>
              <div className="loginWord">LUNZERA</div>
              <div className="loginWordSub">COMMERCE · OPERATIONS</div>
            </div>
          </div>
          <h1>مركز تشغيل المتجر<br /><span>من الطلب إلى التسليم.</span></h1>
          <p>لوحة واحدة للطلبات والمخزون والعملاء والمظهر. القالب والألوان تصل تلقائياً من استوديو التصميم المنشور.</p>
          <div className="loginPoints">
            <div><i /> متابعة الطلبات لحظياً</div>
            <div><i /> مخزون ومتغيرات دقيقة</div>
            <div><i /> قوالب ألوان قابلة للنشر</div>
          </div>
          <div className="loginFoot">© LUNZERA · {new Date().getFullYear()}</div>
        </section>

        <section className="loginPanel">
          <div className="loginPanelHead">
            <span className="eyebrow">SECURE ACCESS</span>
            <h2>تسجيل الدخول</h2>
            <p>استخدم بريدك الإداري أو رقم هاتفك وكلمة المرور.</p>
          </div>
          {error && <div className="alert error">{error}</div>}
          {pendingChallenge ? (
            <>
              <div className="loginHint">أرسلنا رمزاً من 6 أرقام إلى إشعاراتك — أدخله للمتابعة.</div>
              <label className="field">
                <span>رمز التحقق</span>
                <input value={mfaCode} onChange={(e) => setMfaCode(e.target.value)} type="text" inputMode="numeric" maxLength={6} placeholder="000000" />
              </label>
              <button className="primaryButton" disabled={mfaCode.trim().length !== 6 || busy} onClick={verifyMfa}>
                {busy ? 'جارٍ التحقق…' : 'تأكيد الرمز'}
              </button>
            </>
          ) : (
            <>
              <label className="field">
                <span>المعرّف</span>
                <input value={identifier} onChange={(e) => setIdentifier(e.target.value)} type="text" autoComplete="username" placeholder="البريد الإلكتروني أو رقم الهاتف" />
              </label>
              <label className="field">
                <span>كلمة المرور</span>
                <input value={password} onChange={(e) => setPassword(e.target.value)} type="password" autoComplete="current-password" placeholder="••••••••" onKeyDown={(e) => { if (e.key === 'Enter') login(); }} />
              </label>
              <button className="primaryButton" disabled={!identifier.trim() || !password || busy} onClick={login}>
                {busy ? 'جارٍ تسجيل الدخول…' : 'دخول لوحة التحكم'}
              </button>
            </>
          )}
          <small className="loginApi" dir="ltr">{API}</small>
        </section>
      </main>
    );
  }

  return (
    <main className="adminRoot pulseShell" dir="rtl">
      <AppSidebar />
      <section className="hasSidebar dashboardMain">
        <header className="pageTop">
          <div className="pageTopText">
            <div className="eyebrow">LUNZERA / {tab === 'dashboard' ? 'OPERATIONS' : tab.toUpperCase()}</div>
            <h1>{currentTab.label}</h1>
            <p>{tab === 'dashboard' ? 'ملخص المتجر، الطلبات، والحركة اليومية.' : 'إدارة تفصيلية مع تحديث مباشر من الخادم.'}</p>
          </div>
          <div className="topActions">
            <span className="livePill"><i /> متصل</span>
            <button className="softButton" onClick={load} disabled={busy}>{busy ? 'جارٍ…' : '↻ تحديث'}</button>
            <button className="softButton" onClick={() => { setToken(''); setConnected(false); setDashboard(null); }}>خروج</button>
          </div>
        </header>

        {error && <div className="alert error">{error}<button onClick={() => setError('')}>×</button></div>}
        {notice && <div className="alert success">{notice}<button onClick={() => setNotice('')}>×</button></div>}

        <nav className="segTabs">
          {tabs.map((t) => (
            <button key={t.id} className={tab === t.id ? 'segTab on' : 'segTab'} onClick={() => { setTab(t.id); setShowFilter(false); }}>
              <span className="segGlyph"><NavIcon glyph={t.glyph} /></span>
              {t.label}
            </button>
          ))}
        </nav>

        {tab === 'dashboard' && (
          dashboard ? (
            <>
              <section className="heroPulse">
                <div className="heroGlow" />
                <div className="heroCopy">
                  <span className="heroKicker"><i /> لوحة تشغيل حيّة</span>
                  <h2>صباحك تشغيل، فريق LUNZERA</h2>
                  <p>أرقام اليوم جاهزة. ابدأي بالطلبات الجديدة ثم راجعي المخزون قبل عرضه في المتجر.</p>
                  <div className="heroActions">
                    <button className="primaryButton" onClick={() => setTab('orders')}>مراجعة الطلبات</button>
                    <a className="softButton light" href="/appearance">استوديو المظهر</a>
                  </div>
                </div>
                <div className="heroMini">
                  <div className="heroMiniCard">
                    <span>طلبات اليوم</span>
                    <b>{format(dashboard.sales?.todayOrders)}</b>
                    <small>قيد الانتظار {format(dashboard.orders?.pending)}</small>
                  </div>
                  <div className="heroMiniCard">
                    <span>إيراد الشهر</span>
                    <b>{money(dashboard.sales?.monthOrderValueLyd)}</b>
                    <small>المسلَّم {money(dashboard.sales?.deliveredRevenueLyd)}</small>
                  </div>
                </div>
              </section>

              <section className="kpiGrid">
                <Stat icon="▤" label="إجمالي الطلبات" value={format(dashboard.orders?.total)} meta="منذ بداية التشغيل" tone="primary" />
                <Stat icon="◷" label="طلبات قيد الانتظار" value={format(dashboard.orders?.pending)} meta="تحتاج تأكيداً" tone="warning" />
                <Stat icon="♙" label="العملاء" value={format(dashboard.customers)} meta="حساب مسجّل" tone="success" />
                <Stat icon="◇" label="منتجات نشطة" value={format(dashboard.activeProducts)} meta="معروضة في المتجر" tone="primary" />
                <Stat icon="✦" label="إيراد الشهر" value={money(dashboard.sales?.monthOrderValueLyd)} meta="قيمة الطلبات" tone="success" />
                <Stat icon="✓" label="إيراد المسلَّم" value={money(dashboard.sales?.deliveredRevenueLyd)} meta="مكتمل" tone="success" />
                <Stat icon="▦" label="طلبات اليوم" value={format(dashboard.sales?.todayOrders)} meta="محدّثة الآن" tone="primary" />
                <Stat icon="!" label="مخزون منخفض" value={format(dashboard.lowStockVariants)} meta="راجعي قبل النشر" tone="danger" />
              </section>

              <section className="dashTwo">
                <div className="contentCard chartCard">
                  <div className="sectionHead">
                    <div><h3>نشاط المبيعات</h3><p>آخر 7 أيام · قيمة الطلبات اليومية</p></div>
                    <span className="softPill">أعلى يوم {maxSales(dashboard.salesSeries)} د.ل</span>
                  </div>
                  <div className="barsPulse">
                    {(dashboard.salesSeries || []).map((row: any, i: number) => (
                      <div key={i} className="barWrap" title={`${row.day || ''} — ${row.revenue || 0} د.ل`}>
                        <div className="barValue">{Number(row.revenue) > 0 ? short(Number(row.revenue)) : ''}</div>
                        <div className="barTrack"><div className="barFill" style={{ height: `${barHeight(row.revenue, dashboard.salesSeries)}%` }} /></div>
                        <div className="barLabel">{String(row.day || '').slice(5)}</div>
                      </div>
                    ))}
                    {(!dashboard.salesSeries || !dashboard.salesSeries.length) && <div className="emptyState">لا توجد بيانات مبيعات بعد.</div>}
                  </div>
                </div>

                <aside className="contentCard quickCard">
                  <div className="sectionHead"><div><h3>وصول سريع</h3><p>أكثر الشاشات استخداماً</p></div></div>
                  <div className="quickGrid">
                    {quickLinks.map((q) => (
                      <a key={q.href} className="quickTile" href={q.href}>
                        <span className="quickIcon"><NavIcon glyph={q.glyph} /></span>
                        <span className="quickText"><b>{q.label}</b><small>{q.hint}</small></span>
                        <span className="quickArrow">←</span>
                      </a>
                    ))}
                  </div>
                </aside>
              </section>

              <section className="contentCard recentCard">
                <div className="sectionHead">
                  <div><h3>أحدث الطلبات</h3><p>آخر الطلبات المسجلة في المتجر</p></div>
                  <button className="softButton" onClick={() => setTab('orders')}>كل الطلبات ←</button>
                </div>
                <OrdersTable orders={dashboard.recentOrders || []} money={money} onStatus={changeStatus} />
              </section>
            </>
          ) : <Loading />
        )}

        {tab !== 'dashboard' && (
          <section className="contentCard">
            <div className="sectionHead">
              <div><h3>{currentTab.label}</h3><p>{tab === 'orders' ? 'مراجعة الطلبات وتحديث سير تنفيذها' : tab === 'customers' ? 'قائمة العملاء وإجمالي مشترياتهم' : tab === 'inventory' ? 'مراجعة الكميات حسب اللون والمقاس' : 'الحسابات التشغيلية المسجلة في النظام'}</p></div>
              {(tab === 'orders' || tab === 'customers') && (
                <button className={showFilter ? 'softButton on' : 'softButton'} onClick={() => setShowFilter((v) => !v)}>
                  {showFilter ? 'إغلاق الفلترة' : 'فلترة النتائج'}
                </button>
              )}
            </div>

            {showFilter && (tab === 'orders' || tab === 'customers') && (
              <div className="filterRow">
                <input
                  value={query}
                  onChange={(e) => setQuery(e.target.value)}
                  onKeyDown={(e) => { if (e.key === 'Enter') load(); }}
                  placeholder={tab === 'orders' ? 'اسم العميل أو رقم الطلب' : 'اسم أو هاتف أو بريد'}
                  autoFocus
                />
                <button className="primaryButton" onClick={load}>تطبيق</button>
              </div>
            )}

            {busy ? <Loading /> : (
              <>
                {tab === 'orders' && <OrdersTable orders={orders} money={money} onStatus={changeStatus} />}
                {tab === 'customers' && (
                  <div className="tableWrap"><table><thead><tr><th>العميل</th><th>الهاتف</th><th>الطلبات</th><th>إجمالي المشتريات</th><th>الحساب</th></tr></thead><tbody>
                    {customers.map((c) => <tr key={c.id}><td><b>{c.fullName}</b></td><td dir="ltr">{c.phone || '—'}</td><td>{c.orderCount}</td><td><b>{money(c.totalSpentLyd)}</b></td><td><span className={c.isActive ? 'statusPill good' : 'statusPill mutedPill'}>{c.isActive ? 'نشط' : 'موقوف'}</span></td></tr>)}
                  </tbody></table>{!customers.length && <Empty />}</div>
                )}
                {tab === 'inventory' && (
                  <div className="tableWrap"><table><thead><tr><th>المنتج</th><th>SKU</th><th>اللون</th><th>المقاس</th><th>الكمية</th><th>الإجراء</th></tr></thead><tbody>
                    {inventory.map((i) => <tr key={i.variantId}><td><b>{i.productName}</b></td><td dir="ltr">{i.sku || '—'}</td><td>{i.color || '—'}</td><td>{i.size || '—'}</td><td><span className={i.stock <= 5 ? 'stockLow' : 'stockValue'}>{i.stock}</span></td><td><button className="miniButton" onClick={() => adjustStock(i.variantId, i.stock)}>تعديل الكمية</button></td></tr>)}
                  </tbody></table>{!inventory.length && <Empty />}</div>
                )}
                {tab === 'staff' && (
                  <div className="tableWrap"><table><thead><tr><th>الاسم</th><th>الهاتف</th><th>البريد</th><th>الدور</th><th>الحالة</th></tr></thead><tbody>
                    {staff.map((s) => <tr key={s.id}><td><b>{s.fullName}</b></td><td dir="ltr">{s.phone || '—'}</td><td dir="ltr">{s.email || '—'}</td><td>{s.userType === 'admin' ? 'مدير' : s.userType === 'courier' ? 'مندوب' : 'موظف'}</td><td><span className={s.isActive ? 'statusPill good' : 'statusPill mutedPill'}>{s.isActive ? 'نشط' : 'موقوف'}</span></td></tr>)}
                  </tbody></table>{!staff.length && <Empty />}</div>
                )}
              </>
            )}
          </section>
        )}

        <footer className="dashFoot">© LUNZERA · نظام إدارة المتجر · العملة LYD</footer>
      </section>
    </main>
  );
}

function format(v: any) {
  if (v == null || v === '') return '—';
  return Number(v).toLocaleString('ar-LY');
}
function short(v: number) {
  if (!v) return '';
  return v >= 1000 ? `${(v / 1000).toFixed(1)}k` : String(Math.round(v));
}
function maxSales(series: any[] | undefined) {
  const vals = (series || []).map((r) => Number(r.revenue) || 0);
  return vals.length ? Math.max(...vals).toFixed(0) : '0';
}
function barHeight(v: any, series: any[] | undefined) {
  const vals = (series || []).map((r) => Number(r.revenue) || 0);
  const max = Math.max(...vals, 1);
  return Math.max(6, (Number(v) || 0) / max * 100);
}

function Stat({ icon, label, value, meta, tone }: { icon: string; label: string; value: any; meta: string; tone: string }) {
  return (
    <article className={`kpiCard tone-${tone}`}>
      <div className="kpiTop">
        <span className="kpiIcon"><NavIcon glyph={icon} /></span>
        <span className="kpiTrend">اليوم</span>
      </div>
      <div className="kpiValue">{value ?? '—'}</div>
      <div className="kpiLabel">{label}</div>
      <div className="kpiMeta">{meta}</div>
      <span className="kpiLine" />
    </article>
  );
}

function Loading() { return <div className="loading">جارٍ تحميل البيانات…</div>; }
function Empty() { return <div className="emptyState">لا توجد بيانات لعرضها حالياً</div>; }

function OrdersTable({ orders, money, onStatus }: { orders: any[]; money: (v: number) => string; onStatus: (id: string, status: string) => void }) {
  return (
    <div className="tableWrap">
      <table>
        <thead><tr><th>رقم الطلب</th><th>العميل</th><th>التاريخ</th><th>الإجمالي</th><th>الحالة</th><th>تحديث الحالة</th></tr></thead>
        <tbody>
          {orders.map((o) => (
            <tr key={o.id}>
              <td><b dir="ltr">#{o.orderNumber}</b></td>
              <td>{o.customerName || '—'}</td>
              <td>{o.createdAt ? new Date(o.createdAt).toLocaleDateString('ar-LY') : '—'}</td>
              <td><b>{money(o.totalLyd)}</b></td>
              <td><span className={`statusPill st-${o.status}`}>{labels[o.status] || o.status}</span></td>
              <td>
                <select defaultValue="" disabled={!nextStatuses[o.status]?.length} onChange={(e) => { if (e.target.value) onStatus(o.id, e.target.value); e.target.value = ''; }}>
                  <option value="">اختر الحالة</option>
                  {(nextStatuses[o.status] || []).map((s) => <option key={s} value={s}>{labels[s]}</option>)}
                </select>
              </td>
            </tr>
          ))}
        </tbody>
      </table>
      {!orders.length && <Empty />}
    </div>
  );
}
