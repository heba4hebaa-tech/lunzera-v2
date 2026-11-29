import { Router, type Request } from 'express';
import { createHmac, timingSafeEqual } from 'node:crypto';
import { z } from 'zod';
import { pool } from './db';
import { requireAuth, requireAdmin } from './auth';
import { maybeAutoReply } from './auto-reply';

const router = Router();
const graphVersion = process.env.META_GRAPH_VERSION || 'v27.0';
type MetaConfig = { pageId: string; pageToken: string; appSecret: string; verifyToken: string };
let metaCache: { at: number; cfg: MetaConfig } | null = null;
async function metaConfig(): Promise<MetaConfig> {
  if (metaCache && Date.now() - metaCache.at < 60000) return metaCache.cfg;
  let stored: Record<string, unknown> = {};
  try {
    const r = await pool.query("SELECT value FROM app_settings WHERE key='social'");
    if (r.rows[0]?.value && typeof r.rows[0].value === 'object') stored = r.rows[0].value;
  } catch { /* env fallback */ }
  const str = (v: unknown) => typeof v === 'string' ? v.trim() : '';
  const cfg: MetaConfig = {
    pageId: process.env.META_PAGE_ID || str(stored.metaPageId),
    pageToken: process.env.META_PAGE_ACCESS_TOKEN || str(stored.metaAccessToken),
    appSecret: process.env.META_APP_SECRET || str(stored.metaAppSecret),
    verifyToken: process.env.META_VERIFY_TOKEN || str(stored.metaVerifyToken),
  };
  metaCache = { at: Date.now(), cfg };
  return cfg;
}


type MetaMessage = {
  mid?: string;
  text?: string;
  attachments?: Array<{ type?: string; payload?: { url?: string; sticker_id?: number } }>;
  is_echo?: boolean;
};

type MetaEvent = {
  sender?: { id?: string };
  recipient?: { id?: string };
  timestamp?: number;
  message?: MetaMessage;
  delivery?: unknown;
  read?: unknown;
};

function rawBody(req: Request): Buffer | undefined {
  return (req as Request & { rawBody?: Buffer }).rawBody;
}

async function verifyMetaSignature(req: Request): Promise<boolean> {
  const { appSecret } = await metaConfig();
  if (!appSecret) return false;
  const signature = req.header('x-hub-signature-256');
  const body = rawBody(req);
  if (!signature?.startsWith('sha256=') || !body) return false;
  const expected = createHmac('sha256', appSecret).update(body).digest();
  let supplied: Buffer;
  try { supplied = Buffer.from(signature.slice(7), 'hex'); } catch { return false; }
  return supplied.length === expected.length && timingSafeEqual(supplied, expected);
}

// Meta webhook verification handshake.
router.get('/meta/webhook', async (req, res, next) => {
  const mode = req.query['hub.mode'];
  const token = req.query['hub.verify_token'];
  const challenge = req.query['hub.challenge'];
  const { verifyToken } = await metaConfig();
  if (mode === 'subscribe' && typeof token === 'string' && verifyToken && token === verifyToken && typeof challenge === 'string') {
    return res.status(200).type('text/plain').send(challenge);
  }
  return res.sendStatus(403);
});

