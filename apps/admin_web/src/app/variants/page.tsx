'use client';
import { lnmConfirm, lnmPrompt } from '../../components/dialogs';
import { useAdminToken } from "../admin-token";
import { useCallback, useEffect, useState } from "react";
import type { CSSProperties, ReactNode } from "react";

const API=process.env.NEXT_PUBLIC_LUNZERA_API_URL||"http://localhost:4000/api";
type Variant={id:string;sku?:string|null;colorName?:string|null;sizeName?:string|null;priceLyd?:number|null;attributes:Record<string,unknown>;stockQuantity:number;imageUrl?:string|null;isActive:boolean};
type Draft={sku:string;colorName:string;sizeName:string;priceLyd:string;stockQuantity:string;imageUrl:string;attributesText:string;isActive:boolean};
const empty:Draft={sku:"",colorName:"",sizeName:"",priceLyd:"",stockQuantity:"0",imageUrl:"",attributesText:"{}",isActive:true};
const input:CSSProperties={width:"100%",padding:11,border:"1px solid #ead2df",borderRadius:10,background:"#fff",color:"#382333",boxSizing:"border-box"};
export default function VariantsPage(){
 const [productId,setProductId]=useState("");
 useEffect(()=>{setProductId(new URLSearchParams(window.location.search).get("product")||"");},[]);
 const [token,setToken]=useAdminToken(); const [variants,setVariants]=useState<Variant[]>([]); const [product,setProduct]=useState<{name_ar:string}|null>(null);
 const [draft,setDraft]=useState<Draft>(empty); const [editing,setEditing]=useState<string|null>(null); const [form,setForm]=useState(false);
 const [busy,setBusy]=useState(false); const [notice,setNotice]=useState("أدخل رمز الإدارة لتحميل المتغيرات.");
 const request=useCallback(async(path:string,init:RequestInit={})=>{const r=await fetch(`${API}${path}`,{...init,headers:{"Content-Type":"application/json",Authorization:`Bearer ${token}`,...(init.headers||{})}});const d=await r.json();if(!r.ok)throw new Error(d.message||"تعذر تنفيذ العملية");return d;},[token]);
 const load=useCallback(async()=>{if(!token.trim())return;setBusy(true);try{const d=await request(`/products/${productId}/variants`);setVariants(d.variants||[]);setProduct(d.product);setNotice(`تم تحميل ${d.variants?.length||0} متغير.`);}catch(e){setNotice(e instanceof Error?e.message:"تعذر تحميل المتغيرات.");}finally{setBusy(false);}},[token,request,productId]);
 useEffect(()=>{if(token.trim()&&productId)void load();},[token,load,productId]);
 function edit(v:Variant){setEditing(v.id);setDraft({sku:v.sku||"",colorName:v.colorName||"",sizeName:v.sizeName||"",priceLyd:v.priceLyd==null?"":String(v.priceLyd),stockQuantity:String(v.stockQuantity),imageUrl:v.imageUrl||"",attributesText:JSON.stringify(v.attributes||{},null,2),isActive:v.isActive});setForm(true);}
 async function save(){let attributes:Record<string,unknown>;try{attributes=JSON.parse(draft.attributesText||"{}");if(!attributes||Array.isArray(attributes)||typeof attributes!=="object")throw new Error();}catch{setNotice("الخصائص الإضافية يجب أن تكون JSON صالحاً (كائن).");return;}
 const stock=Number(draft.stockQuantity),price=draft.priceLyd.trim()?Number(draft.priceLyd):null;
 if(!Number.isFinite(stock)||stock<0||!Number.isFinite(price===null?0:price)|| (price!==null&&price<0)){setNotice("تحقق من السعر والكمية.");return;}
 if(draft.imageUrl.trim()){try{if(!["http:","https:"].includes(new URL(draft.imageUrl).protocol))throw new Error();}catch{setNotice("رابط الصورة غير صحيح.");return;}}
 const payload={sku:draft.sku.trim()||null,colorName:draft.colorName.trim()||null,sizeName:draft.sizeName.trim()||null,priceLyd:price,attributes,stockQuantity:stock,imageUrl:draft.imageUrl.trim()||null,isActive:draft.isActive};
 setBusy(true);try{if(editing){const old=variants.find(v=>v.id===editing);await request(`/products/${productId}/variants/${editing}`,{method:"PUT",body:JSON.stringify({...payload,stockQuantity:old?.stockQuantity??stock})});if(old&&old.stockQuantity!==stock)await request(`/products/${productId}/variants/${editing}/stock`,{method:"POST",body:JSON.stringify({quantity:stock,reason:"تعديل المخزون من نموذج المتغير"})});}
 else await request(`/products/${productId}/variants`,{method:"POST",body:JSON.stringify(payload)});
 setNotice(editing?"تم تحديث المتغير.":"تم إنشاء المتغير.");setForm(false);setEditing(null);setDraft(empty);await load();
 }catch(e){setNotice(e instanceof Error?e.message:"تعذر الحفظ.");}finally{setBusy(false);}}
 async function adjust(v:Variant){const raw=await lnmPrompt("الكمية الجديدة:",String(v.stockQuantity));if(raw===null)return;const qty=Number(raw);if(!Number.isFinite(qty)||qty<0){setNotice("أدخل كمية صحيحة غير سالبة.");return;}const reason=await lnmPrompt("سبب التعديل:","تعديل يدوي");if(!reason||reason.trim().length<2)return;setBusy(true);try{const d=await request(`/products/${productId}/variants/${v.id}/stock`,{method:"POST",body:JSON.stringify({quantity:qty,reason})});setNotice(`تم تحديث المخزون: ${d.beforeQuantity} ← ${d.afterQuantity}`);await load();}catch(e){setNotice(e instanceof Error?e.message:"تعذر تعديل المخزون.");}finally{setBusy(false);}}
 async function deactivate(v:Variant){if(!await lnmConfirm(`تعطيل المتغير ${v.colorName||""} ${v.sizeName||""}؟`))return;try{await request(`/products/${productId}/variants/${v.id}`,{method:"DELETE"});setNotice("تم تعطيل المتغير.");await load();}catch(e){setNotice(e instanceof Error?e.message:"تعذر تعطيل المتغير.");}}
 return <main dir="rtl" style={{minHeight:"100vh",background:"#fff8fc",padding:24,color:"#382333",fontFamily:"Arial,sans-serif"}}><div style={{maxWidth:1150,margin:"auto"}}>
 <header style={{display:"flex",justifyContent:"space-between",alignItems:"center",gap:12,flexWrap:"wrap",marginBottom:20}}><div><a href="/" style={{color:"#b51d61",fontWeight:800,fontSize:26,textDecoration:"none"}}>LUNZERA</a><p style={{margin:"5px 0",color:"#977e8e"}}>إدارة متغيرات المنتج</p></div><a href="/products" style={{color:"#a51d5c"}}>← المنتجات</a></header>
 <section style={card}><h1 style={{marginTop:0}}>الألوان والمقاسات والمخزون</h1><p style={{color:"#987e8e"}}>{product?.name_ar||`المنتج ${productId}`} · SKU · السعر الاختياري · صور اللون · خصائص إضافية</p><label style={{display:"block",fontWeight:700}}></label><input style={input} type="password" value={token} onChange={e=>setToken(e.target.value)} placeholder="محفوظ تلقائياً"/><div style={{display:"flex",gap:10,marginTop:14,flexWrap:"wrap"}}><button style={primary} disabled={!token||busy} onClick={()=>void load()}>{busy?"جارٍ...":"تحديث"}</button><button style={secondary} onClick={()=>{setEditing(null);setDraft(empty);setForm(v=>!v);}}>{form?"إغلاق":"＋ إضافة متغير"}</button></div><p role="status" style={{background:"#fff0f6",color:"#8e2457",padding:12,borderRadius:9}}>{notice}</p></section>
 {form&&<section style={card}><h2>{editing?"تعديل المتغير":"متغير جديد"}</h2><div style={grid}>
 <Field label="SKU الخاص بالمتغير"><input style={input} value={draft.sku} onChange={e=>setDraft({...draft,sku:e.target.value})}/></Field>
 <Field label="اللون"><input style={input} placeholder="مثلاً: وردي" value={draft.colorName} onChange={e=>setDraft({...draft,colorName:e.target.value})}/></Field>
 <Field label="المقاس"><input style={input} placeholder="XS / S / M / L / XL" value={draft.sizeName} onChange={e=>setDraft({...draft,sizeName:e.target.value})}/></Field>
 <Field label="سعر المتغير (اختياري)"><input type="number" min="0" step="0.001" style={input} value={draft.priceLyd} onChange={e=>setDraft({...draft,priceLyd:e.target.value})}/></Field>
 {!editing&&<Field label="المخزون الافتتاحي"><input type="number" min="0" step="1" style={input} value={draft.stockQuantity} onChange={e=>setDraft({...draft,stockQuantity:e.target.value})}/></Field>}
 <Field label="رابط صورة اللون"><input style={{...input,direction:"ltr"}} value={draft.imageUrl} onChange={e=>setDraft({...draft,imageUrl:e.target.value})}/></Field>
 <Field label="خصائص أخرى JSON" wide><textarea rows={5} style={{...input,direction:"ltr",fontFamily:"monospace"}} value={draft.attributesText} onChange={e=>setDraft({...draft,attributesText:e.target.value})} placeholder='{"fabric":"cotton"}'/></Field>
 <label style={{display:"flex",alignItems:"center",gap:8}}><input type="checkbox" checked={draft.isActive} onChange={e=>setDraft({...draft,isActive:e.target.checked})}/> متغير نشط</label></div>
 <div style={{display:"flex",gap:10,marginTop:16}}><button style={primary} disabled={busy} onClick={()=>void save()}>{busy?"جارٍ الحفظ...":"حفظ المتغير"}</button><button style={secondary} onClick={()=>{setForm(false);setEditing(null);setDraft(empty)}}>إلغاء</button></div></section>}
 <section style={card}><h2>المتغيرات ({variants.length})</h2><div style={{overflowX:"auto"}}><table style={{width:"100%",borderCollapse:"collapse",whiteSpace:"nowrap"}}><thead><tr>{["صورة","SKU","اللون","المقاس","السعر","المخزون","الحالة","الإجراء"].map(t=><th key={t} style={th}>{t}</th>)}</tr></thead><tbody>{variants.map(v=><tr key={v.id}><td style={td}>{v.imageUrl?<img src={v.imageUrl} alt={v.colorName||"صورة المتغير"} style={{width:50,height:50,objectFit:"contain",borderRadius:8}}/>:"—"}</td><td style={td}>{v.sku||"—"}</td><td style={td}>{v.colorName||"—"}</td><td style={td}>{v.sizeName||"—"}</td><td style={td}>{v.priceLyd==null?"سعر المنتج":`${Number(v.priceLyd).toFixed(3)} د.ل`}</td><td style={{...td,fontWeight:700,color:v.stockQuantity<=5?"#c13a45":"#3a775d"}}>{v.stockQuantity}</td><td style={td}>{v.isActive?"نشط":"معطل"}</td><td style={td}><button style={mini} onClick={()=>edit(v)}>تعديل</button><button style={mini} onClick={()=>void adjust(v)}>المخزون</button>{v.isActive&&<button style={{...mini,color:"#b4233b"}} onClick={()=>void deactivate(v)}>تعطيل</button>}</td></tr>)}</tbody></table>{!variants.length&&<p style={{padding:24,color:"#987e8e",textAlign:"center"}}>لا توجد متغيرات بعد.</p>}</div></section>
 <footer style={{textAlign:"center",padding:20,color:"#b09aa7",fontSize:12}}>LUNZERA · Product variants · LYD</footer></div></main>;
}
function Field({label,children,wide}:{label:string;children:ReactNode;wide?:boolean}){return <label style={{display:"grid",gap:7,gridColumn:wide?"1 / -1":undefined,fontWeight:700,fontSize:13}}>{label}{children}</label>}
const grid:CSSProperties={display:"grid",gridTemplateColumns:"repeat(auto-fit,minmax(230px,1fr))",gap:15};
const card:CSSProperties={background:"white",border:"1px solid #f1dce7",borderRadius:18,padding:20,marginBottom:18};
const primary:CSSProperties={background:"#b51d61",color:"white",border:0,borderRadius:10,padding:"11px 18px",fontWeight:700,cursor:"pointer"};
const secondary:CSSProperties={background:"#fce8f1",color:"#9d174d",border:0,borderRadius:10,padding:"11px 18px",fontWeight:700,cursor:"pointer"};
const mini:CSSProperties={border:"1px solid #f0d3e1",background:"white",color:"#a51d5c",padding:"6px 9px",borderRadius:8,cursor:"pointer",marginLeft:6};
const th:CSSProperties={textAlign:"right",padding:12,background:"#fff7fa",color:"#977a8b",fontSize:12};
const td:CSSProperties={padding:11,borderBottom:"1px solid #f5eaf0",fontSize:13};
