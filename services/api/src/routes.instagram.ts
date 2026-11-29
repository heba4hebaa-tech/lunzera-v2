import { Router, type Request } from 'express';
import { createHmac, timingSafeEqual } from 'node:crypto';
import { z } from 'zod';
import { pool } from './db';
import { requireAuth, requireAdmin } from './auth';
import { maybeAutoReply } from './auto-reply';

const router = Router();
const graphVersion = process.env.INSTAGRAM_GRAPH_VERSION || process.env.META_GRAPH_VERSION || 'v27.0';
const graphHost = (process.env.INSTAGRAM_GRAPH_HOST || 'https://graph.facebook.com').replace(/\/$/, '');
type IgConfig = { instagramAccountId: string; accessToken: string; appSecret: string; verifyToken: string };
let igCache: { at: number; cfg: IgConfig } | null = null;
async function igConfig(): Promise<IgConfig> {
  if (igCache && Date.now() - igCache.at < 60000) return igCache.cfg;
  let v: Record<string, unknown> = {};
  try { const r = await pool.query("SELECT value FROM app_settings WHERE key='social'"); if (r.rows[0]?.value && typeof r.rows[0].value === 'object') v = r.rows[0].value; } catch {}
  const str = (x: unknown) => typeof x === 'string' ? x.trim() : '';
  const cfg: IgConfig = {
    instagramAccountId: process.env.INSTAGRAM_ACCOUNT_ID || str(v.instagramAccountId),
    accessToken: process.env.INSTAGRAM_ACCESS_TOKEN || str(v.instagramAccessToken),
    appSecret: process.env.INSTAGRAM_APP_SECRET || process.env.META_APP_SECRET || str(v.metaAppSecret),
    verifyToken: process.env.INSTAGRAM_VERIFY_TOKEN || str(v.metaVerifyToken) || str(v.whatsappVerifyToken),
  };
  igCache = { at: Date.now(), cfg };
  return cfg;
}

type InstagramMessage = { mid?: string; text?: string; is_echo?: boolean; attachments?: Array<{ type?: string; payload?: { url?: string } }> };
type InstagramEvent = { sender?: { id?: string }; recipient?: { id?: string }; timestamp?: number; message?: InstagramMessage };
function rawBody(req: Request): Buffer | undefined { return (req as Request & { rawBody?: Buffer }).rawBody; }
async function verifySignature(req: Request): Promise<boolean> {
  const { appSecret } = await igConfig();
  if (!appSecret) return false;
  const signature = req.header('x-hub-signature-256'); const body = rawBody(req);
  if (!signature?.startsWith('sha256=') || !body) return false;
  const expected = createHmac('sha256', appSecret).update(body).digest();
  let supplied: Buffer;
  try { supplied = Buffer.from(signature.slice(7), 'hex'); } catch { return false; }
  return supplied.length === expected.length && timingSafeEqual(supplied, expected);
}

router.get('/instagram/webhook', async (req, res, next) => {
  const mode = req.query['hub.mode']; const token = req.query['hub.verify_token']; const challenge = req.query['hub.challenge'];
  const { verifyToken } = await igConfig();
  if (mode === 'subscribe' && typeof token === 'string' && verifyToken && token === verifyToken && typeof challenge === 'string') return res.status(200).type('text/plain').send(challenge);
  return res.sendStatus(403);
});