// Public endpoint called by Meta. Raw-body HMAC verification is mandatory.
router.post('/meta/webhook', async (req, res, next) => {
  const meta = await metaConfig(); const { pageId } = meta;
  if (!(await verifyMetaSignature(req))) return res.sendStatus(401);
  if (req.body?.object !== 'page' || !Array.isArray(req.body?.entry)) return res.sendStatus(404);

  // Acknowledge quickly; process each event with idempotent inserts.
  res.sendStatus(200);
  try {
    for (const entry of req.body.entry as Array<{ id?: string; messaging?: MetaEvent[] }>) {
      const eventPageId = String(entry.id || '');
      if (pageId && eventPageId !== pageId) continue;
      for (const event of entry.messaging || []) {
        const message = event.message;
        const senderId = event.sender?.id;
        const recipientId = event.recipient?.id;
        if (!message || !senderId || !recipientId) continue;
        const isEcho = Boolean(message.is_echo);
        const psid = isEcho ? recipientId : senderId;
        const targetPageId = isEcho ? senderId : eventPageId || recipientId;
        const messageId = message.mid || `${targetPageId}:${psid}:${event.timestamp || Date.now()}:${isEcho ? 'echo' : 'in'}`;
        const eventKey = `messenger:${messageId}`;
        const text = typeof message.text === 'string' ? message.text.slice(0, 8000) : '';
        const attachments = Array.isArray(message.attachments) ? message.attachments : [];
        const createdAt = event.timestamp ? new Date(event.timestamp) : new Date();

        const client = await pool.connect();
        try {
          await client.query('BEGIN');
          const dedupe = await client.query(
            `INSERT INTO social_webhook_events(provider,event_key) VALUES('messenger',$1)
             ON CONFLICT(event_key) DO NOTHING RETURNING id`, [eventKey]
          );
          if (!dedupe.rowCount) { await client.query('COMMIT'); continue; }
          const conversation = await client.query(
            `INSERT INTO social_conversations(provider,page_id,participant_psid,last_message_text,last_message_at,unread_count)
             VALUES('messenger',$1,$2,$3,$4,$5)
             ON CONFLICT(provider,page_id,participant_psid) DO UPDATE SET
               last_message_text=EXCLUDED.last_message_text,
               last_message_at=EXCLUDED.last_message_at,
               unread_count=social_conversations.unread_count + EXCLUDED.unread_count,
               updated_at=NOW()
             RETURNING id`,
            [targetPageId, psid, text || (attachments.length ? 'مرفق' : ''), createdAt, isEcho ? 0 : 1]
          );
          await client.query(
            `INSERT INTO social_messages(conversation_id,provider_message_id,direction,message_text,attachments,delivery_status,provider_timestamp)
             VALUES($1,$2,$3,$4,$5::jsonb,$6,$7)
             ON CONFLICT(provider_message_id) DO NOTHING`,
            [conversation.rows[0].id, message.mid || null, isEcho ? 'outbound' : 'inbound', text || null,
             JSON.stringify(attachments), isEcho ? 'sent' : 'received', createdAt]
          );
          await client.query('COMMIT');
             void maybeAutoReply('messenger', { conversationId: conversation.rows[0].id, participantId: psid, pageId: targetPageId });
        } catch (error) {
          await client.query('ROLLBACK');
          console.error('Messenger webhook event processing failed:', error);
        } finally { client.release(); }
      }
    }
  } catch (error) {
    // The webhook was acknowledged; log processing failure for operational monitoring.
    console.error('Messenger webhook processing failed:', error);
  }
});

router.get('/admin/meta/status', requireAuth, requireAdmin, async (_req, res, next) => {
  try {
    const c = await metaConfig();
    res.json({ success: true, configured: Boolean(c.pageId && c.pageToken && c.appSecret && c.verifyToken),
      pageConnected: Boolean(c.pageId && c.pageToken), webhookConfigured: Boolean(c.appSecret && c.verifyToken),
      pageId: c.pageId || null, graphVersion });
  } catch (e) { next(e); }
});

router.get('/admin/meta/conversations', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    const parsed = z.object({ status: z.enum(['open','pending','closed','all']).default('open'), q: z.string().trim().max(120).optional(), page: z.coerce.number().int().min(1).default(1), limit: z.coerce.number().int().min(1).max(60).default(30) }).safeParse(req.query);
    if (!parsed.success) return res.status(400).json({ success:false, message:'معايير البحث غير صحيحة.' });
    const { status, q, page, limit } = parsed.data;
    const values: unknown[] = [];
    const where: string[] = ["provider='messenger'"];
    if (status !== 'all') { values.push(status); where.push(`status=$${values.length}`); }
    if (q) { values.push(`%${q}%`); where.push(`(COALESCE(participant_name,'') ILIKE $${values.length} OR participant_psid ILIKE $${values.length} OR COALESCE(last_message_text,'') ILIKE $${values.length})`); }
    const clause = `WHERE ${where.join(' AND ')}`;
    const count = await pool.query(`SELECT COUNT(*)::int AS total FROM social_conversations ${clause}`, values);
    const rows = await pool.query(
      `SELECT c.id,c.participant_psid,c.participant_name,c.customer_id,c.status,c.last_message_text,c.last_message_at,c.unread_count,c.assigned_to_user_id,u.full_name AS assignee_name
       FROM social_conversations c LEFT JOIN users u ON u.id=c.assigned_to_user_id ${clause} ORDER BY last_message_at DESC NULLS LAST LIMIT $${values.length+1} OFFSET $${values.length+2}`,
      [...values, limit, (page-1)*limit]
    );
    return res.json({ success:true, conversations:rows.rows.map(r=>({ id:r.id, participantId:r.participant_psid,
      participantName:r.participant_name || 'عميل Messenger', customerId:r.customer_id, status:r.status,
      lastMessage:r.last_message_text, lastMessageAt:r.last_message_at, unreadCount:r.unread_count, assignedToUserId:r.assigned_to_user_id, assigneeName:r.assignee_name })),
      pagination:{ page, limit, total:count.rows[0].total } });
  } catch (error) { return next(error); }
});

