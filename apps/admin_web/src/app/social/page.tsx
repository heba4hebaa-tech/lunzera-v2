"use client";
import { useAdminToken } from "../admin-token";
import { useCallback, useEffect, useState } from "react";

type Conversation = { id:string; participantId:string; participantName:string; status:string; lastMessage?:string; lastMessageAt?:string; unreadCount:number };
type Message = { id:string; direction:"inbound"|"outbound"; text?:string; status:string; createdAt:string };
const API = process.env.NEXT_PUBLIC_LUNZERA_API_URL || "http://localhost:4000/api";

export default function SocialInboxPage(){
  const [token,setToken]=useAdminToken();
  const [connected,setConnected]=useState<boolean|null>(null);
  const [conversations,setConversations]=useState<Conversation[]>([]);
  const [selected,setSelected]=useState<Conversation|null>(null);
  const [messages,setMessages]=useState<Message[]>([]);
  const [draft,setDraft]=useState("");
  const [search,setSearch]=useState("");
  const [notice,setNotice]=useState("أدخل رمز دخول الإدارة لعرض صندوق Messenger.");
  const [busy,setBusy]=useState(false);

  const headers={Authorization:`Bearer ${token}`};
  const loadConversations=useCallback(async()=>{
    if(!token)return;
    setBusy(true);
    try{
      const [statusRes,listRes]=await Promise.all([
        fetch(`${API}/admin/meta/status`,{headers}),
        fetch(`${API}/admin/meta/conversations?status=all&q=${encodeURIComponent(search)}`,{headers})
      ]);
      if(!statusRes.ok||!listRes.ok)throw new Error("تعذر التحقق من الصلاحيات أو الاتصال بالخادم.");
      const status=await statusRes.json(); const list=await listRes.json();
      setConnected(Boolean(status.pageConnected&&status.webhookConfigured));
      setConversations(list.conversations||[]);
      setNotice(status.configured?"تم إعداد تكامل Meta على الخادم.":"الخادم متصل، لكن بيانات Meta لم تُضبط بعد في ملف البيئة.");
    }catch(e){setNotice(e instanceof Error?e.message:"حدث خطأ غير متوقع.");}
    finally{setBusy(false);}
  },[token,search]);

  const loadMessages=useCallback(async(id:string)=>{
    try{
      const r=await fetch(`${API}/admin/meta/conversations/${id}/messages`,{headers});
      const d=await r.json(); if(!r.ok)throw new Error(d.message||"تعذر تحميل الرسائل");
      setMessages(d.messages||[]);
    }catch(e){setNotice(e instanceof Error?e.message:"تعذر تحميل المحادثة.");}
  },[token]);

  useEffect(()=>{if(token)loadConversations();},[token,loadConversations]);
  useEffect(()=>{if(selected)loadMessages(selected.id);},[selected,loadMessages]);

  async function sendReply(){
    if(!selected||!draft.trim())return;
    setBusy(true);
    try{
      const r=await fetch(`${API}/admin/meta/conversations/${selected.id}/reply`,{
        method:"POST",headers:{...headers,"Content-Type":"application/json"},body:JSON.stringify({text:draft.trim()})
      });
      const d=await r.json();if(!r.ok)throw new Error(d.message||"تعذر إرسال الرسالة.");
      setDraft("");await loadMessages(selected.id);await loadConversations();
    }catch(e){setNotice(e instanceof Error?e.message:"تعذر إرسال الرسالة.");}
    finally{setBusy(false);}
  }

  async function suggestReply(){
    const last=[...messages].reverse().find(m=>m.direction==="inbound");
    if(!last?.text)return;
    setBusy(true);
    try{
      const r=await fetch(`${API}/admin/ai/reply-suggestion`,{method:"POST",headers:{...headers,"Content-Type":"application/json"},body:JSON.stringify({text:last.text})});
      const d=await r.json();if(!r.ok)throw new Error(d.message||"تعذر اقتراح الرد");
      setDraft(d.draft||"");setNotice(d.ai?"تم توليد رد مقترح بالذكاء الاصطناعي — راجعه قبل الإرسال.":"المساعد غير مفعّل (OPENAI_API_KEY أو الرصيد) — استخدم الرد الاحترافي الجاهز.");
    }catch(e){setNotice(e instanceof Error?e.message:"تعذر اقتراح الرد");}
    finally{setBusy(false);}
  }
  async function changeStatus(status:string){
    if(!selected)return;
    const r=await fetch(`${API}/admin/meta/conversations/${selected.id}/status`,{method:"PATCH",headers:{...headers,"Content-Type":"application/json"},body:JSON.stringify({status})});
    if(r.ok){await loadConversations();setSelected({...selected,status});}
  }

  return <main style={{minHeight:"100vh",background:"#fff7fb",padding:24,color:"#351329"}}>
    <header style={{display:"flex",justifyContent:"space-between",alignItems:"center",gap:16,flexWrap:"wrap",marginBottom:20}}>
      <div><a href="/" style={{color:"#bd1767",fontWeight:800,textDecoration:"none",fontSize:26}}>LUNZERA</a><div style={{color:"#8e7182"}}>مركز التواصل · Facebook Messenger</div></div>
      <div style={{display:"flex",alignItems:"center",gap:8,background:"white",border:"1px solid #f2c9dc",borderRadius:14,padding:"10px 14px"}}>
        <span style={{width:9,height:9,borderRadius:20,background:connected?"#16a34a":"#e7a329"}}/>
        {connected?"اتصال Meta جاهز":"بانتظار إعداد Meta"}
      </div>
    </header>
    <section style={{background:"white",padding:16,border:"1px solid #f3d7e4",borderRadius:18,marginBottom:16}}>
      <label style={{display:"block",fontWeight:700,marginBottom:8}}>رمز الدخول</label>
      <div style={{display:"flex",gap:8,flexWrap:"wrap"}}>
        <input value={token} onChange={e=>setToken(e.target.value)} type="password" placeholder="تم تسجيل الدخول تلقائياً" style={{flex:1,minWidth:240,padding:12,border:"1px solid #e9c7d8",borderRadius:10}}/>
        <button onClick={loadConversations} disabled={!token||busy} style={{background:"#c21868",color:"white",border:0,borderRadius:10,padding:"0 20px",fontWeight:700}}>تحديث الصندوق</button>
      </div>
      <p style={{color:"#866d7d",fontSize:13,marginBottom:0}}>{notice}</p>
    </section>
    <section style={{display:"grid",gridTemplateColumns:"minmax(260px,340px) minmax(300px,1fr)",gap:14,minHeight:600}}>
      <aside style={{background:"white",border:"1px solid #f3d7e4",borderRadius:18,padding:14}}>
        <h2 style={{fontSize:18,marginTop:4}}>صندوق الوارد <span style={{color:"#c21868"}}>({conversations.length})</span></h2>
        <input value={search} onChange={e=>setSearch(e.target.value)} placeholder="بحث في المحادثات" style={{width:"100%",padding:11,border:"1px solid #ecd1de",borderRadius:10,boxSizing:"border-box"}}/>
        <div style={{marginTop:12,display:"grid",gap:8}}>
          {conversations.map(c=><button key={c.id} onClick={()=>setSelected(c)} style={{textAlign:"right",padding:12,borderRadius:12,border:selected?.id===c.id?"1px solid #d63384":"1px solid #f2e3eb",background:selected?.id===c.id?"#fff0f7":"white",cursor:"pointer"}}>
            <div style={{display:"flex",justifyContent:"space-between",gap:8,fontWeight:700}}><span>{c.participantName}</span>{c.unreadCount>0&&<span style={{background:"#c21868",color:"white",borderRadius:20,padding:"1px 7px",fontSize:12}}>{c.unreadCount}</span>}</div>
            <div style={{fontSize:13,color:"#806b79",marginTop:6,overflow:"hidden",textOverflow:"ellipsis",whiteSpace:"nowrap"}}>{c.lastMessage||"لا توجد رسالة نصية"}</div>
          </button>)}
          {!conversations.length&&<p style={{color:"#927e8b",fontSize:14}}>لا توجد محادثات. بعد إعداد Webhook ستظهر الرسائل الجديدة هنا.</p>}
        </div>
      </aside>
      <section style={{background:"white",border:"1px solid #f3d7e4",borderRadius:18,padding:16,display:"flex",flexDirection:"column"}}>
        {selected?<>
          <header style={{display:"flex",justifyContent:"space-between",alignItems:"center",gap:12,borderBottom:"1px solid #f4e4ec",paddingBottom:12}}>
            <div><strong>{selected.participantName}</strong><div style={{fontSize:12,color:"#8d7482"}}>معرّف Messenger: {selected.participantId}</div></div>
            <select value={selected.status} onChange={e=>changeStatus(e.target.value)} style={{padding:9,border:"1px solid #edcede",borderRadius:9}}><option value="open">مفتوحة</option><option value="pending">قيد المتابعة</option><option value="closed">مغلقة</option></select>
          </header>
          <div style={{flex:1,minHeight:390,maxHeight:540,overflowY:"auto",padding:"16px 4px",display:"flex",flexDirection:"column",gap:10}}>
            {messages.map(m=><div key={m.id} style={{alignSelf:m.direction==="outbound"?"flex-start":"flex-end",maxWidth:"78%",padding:12,borderRadius:14,background:m.direction==="outbound"?"#fde4f0":"#f4f0f4",whiteSpace:"pre-wrap"}}>{m.text||"مرفق"}<div style={{fontSize:11,color:"#907c89",marginTop:5}}>{new Date(m.createdAt).toLocaleString("ar-LY")}</div></div>)}
            {!messages.length&&<p style={{color:"#9a8792",textAlign:"center"}}>اختر محادثة لعرض الرسائل.</p>}
          </div>
          <div style={{display:"flex",gap:8,borderTop:"1px solid #f4e4ec",paddingTop:12}}>
            <input value={draft} onChange={e=>setDraft(e.target.value)} onKeyDown={e=>{if(e.key==="Enter"&&!e.shiftKey){e.preventDefault();sendReply();}}} placeholder="اكتب ردك هنا..." style={{flex:1,minWidth:0,padding:12,border:"1px solid #e9c7d8",borderRadius:10}}/>
            <button onClick={suggestReply} disabled={busy||!messages.length} style={{background:"#fff",color:"#c21868",border:"1px solid #e9c7d8",borderRadius:10,padding:"0 14px",fontWeight:700,cursor:"pointer"}}>✨ اقتراح رد</button>
            <button onClick={sendReply} disabled={busy||!draft.trim()} style={{background:"#c21868",color:"white",border:0,borderRadius:10,padding:"0 18px",fontWeight:700}}>إرسال</button>
          </div>
        </>:<div style={{margin:"auto",textAlign:"center",color:"#987f8e"}}> <div style={{fontSize:42}}>💬</div><h2>محادثات LUNZERA</h2><p>اختر محادثة من القائمة لبدء الرد.</p></div>}
      </section>
    </section>
    <style jsx>{`@media(max-width:760px){section[style*="grid-template-columns"]{grid-template-columns:1fr!important}}`}</style>
  </main>;
}