router.post('/instagram/webhook', async (req, res) => {
  if (!(await verifySignature(req))) return res.sendStatus(401);
  if (req.body?.object !== 'instagram' || !Array.isArray(req.body?.entry)) return res.sendStatus(404);
  res.sendStatus(200);
  try {
    for (const entry of req.body.entry as Array<{ id?: string; time?: number; messaging?: InstagramEvent[] }>) {
      const accountId = String(entry.id || '');
      const { instagramAccountId } = await igConfig();
      if (instagramAccountId && accountId !== instagramAccountId) continue;
      for (const event of entry.messaging || []) {
        const message = event.message; const senderId = event.sender?.id; const recipientId = event.recipient?.id;
        if (!message || !senderId || !recipientId) continue;
        const isEcho = Boolean(message.is_echo);
        const participantId = isEcho ? recipientId : senderId;
        const targetAccountId = isEcho ? senderId : accountId || recipientId;
        const providerMessageId = message.mid || `ig:${targetAccountId}:${participantId}:${event.timestamp || Date.now()}`;
        const eventKey = `instagram:${providerMessageId}`;
        const messageText = typeof message.text === 'string' ? message.text.slice(0, 8000) : '';
        const attachments = Array.isArray(message.attachments) ? message.attachments : [];
        const createdAt = event.timestamp ? new Date(event.timestamp) : new Date();
        const client = await pool.connect();
        try {
          await client.query('BEGIN');
          const dedupe = await client.query("INSERT INTO social_webhook_events(provider,event_key) VALUES('instagram',$1) ON CONFLICT(event_key) DO NOTHING RETURNING id", [eventKey]);
          if (!dedupe.rowCount) { await client.query('COMMIT'); continue; }
          const conversation = await client.query(
            `INSERT INTO social_conversations(provider,page_id,participant_psid,last_message_text,last_message_at,unread_count)
             VALUES('instagram',$1,$2,$3,$4,$5)
             ON CONFLICT(provider,page_id,participant_psid) DO UPDATE SET last_message_text=EXCLUDED.last_message_text,last_message_at=EXCLUDED.last_message_at,unread_count=social_conversations.unread_count+EXCLUDED.unread_count,updated_at=NOW()
             RETURNING id`,
            [targetAccountId, participantId, messageText || (attachments.length ? 'مرفق' : ''), createdAt, isEcho ? 0 : 1]
          );
          await client.query(
            `INSERT INTO social_messages(conversation_id,provider_message_id,direction,message_text,attachments,delivery_status,provider_timestamp)
             VALUES($1,$2,$3,$4,$5::jsonb,$6,$7) ON CONFLICT(provider_message_id) DO NOTHING`,
            [conversation.rows[0].id, `ig:${providerMessageId}`, isEcho ? 'outbound' : 'inbound', messageText || null, JSON.stringify(attachments), isEcho ? 'sent' : 'received', createdAt]
          );
          await client.query('COMMIT');
             void maybeAutoReply('instagram', { conversationId: conversation.rows[0].id, participantId: participantId, pageId: targetAccountId });
        } catch (error) { await client.query('ROLLBACK'); console.error('Instagram webhook event processing failed:', error); }
        finally { client.release(); }
      }
    }
  } catch (error) { console.error('Instagram webhook processing failed:', error); }
});

router.get('/admin/instagram/status', requireAuth, requireAdmin, async (_req, res, next) => {
  try {
    const c = await igConfig();
    res.json({ success: true, configured: Boolean(c.instagramAccountId && c.accessToken && c.appSecret && c.verifyToken), accountConnected: Boolean(c.instagramAccountId && c.accessToken), webhookConfigured: Boolean(c.appSecret && c.verifyToken), accountId: c.instagramAccountId || null, graphVersion, graphHost });
  } catch (e) { next(e); }
});

router.get('/admin/instagram/conversations', requireAuth, requireAdmin, async (req, res, next) => {
  try {
    const parsed = z.object({ status: z.enum(['open','pending','closed','all']).default('open'), q: z.string().trim().max(120).optional(), page: z.coerce.number().int().min(1).default(1), limit: z.coerce.number().int().min(1).max(60).default(30) }).safeParse(req.query);
    if (!parsed.success) return res.status(400).json({ success:false, message:'معايير البحث غير صحيحة.' });
    const { status, q, page, limit } = parsed.data; const values: unknown[] = []; const where: string[] = ["provider='instagram'"];
    if (status !== 'all') { values.push(status); where.push(`status=$${values.length}`); }
    if (q) { values.push(`%${q}%`); where.push(`(COALESCE(participant_name,'') ILIKE $${values.length} OR participant_psid ILIKE $${values.length} OR COALESCE(last_message_text,'') ILIKE $${values.length})`); }
    const clause = `WHERE ${where.join(' AND ')}`;
    const count = await pool.query(`SELECT COUNT(*)::int AS total FROM social_conversations ${clause}`, values);
    const rows = await pool.query(`SELECT c.id,c.participant_psid,c.participant_name,c.customer_id,c.status,c.last_message_text,c.last_message_at,c.unread_count,c.assigned_to_user_id,u.full_name AS assignee_name FROM social_conversations c LEFT JOIN users u ON u.id=c.assigned_to_user_id ${clause} ORDER BY last_message_at DESC NULLS LAST LIMIT $${values.length+1} OFFSET $${values.length+2}`, [...values, limit, (page-1)*limit]);
    return res.json({ success:true, conversations:rows.rows.map(r=>({ id:r.id, participantId:r.participant_psid, participantName:r.participant_name || 'عميل Instagram', customerId:r.customer_id, status:r.status, lastMessage:r.last_message_text, lastMessageAt:r.last_message_at, unreadCount:r.unread_count, assignedToUserId:r.assigned_to_user_id, assigneeName:r.assignee_name })), pagination:{page,limit,total:count.rows[0].total} });
  } catch (error) { return next(error); }
});

