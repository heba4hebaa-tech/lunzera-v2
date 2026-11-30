'use client';
import { lnmConfirm } from '../../components/dialogs';
import { useAdminToken } from "../admin-token";
import { useCallback, useEffect, useState } from "react";

const API = process.env.NEXT_PUBLIC_LUNZERA_API_URL || (process.env.NODE_ENV === "production" ? "https://lunzera-api-v2.onrender.com/api" : "http://localhost:4000/api");
type MediaItem = { key: string; sizeBytes: number; lastModified: string | null; publicUrl: string };
type UploadResult = { publicUrl: string; key: string };

export default function MediaLibraryPage() {
  const [token,setToken]=useAdminToken();
  const [file, setFile] = useState<File | null>(null);
  const [busy, setBusy] = useState(false);
  const [notice, setNotice] = useState("أدخل رمز الإدارة لعرض المكتبة وإدارة الصور.");
  const [uploaded, setUploaded] = useState<UploadResult | null>(null);
  const [items, setItems] = useState<MediaItem[]>([]);
  const [loading, setLoading] = useState(false);

  const loadMedia = useCallback(async () => {
    if (!token) return;
    setLoading(true);
    try {
      const response = await fetch(`${API}/admin/media?limit=100`, { headers: { Authorization: `Bearer ${token}` } });
      const data = await response.json();
      if (!response.ok) throw new Error(data.message || "تعذر تحميل مكتبة الوسائط.");
      setItems(data.items || []);
      setNotice(`تم تحميل ${data.items?.length || 0} صورة من التخزين السحابي.`);
    } catch (error) {
      setNotice(error instanceof Error ? error.message : "حدث خطأ أثناء تحميل المكتبة.");
    } finally { setLoading(false); }
  }, [token]);

  useEffect(() => { if (token) void loadMedia(); }, [token, loadMedia]);

  async function upload() {
    if (!file || !token) { setNotice("أدخل رمز الإدارة واختر صورة أولاً."); return; }
    setBusy(true); setNotice("جارٍ تجهيز رابط رفع آمن..."); setUploaded(null);
    try {
      const signed = await fetch(`${API}/admin/media/presign`, {
        method: "POST", headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
        body: JSON.stringify({ fileName: file.name, contentType: file.type, size: file.size })
      });
      const signedData = await signed.json();
      if (!signed.ok) throw new Error(signedData.message || "تعذر تجهيز الرفع.");
      const put = await fetch(signedData.uploadUrl, { method: "PUT", headers: signedData.requiredHeaders, body: file });
      if (!put.ok) throw new Error("فشل رفع الصورة إلى التخزين. تحقق من إعداد CORS في التخزين السحابي.");
      setUploaded({ publicUrl: signedData.publicUrl, key: signedData.key });
      setNotice("تم رفع الصورة بنجاح."); setFile(null);
      await loadMedia();
    } catch (error) { setNotice(error instanceof Error ? error.message : "حدث خطأ أثناء رفع الصورة."); }
    finally { setBusy(false); }
  }

  async function deleteMedia(item: MediaItem) {
    if (!await lnmConfirm("هل تريد حذف هذه الصورة نهائياً من التخزين؟ سيتم رفض الحذف إذا كانت مرتبطة بمنتج.")) return;
    try {
      const response = await fetch(`${API}/admin/media`, {
        method: "DELETE", headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
        body: JSON.stringify({ key: item.key })
      });
      const data = await response.json();
      if (!response.ok) throw new Error(data.message || "تعذر حذف الصورة.");
      setNotice(data.message || "تم الحذف.");
      setItems(current => current.filter(entry => entry.key !== item.key));
    } catch (error) { setNotice(error instanceof Error ? error.message : "حدث خطأ أثناء الحذف."); }
  }

  return <main dir="rtl" style={{ minHeight: "100vh", background: "#fff7fb", padding: 24, color: "#351329" }}>
    <header style={{ marginBottom: 22 }}>
      <a href="/" style={{ color: "#bd1767", fontWeight: 800, textDecoration: "none", fontSize: 27 }}>LUNZERA</a>
      <div style={{ color: "#8e7182" }}>مكتبة الوسائط · إدارة صور المنتجات</div>
    </header>
    <section style={{ maxWidth: 1100, margin: "0 auto", background: "white", border: "1px solid #f3d7e4", borderRadius: 20, padding: 22 }}>
      <h1 style={{ marginTop: 0 }}>مكتبة الصور السحابية</h1>
      <p style={{ color: "#806b79" }}>إدارة صور المنتجات المخزنة في S3 أو Cloudflare R2. الصيغ المدعومة JPEG وPNG وWebP وAVIF، والحد الأقصى المعلن 8 ميغابايت.</p>
      <label style={{ display: "block", fontWeight: 700, margin: "18px 0 8px" }}>رمز الدخول</label>
      <input type="password" value={token} onChange={e => setToken(e.target.value)} placeholder="محفوظ تلقائياً" style={{ width: "100%", boxSizing: "border-box", padding: 13, border: "1px solid #e9c7d8", borderRadius: 11 }} />
      <label style={{ display: "block", fontWeight: 700, margin: "18px 0 8px" }}>اختر صورة جديدة</label>
      <input type="file" accept="image/jpeg,image/png,image/webp,image/avif" onChange={e => setFile(e.target.files?.[0] || null)} />
      {file && <p style={{ color: "#806b79" }}>{file.name} · {(file.size / 1024 / 1024).toFixed(2)} MB</p>}
      <div style={{ display: "flex", gap: 10, flexWrap: "wrap", marginTop: 16 }}>
        <button onClick={upload} disabled={busy || !file || !token} style={{ background: "#c21868", color: "white", border: 0, borderRadius: 12, padding: "12px 20px", fontWeight: 700, cursor: "pointer" }}>{busy ? "جارٍ الرفع..." : "رفع الصورة"}</button>
        <button onClick={() => void loadMedia()} disabled={loading || !token} style={{ background: "#fce7f3", color: "#9d174d", border: 0, borderRadius: 12, padding: "12px 20px", fontWeight: 700, cursor: "pointer" }}>{loading ? "جارٍ التحديث..." : "تحديث المكتبة"}</button>
      </div>
      <p role="status" style={{ background: "#fff0f7", borderRadius: 10, padding: 12, color: "#8e2457" }}>{notice}</p>
      {uploaded && <div style={{ margin: "18px 0", padding: 14, border: "1px solid #f3d7e4", borderRadius: 14 }}>
        <strong>آخر صورة مرفوعة</strong><div style={{ display: "flex", gap: 14, alignItems: "center", flexWrap: "wrap", marginTop: 10 }}>
          <img src={uploaded.publicUrl} alt="الصورة المرفوعة" style={{ width: 120, height: 100, objectFit: "contain", borderRadius: 10 }} />
          <input readOnly value={uploaded.publicUrl} style={{ flex: 1, minWidth: 220, padding: 11, border: "1px solid #e9c7d8", borderRadius: 10 }} />
          <button onClick={() => navigator.clipboard.writeText(uploaded.publicUrl)} style={{ background: "#fce7f3", color: "#9d174d", border: 0, padding: 10, borderRadius: 10, cursor: "pointer" }}>نسخ الرابط</button>
        </div>
      </div>}
      <h2 style={{ marginTop: 28 }}>الصور المخزنة ({items.length})</h2>
      {!items.length && <p style={{ color: "#806b79" }}>لا توجد صور معروضة. أدخل رمز الإدارة وتأكد من إعداد التخزين.</p>}
      <div style={{ display: "grid", gridTemplateColumns: "repeat(auto-fill,minmax(190px,1fr))", gap: 14 }}>
        {items.map(item => <article key={item.key} style={{ border: "1px solid #f3d7e4", borderRadius: 14, padding: 10, minWidth: 0 }}>
          <img src={item.publicUrl} alt="وسيط LUNZERA" loading="lazy" style={{ width: "100%", height: 145, objectFit: "contain", background: "#fff7fb", borderRadius: 9 }} />
          <div style={{ fontSize: 12, color: "#806b79", overflowWrap: "anywhere", margin: "8px 0" }}>{item.key.split("/").slice(-1)[0]}</div>
          <div style={{ fontSize: 12, color: "#806b79" }}>{(item.sizeBytes / 1024).toFixed(1)} KB</div>
          <div style={{ display: "flex", gap: 8, marginTop: 10 }}>
            <button onClick={() => navigator.clipboard.writeText(item.publicUrl)} style={{ flex: 1, background: "#fce7f3", color: "#9d174d", border: 0, padding: 8, borderRadius: 8, cursor: "pointer" }}>نسخ الرابط</button>
            <button onClick={() => void deleteMedia(item)} style={{ background: "#fff1f2", color: "#be123c", border: 0, padding: 8, borderRadius: 8, cursor: "pointer" }}>حذف</button>
          </div>
        </article>)}
      </div>
    </section>
  </main>;
}