router.get('/admin/meta/conversations/:id/messages', requireAuth, requireAdmin, async (req,res,next)=>{
  try {
    const id=z.string().uuid().safeParse(req.params.id);
    if(!id.success)return res.status(400).json({success:false,message:'معرف المحادثة غير صحيح.'});
    const conversation=await pool.query('SELECT id FROM social_conversations WHERE id=$1',[id.data]);
    if(!conversation.rowCount)return res.status(404).json({success:false,message:'المحادثة غير موجودة.'});
    const rows=await pool.query(`SELECT id,direction,message_text,attachments,delivery_status,provider_timestamp,created_at
      FROM social_messages WHERE conversation_id=$1 ORDER BY created_at ASC LIMIT 300`,[id.data]);
    await pool.query('UPDATE social_conversations SET unread_count=0 WHERE id=$1',[id.data]);
    return res.json({success:true,messages:rows.rows.map(r=>({id:r.id,direction:r.direction,text:r.message_text,attachments:r.attachments,status:r.delivery_status,createdAt:r.provider_timestamp||r.created_at}))});
  }catch(error){return next(error);}
});

router.post('/admin/meta/conversations/:id/reply', requireAuth, requireAdmin, async (req,res,next)=>{
  const meta = await metaConfig(); const { pageId, pageToken } = meta;
  try {
    const id=z.string().uuid().safeParse(req.params.id);
    const body=z.object({ text:z.string().trim().min(1).max(2000) }).safeParse(req.body);
    if(!id.success||!body.success)return res.status(400).json({success:false,message:'نص الرسالة غير صحيح.'});
    if(!pageId||!pageToken)return res.status(503).json({success:false,message:'لم يتم إعداد ربط صفحة Meta بعد.'});
    const conversation=await pool.query(`SELECT id,page_id,participant_psid FROM social_conversations WHERE id=$1 AND provider='messenger'`,[id.data]);
    if(!conversation.rowCount)return res.status(404).json({success:false,message:'المحادثة غير موجودة.'});
    const row=conversation.rows[0];
    if(row.page_id!==pageId)return res.status(403).json({success:false,message:'المحادثة لا تتبع صفحة Meta المرتبطة.'});
    const lastInbound=await pool.query(`SELECT provider_timestamp,created_at FROM social_messages
      WHERE conversation_id=$1 AND direction='inbound' ORDER BY COALESCE(provider_timestamp,created_at) DESC LIMIT 1`,[id.data]);
    const lastInboundAt=lastInbound.rows[0] ? new Date(lastInbound.rows[0].provider_timestamp || lastInbound.rows[0].created_at).getTime() : 0;
    if(!lastInboundAt || Date.now()-lastInboundAt > 24*60*60*1000){
      return res.status(403).json({success:false,message:'انتهت نافذة الرد القياسية البالغة 24 ساعة في Messenger. لا ترسل رسالة خارجها إلا باستخدام نوع/وسم مسموح به وفق سياسة Meta.'});
    }

    const response=await fetch(`https://graph.facebook.com/${graphVersion}/${pageId}/messages?access_token=${encodeURIComponent(pageToken)}`,{
      method:'POST',headers:{'Content-Type':'application/json','Authorization':`Bearer ${pageToken}`},
      body:JSON.stringify({recipient:{id:row.participant_psid},messaging_type:'RESPONSE',message:{text:body.data.text}})
    });
    const result=await response.json() as { message_id?:string; error?:{message?:string;code?:number} };
    if(!response.ok||!result.message_id){
      await pool.query(`INSERT INTO social_messages(conversation_id,direction,message_text,delivery_status,sent_by)
        VALUES($1,'outbound',$2,'failed',$3)`,[id.data,body.data.text,req.authUser!.id]);
      return res.status(502).json({success:false,message:result.error?.message||'تعذر إرسال الرسالة إلى Meta.'});
    }
    await pool.query(`INSERT INTO social_messages(conversation_id,provider_message_id,direction,message_text,delivery_status,sent_by,provider_timestamp)
      VALUES($1,$2,'outbound',$3,'sent',$4,NOW())`,[id.data,result.message_id,body.data.text,req.authUser!.id]);
    await pool.query(`UPDATE social_conversations SET last_message_text=$2,last_message_at=NOW(),updated_at=NOW() WHERE id=$1`,[id.data,body.data.text]);
    return res.json({success:true,messageId:result.message_id});
  }catch(error){return next(error);}
});

router.patch('/admin/meta/conversations/:id/status', requireAuth, requireAdmin, async(req,res,next)=>{
  try{
    const id=z.string().uuid().safeParse(req.params.id);
    const body=z.object({status:z.enum(['open','pending','closed'])}).safeParse(req.body);
    if(!id.success||!body.success)return res.status(400).json({success:false,message:'الحالة غير صحيحة.'});
    const result=await pool.query(`UPDATE social_conversations SET status=$2,updated_at=NOW() WHERE id=$1 RETURNING id`,[id.data,body.data.status]);
    if(!result.rowCount)return res.status(404).json({success:false,message:'المحادثة غير موجودة.'});
    return res.json({success:true});
  }catch(error){return next(error);}
});

export default router;
