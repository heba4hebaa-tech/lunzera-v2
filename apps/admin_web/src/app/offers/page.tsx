'use client';
import { useAdminToken } from "../admin-token";
import { useCallback, useEffect, useState } from 'react';
import ImageUploader from '../../components/image-uploader';

const API = process.env.NEXT_PUBLIC_API_BASE_URL || (process.env.NODE_ENV==='production'?'https://lunzera-api-v2.onrender.com/api':'http://localhost:4000/api');
export default function OffersAdminPage(){
  const [token,setToken]=useAdminToken();
  const [products,setProducts]=useState<any[]>([]);
  const [offers,setOffers]=useState<any[]>([]);
  const [productId,setProductId]=useState('');
  const [titleAr,setTitleAr]=useState('عرض خاص');
  const [discountType,setDiscountType]=useState<'percent'|'fixed'>('percent');
  const [discountValue,setDiscountValue]=useState('10');
  const [startsAt,setStartsAt]=useState('');
  const [endsAt,setEndsAt]=useState('');
  const [imageUrl,setImageUrl]=useState('');
  const [notice,setNotice]=useState('');
  const auth={headers:{Authorization:`Bearer ${token}`,'Content-Type':'application/json'}};
  const load=useCallback(async()=>{if(!token)return;try{const [p,o]=await Promise.all([fetch(`${API}/products?limit=60`,auth),fetch(`${API}/admin/offers`,auth)]);const pd=await p.json(),od=await o.json();if(pd.success)setProducts(pd.products||[]);if(od.success)setOffers(od.offers||[]);}catch{setNotice('تعذر تحميل البيانات. تحقق من اتصال API وصلاحية المدير.');}},[token]);
  useEffect(()=>{load();},[load]);
  async function createOffer(e:any){e.preventDefault();if(!productId)return setNotice('اختر المنتج أولاً.');try{const r=await fetch(`${API}/admin/offers`,{method:'POST',...auth,body:JSON.stringify({productId,titleAr,discountType,discountValue:Number(discountValue),startsAt:startsAt?new Date(startsAt).toISOString():null,endsAt:endsAt?new Date(endsAt).toISOString():null,imageUrl:imageUrl||null,isActive:true})});const d=await r.json();if(!r.ok)throw new Error(d.message||'تعذر إنشاء العرض');setNotice('تم إنشاء العرض بنجاح.');setImageUrl('');load();}catch(err:any){setNotice(err.message||'حدث خطأ.');}}
  async function toggle(o:any){try{const r=await fetch(`${API}/admin/offers/${o.id}`,{method:'PATCH',...auth,body:JSON.stringify({isActive:!o.is_active})});if(!r.ok)throw new Error();load();}catch{setNotice('تعذر تغيير حالة العرض.');}}
  return <main style={{maxWidth:960,margin:'30px auto',padding:20,fontFamily:'Arial',direction:'rtl'}}><h1 style={{color:'#c21868'}}>إدارة العروض · LUNZERA</h1><p>إنشاء عروض محددة المدة أو تعطيلها.</p>
  
  <form onSubmit={createOffer} style={{border:'1px solid #f1c4d9',borderRadius:14,padding:18,display:'grid',gap:12}}><h2>إنشاء عرض</h2><select value={productId} onChange={e=>setProductId(e.target.value)} required style={{padding:10}}><option value="">اختر المنتج</option>{products.map(p=><option key={p.id} value={p.id}>{p.nameAr} · {p.priceLyd} د.ل</option>)}</select><input value={titleAr} onChange={e=>setTitleAr(e.target.value)} placeholder="اسم العرض" required style={{padding:10}}/><div style={{display:'flex',gap:10}}><select value={discountType} onChange={e=>setDiscountType(e.target.value as any)} style={{padding:10}}><option value="percent">نسبة %</option><option value="fixed">مبلغ د.ل</option></select><input type="number" min="0.001" max={discountType==='percent'?100:undefined} step="0.001" value={discountValue} onChange={e=>setDiscountValue(e.target.value)} required style={{padding:10,flex:1}}/></div><div style={{border:'1px dashed #d99bbc',borderRadius:10,padding:10}}><b>صورة العرض (اختياري — تظهر كبانر صورة فقط)</b><ImageUploader label="رفع صورة العرض" onUploaded={setImageUrl} />{imageUrl?<img src={imageUrl} alt="صورة العرض" style={{width:120,height:70,objectFit:'cover',borderRadius:8,marginTop:8}}/>:null}</div><label>بداية العرض (اختياري)<input type="datetime-local" value={startsAt} onChange={e=>setStartsAt(e.target.value)} style={{display:'block',padding:10,width:'100%'}}/></label><label>نهاية العرض (اختياري)<input type="datetime-local" value={endsAt} onChange={e=>setEndsAt(e.target.value)} style={{display:'block',padding:10,width:'100%'}}/></label><button type="submit" style={{background:'#c21868',color:'white',padding:12,border:0,borderRadius:10}}>إنشاء العرض</button></form>
  {notice&&<p role="status" style={{padding:10,background:'#fff0f6',borderRadius:8}}>{notice}</p>}<h2 style={{marginTop:28}}>العروض الحالية</h2><button onClick={load}>تحديث</button><div style={{display:'grid',gap:10,marginTop:10}}>{offers.map(o=><article key={o.id} style={{border:'1px solid #eee',borderRadius:12,padding:14,display:'flex',justifyContent:'space-between',gap:12,alignItems:'center'}}><div><b>{o.title_ar}</b><div>{o.discount_type==='percent'?`${o.discount_value}%`:`${o.discount_value} د.ل`} · {o.is_active?'فعال':'معطل'}</div><small>{o.ends_at?new Date(o.ends_at).toLocaleString('ar'): 'بدون تاريخ انتهاء'}</small></div><button onClick={()=>toggle(o)}>{o.is_active?'تعطيل':'تفعيل'}</button></article>)}</div></main>;
}
