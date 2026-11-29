import { Router, type Request } from 'express';
import { createHmac, timingSafeEqual } from 'node:crypto';
import { z } from 'zod';
import { pool } from './db';
import { requireAuth, requireAdmin } from './auth';
import { maybeAutoReply } from './auto-reply';

const router = Router();
const graphVersion = process.env.META_GRAPH_VERSION || 'v27.0';
type WaConfig = { phoneNumberId: string; accessToken: string; appSecret: string; verifyToken: string };
let waCache: { at: number; cfg: WaConfig } | null = null;
async function waConfig(): Promise<WaConfig> {
  if (waCache && Date.now() - waCache.at < 60000) return waCache.cfg;
  let v: Record<string, unknown> = {};
  try { const r = await pool.query("SELECT value FROM app_settings WHERE key='social'"); if (r.rows[0]?.value && typeof r.rows[0].value === 'object') v = r.rows[0].value; } catch {}
  const str = (x: unknown) => typeof x === 'string' ? x.trim() : '';
  const cfg: WaConfig = {
    phoneNumberId: process.env.WA_PHONE_NUMBER_ID || str(v.whatsappPhoneNumberId),
    accessToken: process.env.WA_ACCESS_TOKEN || str(v.whatsappAccessToken),
    appSecret: process.env.META_APP_SECRET || str(v.metaAppSecret),
    verifyToken: process.env.WA_VERIFY_TOKEN || str(v.whatsappVerifyToken),
  };
  waCache = { at: Date.now(), cfg };
  return cfg;
}

type WaMessage = { id?: string; from?: string; timestamp?: string; type?: string; text?: { body?: string }; image?: { id?: string; mime_type?: string; caption?: string }; document?: { id?: string; filename?: string; mime_type?: string; caption?: string }; video?: { id?: string; mime_type?: string; caption?: string }; audio?: { id?: string; mime_type?: string }; location?: { latitude?: number; longitude?: number; name?: string; address?: string }; interactive?: unknown; button?: { text?: string }; };
type WaStatus = { id?: string; status?: string; timestamp?: string; recipient_id?: string; errors?: unknown[] };

function rawBody(req: Request): Buffer | undefined { return (req as Request & { rawBody?: Buffer }).rawBody; }
async function verifySignature(req: Request): Promise<boolean> {
  const { appSecret } = await waConfig();
  if (!appSecret) return false;
  const signature = req.header('x-hub-signature-256');
  const body = rawBody(req);
  if (!signature?.startsWith('sha256=') || !body) return false;
  const expected = createHmac('sha256', appSecret).update(body).digest();
  let supplied: Buffer;
  try { supplied = Buffer.from(signature.slice(7), 'hex'); } catch { return false; }
  return supplied.length === expected.length && timingSafeEqual(supplied, expected);
}

router.get('/whatsapp/webhook', async (req, res, next) => {
  const mode = req.query['hub.mode'];
  const token = req.query['hub.verify_token'];
  const challenge = req.query['hub.challenge'];
  const { verifyToken } = await waConfig();
  if (mode === 'subscribe' && typeof token === 'string' && verifyToken && token === verifyToken && typeof challenge === 'string') {
    return res.status(200).type('text/plain').send(challenge);
  }
  return res.sendStatus(403);
});

