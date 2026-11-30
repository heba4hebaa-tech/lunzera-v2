'use client';
import { useCallback, useEffect, useState } from 'react';
import { useAdminToken } from '../admin-token';
import ImageUploader from '../../components/image-uploader';

const API = process.env.NEXT_PUBLIC_LUNZERA_API_URL || (process.env.NODE_ENV === 'production' ? 'https://lunzera-api-v2.onrender.com/api' : 'http://localhost:4000/api');
type Key = 'general' | 'social' | 'auto_reply' | 'notifications' | 'loyalty';
const tabs: Array<[Key, string]> = [
  ['general', 'عام'], ['social', 'مركز السوشيال ميديا'], ['auto_reply', 'الرد التلقائي'], ['notifications', 'التنبيهات'], ['loyalty', 'الولاء والمخزون'],
];

export default function SettingsPage() {
  const [token] = useAdminToken();
  const [tab, setTab] = useState<Key>('general');
  const [settings, setSettings] = useState<Record<string, Record<string, unknown>>>({});
  const [draft, setDraft] = useState<Record<string, unknown>>({});
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState('');
  const [error, setError] = useState('');

  const call = useCallback(async (path: string, init: RequestInit = {}) => {
    const r = await fetch(`${API}${path}`, { ...init, headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}`, ...(init.headers || {}) } });
    const d = await r.json();
    if (!r.ok) throw new Error(d.message || 'تعذر تنفيذ الطلب.');
    return d;
  }, [token]);

  useEffect(() => {
    if (!token) return;
    call('/admin/settings').then((d) => setSettings(d.settings || {})).catch((e) => setError(e.message));
  }, [token, call]);

  useEffect(() => {
    const value = { ...(settings[tab] || {}) };
    if (tab === 'general' && Array.isArray(value.deliveryZones)) {
      const zones = value.deliveryZones as Array<Record<string, unknown>>;
      for (let i = 0; i < 3; i++) {
        const z = zones[i];
        if (!z) continue;
        value[`zone${i + 1}Name`] = String(z.name ?? '');
        value[`zone${i + 1}Fee`] = String(z.feeLyd ?? z.fee ?? '');
        value[`zone${i + 1}Keywords`] = (Array.isArray(z.keywords) ? z.keywords : []).join(', ');
        value[`zone${i + 1}Lat`] = String(z.lat ?? '');
        value[`zone${i + 1}Lng`] = String(z.lng ?? '');
        value[`zone${i + 1}Radius`] = String(z.radiusKm ?? z.radius ?? '');
      }
    }
    setDraft(value);
  }, [settings, tab]);

  async function save() {
    setBusy(true); setMessage(''); setError('');
    try {
      const value: Record<string, unknown> = { ...draft };
      if (tab === 'general') {
        const zones: Array<Record<string, unknown>> = [];
        for (let i = 1; i <= 3; i++) {
          const name = String(value[`zone${i}Name`] ?? '').trim();
          if (!name) continue;
          zones.push({
            name,
            feeLyd: Number(value[`zone${i}Fee`] ?? 0) || 0,
            keywords: String(value[`zone${i}Keywords`] ?? '').split(/[,|،]/).map((s) => s.trim()).filter(Boolean),
            lat: Number(value[`zone${i}Lat`] ?? 0) || 0,
            lng: Number(value[`zone${i}Lng`] ?? 0) || 0,
            radiusKm: Number(value[`zone${i}Radius`] ?? 0) || 0,
          });
        }
        value.deliveryZones = zones;
      }
      await call(`/admin/settings/${tab}`, { method: 'PUT', body: JSON.stringify({ value }) });
      setMessage('تم حفظ الإعدادات بنجاح.');
    }
    catch (e) { setError(e instanceof Error ? e.message : 'تعذر الحفظ.'); }
    finally { setBusy(false); }
  }

  const set = (key: string, value: unknown) => setDraft((d) => ({ ...d, [key]: value }));
  const input = (key: string, label: string, type = 'text') => (
    <label style={{ display: 'grid', gap: 6, marginBottom: 12 }}>
      <span style={{ fontWeight: 700 }}>{label}</span>
      <input type={type} dir={type === 'password' ? 'ltr' : 'auto'} value={String(draft[key] ?? '')} onChange={(e) => set(key, e.target.value)} style={{ padding: 11, borderRadius: 10, border: '1px solid #65502f', background: '#111', color: '#fff' }} />
    </label>
  );
  const toggle = (key: string, label: string) => (
    <label style={{ display: 'flex', alignItems: 'center', gap: 10, marginBottom: 10 }}>
      <input type="checkbox" checked={Boolean(draft[key])} onChange={(e) => set(key, e.target.checked)} />
      <span>{label}</span>
    </label>
  );

  return <main dir="rtl" style={{ minHeight: '100vh', background: '#0f0f14', color: '#f8f8f8', padding: 28, fontFamily: 'Arial' }}>
    <a href="/" style={{ color: '#d4af37' }}>← العودة إلى لوحة التحكم</a>
    <h1 style={{ color: '#d4af37' }}>الإعدادات</h1>
    <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap', margin: '20px 0' }}>
      {tabs.map(([id, label]) => <button key={id} onClick={() => setTab(id)} style={{ padding: '10px 16px', borderRadius: 10, border: '1px solid #65502f', background: tab === id ? '#d4af37' : '#1c1a17', color: tab === id ? '#111' : '#f8f8f8', fontWeight: 700, cursor: 'pointer' }}>{label}</button>)}
    </div>
    <section style={{ maxWidth: 720, background: '#1c1a17', border: '1px solid #65502f', borderRadius: 16, padding: 24 }}>
      {tab === 'general' && <>{input('storeName', 'اسم المتجر')}{input('supportPhone', 'هاتف الدعم')}{input('whatsappNumber', 'رقم واتساب الدعم (مثال 218912345678)')}
        <label style={{ display: 'grid', gap: 6, marginBottom: 12 }}>
          <span style={{ fontWeight: 700 }}>مكان ظهور سلايد العروض في تطبيق العملاء</span>
          <select value={String(draft.offersPlacement ?? 'after_categories')} onChange={e => set('offersPlacement', e.target.value)} style={{ padding: 11, borderRadius: 10, border: '1px solid #65502f', background: '#111', color: '#fff' }}>
            <option value="after_banner">بعد الإعلانات مباشرة</option>
            <option value="after_categories">بعد «تسوق حسب القسم»</option>
            <option value="before_categories">قبل «تسوق حسب القسم»</option>
            <option value="after_bestsellers">بعد «الأكثر مبيعاً»</option>
            <option value="bottom">في نهاية الرئيسية</option>
          </select>
        </label>
        <h2 style={{ color: '#d4af37', margin: '14px 0 8px', fontSize: 15 }}>أيقونة التطبيق الخارجية (Launcher)</h2>
        {([['shopLauncherIcon','أيقونة تطبيق العملاء'],['adminLauncherIcon','أيقونة تطبيق الإدارة'],['courierLauncherIcon','أيقونة تطبيق المندوب']] as const).map(([key,label]) => (
          <label key={key} style={{ display: 'grid', gap: 6, marginBottom: 10 }}>
            <span style={{ fontWeight: 700 }}>{label}</span>
            <select value={String(draft[key] ?? 'default')} onChange={e => set(key, e.target.value)} style={{ padding: 10, borderRadius: 10, border: '1px solid #65502f', background: '#111', color: '#fff' }}>
              <option value="default">الافتراضية</option><option value="brand">شعار LUNZERA الرسمي</option><option value="gold">ذهبية</option><option value="green">خضراء</option><option value="pink">وردية</option>
            </select>
          </label>
        ))}
        <p style={{ color: '#9e8e70', fontSize: 12, marginBottom: 12 }}>يتغيّر اختيارك في الشاشة الرئيسية للهاتف بعد فتح التطبيق مرة واحدة. الأيقونة الافتراضية هي الموجودة مسبقاً.</p>
        <h2 style={{ color: '#d4af37', margin: '14px 0 8px', fontSize: 15 }}>روابط السوشيال ميديا في تطبيق العملاء</h2>
        {input('socialFacebook', 'رابط فيسبوك')}{input('socialInstagram', 'رابط إنستغرام')}{input('socialTiktok', 'رابط تيك توك')}{input('socialX', 'رابط إكس / تويتر')}{input('socialYoutube', 'رابط يوتيوب')}{input('socialTelegram', 'رابط تليجرام')}{input('socialSnapchat', 'رابط سناب شات')}
        <p style={{ color: '#d4af37', fontSize: 12, margin: '12px 0 8px' }}>إظهار/إخفاء كل قناة في زر التواصل بتطبيق العميل:</p>
        <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit,minmax(160px,1fr))', gap: 6 }}>
          {[
            ['socialShowWhatsapp','واتساب'],['socialShowFacebook','فيسبوك'],['socialShowInstagram','إنستغرام'],['socialShowTiktok','تيك توك'],
            ['socialShowX','إكس'],['socialShowYoutube','يوتيوب'],['socialShowTelegram','تليجرام'],['socialShowSnapchat','سناب شات'],
          ].map(([key,label]) => <label key={key} style={{ display: 'flex', alignItems: 'center', gap: 8, fontSize: 12 }}>
            <input type="checkbox" checked={draft[key] === undefined ? true : Boolean(draft[key])} onChange={e => set(key, e.target.checked)} />{label}
          </label>)}
        </div>
        <p style={{ color: '#d4af37', fontSize: 12, margin: '12px 0 8px' }}>أيقونات مخصصة لكل قناة (اختياري — إن لم ترفعها سيظهر أيقونة جاهزة):</p>
        <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit,minmax(180px,1fr))', gap: 10 }}>
          {[
            ['iconWhatsapp','واتساب'],['iconFacebook','فيسبوك'],['iconInstagram','إنستغرام'],['iconTiktok','تيك توك'],
            ['iconX','إكس'],['iconYoutube','يوتيوب'],['iconTelegram','تليجرام'],['iconSnapchat','سناب شات'],
          ].map(([key,label]) => <div key={key} style={{ border: '1px solid #65502f', borderRadius: 10, padding: 10 }}>
            <b style={{ fontSize: 12 }}>{label}</b>
            <ImageUploader label={`رفع أيقونة ${label}`} onUploaded={(url) => set(key, url)} />
            {String(draft[key] ?? '') ? <img src={String(draft[key])} alt={label} style={{ width: 36, height: 36, objectFit: 'contain', marginTop: 6, borderRadius: 8 }} /> : null}
          </div>)}
        </div>
        <h2 style={{ color: '#d4af37', margin: '14px 0 8px', fontSize: 15 }}>رسوم التوصيل</h2>
        {input('deliveryFeeLyd', 'رسوم التوصيل الافتراضية (د.ل)')}
        <p style={{ color: '#d4af37', fontSize: 12, margin: '10px 0' }}>تسعير حسب المنطقة — يُطابق عنوان العميل ويُحسب تلقائياً في السلة والطلب:</p>
        {input('zone1Name', 'اسم المنطقة 1 (مثال: طرابلس)')}{input('zone1Fee', 'سعر المنطقة 1 (د.ل)', 'number')}{input('zone1Keywords', 'كلمات مطابقة المنطقة 1 (طرابلس, tripoli)')}
        {input('zone2Name', 'اسم المنطقة 2 (مثال: خارج طرابلس)')}{input('zone2Fee', 'سعر المنطقة 2 (د.ل)', 'number')}{input('zone2Keywords', 'كلمات مطابقة المنطقة 2 (مصراتة, بنغازي)')}
        {toggle('deliveryGeoEnabled', 'حساب سعر التوصيل من الموقع الجغرافي (GPS)')}
        {toggle('showDeliveryPriceInCart', 'إظهار أسعار التوصيل في سلة العميل')}
        <p style={{ color: '#9e8e70', fontSize: 12 }}>أدخل إحداثيات مركز المنطقة ونصف قطرها بالكيلومتر ليُطابق العنوان تلقائياً عبر GPS.</p>
        {input('zone1Lat', 'خط عرض المنطقة 1', 'number')}{input('zone1Lng', 'خط طول المنطقة 1', 'number')}{input('zone1Radius', 'نصف قطر المنطقة 1 (كم)', 'number')}
        {input('zone2Lat', 'خط عرض المنطقة 2', 'number')}{input('zone2Lng', 'خط طول المنطقة 2', 'number')}{input('zone2Radius', 'نصف قطر المنطقة 2 (كم)', 'number')}
        {input('zone3Lat', 'خط عرض المنطقة 3', 'number')}{input('zone3Lng', 'خط طول المنطقة 3', 'number')}{input('zone3Radius', 'نصف قطر المنطقة 3 (كم)', 'number')}
        <p style={{ color: '#9e8e70', fontSize: 12, marginBottom: 12 }}>تُضاف رسوم التوصيل تلقائياً إلى سلة العميل وإجمالي الطلب، ويحصل المندوب على مبلغ التوصيل كاملاً.</p>
        <div style={{ marginTop: 10 }}><b>لوجو المتجر</b><ImageUploader label="رفع لوجو المتجر" onUploaded={(url)=>set('logoUrl',url)} />{String(draft.logoUrl ?? '') ? <div style={{marginTop:8}}><img src={String(draft.logoUrl)} alt="اللوجو" style={{width:90,height:60,objectFit:'contain',borderRadius:8,background:'#fff'}}/><button onClick={()=>set('logoUrl','')} style={{marginInlineStart:8,background:'none',border:0,color:'#ff8b8b',cursor:'pointer'}}>إزالة</button></div> : null}<div style={{marginTop:8,fontSize:12,color:'#b9aa91'}}>أو الصق رابطاً: {input('logoUrl', 'رابط اللوجو (/api/media/... أو https)')}</div></div>
        <div style={{ marginTop: 12 }}><b>لوجو تطبيق العملاء (داخل التطبيق)</b><ImageUploader label="رفع لوجو تطبيق العملاء" onUploaded={(url)=>set('shopAppLogoUrl',url)} />{String(draft.shopAppLogoUrl ?? '') ? <img src={String(draft.shopAppLogoUrl)} alt="لوجو العملاء" style={{width:64,height:64,objectFit:'contain',borderRadius:12,background:'#fff',marginTop:8}}/> : null}{input('shopAppLogoUrl', 'أو رابط لوجو تطبيق العملاء')}</div>
        <div style={{ marginTop: 10 }}><b>لوجو تطبيق الإدارة (داخل التطبيق)</b><ImageUploader label="رفع لوجو تطبيق الإدارة" onUploaded={(url)=>set('adminAppLogoUrl',url)} />{String(draft.adminAppLogoUrl ?? '') ? <img src={String(draft.adminAppLogoUrl)} alt="لوجو الإدارة" style={{width:64,height:64,objectFit:'contain',borderRadius:12,background:'#fff',marginTop:8}}/> : null}{input('adminAppLogoUrl', 'أو رابط لوجو تطبيق الإدارة')}</div>
        <div style={{ marginTop: 10 }}><b>لوجو تطبيق المندوب (داخل التطبيق)</b><ImageUploader label="رفع لوجو تطبيق المندوب" onUploaded={(url)=>set('courierAppLogoUrl',url)} />{String(draft.courierAppLogoUrl ?? '') ? <img src={String(draft.courierAppLogoUrl)} alt="لوجو المندوب" style={{width:64,height:64,objectFit:'contain',borderRadius:12,background:'#fff',marginTop:8}}/> : null}{input('courierAppLogoUrl', 'أو رابط لوجو تطبيق المندوب')}</div>
        </>}
      {tab === 'social' && <>
        <h2 style={{ color: '#d4af37' }}>Messenger / Facebook</h2>
        {input('metaPageId', 'معرّف الصفحة (Page ID)')}{input('metaAccessToken', 'Page Access Token', 'password')}{input('metaAppSecret', 'Meta App Secret', 'password')}{input('metaVerifyToken', 'Verify Token')}
        <h2 style={{ color: '#d4af37', marginTop: 18 }}>WhatsApp Cloud</h2>
        {input('whatsappPhoneNumberId', 'Phone Number ID')}{input('whatsappAccessToken', 'Access Token', 'password')}{input('whatsappVerifyToken', 'Verify Token')}
        <h2 style={{ color: '#d4af37', marginTop: 18 }}>Instagram</h2>
        {input('instagramAccountId', 'Account ID')}{input('instagramAccessToken', 'Access Token', 'password')}
      </>}
      {tab === 'auto_reply' && <>
        {toggle('enabled', 'تفعيل الرد التلقائي')}
        <label style={{ display: 'grid', gap: 6 }}><span>نمط الرد</span><select value={String(draft.mode ?? 'canned')} onChange={(e) => set('mode', e.target.value)} style={{ padding: 12, borderRadius: 10, border: '1px solid #65502f', background: '#111', color: '#fff' }}><option value="canned">رد جاهز احترافي (ثابت)</option><option value="ai">ذكاء اصطناعي (مع رد احترافي احتياطي)</option></select></label>
        <label style={{ display: 'grid', gap: 6 }}><span>نص الرد التلقائي</span><textarea rows={4} value={String(draft.message ?? '')} onChange={(e) => set('message', e.target.value)} placeholder="أهلاً بك في LUNZERA..." style={{ padding: 12, borderRadius: 10, border: '1px solid #65502f', background: '#111', color: '#fff' }} /></label>
        <p style={{ color: '#b9aa91' }}>يُرسل الرد تلقائياً على رسائل Messenger وواتساب وإنستغرام عند تفعيله وضبط بيانات الربط أعلاه.</p>
      </>}
      {tab === 'notifications' && <>{toggle('newOrder', 'تنبيه عند طلب جديد')}{toggle('offers', 'تنبيه بالعروض')}{toggle('deliveryUpdates', 'تحديثات التوصيل')}
        <div style={{ display: 'flex', gap: 10, flexWrap: 'wrap', marginTop: 12 }}>
          <label>ساعات هادئة من<input type="time" value={String(draft.quietFrom ?? '')} onChange={(e) => set('quietFrom', e.target.value)} style={{ padding: 10, borderRadius: 10, background: '#111', color: '#fff' }} /></label>
          <label>إلى<input type="time" value={String(draft.quietTo ?? '')} onChange={(e) => set('quietTo', e.target.value)} style={{ padding: 10, borderRadius: 10, background: '#111', color: '#fff' }} /></label>
        </div>
      </>}
      {tab === 'loyalty' && <>
        {toggle('enabled', 'تفعيل برنامج نقاط الولاء')}
        {input('pointsPer100Lyd', 'نقاط لكل 100 د.ل')}
        {input('redeemPoints', 'النقاط المطلوبة للاستبدال')}
        {input('redeemValueLyd', 'قيمة القسيمة بالدينار')}
        {input('lowStockThreshold', 'حد تنبيه المخزون المنخفض')}
        <p style={{ color: '#b9aa91' }}>تُضاف النقاط تلقائياً عند تسليم الطلب، ويستطيع العميل تحويلها إلى قسيمة من التطبيق. فحص المخزون المنخفض من صفحة «الإرجاعات والمخزون».</p>
      </>}
      <div style={{ display: 'flex', gap: 10, flexWrap: 'wrap', marginTop: 18 }}>
        <button onClick={async () => { const d = await call('/admin/settings/export'); const blob = new Blob([JSON.stringify(d, null, 2)], { type: 'application/json' }); const a = document.createElement('a'); a.href = URL.createObjectURL(blob); a.download = 'lunzera-settings.json'; a.click(); }} style={{ padding: '8px 14px', borderRadius: 9, border: '1px solid #65502f', background: '#111', color: '#fff' }}>تصدير الإعدادات</button>
        <label style={{ padding: '8px 14px', borderRadius: 9, border: '1px solid #65502f', background: '#111', color: '#fff', cursor: 'pointer' }}>استيراد الإعدادات<input type="file" accept="application/json" hidden onChange={async (e) => { const f = e.target.files?.[0]; if (!f) return; const obj = JSON.parse(await f.text()); await call('/admin/settings/import', { method: 'PUT', body: JSON.stringify(obj) }); setMessage('تم استيراد الإعدادات.'); const d = await call('/admin/settings'); setSettings(d.settings || {}); }} /></label>
      </div>
      <button onClick={() => void save()} disabled={!token || busy} style={{ marginTop: 18, padding: '12px 22px', border: 0, borderRadius: 10, background: '#d4af37', color: '#111', fontWeight: 800, cursor: 'pointer' }}>{busy ? 'جارٍ الحفظ...' : 'حفظ الإعدادات'}</button>
      {message && <p style={{ color: '#8fe0a0' }}>{message}</p>}{error && <p style={{ color: '#ff8b8b' }}>{error}</p>}
    </section>
    <p style={{ marginTop: 20 }}><a href="/change-password/" style={{ color: '#d4af37' }}>تغيير كلمة المرور</a></p>
  </main>;
}