router.get('/admin/instagram/conversations/:id/messages', requireAuth, requireAdmin, async (req,res,next) => {
  try {
    const id=z.string().uuid().safeParse(req.params.id); if(!id.success) return res.status(400).json({success:false,message:'معرف المحادثة غير صحيح.'});
    const conversation=await pool.query("SELECT id FROM social_conversations WHERE id=$1 AND provider='instagram'",[id.data]);
    if(!conversation.rowCount) return res.status(404).json({success:false,message:'المحادثة غير موجودة.'});
    const rows=await pool.query('SELECT id,direction,message_text,attachments,delivery_status,provider_timestamp,created_at FROM social_messages WHERE conversation_id=$1 ORDER BY created_at ASC LIMIT 300',[id.data]);
    await pool.query('UPDATE social_conversations SET unread_count=0 WHERE id=$1',[id.data]);
    return res.json({success:true,messages:rows.rows.map(r=>({id:r.id,direction:r.direction,text:r.message_text,attachments:r.attachments,status:r.delivery_status,createdAt:r.provider_timestamp||r.created_at}))});
  } catch(error) { return next(error); }
});

router.post('/admin/instagram/conversations/:id/reply', requireAuth, requireAdmin, async (req,res,next) => {
    const cfg=await igConfig(); const accessToken=cfg.accessToken, instagramAccountId=cfg.instagramAccountId;
  try {
    const id=z.string().uuid().safeParse(req.params.id); const body=z.object({text:z.string().trim().min(1).max(2000)}).safeParse(req.body);
    if(!id.success||!body.success) return res.status(400).json({success:false,message:'نص الرسالة غير صحيح.'});
    if(!instagramAccountId||!accessToken) return res.status(503).json({success:false,message:'لم يتم إعداد Instagram Messaging API بعد.'});
    const conversation=await pool.query("SELECT id,page_id,participant_psid FROM social_conversations WHERE id=$1 AND provider='instagram'",[id.data]);
    if(!conversation.rowCount) return res.status(404).json({success:false,message:'المحادثة غير موجودة.'});
    const row=conversation.rows[0]; if(row.page_id!==instagramAccountId) return res.status(403).json({success:false,message:'المحادثة لا تتبع حساب Instagram المرتبط.'});
    const lastInbound=await pool.query("SELECT provider_timestamp,created_at FROM social_messages WHERE conversation_id=$1 AND direction='inbound' ORDER BY COALESCE(provider_timestamp,created_at) DESC LIMIT 1",[id.data]);
    const lastInboundAt=lastInbound.rows[0]?new Date(lastInbound.rows[0].provider_timestamp||lastInbound.rows[0].created_at).getTime():0;
    if(!lastInboundAt||Date.now()-lastInboundAt>24*60*60*1000) return res.status(403).json({success:false,message:'انتهت نافذة الرد القياسية في Instagram (24 ساعة). لا يمكن إرسال رد عادي خارج النافذة.'});
    const response=await fetch(`${graphHost}/${graphVersion}/${instagramAccountId}/messages`,{method:'POST',headers:{'Content-Type':'application/json','Authorization':`Bearer ${accessToken}`},body:JSON.stringify({recipient:{id:row.participant_psid},message:{text:body.data.text}})});
    const result=await response.json() as {message_id?:string;recipient_id?:string;error?:{message?:string}}; const messageId=result.message_id;
    if(!response.ok||!messageId){await pool.query("INSERT INTO social_messages(conversation_id,direction,message_text,delivery_status,sent_by) VALUES($1,'outbound',$2,'failed',$3)",[id.data,body.data.text,req.authUser!.id]);return res.status(502).json({success:false,message:result.error?.message||'تعذر إرسال الرسالة إلى Instagram.'});}
    await pool.query("INSERT INTO social_messages(conversation_id,provider_message_id,direction,message_text,delivery_status,sent_by,provider_timestamp) VALUES($1,$2,'outbound',$3,'sent',$4,NOW())",[id.data,`ig:${messageId}`,body.data.text,req.authUser!.id]);
    await pool.query('UPDATE social_conversations SET last_message_text=$2,last_message_at=NOW(),updated_at=NOW() WHERE id=$1',[id.data,body.data.text]);
    return res.json({success:true,messageId});
  } catch(error) { return next(error); }
});

router.patch('/admin/instagram/conversations/:id/status', requireAuth, requireAdmin, async(req,res,next)=>{ const cfg=await igConfig(); const accessToken=cfg.accessToken, instagramAccountId=cfg.instagramAccountId;
  try { const id=z.string().uuid().safeParse(req.params.id); const body=z.object({status:z.enum(['open','pending','closed'])}).safeParse(req.body); if(!id.success||!body.success)return res.status(400).json({success:false,message:'الحالة غير صحيحة.'}); const result=await pool.query("UPDATE social_conversations SET status=$2,updated_at=NOW() WHERE id=$1 AND provider='instagram' RETURNING id",[id.data,body.data.status]); if(!result.rowCount)return res.status(404).json({success:false,message:'المحادثة غير موجودة.'}); return res.json({success:true}); } catch(error) { return next(error); }
});

export default router;