router.post('/whatsapp/webhook', async (req, res) => {
  if (!(await verifySignature(req))) return res.sendStatus(401);
  if (req.body?.object !== 'whatsapp_business_account' || !Array.isArray(req.body?.entry)) return res.sendStatus(404);
  res.sendStatus(200);
  try {
    for (const entry of req.body.entry as Array<{ changes?: Array<{ field?: string; value?: any }> }>) {
      for (const change of entry.changes || []) {
        if (change.field !== 'messages') continue;
        const value = change.value || {};
        const metadataPhoneId = String(value.metadata?.phone_number_id || '');
        const { phoneNumberId } = await waConfig();
  if (phoneNumberId && metadataPhoneId !== phoneNumberId) continue;
        const contacts = new Map<string, string>((value.contacts || []).map((c: any) => [String(c.wa_id || ''), String(c.profile?.name || '')]));
        for (const message of (value.messages || []) as WaMessage[]) {
          const waId = String(message.from || '');
          if (!waId || !message.id) continue;
          const providerMessageId = `wa:${message.id}`;
          const timestamp = message.timestamp ? new Date(Number(message.timestamp) * 1000) : new Date();
          const text = message.text?.body || message.image?.caption || message.document?.caption || message.video?.caption || message.button?.text || (message.location ? `موقع: ${message.location.latitude}, ${message.location.longitude}` : `[${message.type || 'رسالة'}]`);
          const attachments = message.type === 'text' ? [] : [{ type: message.type || 'unknown', mediaId: message.image?.id || message.document?.id || message.video?.id || message.audio?.id || null, filename: message.document?.filename || null, mimeType: message.image?.mime_type || message.document?.mime_type || message.video?.mime_type || message.audio?.mime_type || null, location: message.location || null }];
          const client = await pool.connect();
          try {
            await client.query('BEGIN');
            const dedupe = await client.query(`INSERT INTO social_webhook_events(provider,event_key) VALUES('whatsapp',$1) ON CONFLICT(event_key) DO NOTHING RETURNING id`, [providerMessageId]);
            if (!dedupe.rowCount) { await client.query('COMMIT'); continue; }
            const conversation = await client.query(
              `INSERT INTO social_conversations(provider,page_id,participant_psid,participant_name,last_message_text,last_message_at,unread_count)
               VALUES('whatsapp',$1,$2,$3,$4,$5,1)
               ON CONFLICT(provider,page_id,participant_psid) DO UPDATE SET participant_name=COALESCE(EXCLUDED.participant_name,social_conversations.participant_name), last_message_text=EXCLUDED.last_message_text,last_message_at=EXCLUDED.last_message_at,unread_count=social_conversations.unread_count+1,updated_at=NOW()
               RETURNING id`, [metadataPhoneId, waId, contacts.get(waId) || null, text.slice(0, 8000), timestamp]
            );
            await client.query(`INSERT INTO social_messages(conversation_id,provider_message_id,direction,message_text,attachments,delivery_status,provider_timestamp)
              VALUES($1,$2,'inbound',$3,$4::jsonb,'received',$5) ON CONFLICT(provider_message_id) DO NOTHING`,
              [conversation.rows[0].id, providerMessageId, text.slice(0,8000), JSON.stringify(attachments), timestamp]);
            await client.query('COMMIT');
             void maybeAutoReply('whatsapp', { conversationId: conversation.rows[0].id, participantId: waId, pageId: metadataPhoneId });
          } catch (error) { await client.query('ROLLBACK'); console.error('WhatsApp webhook message failed:', error); }
          finally { client.release(); }
        }
        for (const status of (value.statuses || []) as WaStatus[]) {
          if (!status.id || !status.status) continue;
          const statusMap: Record<string,string> = { sent:'sent', delivered:'delivered', read:'read', failed:'failed' };
          const mapped = statusMap[status.status];
          if (mapped) await pool.query(`UPDATE social_messages SET delivery_status=$2 WHERE provider_message_id=$1`, [`wa:${status.id}`, mapped]);
        }
      }
    }
  } catch (error) { console.error('WhatsApp webhook processing failed:', error); }
});

router.get('/admin/whatsapp/status', requireAuth, requireAdmin, async (_req,res,next) => {
  try {
    const c = await waConfig();
    res.json({ success:true, configured:Boolean(c.phoneNumberId && c.accessToken && c.appSecret && c.verifyToken), phoneNumberConnected:Boolean(c.phoneNumberId && c.accessToken), webhookConfigured:Boolean(c.appSecret && c.verifyToken), phoneNumberId:c.phoneNumberId || null, graphVersion });
  } catch(e) { next(e); }
});

router.get('/admin/whatsapp/conversations', requireAuth, requireAdmin, async(req,res,next)=>{
  try {
    const parsed=z.object({status:z.enum(['open','pending','closed','all']).default('open'),q:z.string().trim().max(120).optional(),page:z.coerce.number().int().min(1).default(1),limit:z.coerce.number().int().min(1).max(60).default(30)}).safeParse(req.query);
    if(!parsed.success)return res.status(400).json({success:false,message:'معايير البحث غير صحيحة.'});
    const {status,q,page,limit}=parsed.data; const values:unknown[]=[]; const where:string[]=["provider='whatsapp'"];
    if(status!=='all'){values.push(status);where.push(`status=$${values.length}`);}
    if(q){values.push(`%${q}%`);where.push(`(COALESCE(participant_name,'') ILIKE $${values.length} OR participant_psid ILIKE $${values.length} OR COALESCE(last_message_text,'') ILIKE $${values.length})`);}
    const clause=`WHERE ${where.join(' AND ')}`;
    const count=await pool.query(`SELECT COUNT(*)::int AS total FROM social_conversations ${clause}`,values);
    const rows=await pool.query(`SELECT c.id,c.participant_psid,c.participant_name,c.customer_id,c.status,c.last_message_text,c.last_message_at,c.unread_count,c.assigned_to_user_id,u.full_name AS assignee_name FROM social_conversations c LEFT JOIN users u ON u.id=c.assigned_to_user_id ${clause} ORDER BY last_message_at DESC NULLS LAST LIMIT $${values.length+1} OFFSET $${values.length+2}`,[...values,limit,(page-1)*limit]);
    return res.json({success:true,conversations:rows.rows.map(r=>({id:r.id,participantId:r.participant_psid,participantName:r.participant_name||'عميل WhatsApp',customerId:r.customer_id,status:r.status,lastMessage:r.last_message_text,lastMessageAt:r.last_message_at,unreadCount:r.unread_count,assignedToUserId:r.assigned_to_user_id,assigneeName:r.assignee_name})),pagination:{page,limit,total:count.rows[0].total}});
  }catch(error){return next(error);}
});

router.get('/admin/whatsapp/conversations/:id/messages', requireAuth, requireAdmin, async(req,res,next)=>{
  try{
    const id=z.string().uuid().safeParse(req.params.id);if(!id.success)return res.status(400).json({success:false,message:'معرف المحادثة غير صحيح.'});
    const conversation=await pool.query("SELECT id FROM social_conversations WHERE id=$1 AND provider='whatsapp'",[id.data]);if(!conversation.rowCount)return res.status(404).json({success:false,message:'المحادثة غير موجودة.'});
    const rows=await pool.query('SELECT id,direction,message_text,attachments,delivery_status,provider_timestamp,created_at FROM social_messages WHERE conversation_id=$1 ORDER BY created_at ASC LIMIT 300',[id.data]);
    await pool.query('UPDATE social_conversations SET unread_count=0 WHERE id=$1',[id.data]);
    return res.json({success:true,messages:rows.rows.map(r=>({id:r.id,direction:r.direction,text:r.message_text,attachments:r.attachments,status:r.delivery_status,createdAt:r.provider_timestamp||r.created_at}))});
  }catch(error){return next(error);}
});

router.post('/admin/whatsapp/conversations/:id/reply', requireAuth, requireAdmin, async(req,res,next)=>{ const wa=await waConfig(); const phoneNumberId=wa.phoneNumberId, accessToken=wa.accessToken;
  try{
    const id=z.string().uuid().safeParse(req.params.id);const body=z.object({text:z.string().trim().min(1).max(4096)}).safeParse(req.body);
    if(!id.success||!body.success)return res.status(400).json({success:false,message:'نص الرسالة غير صحيح.'});
    if(!phoneNumberId||!accessToken)return res.status(503).json({success:false,message:'لم يتم إعداد WhatsApp Cloud API بعد.'});
    const conversation=await pool.query("SELECT id,page_id,participant_psid FROM social_conversations WHERE id=$1 AND provider='whatsapp'",[id.data]);
    if(!conversation.rowCount)return res.status(404).json({success:false,message:'المحادثة غير موجودة.'});
    const row=conversation.rows[0];if(row.page_id!==phoneNumberId)return res.status(403).json({success:false,message:'المحادثة لا تتبع رقم WhatsApp المرتبط.'});
    const lastInbound=await pool.query(`SELECT provider_timestamp,created_at FROM social_messages WHERE conversation_id=$1 AND direction='inbound' ORDER BY COALESCE(provider_timestamp,created_at) DESC LIMIT 1`,[id.data]);
    const lastInboundAt=lastInbound.rows[0]?new Date(lastInbound.rows[0].provider_timestamp||lastInbound.rows[0].created_at).getTime():0;
    if(!lastInboundAt||Date.now()-lastInboundAt>24*60*60*1000)return res.status(403).json({success:false,message:'انتهت نافذة خدمة العملاء في WhatsApp (24 ساعة). استخدم قالب رسالة معتمداً لبدء محادثة جديدة.'});
    const response=await fetch(`https://graph.facebook.com/${graphVersion}/${phoneNumberId}/messages`,{method:'POST',headers:{'Content-Type':'application/json','Authorization':`Bearer ${accessToken}`},body:JSON.stringify({messaging_product:'whatsapp',recipient_type:'individual',to:row.participant_psid,type:'text',text:{preview_url:false,body:body.data.text}})});
    const result=await response.json() as {messages?:Array<{id?:string}>;error?:{message?:string}};const messageId=result.messages?.[0]?.id;
    if(!response.ok||!messageId){await pool.query(`INSERT INTO social_messages(conversation_id,direction,message_text,delivery_status,sent_by) VALUES($1,'outbound',$2,'failed',$3)`,[id.data,body.data.text,req.authUser!.id]);return res.status(502).json({success:false,message:result.error?.message||'تعذر إرسال الرسالة إلى WhatsApp.'});}
    await pool.query(`INSERT INTO social_messages(conversation_id,provider_message_id,direction,message_text,delivery_status,sent_by,provider_timestamp) VALUES($1,$2,'outbound',$3,'sent',$4,NOW())`,[id.data,`wa:${messageId}`,body.data.text,req.authUser!.id]);
    await pool.query('UPDATE social_conversations SET last_message_text=$2,last_message_at=NOW(),updated_at=NOW() WHERE id=$1',[id.data,body.data.text]);
    return res.json({success:true,messageId});
  }catch(error){return next(error);}
});

router.patch('/admin/whatsapp/conversations/:id/status', requireAuth, requireAdmin, async(req,res,next)=>{
  try{const id=z.string().uuid().safeParse(req.params.id);const body=z.object({status:z.enum(['open','pending','closed'])}).safeParse(req.body);if(!id.success||!body.success)return res.status(400).json({success:false,message:'الحالة غير صحيحة.'});const result=await pool.query("UPDATE social_conversations SET status=$2,updated_at=NOW() WHERE id=$1 AND provider='whatsapp' RETURNING id",[id.data,body.data.status]);if(!result.rowCount)return res.status(404).json({success:false,message:'المحادثة غير موجودة.'});return res.json({success:true});}catch(error){return next(error);}
});

export default router;
